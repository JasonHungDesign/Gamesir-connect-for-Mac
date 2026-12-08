#!/usr/bin/env python3
"""等待手柄进入配置身份后自动读取全部参数。

用法: .venv/bin/python SwiftUI/tools/watch_connect.py [等待秒数]

本脚本只针对通用 C3/BaseInfo 配置通道，不支持 T4N Pro / NovaPro 的 SAPJoy。
T4N Pro 的只读设备信息查询已放进 SwiftUI App；此脚本不会对它发 C3 报文。

一旦某接口能响应 BaseInfo(cmd 32)，dump 所有配置到 SwiftUI/captured_config.txt 并退出。
遍历多个 report ID，避免配置接口用 6/7 而非 0 时漏判。
"""
import sys, time, json, os
import hid

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "SwiftUI", "captured_config.txt")
WAIT = float(sys.argv[1]) if len(sys.argv) > 1 else 150.0

CMDS = {
    "BaseInfo": 32, "Heartbeat": 33, "ChargeSleep": 36, "ReportRate": 38,
    "Light": 39, "Vibration": 40, "Motion": 44, "ProfileSwitch": 50,
    "ProfileName": 51,
}
QUERY = 0
# 优先试 0/6/7 —— 文档里无线配置用 6(input)/7(output)，有线多为 0
RIDS = (0, 6, 7, 4, 5, 1, 2)
# 期望的配置身份，命中时优先探测
CONFIG_IDS = {(0x3537, 0x1050), (0x3537, 0x103E)}


def frame(cmd, action, payload=b""):
    n = len(payload) + 4
    b = bytearray(64)
    b[0], b[1], b[2] = cmd, action, n
    b[3:3 + len(payload)] = payload
    b[n - 1] = sum(b[:n - 1]) & 0xFF
    return bytes(b)


def decode(raw):
    for cand in (raw[1:], raw):
        if len(cand) < 4:
            continue
        n = cand[2]
        if not (4 <= n <= 64 and n <= len(cand)):
            continue
        if (sum(cand[:n - 1]) & 0xFF) != cand[n - 1]:
            continue
        return {"cmd": cand[0], "action": cand[1], "payload": bytes(cand[3:n - 1])}
    return None


def transact(dev, cmd, payload=b"", timeout=0.7, rid=0):
    try:
        dev.write(bytes([rid]) + frame(cmd, QUERY, payload))
    except Exception:
        return None
    end = time.time() + timeout
    while time.time() < end:
        try:
            r = dev.read(65, 60)
        except OSError:
            # 切模式瞬间设备重枚举，read 会抛错；当作本次试探失败
            return None
        if r:
            f = decode(bytes(r))
            if f and f["cmd"] == cmd:
                return f
        else:
            time.sleep(0.005)
    return None


def probe_base(dev, timeout=0.25):
    """遍历 report ID 找 BaseInfo 响应，返回 (frame, rid)。"""
    for rid in RIDS:
        f = transact(dev, 32, timeout=timeout, rid=rid)
        if f and len(f["payload"]) >= 16:
            return f, rid
    return None, None


def snapshot():
    return {(d["path"], d.get("vendor_id"), d.get("product_id"),
             d.get("interface_number"), d.get("usage_page"))
            for d in hid.enumerate()}


def dump(dev, d, base, rid):
    lines = []
    lines.append("=== 读取成功 ===")
    lines.append("设备    %s  %04X:%04X  iface=%s  usagePage=%s  reportID=%d" % (
        d.get("product_string"), d.get("vendor_id", 0), d.get("product_id", 0),
        d.get("interface_number"), d.get("usage_page"), rid))
    p = base["payload"]
    if len(p) >= 16:
        u16 = lambda o: p[o] | (p[o + 1] << 8)
        lines.append("MAC     " + ":".join("%02X" % x for x in p[0:6]))
        lines.append("硬件版本 %d   蓝牙版本 %d   固件版本 %d" % (u16(6), u16(8), u16(10)))
        lines.append("生产日期 %d-%02d-%02d" % (u16(12), p[14], p[15]))
    lines.append("")
    for name, cmd in CMDS.items():
        if cmd == 32:
            continue
        f = transact(dev, cmd, rid=rid)
        lines.append("%-14s cmd=%-3d %s" % (
            name, cmd, f["payload"].hex(" ") if f else "(无响应)"))
    for i in (0, 1):
        f = transact(dev, 45, bytes([i]), rid=rid)
        lines.append("%-14s cmd=45 idx=%d  %s" % (
            "Stick", i, f["payload"].hex(" ") if f else "(无响应)"))
    for i in (0, 1):
        f = transact(dev, 48, bytes([i, 0]), rid=rid)
        lines.append("%-14s cmd=48 idx=%d  %s" % (
            "Trigger", i, f["payload"].hex(" ") if f else "(无响应)"))
    lines.append("")
    lines.append("=== 按键映射 ===")
    for kid in list(range(0, 16)) + list(range(36, 42)) + [45]:
        f = transact(dev, 43, bytes([kid]), timeout=0.35, rid=rid)
        if f:
            lines.append("key %-3d  %s" % (kid, f["payload"].hex(" ")))
    text = "\n".join(lines) + "\n"
    with open(OUT, "w") as fh:
        fh.write(text)
    print(text, flush=True)
    print("已保存 ->", OUT, flush=True)


def main():
    dev = None
    try:
        baseline = snapshot()
        print("基线 %d 个 HID 接口，等待最多 %.0f 秒…" % (len(baseline), WAIT), flush=True)
        print("等待通用 C3/BaseInfo 设备；T4N Pro / NovaPro 请用 SwiftUI App 的 SAPJoy 查询。", flush=True)
        end = time.time() + WAIT
        ticks = 0
        last_report = 0
        while time.time() < end:
            ticks += 1
            cur = snapshot()
            fresh = cur - baseline
            # 每 8 轮（约 3 秒）强制重探，防止切模式不换 path
            force = (ticks % 8 == 0)
            if fresh or force:
                cands = []
                for d in hid.enumerate():
                    key = (d["path"], d.get("vendor_id"), d.get("product_id"),
                           d.get("interface_number"), d.get("usage_page"))
                    isFresh = key in fresh
                    if not force and not isFresh:
                        continue
                    if (d.get("product_string") or "").lower().startswith("apple"):
                        continue
                    if force and not isFresh and d.get("vendor_id") != 0x3537:
                        continue
                    cands.append((d, isFresh))
                if fresh:
                    print("检测到 %d 个新接口，开始试探…" % len(fresh), flush=True)
                # 配置身份优先
                cands.sort(key=lambda x: (x[0].get("vendor_id"), x[0].get("product_id")) not in CONFIG_IDS)
                for d, isFresh in cands:
                    ident = (d.get("vendor_id"), d.get("product_id"))
                    # T4N Pro is a different SAPJoy family; DS4 personas are
                    # game-input transports, not C3 configuration candidates.
                    if ident in {(0x3537, 0x100E), (0x054C, 0x05C4), (0x054C, 0x09CC)}:
                        continue
                    try:
                        cand = hid.device()
                        cand.open_path(d["path"])
                    except Exception:
                        continue
                    f, rid = probe_base(cand)
                    if f:
                        dev = cand
                        print("✓ 命中 %s  reportID=%d 通道 OK" % (d.get("product_string"), rid), flush=True)
                        dump(cand, d, f, rid)
                        cand.close()
                        return 0
                    cand.close()
                baseline = cur
            # 每 30 秒报一次当前候选，方便确认在等什么
            if ticks - last_report >= 75:
                last_report = ticks
                devs = []
                for d in hid.enumerate():
                    if d.get("vendor_id") == 0x3537:
                        devs.append("%04X:%04X" % (d["vendor_id"], d["product_id"]))
                print("仍在等待… 当前 GameSir 接口: %s" % (set(devs) or "无"), flush=True)
            time.sleep(0.4)
        print("超时：未检测到能响应 BaseInfo 的设备。", flush=True)
        return 1
    finally:
        if dev:
            try:
                dev.close()
            except Exception:
                pass


if __name__ == "__main__":
    sys.exit(main())
