#!/bin/zsh
# Local development preview. Does not install or register anything.
set -euo pipefail
cd "$(dirname "$0")"
umask 022
zsh Tools/prepare_mac.command --fetch
mkdir -p dist
run="$(mktemp -d "$PWD/dist/tmp.XXXXXXXX")"
trap 'rm -rf -- "$run"' EXIT
out="$run/DerivedData"
for name in SuiYiInput SuiYiMac; do
    /usr/bin/xcodebuild -project SuiYi.xcodeproj -scheme "$name" -configuration Release \
        -derivedDataPath "$out" -destination 'generic/platform=macOS' \
        CODE_SIGN_IDENTITY=- COMPILER_INDEX_STORE_ENABLE=NO ONLY_ACTIVE_ARCH=NO \
        -disableAutomaticPackageResolution build >"$PWD/dist/$name.log" 2>&1 || {tail -30 "$PWD/dist/$name.log";exit 1;}
done
input="$out/Build/Products/Release/SuiYiCommunityInput.app"
manager="$out/Build/Products/Release/随译社区版.app"
image="$run/Image"
mkdir -p "$manager/Contents/Helpers" "$image"
identity="-"
signargs=(--force --timestamp=none --sign -)
if [[ -n "${SUIYI_IDENTITY:-}" ]];then
    [[ "$SUIYI_IDENTITY" == "Developer ID Application: "* ]] || {echo 'Developer ID Application required.';exit 1;}
    identity="$SUIYI_IDENTITY"
    signargs=(--force --options runtime --timestamp --sign "$identity")
fi
for app in "$input" "$manager"; do
    /usr/bin/strip -S "$app/Contents/MacOS/"*
    for lib in "$app/Contents/Frameworks/"*.dylib;do
        codesign "${signargs[@]}" "$lib"
    done
    if [[ "$app" == "$manager" ]];then
        ditto "$input" "$app/Contents/Helpers/SuiYiCommunityInput.app"
    fi
    codesign "${signargs[@]}" "$app"
    codesign --verify --strict --deep "$app"
done
"$manager/Contents/MacOS/随译社区版" --verify-offline
ditto "$manager" "$image/随译社区版.app"
cp CommunityGuide.html "$image/先读我.html"
ln -s /Applications "$image/Applications"
hdiutil create -quiet -ov -fs HFS+ -format UDZO -volname '随译社区版' -srcfolder "$image" "$run/community.dmg"
if [[ "$identity" != "-" ]]; then codesign --force --timestamp --sign "$identity" "$run/community.dmg";fi
hdiutil verify "$run/community.dmg" >/dev/null
mv "$run/community.dmg" dist/SuiYi-Community-Mac.dmg
print "Verified a local disk image. No upload or notarization performed."
