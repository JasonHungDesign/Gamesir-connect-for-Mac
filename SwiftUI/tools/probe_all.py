#!/usr/bin/env python3
"""穷举两套协议帧 × 所有 report ID，探当前手柄的配置通道。

两套帧：
  C3       [cmd][action][len][payload][checksum]   —— 我们 app 现在实现的
  SAPJoy info [rid=0x07][len][cmd=0x0A][sub=0x01]    —— 只读查询候选；仅其精确 32B 格式有公开记录

本工具用于协议探索，不是 T4N Pro 配置器。T4N Pro 的官方映射 API 帧尚未恢复；
SAPJoy 信息查询应使用 report 0x07、32 字节长度，不能据此推导按键写入协议。

用法: .venv/bin/python SwiftUI/tools/probe_all.py
"""
import hid, time, sys

TARGETS = (0x3537, 0x054C, 0x057E, 0x045E, 0x0C12, 0x2345)


def c3(cmd, action=0, payload=b""):
    n = len(payload) + 4
    b = bytearray(64)
    b[0], b[1], b[2] = cmd, action, n
    b[3:3 + len(payload)] = payload
    b[n - 1] = sum(b[:n - 1]) & 0xFF
    return bytes(b)


def sap(obj, op, payload=b""):
    """SAPJoyUni: rid 0x07, len = payload+3, obj, op"""
    n = len(payload) + 3
    b = bytearray(64)
    b[0], b[1], b[2], b[3] = 0x07, n, obj, op
    b[4:4 + len(payload)] = payload
    return bytes(b)


def valid_c3(raw):
    for cand in (raw[1:], raw):
        if len(cand) >= 4 and 4 <= cand[2] <= len(cand):
            if (sum(cand[:cand[2] - 1]) & 0xFF) == cand[cand[2] - 1]:
                return cand[0], cand[1], bytes(cand[3:cand[2] - 1])
    return None


def heartbeat(g):
    """已知的自发心跳前缀，过滤掉"""
    heads = (
        b"\x01\x80\x80",     # DS4
        b"\x30",             # Switch Pro
        b"\x06\x1a\x0a\x03", # SAPJoyUni state
        b"\x06\x00\x00\x00", # SAPJoyUni keepalive
    )
    return any(g.startswith(h) for h in heads)


def try_one(dev, name, buf, wait=0.18):
    try:
        n = dev.write(buf)
    except Exception as e:
        return f"写失败 {e}"
    got = []
    end = time.time() + wait
    while time.time() < end:
        try:
            r = dev.read(65, 30)
        except OSError as e:
            return f"读失败 {e}"
        if r and any(r):
            g = bytes(r)
            if not heartbeat(g):
                got.append(g)
        else:
            time.sleep(0.003)
    uniq = []
    for g in got:
        if g not in uniq:
            uniq.append(g)
    return f"write={n} 非心跳回包={len(uniq)} " + " ".join(g[:16].hex() for g in uniq[:3])


def main():
    all_devices = [d for d in hid.enumerate() if d.get("vendor_id") in TARGETS]
    t4n = [d for d in all_devices
           if d.get("vendor_id") == 0x3537 and d.get("product_id") == 0x100E]
    if t4n:
        print("跳过 3537:100E：本脚本会混试 C3/候选帧，T4N Pro 仅有独立的只读 SAPJoy 信息帧已公开。")
    devices = [(d, d.get("product_string")) for d in all_devices if d not in t4n]
    if not devices:
        print("没有找到手柄。请先把手柄连到 Mac（蓝牙或有线）再跑。")
        return 1
    print(f"找到 {len(devices)} 个候选接口\n")
    for d, p in devices:
        p = p.decode(errors="replace") if isinstance(p, bytes) else p
        print("=" * 72)
        print(f"{d['vendor_id']:04X}:{d['product_id']:04X} "
              f"usagePage=0x{d.get('usage_page') or 0:04X} iface={d.get('interface_number')} {p}")
        dev = hid.device()
        try:
            dev.open_path(d["path"])
            dev.set_nonblocking(1)
        except Exception as e:
            print("  打开失败:", e)
            continue

        interesting = []
        # 先纯监听 0.8s 看有哪些自发上报
        got = []
        end = time.time() + 0.8
        while time.time() < end:
            try:
                r = dev.read(65, 30)
            except OSError:
                break
            if r and any(r):
                g = bytes(r)
                if g not in got:
                    got.append(g)
            else:
                time.sleep(0.003)
        print(f"  自发上报 {len(got)} 种: " + " ".join(g[:12].hex() for g in got[:4]))

        # 帧集合
        frames = []
        # C3: BaseInfo(32), Heartbeat(33), ReportRate(38), Light(39)
        for cmd in (32, 33, 38, 39, 44, 45, 48, 50, 244):
            frames.append((f"C3-{cmd}", c3(cmd)))
        # SAPJoyUni: GetDeviceInfo(0a/01), GetVersion(84/01), GetMac(84/02)
        for obj, op in ((0x0a, 0x01), (0x84, 0x01), (0x84, 0x02),
                        (0x05, 0x02), (0x02, 0x04), (0x08, 0x02)):
            frames.append((f"SAP-{obj:02x}{op:02x}", sap(obj, op)))

        # 遍历 report id 0..9, 0x21
        for rid in (0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 0x21):
            for fname, frame in frames:
                buf = bytes([rid]) + frame
                res = try_one(dev, fname, buf)
                # 只打印有非心跳回包的
                if "非心跳回包=0" not in res and "失败" not in res:
                    line = f"  rid={rid:02X} {fname:10s} {res}"
                    print(line)
                    interesting.append(line)
                # 裸帧（无 report id 前缀）
                if rid == 0:
                    res2 = try_one(dev, fname + "(裸)", frame)
                    if "非心跳回包=0" not in res2 and "失败" not in res2:
                        line = f"  裸帧      {fname:10s} {res2}"
                        print(line)
                        interesting.append(line)
        if not interesting:
            print("  所有组合都没有非心跳回包 —— 这个接口不是配置通道")
        dev.close()
        print()
    return 0


if __name__ == "__main__":
    sys.exit(main())
