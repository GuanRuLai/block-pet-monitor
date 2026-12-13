#!/bin/zsh
# 量 CPU 和記憶體：開一份測試用的 App 放著不動，取 20 秒平均。螢幕要亮著。
# 用法：zsh tools/measure.sh installed|dev [third|fight|hidden]
. "${0:A:h}/common.sh"
case "${1:-}" in installed) T="$APP";; dev) T="Build/dev.app";; *) echo "要寫 installed（使用中的版本）或 dev（check.sh 編譯的測試版）"; exit 1;; esac
[ -d "$T" ] || { echo "還沒有測試版，先跑 tools/check.sh"; exit 1; }
mkdir -p Build/shots
"$T/Contents/MacOS/BlockPet" --selftest "$PWD/Build/shots" --idle 34 ${2:+"$2"} >/dev/null &
P=$!
/bin/sleep 8
R=$(top -l 3 -s 10 -pid $P -stats pid,cpu,mem | grep "^$P" | tail -2)
wait $P
print -r -- "$R" | awk -v n="$1 ${2:-放著不動}" '{c+=$2; m=$3} END {printf "%s：CPU %.1f%%（一個核心）、記憶體 %s\n", n, c/NR, m}'
