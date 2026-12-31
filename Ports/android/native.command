#!/usr/bin/env bash
# Usage: bash Ports/android/native.command OUTPUT-DIRECTORY DEPENDENCY-DIRECTORY
set -euo pipefail
cd "$(dirname "$0")/../.."
ndk="${ANDROID_NDK_HOME:-${ANDROID_HOME:?}/ndk/28.2.13676358}"
case "$(uname)" in
    Darwin) host=darwin-x86_64 ;;
    Linux) host=linux-x86_64 ;;
    *) exit 3 ;;
esac
for abi in arm64-v8a x86_64;do
    triple=aarch64
    if [ "$abi" = x86_64 ];then triple=x86_64;fi
    compiler="$ndk/toolchains/llvm/prebuilt/$host/bin/$triple-linux-android26-clang++"
    mkdir -p "$1/lib/$abi"
    "$compiler" -std=c++17 -Os -fPIC -fvisibility=hidden -fvisibility-inlines-hidden -shared -static-libstdc++ \
        -fdata-sections -ffunction-sections -Wl,--gc-sections -Wl,--no-undefined -Wl,-z,max-page-size=16384 \
        -Wl,-soname,libsuiyi.so -Wl,-s "-ffile-prefix-map=$PWD=." "-ffile-prefix-map=$ndk=ndk" "-ffile-prefix-map=$(cd "$2" && pwd)=deps" \
        -IRimeKit -IPorts/core -I"$2" Ports/android/bridge.cpp Ports/core/core.cpp Ports/core/cloud.cpp Ports/core/details.cpp RimeKit/PhoneSegments.cpp \
        -o "$1/lib/$abi/libsuiyi.so"
done
