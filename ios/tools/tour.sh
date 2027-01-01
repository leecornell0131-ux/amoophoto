#!/bin/bash
# 새 시뮬레이터에 사진 수천 장을 넣고, 처음 설치부터 손가락 동작으로 한 바퀴 돌며 녹화한다.
set -euo pipefail
cd "$(dirname "$0")/.."
ID=com.leecornell.amoophoto OUT="$PWD/build/shots" ONE="${ONE:-}"
# 한 바퀴(testTour)는 달마다 사진이 넉넉해야 쓸어 고르기가 열 장을 채운다.
COUNT="${COUNT:-$([ -n "$ONE" ] && [ "$ONE" != testTour ] && echo 300 || echo 1200)}"
mkdir -p "$OUT"
swiftc -O tools/many.swift -o /tmp/many
/tmp/many samples /tmp/many-photos "$COUNT"
# 이미 있는 아이폰과 같은 기종, 같은 iOS로 빈 시뮬레이터를 새로 만든다.
read -r KIND RUNTIME < <(xcrun simctl list devices available -j | python3 -c '
import json,sys
all=[(d["name"],d["deviceTypeIdentifier"],r) for r,v in json.load(sys.stdin)["devices"].items() if "iOS" in r for d in v]
want=[d for d in all if d[0]=="iPhone 16 Pro"] or [d for d in all if "iPhone" in d[0] and "Pro" in d[0]]
print(want[-1][1],want[-1][2])')
echo "$KIND $RUNTIME"
DEVICE="$(xcrun simctl create Tour "$KIND" "$RUNTIME")"
xcrun simctl boot "$DEVICE"; xcrun simctl bootstatus "$DEVICE" -b >/dev/null
find /tmp/many-photos -name '*.jpg' | sort | xargs -n 250 xcrun simctl addmedia "$DEVICE"
[ "$ONE" = testTourTwins ] && { xcrun simctl addmedia "$DEVICE" samples-twins/*.jpg; sleep 3; }
xcrun simctl install "$DEVICE" build/Build/Products/Debug-iphonesimulator/PhotoTidy.app
xcrun simctl privacy "$DEVICE" grant photos "$ID"
sqlite3 "$HOME/Library/Developer/CoreSimulator/Devices/$DEVICE/data/Library/TCC/TCC.db" "update access set auth_value=2, auth_version=2 where client='$ID'" || true
xcrun simctl shutdown "$DEVICE"; xcrun simctl boot "$DEVICE"; xcrun simctl bootstatus "$DEVICE" -b >/dev/null
rm -f /tmp/tour.mov
date +%s > "$OUT/tour-start.txt"
xcrun simctl io "$DEVICE" recordVideo --codec h264 --force /tmp/tour.mov & FILM=$!
# 쓰는 도중에도 사진이 늘어난다. 화면을 갈무리하거나 사진을 찍을 때와 같다.
( sleep 60; for f in $(ls samples/*.jpg | head -8); do xcrun simctl addmedia "$DEVICE" "$f" || true; sleep 25; done ) & MORE=$!
# 어디까지 갔는지 바로 보이게 하고, 너무 오래 걸리면 그때까지 찍은 것으로 끝낸다.
perl -e 'alarm shift; exec @ARGV' "${LIMIT:-900}" xcodebuild test-without-building -project PhotoTidy.xcodeproj -scheme Tour -destination "id=$DEVICE" -derivedDataPath build ${ONE:+-only-testing:TourTests/TourTests/$ONE} 2>&1 \
  | tee /tmp/tour.log | grep --line-buffered -E "^TOUR [0-9]|error:" && echo "끝까지 돎" || echo "한 바퀴에서 걸린 것이 있음"
kill "$MORE" 2>/dev/null || true
kill -INT "$FILM"; wait "$FILM" || true
cp "$(xcrun simctl get_app_container "$DEVICE" "$ID" data)/Documents/sorter.txt" "$OUT/" 2>/dev/null && cat "$OUT/sorter.txt" || true
cp "$(xcrun simctl get_app_container "$DEVICE" "$ID" data)/Documents/trace.txt" "$OUT/tour-trace.txt" 2>/dev/null || true
grep -E "^TOUR|error:|Assertion|Crash|crashed|passed|failed" /tmp/tour.log > "$OUT/tour.txt" || tail -40 /tmp/tour.log > "$OUT/tour.txt"
grep -E "error:|passed|failed|crash" "$OUT/tour.txt" | sort | uniq -c | head -30
cp "$HOME/Library/Logs/DiagnosticReports/"PhotoTidy*.ips "$OUT/" 2>/dev/null || true
# GitHub에는 100MB가 넘는 파일을 올릴 수 없다.
if [ -n "${GITHUB_ACTIONS:-}" ]; then
  command -v ffmpeg >/dev/null || HOMEBREW_NO_AUTO_UPDATE=1 brew install ffmpeg >/dev/null 2>&1 || true
  ffmpeg -v error -y -i /tmp/tour.mov -vf "fps=30,scale=590:-2" -c:v libx264 -preset veryfast -crf 27 "$OUT/tour.mp4" || echo "녹화를 줄이지 못함"
else
avconvert --source /tmp/tour.mov --preset Preset1280x720 --output "$OUT/tour.mp4" --replace >/dev/null 2>&1 || cp /tmp/tour.mov "$OUT/tour.mov"
fi
xcrun simctl shutdown "$DEVICE" || true
