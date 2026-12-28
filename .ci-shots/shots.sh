#!/bin/bash
# CI only: run the app in an iPhone simulator against a demo server and report screenshots.
set -u
OUT=build/shots
APP=build/shots/FinanceFly.app
BID=com.example.financefly.ci
rm -rf "$OUT" && mkdir -p "$APP" "$OUT/src"
report() { # name, title, summary file, text file
  gh api "repos/$GITHUB_REPOSITORY/check-runs" -f name="$1" -f head_sha="$GITHUB_SHA" -f status=completed -f conclusion=neutral \
    -f "output[title]=$2" -F "output[summary]=@$3" -F "output[text]=@$4" >/dev/null && echo "reported $1"
}
note() { printf '%s' "$2" > "$OUT/note"; echo . > "$OUT/dot"; report "shots-note-$1" "$1" "$OUT/note" "$OUT/dot"; }

# server with made-up data
npm ci --omit=dev --no-audit --no-fund >"$OUT/npm.log" 2>&1 || { note npm "$(tail -c 3000 "$OUT/npm.log")"; exit 1; }
PORT=3999 DATA_DIR="$PWD/$OUT/data" node server/index.js >"$OUT/server.log" 2>&1 &
SERVER_PID=$!
for i in $(seq 1 30); do curl -sf http://127.0.0.1:3999/api/auth/status >/dev/null && break; sleep 1; done
node .ci-shots/seed.mjs >"$OUT/seed.log" 2>&1 || { note seed "$(tail -c 3000 "$OUT/seed.log") $(tail -c 3000 "$OUT/server.log")"; kill $SERVER_PID; exit 1; }

# the app, with the screenshot driver patched in
cp -R ios-native/Sources "$OUT/src/"
cp .ci-shots/Driver.swift "$OUT/src/"
python3 - "$OUT/src/Sources/FinanceFly/App/FinanceFlyApp.swift" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
a = '.onAppear { updateCover(scenePhase) }'
assert a in s
open(p, 'w').write(s.replace(a, a + '\n        .task { await ScreenshotDriver.run(model) }'))
PY
xcrun --sdk iphonesimulator swiftc -parse-as-library -swift-version 5 -target "$(uname -m)-apple-ios17.0-simulator" \
  -module-name FinanceFly $(find "$OUT/src" -name '*.swift' | sort) -o "$APP/FinanceFly" >"$OUT/swiftc.log" 2>&1 \
  || { note build "$(grep -E 'error:' "$OUT/swiftc.log" | head -c 5000)"; kill $SERVER_PID; exit 1; }
python3 - ios-native/Info.plist "$APP/Info.plist" <<'PY'
import plistlib, sys
info = plistlib.load(open(sys.argv[1], 'rb'))
info.update({'CFBundleExecutable': 'FinanceFly', 'CFBundleIdentifier': 'com.example.financefly.ci', 'CFBundleName': 'FinanceFly',
             'CFBundlePackageType': 'APPL', 'CFBundleShortVersionString': '1.0', 'CFBundleVersion': '1', 'UIDeviceFamily': [1],
             'UILaunchScreen': {}, 'MinimumOSVersion': '17.0', 'UISupportedInterfaceOrientations': ['UIInterfaceOrientationPortrait']})
plistlib.dump(info, open(sys.argv[2], 'wb'))
PY
cp -R ios-native/Resources/fa.lproj ios-native/Resources/Fonts "$APP/"
codesign --force --sign - "$APP" >"$OUT/sign.log" 2>&1

UDID=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
d = json.load(sys.stdin)["devices"]
best = []
for runtime, devices in d.items():
    if "iOS" not in runtime: continue
    for x in devices:
        n = x["name"]
        if n.startswith("iPhone") and "Pro Max" not in n and "Plus" not in n and "Air" not in n:
            best.append((runtime, n, x["udid"]))
best.sort()
print(best[-1][2] if best else "")')
[ -n "$UDID" ] || { note simulator "no iPhone simulator: $(xcrun simctl list devices available | head -40)"; kill $SERVER_PID; exit 1; }
xcrun simctl boot "$UDID" >/dev/null 2>&1
xcrun simctl bootstatus "$UDID" -b >/dev/null 2>&1
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 >/dev/null 2>&1
xcrun simctl install "$UDID" "$APP" >"$OUT/install.log" 2>&1 || { note install "$(cat "$OUT/install.log")"; kill $SERVER_PID; exit 1; }

send() { # name, png/jpg source
  sips -s format jpeg -s formatOptions 55 -Z 1100 "$2" --out "$OUT/$1.jpg" >/dev/null 2>&1
  base64 -i "$OUT/$1.jpg" | tr -d '\n' > "$OUT/$1.b64"
  head -c 65000 "$OUT/$1.b64" > "$OUT/a"
  tail -c +65001 "$OUT/$1.b64" | head -c 65000 > "$OUT/b"
  [ -s "$OUT/b" ] || echo . > "$OUT/b"
  report "shot-$1" "$(wc -c < "$OUT/$1.b64" | tr -d ' ') base64 chars" "$OUT/a" "$OUT/b"
}
DATA=$(xcrun simctl get_app_container "$UDID" "$BID" data)
launch() { # screen: open it and wait until the app says it is on screen
  rm -f "$DATA/Documents/ready-$1"
  SIMCTL_CHILD_SHOT="$1" SIMCTL_CHILD_SERVER=http://127.0.0.1:3999 \
    xcrun simctl launch --terminate-running-process --stdout="$PWD/$OUT/$1.out" --stderr="$PWD/$OUT/$1.err" "$UDID" "$BID" >/dev/null 2>&1
  for i in $(seq 1 90); do [ -f "$DATA/Documents/ready-$1" ] && break; sleep 1; done
  [ -f "$DATA/Documents/ready-$1" ] || echo "shot timeout: $1" >>"$OUT/$1.err"
  sleep 2
}
SCREENS="${SCREENS:-contracts party payments payment invoice}"
for s in $SCREENS; do
  launch "$s"
  xcrun simctl io "$UDID" screenshot "$OUT/$s.png" >/dev/null 2>&1
  send "$s" "$OUT/$s.png"
done
xcrun simctl ui "$UDID" appearance dark >/dev/null 2>&1
launch home-dark
xcrun simctl io "$UDID" screenshot "$OUT/home-dark.png" >/dev/null 2>&1
send home-dark "$OUT/home-dark.png"
xcrun simctl ui "$UDID" appearance light >/dev/null 2>&1
launch login
xcrun simctl io "$UDID" screenshot "$OUT/login.png" >/dev/null 2>&1
send login "$OUT/login.png"

# the PDF files the app draws
launch pdf
for f in invoice statement; do
  [ -f "$DATA/Documents/$f.pdf" ] && sips -s format png "$DATA/Documents/$f.pdf" --resampleHeight 1300 --out "$OUT/$f.png" >/dev/null 2>&1 && send "pdf-$f" "$OUT/$f.png"
done
# the Face ID offer after signing in: pretend a face is enrolled
xcrun simctl spawn "$UDID" notifyutil -s com.apple.BiometricKit.enrollmentChanged 1 >/dev/null 2>&1
xcrun simctl spawn "$UDID" notifyutil -p com.apple.BiometricKit.enrollmentChanged >/dev/null 2>&1
launch faceid
xcrun simctl io "$UDID" screenshot "$OUT/faceid.png" >/dev/null 2>&1
send faceid "$OUT/faceid.png"
note log "$(cat "$OUT"/*.out "$OUT"/*.err 2>/dev/null | grep -iE 'shot|fatal|crash|error' | head -c 4000)"
note crashes "$(ls ~/Library/Logs/DiagnosticReports 2>/dev/null | head -20)"
kill $SERVER_PID
echo done
