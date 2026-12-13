# 其他工具共用的小功能。從專案資料夾執行。
set -u
export LC_ALL=zh_TW.UTF-8
cd "${0:A:h:h}"
NAME="方塊寵物監控.app"
APP=$(sed -n 1p Update/installed 2>/dev/null)          # 使用者正在用的 App（App 啟動時自己記下）
[ -n "$APP" ] && [ -d "$APP" ] || { echo "找不到正在使用的 App。請先打開它一次，等 5 秒再試。"; exit 1; }
version_of() { /usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$1/Contents/Info.plist"; }
# run_tests <app> <模式…>：每個模式各跑一次，"plain" 是基本測試。測試用自己的假資料，不碰使用者的進度。
run_tests() {
  local bin="$1/Contents/MacOS/BlockPet" bad=0 out m r a; shift
  out="Build/shots"; mkdir -p "$out"
  for m in "$@"; do
    a=(--selftest "$PWD/$out"); [ "$m" = plain ] || a+=("--$m")
    r=$(perl -e 'alarm shift; exec @ARGV' 300 "$bin" "${a[@]}" 2>&1)
    if print -r -- "$r" | grep -q "^ALL PASSED"; then echo "通過  $m"
    else bad=1; echo "失敗  $m"; print -r -- "$r" | grep "FAIL" || echo "  沒有跑完（螢幕關著或鎖定時測試會停住）"; print -r -- "$r" | tail -3; fi
  done
  return $bad
}
