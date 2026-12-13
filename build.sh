#!/bin/zsh
# Builds 方塊寵物監控.app next to this script. Needs only Apple's Command Line Tools.
set -e
cd "${0:A:h}"
APP="方塊寵物監控.app"; TMP=$(mktemp -d)
mkdir -p "$TMP/a.app/Contents/MacOS" "$TMP/a.app/Contents/Resources" "$TMP/i.iconset"
swiftc -O -swift-version 5 -target arm64-apple-macosx14.0 Sources/*.swift -o "$TMP/a.app/Contents/MacOS/BlockPet"
"$TMP/a.app/Contents/MacOS/BlockPet" --icon "$TMP/icon.png"
for s in 16 32 128 256 512; do
  sips -z $s $s "$TMP/icon.png" --out "$TMP/i.iconset/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$TMP/icon.png" --out "$TMP/i.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
mkdir "$TMP/a.app/Contents/Resources/Audio"
"$TMP/a.app/Contents/MacOS/BlockPet" --audio "$TMP/a.app/Contents/Resources/Audio"
iconutil -c icns "$TMP/i.iconset" -o "$TMP/a.app/Contents/Resources/AppIcon.icns"
cat > "$TMP/a.app/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.blockpet</string>
<key>CFBundleDevelopmentRegion</key><string>zh-Hant</string>
<key>CFBundleLocalizations</key><array><string>zh-Hant</string></array>
<key>CFBundleName</key><string>方塊寵物監控</string>
<key>CFBundleExecutable</key><string>BlockPet</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>5.1</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSAppleEventsUsageDescription</key><string>讓寵物依照你的要求操作其他 App，例如請 Finder 清空垃圾桶。</string>
<key>NSDesktopFolderUsageDescription</key><string>讓寵物依照你的要求處理桌面上的檔案。</string>
<key>NSDocumentsFolderUsageDescription</key><string>讓寵物依照你的要求處理「文件」裡的檔案。</string>
<key>NSDownloadsFolderUsageDescription</key><string>讓寵物依照你的要求處理「下載項目」裡的檔案。</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
codesign --force --sign - "$TMP/a.app" 2>/dev/null
rm -rf "./方塊寵物監控.app"; mv "$TMP/a.app" "$APP"; rm -rf "${TMP:?}"
echo "Built $APP"
