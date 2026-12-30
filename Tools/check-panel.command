#!/bin/zsh
# Render the real panel in a private temporary app bundle. No IMK registration.
set -euo pipefail
cd "${0:A:h:h}"
umask 077
zsh Tools/prepare_mac.command --check
temp="$(mktemp -d "${TMPDIR:-/tmp}/suiyi-panel.XXXXXXXX")"
trap 'rm -rf -- "$temp"' EXIT
app="$temp/PanelCheck.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources" "$temp/images"
cat > "$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>org.suiyi.test.PanelCheck</string>
<key>CFBundleExecutable</key><string>PanelCheck</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
ditto CoreRime "$app/Resources/CoreRime"
cp Resources/Pinyin.bin Keyboard/PhoneSegments.bin "$app/Resources/"
xcrun clang++ -std=c++17 -I Vendor/Librime/include -c RimeKit/SuiYiRime.cpp -o "$temp/bridge.o"
xcrun clang++ -std=c++17 -c RimeKit/PhoneSegments.cpp -o "$temp/segments.o"
xcrun swiftc -j 4 -parse-as-library -swift-version 5 -D SUIYI_COMMUNITY -D SUIYI_RIME \
    -import-objc-header RimeKit/SuiYiRime.h -I Vendor/Librime/include RimeKit/RimeInput.swift Shared/*.swift \
    IME/{InputController,SubscriptionEnglish,LocalEnglishEditor,CandidatePanel,ChineseCandidatePanel,ChinesePunctuation,LanguageSwitch,MarkedTranslation,ChromiumEditProtection,WeChatComposition}.swift \
    Tools/CheckPanelLayout.swift "$temp/bridge.o" "$temp/segments.o" \
    -L Vendor/Librime/lib -lrime.1 -lrime-octagram -lc++ -Xlinker -rpath -Xlinker "$PWD/Vendor/Librime/lib" \
    -o "$app/MacOS/PanelCheck"
"$app/MacOS/PanelCheck" "$temp/images"
if [[ -n "${1:-}" ]];then
    mkdir "$1"
    cp "$temp/images/"*.png "$1/"
fi
