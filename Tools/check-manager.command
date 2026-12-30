#!/bin/zsh
# Verify a pair of already mounted, trusted builds without changing input sources.
set -euo pipefail
if [[ $# != 3 ]];then
    echo 'Usage: zsh Tools/check-manager.command old.app new.app new.dmg  (leave new.dmg.sig next to the DMG)' >&2
    exit 2
fi
old="${1:A}"; current="${2:A}"; dmg="${3:A}"
test -d "$old"; test -d "$current";test -s "$dmg"; test -s "$dmg.sig"
cd "${0:A:h:h}"
zsh Tools/prepare_mac.command --check
umask 077
temp="$(mktemp -d "${TMPDIR:-/tmp}/suiyi-manager.XXXXXXXX")"
function finish_suiyi_check() {
    for file in "$temp"/{check,bridge.o,segments.o};do
        if [[ -f "$file" ]];then /bin/unlink "$file";fi
    done
    rmdir "$temp" 2>/dev/null || true
}
trap finish_suiyi_check EXIT
xcrun clang++ -std=c++17 -I Vendor/Librime/include -c RimeKit/SuiYiRime.cpp -o "$temp/bridge.o"
xcrun clang++ -std=c++17 -c RimeKit/PhoneSegments.cpp -o "$temp/segments.o"
xcrun swiftc -parse-as-library -swift-version 5 -D SUIYI_COMMUNITY -D SUIYI_RIME \
   -import-objc-header RimeKit/SuiYiRime.h -I Vendor/Librime/include RimeKit/RimeInput.swift Shared/*.swift \
   Mac/Installation.swift Mac/CommunityUpdates.swift Tools/CheckManager.swift \
   -L Vendor/Librime/lib -lrime.1 -lrime-octagram -lc++ -Xlinker -rpath -Xlinker "$PWD/Vendor/Librime/lib" \
   "$temp/bridge.o" "$temp/segments.o" -o "$temp/check"
"$temp/check" "$old" "$current" "$dmg" "$dmg.sig" "$temp"
