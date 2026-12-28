#!/bin/sh
# 一位秘书从形体到成品：one.sh 人  （raw.glb 已在 build/人/ 里）
cd "$(dirname "$0")/.."; P=${PYTHON:-python3}; w=$1
[ -f build/$w/aligned.npz ] || $P src/align.py $w 2>&1 | grep -v WARN | tail -3
[ -f build/$w/fields.npz ] || $P src/fields.py $w 2>&1 | grep -v WARN | tail -3
$P src/forge.py $w 2>&1 | grep -v WARN | tail -4
$P src/preview.py $w build/$w/p1.jpg & $P src/zoom.py $w build/$w/z.jpg & wait
