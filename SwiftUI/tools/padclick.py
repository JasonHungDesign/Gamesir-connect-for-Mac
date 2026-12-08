#!/usr/bin/env python3
"""按「画布坐标」点击手柄热点，并截图。

画布坐标 = PadArt 里的坐标系（原图 881×593，顶部再留 28pt 给 LT/RT 标签）。

用法:
    tools/padclick.py 670,275 213,13 ...       # 依次点击，每点之间自动等待
    tools/padclick.py --shot out.png           # 只截图，不点击
"""
import os, subprocess, sys, time
from collections import deque

from PIL import Image
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
APP_BIN = os.path.join(ROOT, "build", "GameSirPad")

LEFT_STICK = (208.0, 216.0)    # 画布坐标
RIGHT_STICK = (554.0, 334.0)


def sh(cmd):
    return subprocess.run(cmd, shell=True, capture_output=True, text=True).stdout.strip()


def pid_of_app():
    return int(sh(f'pgrep -f "MacOS/GameSirPad" | head -1') or 0)


def window_geometry(pid):
    out = sh(f'"{os.path.join(ROOT, "build", "winshot")}" {pid}')
    wid, x, y, wh = out.split()
    w, h = wh.split("x")
    return int(wid), int(x), int(y), int(w), int(h)


def capture(wid, path):
    sh(f'screencapture -l {wid} -x -o "{path}"')
    return Image.open(path).convert("RGB")


def orange_rings(im):
    a = np.array(im).astype(int)
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    mask = (r > 170) & (r < 245) & (g > 45) & (g < 140) & (b < 95)
    H, W = mask.shape
    lab = np.zeros((H, W), dtype=int)
    cur = 0
    blobs = []
    for y in range(H):
        for x in range(W):
            if mask[y, x] and lab[y, x] == 0:
                cur += 1
                q = deque([(y, x)])
                lab[y, x] = cur
                n = 0
                x0 = x1 = x
                y0 = y1 = y
                while q:
                    cy, cx = q.popleft()
                    n += 1
                    x0 = min(x0, cx); x1 = max(x1, cx)
                    y0 = min(y0, cy); y1 = max(y1, cy)
                    for dy in (-1, 0, 1):
                        for dx in (-1, 0, 1):
                            ny, nx = cy + dy, cx + dx
                            if 0 <= ny < H and 0 <= nx < W and mask[ny, nx] and lab[ny, nx] == 0:
                                lab[ny, nx] = cur
                                q.append((ny, nx))
                if n > 2000:
                    blobs.append(((x0 + x1) / 2, (y0 + y1) / 2, n))
    blobs.sort(key=lambda t: -t[2])
    return blobs


def calibrate(im):
    rings = orange_rings(im)
    if len(rings) < 2:
        raise SystemExit("橙色摇杆环没找到，无法标定")
    left = min(rings[:2], key=lambda t: t[0])
    right = max(rings[:2], key=lambda t: t[0])
    sx = (right[0] - left[0]) / (RIGHT_STICK[0] - LEFT_STICK[0])
    sy = (right[1] - left[1]) / (RIGHT_STICK[1] - LEFT_STICK[1])
    s = (sx + sy) / 2
    ox = left[0] - LEFT_STICK[0] * s
    oy = left[1] - LEFT_STICK[1] * s
    return s, ox, oy


def main():
    args = [a for a in sys.argv[1:]]
    shot_path = "/tmp/padclick.png"
    points = []
    i = 0
    while i < len(args):
        if args[i] == "--shot":
            shot_path = args[i + 1]
            i += 2
            continue
        points.append(tuple(float(v) for v in args[i].split(",")))
        i += 1

    pid = pid_of_app()
    if not pid:
        raise SystemExit("GameSirPad 没在运行")
    sh(f'"{os.path.join(ROOT, "build", "activate")}" {pid} >/dev/null')
    time.sleep(0.6)

    wid, wx, wy, ww, wh = window_geometry(pid)
    im = capture(wid, "/tmp/_padcal.png")
    s, ox, oy = calibrate(im)
    print(f"window {ww}x{wh}@{wx},{wy}  scale={s:.4f}  origin=({ox:.1f},{oy:.1f})")

    for (cx, cy) in points:
        px = ox + cx * s
        py = oy + cy * s
        sx_ = wx + px / 2
        sy_ = wy + py / 2
        # 每次点击前重新激活：shell 跑命令会把焦点抢回去
        sh(f'"{os.path.join(ROOT, "build", "activate")}" {pid} >/dev/null')
        time.sleep(0.25)
        sh(f'"{os.path.join(ROOT, "build", "click")}" {sx_:.1f} {sy_:.1f}')
        print(f"click canvas ({cx:.0f},{cy:.0f}) -> screen ({sx_:.0f},{sy_:.0f})")
        time.sleep(0.4)

    if points:
        time.sleep(0.35)
        im2 = capture(wid, shot_path)
        print("shot", shot_path, im2.size)
    else:
        im.save(shot_path)
        print("shot", shot_path, im.size)


if __name__ == "__main__":
    main()
