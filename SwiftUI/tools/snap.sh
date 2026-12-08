#!/usr/bin/env bash
# 截图当前 GameSirPad 窗口。用法：bash tools/snap.sh /tmp/out.png [宽/缩比]
set -euo pipefail
OUT="${1:-/tmp/snap.png}"
HALF="${2:-2}"
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"

caffeinate -u -t 2
sleep 0.35
PID="$(pgrep -f "MacOS/GameSirPad" | head -1)"
[[ -n "$PID" ]] || { echo "应用没在跑" >&2; exit 1; }
"$ROOT/build/activate" "$PID" >/dev/null 2>&1 || true
sleep 0.5
WID="$("$ROOT/build/winshot" "$PID" | awk '{print $1}')"
screencapture -l "$WID" -x -o "$OUT"
PARENT="$(cd "$ROOT/.." && pwd)"
"$PARENT/.venv/bin/python" - "$OUT" "$HALF" <<'EOF'
import sys
from PIL import Image
p, div = sys.argv[1], max(1, int(sys.argv[2]))
im = Image.open(p)
if div > 1:
    im.resize((im.width // div, im.height // div), Image.LANCZOS).save(p)
print(f"{p} {Image.open(p).size}")
EOF
