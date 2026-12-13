#!/bin/zsh
# 做出正式版、重跑測試、留下備份，然後標成「準備好了」。真正的換版由 App 在這一輪對話結束後自己做。約 2 到 4 分鐘。
# 用法：zsh tools/install.sh 5.1 "一句話說明改了什麼"
. "${0:A:h}/common.sh"
V="${1:-}"; WHAT="${2:-}"; NOW=$(version_of "$APP")
[[ "$V" =~ '^[0-9]+(\.[0-9]+){1,2}$' ]] && [ -n "$WHAT" ] || { echo '用法：zsh tools/install.sh 5.1 "一句話說明"'; exit 1; }
[ "$V" != "$NOW" ] && [ "$(printf '%s\n' "$NOW" "$V" | sort -V | tail -1)" = "$V" ] || { echo "版本號要比現在的 $NOW 大"; exit 1; }
for f in tools/*.sh build.sh; do zsh -n "$f" || { echo "$f 有語法錯誤"; exit 1; }; done
grep -q "$V" 維護手冊.md || { echo "先在 維護手冊.md 的版本紀錄寫上 $V"; exit 1; }
rm -f ./Update/ready
sed -i '' -E "/CFBundleShortVersionString/s#<string>[^<]*</string>#<string>$V</string>#" build.sh
R="Build/release"; rm -rf ./Build/release; mkdir -p "$R"
cp -R Sources build.sh "$R/"
echo "== 做正式版 $V"
zsh "$R/build.sh" 2>&1 | grep -E "error|Built"
[ -d "$R/$NAME" ] && [ "$(version_of "$R/$NAME")" = "$V" ] || { echo "沒有做出來"; exit 1; }
echo "== 測試正式版"
run_tests "$R/$NAME" plain layer history battery || { echo "測試沒過，沒有換版"; exit 1; }
[ -d "Versions/$V" ] && mv "Versions/$V" "Versions/$V-舊的嘗試-$(date +%m%d%H%M%S)"
mkdir -p "Versions/$V" Update
cp -R Sources tools build.sh 維護手冊.md "Versions/$V/"
print -r -- "$(date '+%Y-%m-%d %H:%M')  $WHAT" > "Versions/$V/說明.txt"
print -r -- "$PWD/$R/$NAME"$'\n'"$V" > Update/ready.tmp && mv Update/ready.tmp Update/ready
echo "準備好了。這一輪回答結束後，App 會自己關掉、換成 $V 再打開。"
