#!/bin/zsh
# 編譯測試版並跑測試，完全不動使用者正在用的 App。約 1 到 2 分鐘。
# 用法：zsh tools/check.sh [加跑的模式…]    例如：zsh tools/check.sh raid den
. "${0:A:h}/common.sh"
V=$(version_of "$APP")
echo "== 跟使用中的 $V 比，改了什麼"
if [ -d "Versions/$V/Sources" ]; then
  diff -rq "Versions/$V/Sources" Sources; diff -rq "Versions/$V/tools" tools; diff -q "Versions/$V/build.sh" build.sh
  for f in Sources/Brain.swift Sources/Upkeep.swift tools/install.sh tools/swap.sh; do
    cmp -s "Versions/$V/$f" "$f" || { echo "⚠ 動到安全規則：$f（要跟使用者說明）"; diff "Versions/$V/$f" "$f"; }
  done
else echo "沒有 $V 的原始碼備份可以比"; fi
echo "== 編譯"
mkdir -p Build
[ -d Build/dev.app ] && [ "$(cat Build/dev-base 2>/dev/null)" = "$V" ] || { rm -rf ./Build/dev.app; cp -R "$APP" Build/dev.app; echo "$V" > Build/dev-base; }
swiftc -O -swift-version 5 -target arm64-apple-macosx14.0 Sources/*.swift -o Build/dev.app/Contents/MacOS/BlockPet 2>&1 | grep "error"
[ "${pipestatus[1]}" = 0 ] || { echo "編譯失敗"; exit 1; }
codesign --force --sign - Build/dev.app 2>/dev/null
echo "== 測試（截圖在 Build/shots）"
run_tests Build/dev.app plain layer history battery "$@" && echo "全部通過" || { echo "有測試沒通過"; exit 1; }
