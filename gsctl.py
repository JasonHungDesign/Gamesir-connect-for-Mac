#!/usr/bin/env python3
"""
gsctl - GameSir C3 手柄配置工具（macOS / Linux）

协议提取自 GameSir Connect v1.14.5 的 main.js，详见 PROTOCOL.md。

用法:
    gsctl.py list                     列出所有 HID 设备
    gsctl.py probe                    探测哪个设备是 GameSir
    gsctl.py info                     读设备信息（MAC / 版本 / 生产日期）
    gsctl.py dump                     读出全部按键映射
    gsctl.py get L1                   读单个键
    gsctl.py set FL1 --to A           把背键 M1 映射成 A
    gsctl.py set FL1 --to L1 --to R1  组合键（同时按下生效）
    gsctl.py reset L1                 恢复单键默认
    gsctl.py raw 2b 00 0a ...         发原始载荷，用于试验

注意: 写配置前请先 dump 一次存档，改坏了还能照着改回来。
注意: 这是通用 C3 工具，不支持 T4N Pro / NovaPro；该型号会被跳过，避免误发 C3 报文。
"""

import argparse
import sys
import time

try:
    import hid
except ImportError:
    sys.exit("缺少 hidapi:  pip install hidapi")

FRAME_LEN = 64

QUERY, WRITE, RESET, TEST = 0, 1, 2, 3

CMD = {
    "BaseInfo": 32, "Heartbeat": 33, "EnterUpgrade": 34, "RawReport": 35,
    "ChargeSleep": 36, "Calibration": 37, "ReportRate": 38, "Light": 39,
    "Vibration": 40, "DpadDiagonalLock": 41, "FineCalibration": 42,
    "KeyMapping": 43, "Motion": 44, "Stick": 45, "StickCenter": 46,
    "Macro": 47, "Trigger": 48, "DpadStickSwap": 49, "ProfileSwitch": 50,
    "ProfileName": 51, "ComboKeyTurbo": 52, "KeyMappingBatch": 53,
    "DongleVersion": 54, "PrivateInputReport": 244,
    "KeyMappingBatchReport": 245, "RgbColorReport": 246,
}

KEY_ID = {
    "CIR": 0, "CRO": 1, "TRI": 2, "SQU": 3,
    "L1": 4, "L2": 5, "L3": 6, "R1": 7, "R2": 8, "R3": 9,
    "Sel": 10, "Sta": 11, "Left": 12, "Right": 13, "Up": 14, "Under": 15,
    "FL1": 36, "FR1": 37, "FL2": 38, "FR2": 39, "FL3": 40, "FR3": 41,
    "Camera": 45, "NC": 255,
}
KEY_NAME = {v: k for k, v in KEY_ID.items()}

ALIAS = {
    "A": "CRO", "B": "CIR", "X": "SQU", "Y": "TRI",
    "LB": "L1", "RB": "R1", "LT": "L2", "RT": "R2",
    "M1": "FL1", "M2": "FR1", "M3": "FL2", "M4": "FR2", "M5": "FL3", "M6": "FR3",
    "START": "Sta", "SELECT": "Sel", "MENU": "Sta", "VIEW": "Sel",
    "DUP": "Up", "DDOWN": "Under", "DLEFT": "Left", "DRIGHT": "Right",
}

MAP_MODE = {"none": 0, "pad": 1, "shift": 4}


def key_id_of(token):
    t = str(token).strip().upper()
    if t.isdigit():
        return int(t) & 0xFF
    t = ALIAS.get(t, t)
    for name, val in KEY_ID.items():
        if name.upper() == t:
            return val
    raise SystemExit("不认识的按键: %s" % token)


DISPLAY = {
    "CIR": "B", "CRO": "A", "TRI": "Y", "SQU": "X",
    "L2": "LT", "R2": "RT", "L3": "L3", "R3": "R3",
    "Sel": "View", "Sta": "Menu", "Under": "D-Down",
}


def key_name_of(val):
    name = KEY_NAME.get(val)
    if name is None:
        return "0x%02X" % val
    return DISPLAY.get(name, name)


# ---------------------------------------------------------------- 帧编解码

def encode_frame(cmd, action, payload=b""):
    n = len(payload) + 4
    if n > FRAME_LEN:
        raise SystemExit("载荷太长: %d" % len(payload))
    buf = bytearray(FRAME_LEN)
    buf[0] = cmd & 0xFF
    buf[1] = action & 0xFF
    buf[2] = n & 0xFF
    buf[3:3 + len(payload)] = payload
    buf[n - 1] = sum(buf[0:n - 1]) & 0xFF
    return bytes(buf)


def decode_frame(raw):
    """把 input report 归一化成不带 report id 的帧，并校验 checksum。"""
    r = bytes(raw)
    for cand in (r[1:], r):
        if len(cand) < 4:
            continue
        n = cand[2]
        if not (4 <= n <= FRAME_LEN and n <= len(cand)):
            continue
        if (sum(cand[0:n - 1]) & 0xFF) != cand[n - 1]:
            continue
        return {
            "cmd": cand[0], "action": cand[1], "len": n,
            "data": cand[3:n - 1], "raw": cand[:n],
        }
    return None


# ---------------------------------------------------------------- 设备

def enumerate_reports():
    seen, out = set(), []
    for d in hid.enumerate():
        p = d.get("path")
        if p in seen:
            continue
        seen.add(p)
        out.append(d)
    return out


def open_path(path):
    d = hid.device()
    d.open_path(path)
    d.set_nonblocking(0)
    return d


def transact(dev, cmd, action, payload=b"", timeout=1.2, expect_reply=True):
    dev.write(b"\x00" + encode_frame(cmd, action, payload))
    if not expect_reply:
        return None
    deadline = time.time() + timeout
    while time.time() < deadline:
        rep = dev.read(FRAME_LEN + 1, 120)
        if not rep:
            continue
        f = decode_frame(rep)
        if f and f["cmd"] == cmd:
            return f
    return None


APPLE_VID = 0x05AC
SKIP_WORDS = ("apple internal", "keyboard backlight", "trackpad", "touch bar",
              "headset", "airpods")


def find_device(timeout=0.4):
    """按 BaseInfo 试探。跳过 Apple 自家接口，避免逐个等超时。"""
    rows = enumerate_reports()
    has_t4npro = any(d.get("vendor_id") == 0x3537 and d.get("product_id") == 0x100E for d in rows)
    if has_t4npro:
        print("发现 T4N Pro / NovaPro：gsctl.py 的 C3 协议不适用；请使用 SwiftUI App 的 SAPJoy 按键映射页面（有线写入待真机验证）。",
              file=sys.stderr)
    for d in rows:
        if d.get("vendor_id") == APPLE_VID:
            continue
        if d.get("vendor_id") == 0x3537 and d.get("product_id") == 0x100E:
            continue
        product = (d.get("product_string") or "").lower()
        if any(w in product for w in SKIP_WORDS):
            continue
        try:
            dev = open_path(d["path"])
        except Exception:
            continue
        try:
            f = transact(dev, CMD["BaseInfo"], QUERY, timeout=timeout)
            if f and len(f["data"]) >= 16:
                return dev, d, f
        except Exception:
            pass
        try:
            dev.close()
        except Exception:
            pass
    return None, None, None


# ---------------------------------------------------------------- KeyMapping

def encode_key_mapping(key_id, entries, turbo=0, toggle=0):
    maps = list(entries)[:3]
    while len(maps) < 3:
        maps.append((0, 0))
    b = bytearray(10)
    b[0] = key_id & 0xFF
    b[1] = sum(1 for m in maps if m[0] != 0)
    for i, (mode, kid) in enumerate(maps):
        b[2 + 2 * i] = mode & 0xFF
        b[3 + 2 * i] = kid & 0xFF
    b[8] = turbo & 0xFF
    b[9] = toggle & 0xFF
    return bytes(b)


def decode_key_mapping(data):
    if len(data) < 10:
        return None
    return {
        "key_id": data[0],
        "mapping_id": data[1],
        "map": [(data[2 + 2 * i], data[3 + 2 * i]) for i in range(3)],
        "turbo_times": data[8],
        "toggle": data[9],
    }


def describe(m):
    if not m:
        return "(无响应)"
    parts = []
    for mode, kid in m["map"]:
        if mode == 0:
            continue
        if mode == 1:
            parts.append(key_name_of(kid))
        elif mode == 4:
            parts.append("Shift(%d)" % kid)
        else:
            parts.append("mode%d:%d" % (mode, kid))
    body = " + ".join(parts) if parts else "原样"
    extra = []
    if m["turbo_times"]:
        extra.append("连发×%d" % m["turbo_times"])
    if m["toggle"]:
        extra.append("切换模式")
    return "%s -> %s%s" % (
        key_name_of(m["key_id"]), body, ("  " + " ".join(extra)) if extra else "")


# ---------------------------------------------------------------- 子命令

def cmd_list(_args):
    rows = enumerate_reports()
    print("%-42s %04x:%04x  %s" % ("path", 0, 0, "product"))
    for d in rows:
        print("%-42s %04x:%04x  %s" % (
            str(d.get("path"))[-42:],
            d.get("vendor_id", 0), d.get("product_id", 0),
            d.get("product_string") or "?"))
    print("\n共 %d 个 HID 接口" % len(rows))


def cmd_probe(_args):
    dev, info, f = find_device()
    if not dev:
        print("没找到会响应 BaseInfo 的设备。")
        print("排查顺序: 1) 有线连接  2) 退出 XInput 模式  3) 换个 USB 口")
        return 1
    print("找到设备: %s  (%04x:%04x)" % (
        info.get("product_string") or "?", info.get("vendor_id", 0), info.get("product_id", 0)))
    print("BaseInfo 原始: %s" % f["data"].hex(" "))
    dev.close()
    return 0


def cmd_info(_args):
    dev, info, f = find_device()
    if not dev:
        print("没找到设备")
        return 1
    d = f["data"]
    mac = ":".join("%02X" % x for x in d[0:6])
    u16 = lambda o: d[o] | (d[o + 1] << 8) if len(d) > o + 1 else 0
    print("型号      %s" % (info.get("product_string") or "?"))
    print("MAC       %s" % mac)
    print("硬件版本  %d" % u16(6))
    print("蓝牙版本  %d" % u16(8))
    print("固件版本  %d" % u16(10))
    print("生产日期  %d-%02d-%02d" % (u16(12), d[14] if len(d) > 14 else 0,
                                    d[15] if len(d) > 15 else 0))
    dev.close()
    return 0


def cmd_dump(_args):
    dev, info, _ = find_device()
    if not dev:
        print("没找到设备")
        return 1
    print("型号: %s\n" % (info.get("product_string") or "?"))
    profile_keys = ["CIR", "CRO", "TRI", "SQU", "L1", "L2", "L3", "R1", "R2", "R3",
                    "Sel", "Sta", "Camera", "Left", "Right", "Up", "Under",
                    "FL1", "FR1", "FL2", "FR2", "FL3", "FR3"]
    for name in profile_keys:
        kid = KEY_ID[name]
        f = transact(dev, CMD["KeyMapping"], QUERY, bytes([kid]))
        print("  %-8s %s" % (name, describe(decode_key_mapping(f["data"]) if f else None)))
    dev.close()
    return 0


def cmd_get(args):
    dev, _, _ = find_device()
    if not dev:
        print("没找到设备")
        return 1
    kid = key_id_of(args.key)
    f = transact(dev, CMD["KeyMapping"], QUERY, bytes([kid]))
    print(describe(decode_key_mapping(f["data"]) if f else None))
    dev.close()
    return 0


def cmd_set(args):
    dev, _, _ = find_device()
    if not dev:
        print("没找到设备")
        return 1
    kid = key_id_of(args.key)

    before = transact(dev, CMD["KeyMapping"], QUERY, bytes([kid]))
    print("改前: %s" % describe(decode_key_mapping(before["data"]) if before else None))

    entries = []
    for tok in args.to:
        if tok.lower() in MAP_MODE:
            entries.append((MAP_MODE[tok.lower()], 0))
        else:
            entries.append((1, key_id_of(tok)))

    payload = encode_key_mapping(kid, entries, args.turbo, 1 if args.toggle else 0)
    ack = transact(dev, CMD["KeyMapping"], WRITE, payload)
    if not ack:
        print("写入无响应（超时）")
        return 1
    print("写入: %s" % payload.hex(" "))
    print("设备回读: %s" % describe(decode_key_mapping(ack["data"])))

    after = transact(dev, CMD["KeyMapping"], QUERY, bytes([kid]))
    print("改后: %s" % describe(decode_key_mapping(after["data"]) if after else None))
    dev.close()
    return 0


def cmd_reset(args):
    dev, _, _ = find_device()
    if not dev:
        print("没找到设备")
        return 1
    kid = key_id_of(args.key)
    ack = transact(dev, CMD["KeyMapping"], RESET, bytes([kid]))
    print("重置: %s" % describe(decode_key_mapping(ack["data"]) if ack else "(无响应)"))
    dev.close()
    return 0


def cmd_raw(args):
    dev, _, _ = find_device()
    if not dev:
        print("没找到设备")
        return 1
    payload = bytes(int(x, 16) for x in args.payload)
    ack = transact(dev, args.cmd, args.action, payload)
    if ack:
        print("响应 cmd=0x%02x action=%d len=%d" % (ack["cmd"], ack["action"], ack["len"]))
        print(ack["raw"].hex(" "))
    else:
        print("无响应")
    dev.close()
    return 0


def main():
    ap = argparse.ArgumentParser(description="GameSir C3 配置工具")
    sub = ap.add_subparsers(dest="op", required=True)

    sub.add_parser("list").set_defaults(fn=cmd_list)
    sub.add_parser("probe").set_defaults(fn=cmd_probe)
    sub.add_parser("info").set_defaults(fn=cmd_info)
    sub.add_parser("dump").set_defaults(fn=cmd_dump)

    g = sub.add_parser("get"); g.add_argument("key"); g.set_defaults(fn=cmd_get)

    s = sub.add_parser("set")
    s.add_argument("key")
    s.add_argument("--to", nargs="+", action="append", default=[], metavar="KEY")
    s.add_argument("--turbo", type=int, default=0)
    s.add_argument("--toggle", action="store_true")
    s.set_defaults(fn=cmd_set)

    r = sub.add_parser("reset"); r.add_argument("key"); r.set_defaults(fn=cmd_reset)

    w = sub.add_parser("raw")
    w.add_argument("cmd", type=lambda x: int(x, 0))
    w.add_argument("action", type=int, nargs="?", default=0)
    w.add_argument("payload", nargs="*", default=[])
    w.set_defaults(fn=cmd_raw)

    args = ap.parse_args()
    if args.op == "set":
        flat = []
        for grp in args.to:
            flat.extend(grp)
        args.to = flat
        if not args.to:
            sys.exit("至少给一个 --to")
    sys.exit(args.fn(args))


if __name__ == "__main__":
    main()
