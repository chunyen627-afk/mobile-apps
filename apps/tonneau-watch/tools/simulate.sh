#!/bin/bash
set -euo pipefail
command -v xcodegen >/dev/null || brew install xcodegen
command -v ffprobe >/dev/null || brew install ffmpeg
xcodebuild -version
runtime() {
  xcrun simctl list runtimes -j | python3 -c 'import json,sys; a=[r for r in json.load(sys.stdin)["runtimes"] if r["name"].startswith("watchOS") and r["isAvailable"]]; print(max(a,key=lambda r:tuple(map(int,r["version"].split("."))))["identifier"] if a else "")'
}
osid=$(runtime)
if [[ -z "$osid" ]]; then
  xcodebuild -downloadPlatform watchOS
  osid=$(runtime)
fi
test -n "$osid"
type=$(xcrun simctl list devicetypes -j | python3 -c 'import json,sys; a=json.load(sys.stdin)["devicetypes"]; types=[d for d in a if "Apple Watch SE 3" in d["name"] and "44mm" in d["name"]]; print(types[0]["identifier"] if types else sys.exit("No Apple Watch SE 3 44mm device type: "+str([d["name"] for d in a if "Watch SE" in d["name"]])))')
udid=$(xcrun simctl create "Tonneau SE 3" "$type" "$osid")
trap 'xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true' EXIT
xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" -b
open -a "$(xcode-select -p)/Applications/Simulator.app" --args -CurrentDeviceUDID "$udid"
xcodegen generate
xcodebuild -quiet -scheme Tonneau -configuration Release -destination "platform=watchOS Simulator,id=$udid" -derivedDataPath "$RUNNER_TEMP/tonneau-build" CODE_SIGNING_ALLOWED=NO build
app=$(find "$RUNNER_TEMP/tonneau-build/Build/Products" -name Tonneau.app -type d | head -1)
test -f "$app/plate.png"
xcrun simctl install "$udid" "$app"
xcrun simctl launch "$udid" org.personal.tonneau.watch --demo-time
sleep 5
mkdir -p capture
xcrun simctl io "$udid" screenshot capture/SE3.png
xcrun simctl io "$udid" recordVideo --codec=h264 --force capture/SE3.mp4 &
rec=$!
sleep 12
kill -INT "$rec"
wait "$rec" || test -s capture/SE3.mp4
container=$(xcrun simctl get_app_container "$udid" org.personal.tonneau.watch data)
if [[ -s "$container/Documents/cadence.txt" ]]; then
  cp "$container/Documents/cadence.txt" capture/cadence.txt
  cat capture/cadence.txt
fi
ffprobe -v error -select_streams v:0 -count_frames -show_entries stream=width,height,avg_frame_rate,nb_read_frames,duration -of json capture/SE3.mp4 > capture/recording.json
python3 - <<'PY'
import json
v=json.load(open("capture/recording.json"))["streams"][0]
assert float(v["duration"])>=6 and int(v["nb_read_frames"])>=12,v
PY
{
  echo "$type"
  echo "$osid"
  xcodebuild -version
  cat capture/recording.json
} | tee capture/environment.txt
