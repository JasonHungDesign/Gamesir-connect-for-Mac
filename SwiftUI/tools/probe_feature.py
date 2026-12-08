#!/usr/bin/env python3
"""穷举 HID feature report 通道 —— probe_all.py 漏掉的方向。

Windows vendor HID 配置常走 get/set feature report，而非 interrupt write。
本脚本：
  1) 对 report ID 0..63 逐个 get_feature_report，找所有非零回包
  2) 对有回包的 ID，用 send_feature_report 发 C3 / SAPJoyUni 帧看针对性响应
"""
import hid, time, sys

TARGETS = (0x3537, 0x054C, 0x057E, 0x045E, 0x0C12, 0x2345)

def c3(cmd, action=0, payload=b""):
    n = len(payload) + 4
    b = bytearray(64); b[0], b[1], b[2] = cmd, action, n
    b[3:3+len(payload)] = payload
    b[n-1] = sum(b[:n-1]) & 0xFF
    return bytes(b)

def sap(obj, op, payload=b""):
    n = len(payload) + 3
    b = bytearray(64); b[0], b[1], b[2], b[3] = 0x07, n, obj, op
    b[4:4+len(payload)] = payload
    return bytes(b)

def short(g):
    return g[:24].hex()

def main():
    devs = [d for d in hid.enumerate() if d.get("vendor_id") in TARGETS]
    if not devs:
        print("没有手柄设备"); return 1
    for d in devs:
        p = d.get("product_string"); p = p.decode(errors="replace") if isinstance(p, bytes) else p
        print("=" * 70)
        print(f"{d['vendor_id']:04X}:{d['product_id']:04X} usagePage=0x{d.get('usage_page') or 0:04X} {p}")
        try:
            dev = hid.device(); dev.open_path(d["path"]); dev.set_nonblocking(1)
        except Exception as e:
            print("打开失败:", e); continue

        # 阶段1: get_feature_report 全 ID 扫描
        print("  [1] get_feature_report(0..63) 扫描…")
        responsive = []
        baseline = None
        for rid in range(64):
            try:
                r = dev.get_feature_report(rid, 64)
            except Exception:
                continue
            if not r: continue
            g = bytes(r)
            if not any(g): continue
            # 记录前两个字节特征
            if baseline is None:
                baseline = g
            # 打印非全 0 / 非明显心跳的
            if rid <= 12 or g[:4] != baseline[:4]:
                responsive.append((rid, g))
                print(f"    rid={rid:02X} len={len(g)} {short(g)}")

        # 阶段2: 对所有有响应的 ID 发命令
        print(f"  [2] 对 {len(responsive)} 个响应 ID 发 SAPJoyUni / C3 帧…")
        frames = [
            ("C3-BaseInfo", c3(32)),
            ("SAP-DevInfo", sap(1, 0)),
            ("SAP-GetMac", sap(2, 0)),
            ("SAP-GetVer", sap(3, 0)),
        ]
        for rid, before in responsive:
            for fname, frame in frames:
                buf = bytes([rid]) + frame
                try:
                    n = dev.send_feature_report(buf)
                except Exception as e:
                    continue
                time.sleep(0.12)
                try:
                    r = dev.get_feature_report(rid, 64)
                except Exception:
                    continue
                if not r: continue
                g = bytes(r)
                if g != before and any(g):
                    print(f"    rid={rid:02X} {fname}: 变化 before={short(before)} -> after={short(g)}")
        dev.close()
    return 0

if __name__ == "__main__":
    sys.exit(main())
