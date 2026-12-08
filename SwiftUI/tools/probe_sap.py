#!/usr/bin/env python3
"""穷举 SAPJoyUni 帧封装格式 × report ID，找 DS4 接口上的配置响应。

SAPJoyUni 命令 id (gs_pc3.h):
  1=GetDeviceInfo  2=GetMacAddress  3=GetVersion  48=GetReportRate
帧格式候选（DLL 逆向未完成，靠合理推测穷举）:
  A. [0x07][len][obj][op][payload...]      obj=命令id, op=0
  B. [obj][op][len][payload...]            cmd 在前
  C. [0xAA][cmd][len][payload][checksum]
  D. [0x07][len][0x00][cmd][payload...]
  E. C3 风格 [cmd][action][len][payload][checksum]
配合 report ID 0/1/2/4/5 和多种帧长(20/64/78)。
"""
import hid, time, sys

TARGET_VIDS = (0x054C, 0x3537, 0x057E)

def build(fmt, cmd):
    """返回若干候选帧（不含 report id 前缀）"""
    out = []
    # A: 07 len obj(=cmd) op(0)
    for obj, op in [(cmd, 0), (0x00, cmd), (cmd, 1), (0x84, cmd)]:
        b = bytearray(64); b[0]=0x07; b[1]=4; b[2]=obj; b[3]=op
        out.append((f"A_obj{obj:02x}_op{op:02x}", bytes(b)))
    # B: cmd op len
    b = bytearray(64); b[0]=cmd; b[1]=0; b[2]=4
    out.append(("B_cmd_op_len", bytes(b)))
    # D: 07 len 00 cmd
    b = bytearray(64); b[0]=0x07; b[1]=4; b[2]=0x00; b[3]=cmd
    out.append(("D_07_len_00_cmd", bytes(b)))
    # E: C3 风格
    b = bytearray(64); b[0]=cmd; b[1]=0; b[2]=4; b[3]=sum(b[:3])&0xFF
    out.append(("E_c3", bytes(b)))
    # F: 单字节命令
    b = bytearray(64); b[0]=cmd
    out.append(("F_single", bytes(b)))
    return out

def heartbeat(g):
    heads = (b"\x01\x80\x80", b"\x30", b"\x11\xc0", b"\x06\x00\x00\x00", b"\x06\x1a\x0a\x03")
    return any(g.startswith(h) for h in heads)

def try_send(dev, buf, wait=0.12):
    try:
        n = dev.write(buf)
    except Exception as e:
        return None
    got = []
    end = time.time()+wait
    while time.time()<end:
        try: r = dev.read(65, 30)
        except OSError: break
        if r and any(r):
            g=bytes(r)
            if not heartbeat(g): got.append(g)
        else: time.sleep(0.002)
    uniq=[]
    for g in got:
        if g not in uniq: uniq.append(g)
    return n, uniq

def main():
    devs=[d for d in hid.enumerate() if d.get('vendor_id') in TARGET_VIDS]
    if not devs: print("无手柄"); return 1
    for d in devs:
        p=d.get('product_string'); p=p.decode(errors='replace') if isinstance(p,bytes) else p
        print(f"\n=== {d['vendor_id']:04X}:{d['product_id']:04X} usagePage=0x{d.get('usage_page') or 0:04X} {p} ===")
        try:
            dev=hid.device(); dev.open_path(d['path']); dev.set_nonblocking(1)
        except Exception as e:
            print("打开失败:",e); continue
        hits=[]
        for cmd in (1,2,3,48):
            for fmt, frame in build(None, cmd):
                # 多种 report id 和帧长
                for rid in (0,1,2,4,5,7):
                    for flen in (20,64,78):
                        f = frame[:flen] if len(frame)>=flen else frame + bytes(flen-len(frame))
                        buf = bytes([rid]) + f
                        res = try_send(dev, buf)
                        if not res: continue
                        n, uniq = res
                        if uniq:
                            line=f"  cmd={cmd} {fmt} rid={rid:02X} len={flen} write={n} 回包={[g[:16].hex() for g in uniq[:2]]}"
                            print(line); hits.append(line)
        if not hits: print("  所有 SAPJoyUni 候选帧组合都无有效回包")
        dev.close()
    return 0

if __name__=="__main__": sys.exit(main())
