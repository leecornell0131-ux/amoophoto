#!/bin/bash
# 시뮬레이터에 연습용 사진을 넣고 화면을 찍는다.
set -euo pipefail
cd "$(dirname "$0")/.."
ID=com.leecornell.amoophoto OUT="$PWD/build/shots"
mkdir -p "$OUT"
DEVICE="$(xcrun simctl list devices available -j | python3 -c '
import json,sys
all=[d for v in json.load(sys.stdin)["devices"].values() for d in v]
want=[d for d in all if d["name"]=="iPhone 16 Pro"] or [d for d in all if "iPhone" in d["name"] and "Pro" in d["name"]]
print(want[-1]["udid"])')"
xcrun simctl boot "$DEVICE" || true
xcrun simctl bootstatus "$DEVICE" -b >/dev/null
[ -d samples ] && xcrun simctl addmedia "$DEVICE" samples/*.jpg
cp build/Build/Products/Debug-iphonesimulator/PhotoTidy.app/AppIcon*.png "$OUT" || true # 앱에 실제로 들어간 아이콘
xcrun simctl install "$DEVICE" build/Build/Products/Debug-iphonesimulator/PhotoTidy.app
xcrun simctl privacy "$DEVICE" grant photos "$ID"
# 위 명령만으로는 "전체 접근" 창이 다시 뜬다. 허용 기록을 직접 전체 접근으로 바꾼다.
TCC="$HOME/Library/Developer/CoreSimulator/Devices/$DEVICE/data/Library/TCC/TCC.db"
sqlite3 "$TCC" "update access set auth_value=2, auth_version=2 where client='$ID'" || true
sqlite3 -header "$TCC" "select service,client,auth_value,auth_reason,auth_version from access" > "$OUT/tcc.txt" || true
xcrun simctl shutdown "$DEVICE"; xcrun simctl boot "$DEVICE"; xcrun simctl bootstatus "$DEVICE" -b >/dev/null
# 몇 장만 다시 볼 때는 tools/shots.only에 이름 앞부분을 적는다. 비어 있으면 모두 찍는다.
SHOTS="${SHOTS:-$(cat tools/shots.only 2>/dev/null || true)}"
READY="$(xcrun simctl get_app_container "$DEVICE" "$ID" data)/Documents/ready.txt"
shot() { # 이름, 실행 옵션. SHOTS에 이름 앞부분을 적으면 그것만 찍는다: SHOTS="1b 1g 7"
  local name="$1"; shift
  if [ -n "${SHOTS:-}" ]; then local hit=; for want in $SHOTS; do [[ "$name" == "$want"* ]] && hit=1; done; [ -n "$hit" ] || return 0; fi
  xcrun simctl terminate "$DEVICE" "$ID" >/dev/null 2>&1 || true
  rm -f "$READY"
  xcrun simctl launch "$DEVICE" "$ID" -demo YES "$@" >/dev/null
  # 정해진 시간만큼 자지 않고, 앱이 다 그렸다고 알릴 때까지 기다린다.
  for _ in $(seq 160); do [ -f "$READY" ] && break; sleep 0.5; done
  echo "$name: $(cat "$READY" 2>/dev/null || echo '못 기다림')" | tee -a "$OUT/ready.txt"
  sleep 0.6
  xcrun simctl io "$DEVICE" screenshot "$OUT/$name.png" >/dev/null 2>&1
}
xcrun simctl launch "$DEVICE" "$ID" -demo YES >/dev/null; sleep 12
if [ "${ONLY:-}" != faces ]; then
shot 1-folders -skin auto
shot 1b-space
shot 1b2-nudge -skin space -nudge YES -rude YES
xcrun simctl spawn "$DEVICE" defaults write com.apple.Accessibility ButtonShapesEnabled -bool true || true
shot 1b3-shapes -skin space
shot 7d-shapes-list -skin space -list YES -pick YES
xcrun simctl spawn "$DEVICE" defaults write com.apple.Accessibility ButtonShapesEnabled -bool false || true
shot 1b4-reading -skin space -opening 1
shot 1b5-sorting -skin space -opening 2
shot 1b6-found -skin space -opening 3
shot 1b7-sorting-celadon -skin celadon -opening 2
shot 1c-celadon -skin celadon
# 실제 앱처럼 우주만 쓸 때. 청자를 골라 둔 폰도 우주로 열려야 한다.
shot v1-only-space -skin celadon -shape pop -only space
shot v2-only-places -skin celadon -only space -tab 3 -earth 12
# 첫 실행 설문
shot q1-cards -skin space -ask YES -pretend YES
shot q2-cards-celadon -skin celadon -ask YES -pretend YES
shot 1d-gallery -skin gallery
shot 1e-space-inside -skin space -open demo
shot 1f-space-leaf -skin space -zoom 0.55 -on 데이트
shot 1f2-space-fly -skin space -zoom 0.7 -on 데이트
shot 1f3-space-land -skin space -zoom 0.82 -on 데이트
shot 1g-space-photos -skin space -zoom 1 -on 데이트
shot 1g2-space-loose -skin space -zoom 0.72
# 폴더 안 아래 줄: 안쪽에 폴더가 있을 때, 단추가 가장 많을 때, 정리 탭의 묶음.
shot r1-rail-kids -skin space -open demo
shot r2-rail-celadon -skin celadon -zoom 1 -on 데이트
shot 1g3-space-loose -skin space -zoom 1
shot 1h-gallery-photos -skin gallery -zoom 1 -on 데이트
shot 1h2-celadon-photos -skin celadon -zoom 1 -on 데이트
shot 1i-space-tidy -skin space -tab 1
shot 1j-celadon-disk -skin celadon -tab 2
shot 2-star -skin star
shot 3-file-grid -skin grid -shape file
shot 4-tidy -skin sun -tab 1
shot 5-storage -skin blue -shape pop -tab 2
shot 6-inside -skin mint -open demo
shot 6b-zoom -skin star -zoom 0.62 -on 일상
shot 6c-zoom -skin star -zoom 0.6 -on 데이트
shot 6d-loose -skin cork -shape film -zoom 0.75 -on 데이트
shot 6e-age -skin auto -split age
shot 6f-aged -skin auto -split age -done YES
shot 6g-place -skin star -split place
shot 6h-days -skin auto -split days
shot 6i-dplus -skin auto -split days -done YES
shot 6j-inside -skin star -shape film -split days -done YES -inside YES
shot 6k-dates -skin mint -split days -done YES -whole YES -inside YES
shot 6l-pick -skin auto -pick YES
shot 6m-carry -skin star -shape clay -pick YES -carry YES
shot 7-list -skin auto -list YES
shot 7b-list-pick -skin auto -list YES -pick YES
shot 7c-list-big -list YES -big YES
shot 8-viewer -skin auto -view YES
# 한 장 보기의 폴더 카드: 정리 전, 안쪽 폴더와 함께 두 곳, 네 곳.
shot 8b-homes-none -skin space -view YES -in 없음
shot 8c-homes-two -skin space -view YES -in 데이트,여행
shot 8d-homes-four -skin gallery -view YES -in 데이트,여행,아기,음식
shot 9-skins -skin cork -shape film -panel YES
# 가운데 세 줄이 칸 모양마다 안에 들어오는지, 되묻기 창.
for look in "space orb" "celadon jade" "gallery frame" "star clay" "cork film" "grid file" "blue pop"; do set -- $look
shot "h-$1-$2" -skin "$1" -shape "$2" -foot YES
done
shot h-disk -skin space -tab 2 -foot YES
shot a1-about -skin space -about 아기
shot a2-about-celadon -skin celadon -about 일
# 장소 지도: 일식에서 지구로, 나라, 도시, 동네. 20을 넘으면 애플 지도라 인터넷에서 그림을 받는다.
shot p1-dive -skin space -tab 3 -earth 1.5
shot p2-globe -skin space -tab 3 -earth 2.6
shot p3-country -skin space -tab 3 -earth 12
shot p4-seam -skin space -tab 3 -earth 26
shot p5-city -skin space -tab 3 -earth 900
shot p6-street -skin space -tab 3 -earth 20000
shot p7-celadon -skin celadon -tab 3 -earth 2.6
fi
# 폴더 학습시키기: 단추, 배우는 중, 실제로 배운 결과.
shot l1-button -skin space -learn 1
shot l2-progress -skin space -learn 2
shot l3-results -skin auto -learn 3
shot l0-menu -skin space -menu 아기
shot l4-scattered -skin space -learn 4
# 겹친 사진이 아직 없거나 찾는 중일 때의 정리 탭과 창.
shot t-none-tidy -skin space -tab 1
shot t-none-sheet -skin space -twins 9
# 겹친 사진: 이어 찍은 것처럼 조금씩 바꾼 사진과 작게 다시 저장한 사본을 쓴다.
if [ -z "${SHOTS:-}" ] || [[ " $SHOTS" == *" t"* ]]; then xcrun simctl addmedia "$DEVICE" samples-twins/*.jpg; sleep 3; fi
shot t0-finding -skin space -twins 9
shot t1-card -skin space -twins 1
shot t2-sheet -skin space -twins 2
shot t3-sheet-light -skin gallery -twins 2
shot t4-similar -skin space -twins 3
shot t6-recent -skin space -twins 2 -twinsOrder recent
shot t5-tidy -skin space -twins 1 -tab 1
# 얼굴로 사진 모으기. 공개 사진(NASA) 한 장을 여섯 가지로 바꾼 연습용 얼굴을 쓴다.
xcrun simctl addmedia "$DEVICE" samples-faces/*.jpg; sleep 3
shot f1-consent -skin auto -faces YES -facesAllowed NO
shot f2-who -faces YES -facesAllowed YES
shot f3-results -faces YES -facesAllowed YES -facesPick YES
# 폴더가 많을 때 장수가 적은 폴더가 가운데로 모이는지. 폴더를 늘리므로 맨 끝에 둔다.
shot z1-crowd -skin space -crowd YES
shot z2-crowd-pop -skin blue -shape pop -crowd YES
shot z3-crowd-foot -skin space -crowd YES -foot YES
cp "$(dirname "$READY")/trace.txt" "$OUT/shots-trace.txt" 2>/dev/null || true
cd "$OUT" && for f in *.png; do sips -Z 1100 -s format jpeg "$f" --out "${f%.png}.jpg" >/dev/null && rm "$f"; done
