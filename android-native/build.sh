#!/usr/bin/env bash
# Builds FinanceFly.apk without Gradle or Android Studio.
#
# Ubuntu / Debian:  sudo apt install openjdk-17-jdk aapt zipalign apksigner android-sdk-platform-23 zip curl
# Then:             ./build.sh                  (the APK is build/FinanceFly.apk)
#
# Optional:
#   DEFAULT_SERVER=https://finance.example.com ./build.sh   pre-fills the server address on first run
#   fonts/*.ttf            IRANSans (FaNum) files for the native menus; they are licensed, so never commit them
#   KEYSTORE=/path/key.jks signing key; its password is read from the .pass file next to it
set -euo pipefail
cd "$(dirname "$0")"

ANDROID_JAR=${ANDROID_JAR:-/usr/lib/android-sdk/platforms/android-23/android.jar}
CACHE=${FF_BUILD_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/financefly-android}
KEYSTORE=${KEYSTORE:-financefly.jks}
PASSFILE=${KEYSTORE%.jks}.pass

for tool in javac java keytool aapt2 zipalign apksigner zip curl sha256sum; do
    command -v "$tool" >/dev/null || { echo "Missing tool: $tool (see the top of $0)" >&2; exit 1; }
done
[ -f "$ANDROID_JAR" ] || { echo "Missing $ANDROID_JAR (install android-sdk-platform-23)" >&2; exit 1; }

# D8 (from Google's R8 bucket) turns Java into Android code; android-all (Maven Central) provides the
# Android 14 classes to compile against. Both are checked against a known checksum.
fetch() { # url sha256 file
    if [ ! -f "$3" ] || ! echo "$2  $3" | sha256sum -c --quiet - >/dev/null 2>&1; then
        echo "Downloading $(basename "$3")..."
        curl -fL --retry 3 -o "$3.part" "$1"
        echo "$2  $3.part" | sha256sum -c --quiet -
        mv "$3.part" "$3"
    fi
}
mkdir -p "$CACHE"
fetch https://storage.googleapis.com/r8-releases/raw/8.11.18/r8lib.jar \
    fbe6f7d59d46d6296919f6cc4793536439921d357c9a6bbf45ea4acc3c8736a7 "$CACHE/r8.jar"
fetch https://repo1.maven.org/maven2/org/robolectric/android-all/14-robolectric-10818077/android-all-14-robolectric-10818077.jar \
    6be2218c6a53fe3c57bc22ebdc723edcb7270a8a6f187545708aa5c0ed813977 "$CACHE/android-all.jar"
STUBS="$CACHE/android-all.jar"

rm -rf build
mkdir -p build/gen build/classes build/dex build/assets

cp assets/bridge.js build/assets/
if [ -n "${DEFAULT_SERVER:-}" ]; then printf '%s\n' "$DEFAULT_SERVER" > build/assets/default-server.txt; fi
if ls fonts/*.ttf >/dev/null 2>&1; then
    mkdir -p build/assets/fonts
    cp fonts/*.ttf build/assets/fonts/
    echo "Fonts: $(ls build/assets/fonts | wc -l) file(s) from fonts/"
else
    echo "Fonts: none in fonts/, the native menus use the phone's font"
fi

echo "Resources..."
aapt2 compile --dir res -o build/res.zip
aapt2 link -o build/base.apk -I "$ANDROID_JAR" --manifest AndroidManifest.xml --java build/gen -A build/assets build/res.zip

echo "Java..."
javac -encoding utf-8 --release 8 -Xlint:-options -nowarn -classpath "$STUBS" -d build/classes \
    $(find src build/gen -name '*.java')

echo "Dex..."
java -cp "$CACHE/r8.jar" com.android.tools.r8.D8 --release --min-api 26 \
    --lib "$ANDROID_JAR" --classpath "$STUBS" --output build/dex $(find build/classes -name '*.class')

echo "Package and sign..."
cp build/base.apk build/unsigned.apk
(cd build/dex && zip -q ../unsigned.apk classes*.dex)
zipalign -f -p 4 build/unsigned.apk build/aligned.apk

if [ ! -f "$KEYSTORE" ]; then
    echo "Creating a signing key: $KEYSTORE (keep it and $PASSFILE: updates must be signed with the same key)"
    (umask 077; head -c 48 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 24 > "$PASSFILE")
    keytool -genkeypair -keystore "$KEYSTORE" -storetype pkcs12 -storepass:file "$PASSFILE" \
        -alias financefly -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=FinanceFly"
fi
apksigner sign --ks "$KEYSTORE" --ks-key-alias financefly --ks-pass "file:$PASSFILE" \
    --out build/FinanceFly.apk build/aligned.apk
apksigner verify build/FinanceFly.apk
rm -f build/unsigned.apk build/aligned.apk build/base.apk
echo "Done: $(pwd)/build/FinanceFly.apk ($(du -h build/FinanceFly.apk | cut -f1))"
