#!/bin/bash
# Compile ios-native for the iOS simulator and report errors as annotations.
set -u
OS_NAME="${1:-mac}"
OUT=build
APP=$OUT/FinanceFly.app
mkdir -p "$APP"
xcodebuild -version | tr '\n' ' '; echo
report() { gh api "repos/$GITHUB_REPOSITORY/check-runs" -f name="$1" -f head_sha="$GITHUB_SHA" -f status=completed -f conclusion=neutral -f "output[title]=$1" -f "output[summary]=$2" -F "output[text]=@$3" >/dev/null && echo "reported $1"; }
xcrun --sdk iphonesimulator swiftc -parse-as-library -swift-version 5 -target arm64-apple-ios17.0-simulator \
  -module-name FinanceFly $(find ios-native/Sources -name '*.swift' | sort) -o "$APP/FinanceFly" > "$OUT/swiftc.log" 2>&1
status=$?
grep -E "(error|warning):" "$OUT/swiftc.log" | sed "s#$PWD/##" | sort -u > "$OUT/diag.txt"
head -c 60000 "$OUT/diag.txt" > "$OUT/diag.head"
[ -s "$OUT/diag.head" ] || echo "no diagnostics" > "$OUT/diag.head"
report "swiftc-$OS_NAME" "exit $status, $(grep -c 'error:' "$OUT/diag.txt") errors, $(grep -c 'warning:' "$OUT/diag.txt") warnings, $(xcodebuild -version | head -1)" "$OUT/diag.head"
grep 'error:' "$OUT/diag.txt" | head -20
exit $status
