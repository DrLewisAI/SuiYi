#!/bin/zsh
# Offline contract test for the Mac subscription editor.
set -euo pipefail
cd "${0:A:h:h}"
zsh Tools/prepare_mac.command --check
temp="$(mktemp -d "${TMPDIR:-/tmp}/suiyi-editor-check.XXXXXXXX")"
function cleanup_editor_checks() {
    for file in "$temp"/{check,bridge.o,segments.o}; do
        if [[ -f "$file" ]]; then /bin/unlink "$file"; fi
    done
    rmdir "$temp" 2>/dev/null || true
}
trap cleanup_editor_checks EXIT
/usr/bin/xcrun clang++ -std=c++17 -I Vendor/Librime/include -c RimeKit/SuiYiRime.cpp -o "$temp/bridge.o"
/usr/bin/xcrun clang++ -std=c++17 -c RimeKit/PhoneSegments.cpp -o "$temp/segments.o"
/usr/bin/xcrun swiftc -parse-as-library -swift-version 5 -D SUIYI_COMMUNITY -D SUIYI_RIME \
    -import-objc-header RimeKit/SuiYiRime.h RimeKit/RimeInput.swift Shared/*.swift \
    IME/SubscriptionEnglish.swift IME/LocalEnglishEditor.swift Tools/CheckEditors.swift \
    "$temp/bridge.o" "$temp/segments.o" -L Vendor/Librime/lib -lrime.1 -lrime-octagram -lc++ \
    -Xlinker -rpath -Xlinker "$PWD/Vendor/Librime/lib" -o "$temp/check"
"$temp/check"
