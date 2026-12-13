#!/bin/zsh
# 由 App 自己啟動，不要手動執行。等 App 關掉後換成新版；新版打不開就換回原本的。
# swap.sh <App 的 pid> <App 位置> <新版位置> <新版號>
export LC_ALL=zh_TW.UTF-8   # 沒有這行，ps 會把中文路徑印成代碼，就認不出 App
cd "${0:A:h:h}" || exit 1
mkdir -p Update; exec >> Update/log.txt 2>&1
PID=$1; OLD=$2; NEW=$3; V=$4; STAMP=$(date +%Y%m%d-%H%M%S); BACK=""
NOW=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$OLD/Contents/Info.plist")
ID=$(/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" "$OLD/Contents/Info.plist")
echo; echo "[$STAMP] $NOW → $V，$OLD"
say() { echo "結果：$1 $2"; print -r -- "$1"$'\n'"$V"$'\n'"$2" > Update/result.tmp; mv Update/result.tmp Update/result; }
running() { ps -axo pid=,comm= | awk -v p="$OLD/Contents/MacOS/BlockPet" '{i=$1; sub(/^ *[0-9]+ /,""); if ($0==p) print i}'; }
back() {   # 不管在哪一步出錯，最後都要有一個能用的 App 開著
  say failed "$1"
  for p in $(running); do kill $p; done; /bin/sleep 2; for p in $(running); do kill -9 $p; done
  if [ -n "$BACK" ] && [ -d "$BACK" ]; then
    [ -d "$OLD" ] && mv "$OLD" "Build/打不開的-$V-$STAMP.app"
    cp -R "$BACK" "$OLD"
  fi
  open "$OLD"; exit 1
}
for i in {1..60}; do kill -0 $PID 2>/dev/null || break; /bin/sleep 0.5; done
kill -0 $PID 2>/dev/null && { say failed "舊版沒有關掉"; exit 1; }
[ -d "$NEW" ] || back "找不到新版"
mkdir -p "Versions/$NOW"; defaults export "$ID" "Versions/$NOW/進度備份-$STAMP.plist"
KEEP="Versions/$NOW/方塊寵物監控.app"; [ -e "$KEEP" ] && KEEP="Versions/$NOW/方塊寵物監控-$STAMP.app"
mv "$OLD" "$KEEP" || back "舊版搬不開"
BACK="$KEEP"
cp -R "$NEW" "$OLD" || back "新版放不進去"
rm -f ./Update/alive; open "$OLD" || back "新版打不開"
for i in {1..60}; do [ "$(cat Update/alive 2>/dev/null)" = "$V" ] && { say ok ""; exit 0; }; /bin/sleep 0.5; done
back "新版 30 秒內沒有正常啟動"
