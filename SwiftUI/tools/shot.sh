#!/bin/bash
# 用法: shot.sh <输出png>
# 激活 GameSirPad → 全屏截图 → 按窗口位置裁剪（screencapture -l 对 Metal 层不可靠）
PID=$(pgrep -f "MacOS/GameSirPad" | head -1)
[ -z "$PID" ] && { echo "app not running"; exit 1; }
DIR="$(cd "$(dirname "$0")/.." && pwd)"
"$DIR/build/activate" "$PID" >/dev/null
sleep 1.2
GEO=$("$DIR/build/winshot" "$PID")
[ -z "$GEO" ] && { echo "no window"; exit 1; }
X=$(echo "$GEO" | awk '{print $2}')
Y=$(echo "$GEO" | awk '{print $3}')
WH=$(echo "$GEO" | awk '{print $4}')
W=${WH%x*}
H=${WH#*x}
screencapture -x /tmp/_shot_full.png
"$DIR/../.venv/bin/python" - "$X" "$Y" "$W" "$H" "$1" <<'PY'
import sys
from PIL import Image
x, y, w, h, out = int(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4]), sys.argv[5]
im = Image.open('/tmp/_shot_full.png').convert('RGB')
sx = im.width / (im.width / 2 * 2)  # retina 2x
scale = round(im.width / 1800) or 2
c = im.crop((x*scale, y*scale, (x+w)*scale, (y+h)*scale))
c.save(out)
print(f"window {w}x{h} @ {x},{y}  scale={scale}  -> {out} {c.size}")
PY
