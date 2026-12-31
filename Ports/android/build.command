#!/usr/bin/env bash
# Usage: bash Ports/android/build.command [output directory] [pinned json header directory]
set -euo pipefail
cd "$(dirname "$0")/../.."
out="${1:-$PWD/.build/portable-android}"
dep="${2:-$out/deps}"
base="$PWD"
sdk="${ANDROID_HOME:?Android SDK required}"
ndk="${ANDROID_NDK_HOME:-$sdk/ndk/28.2.13676358}"
tools="$sdk/build-tools/35.0.0"
android="$sdk/platforms/android-35/android.jar"
mkdir -p "$out"
if [ ! -f "$dep/json.hpp" ];then echo "Run Ports/dependencies.py first" >&2;exit 2;fi
scratch="$(mktemp -d "$out/build.XXXXXXXX")"
trap 'rm -rf -- "$scratch"' EXIT
mkdir "$scratch"/{assets,classes,java}
if [ "${SY_NATIVE_CACHE:-}" = "" ];then
    bash Ports/android/native.command "$scratch" "$dep"
else
    cp -R "$SY_NATIVE_CACHE/lib" "$scratch/"
fi
cp Resources/Pinyin.bin Keyboard/PhoneSegments.bin "$scratch/assets/"
cat LICENSE THIRD_PARTY.md Vendor/Librime/licenses/wanxiang-{notice.md,LICENSE.txt} "$dep/LICENSE.MIT" "$ndk/NOTICE" > "$scratch/assets/NOTICE.txt"
"$tools/aapt2" compile --dir Ports/android/res -o "$scratch/resources.zip"
"$tools/aapt2" link -o "$scratch/base.apk" -I "$android" --manifest Ports/android/AndroidManifest.xml \
    --java "$scratch/java" -A "$scratch/assets" -0 bin "$scratch/resources.zip"
javac -encoding UTF-8 -source 8 -target 8 -bootclasspath "$android" -classpath "$tools/core-lambda-stubs.jar" \
    -g:none -d "$scratch/classes" "$scratch/java/org/suiyi/keyboard/R.java" Ports/android/src/org/suiyi/keyboard/*.java
jar cf "$scratch/classes.jar" -C "$scratch/classes" .
"$tools/d8" --release --lib "$android" --min-api 26 --output "$scratch" "$scratch/classes.jar"
(cd "$scratch" && zip -q -0 -X base.apk classes.dex lib/arm64-v8a/libsuiyi.so lib/x86_64/libsuiyi.so)
"$tools/zipalign" -P 16 -f 4 "$scratch/base.apk" "$scratch/aligned.apk"
# Development signature only. Never supply release secrets to the CI workflow.
if [ ! -f "$out/test.p12" ];then
    (umask 077; keytool -genkeypair -keystore "$out/test.p12" -alias testing -storetype PKCS12 \
        -dname "CN=SuiYi Development" -storepass android -keypass android -keyalg RSA -keysize 2048 -validity 1000)
fi
"$tools/apksigner" sign --ks "$out/test.p12" --ks-pass pass:android --ks-key-alias testing \
    --out "$out/SuiYi-test.apk" "$scratch/aligned.apk"
"$tools/apksigner" verify --min-sdk-version 26 "$out/SuiYi-test.apk"
"$tools/zipalign" -c -P 16 4 "$out/SuiYi-test.apk"
echo "Development APK built and verified."
