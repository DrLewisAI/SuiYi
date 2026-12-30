#!/bin/zsh
# Keep upstream libraries out of source control. Only restore pinned files
# inside this working copy. Never touch a system or user input-method folder.
set -euo pipefail
cd "${0:A:h:h}"
umask 022
case "${1:-}" in
    --check|--fetch) ;;
    *) echo "Usage: zsh Tools/prepare_mac.command --check|--fetch" >&2; exit 2 ;;
esac
lib="$PWD/Vendor/Librime"
for dir in "$PWD/Vendor" "$lib" "$lib/include" "$lib/lib";do
    [[ ! -L "$dir" ]] || { echo "Refusing a symbolic link in the vendor path." >&2;exit 1; }
done
targets=(include/rime_api.h lib/librime.1.dylib lib/librime-octagram.dylib)
members=(dist/include/rime_api.h dist/lib/librime.1.19.0.dylib dist/lib/rime-plugins/librime-octagram.dylib)
hashes=(1a1933811f5bf66e42579e7de50547297a07209c43b69f515002137bfb731fa6 fd89396353ba8b6207a006232866a2d49ccd38646560c6a18f1df886de761993 233557681ba4d2afa425e76a8be4f9da56bb31d46208f10c751e7a1129b3a71b)
function verify_suiyi_file() {
    [[ -f "$1" && ! -L "$1" && "$(/usr/bin/shasum -a 256 < "$1" | /usr/bin/awk '{print $1}')" == "$2" ]]
}
missing=()
for i in 1 2 3;do
    file="$lib/$targets[$i]"
    if verify_suiyi_file "$file" "$hashes[$i]";then continue;fi
    [[ ! -e "$file" && ! -L "$file" ]] || { echo "Unexpected file, will not replace $targets[$i]" >&2;exit 1; }
    missing+=("$i")
done
if (( ${#missing} ));then
    [[ "$1" == --fetch ]] || { echo "Run zsh Tools/prepare_mac.command --fetch first." >&2;exit 1; }
    stage="$(mktemp -d "$lib/.suiyi-download.XXXXXXXX")"
    function cleanup_suiyi_download() {
        for item in "$stage"/{archive,1,2,3};do if [[ -f "$item" ]];then /bin/unlink "$item";fi;done
        rmdir "$stage" 2>/dev/null || true
    }
    trap cleanup_suiyi_download EXIT
    echo 'Downloading the official Rime 1.19.0 macOS archive from GitHub…'
    /usr/bin/curl -q --fail --silent --show-error --location --max-time 180 --retry 2 --proto '=https' --proto-redir '=https' \
       'https://github.com/rime/librime/releases/download/1.19.0/rime-1.19.0-macOS-universal.tar.bz2' -o "$stage/archive"
    verify_suiyi_file "$stage/archive" cf6ab85ebf5b4ac63db1ca227520e4d7c3a149601691f42d8cfa2872da956154 || { echo 'Rime release digest mismatch' >&2;exit 1; }
    for i in "$missing[@]";do
        /usr/bin/tar -xjOf "$stage/archive" "$members[$i]" > "$stage/$i"
        verify_suiyi_file "$stage/$i" "$hashes[$i]" || { echo "Digest mismatch for $targets[$i]" >&2;exit 1; }
        if [[ $i != 1 ]]; then chmod 755 "$stage/$i";fi
    done
    mkdir -p "$lib/lib" "$lib/include"
    for i in "$missing[@]"; do
        mv -n "$stage/$i" "$lib/$targets[$i]"
        verify_suiyi_file "$lib/$targets[$i]" "$hashes[$i]"
    done
fi
echo 'Verified the three macOS dependencies.'
