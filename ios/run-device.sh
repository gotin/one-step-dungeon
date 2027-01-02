#!/bin/zsh
# iPhone の移植版を実機に入れて動かす（無料の Apple ID で足りる＝有料の Apple Developer Program は要らない）。
#   ・iPhone の「設定 → プライバシーとセキュリティ → デベロッパモード」をオンにしておく（1度だけ・再起動する）
#   ・初めて開くときは「設定 → 一般 → VPNとデバイス管理」で開発元を信頼する
#   ・無料のチームで入れたアプリは7日で開けなくなる＝もう一度このスクリプトを回す
# 使い方：ios/run-device.sh [アプリへ渡す起動引数…]
# 署名のチームは、Xcode に登録済みの無料の個人チーム（会社のチームでは署名しない）。
#   複数あるときは BLADE_TEAM=チームID で選ぶ。
set -euo pipefail
ROOT="${0:A:h:h}"
DERIVED="$ROOT/ios/.build-device"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

xcrun devicectl list devices --json-output "$TMP/devices.json" >/dev/null
read -r DEVICE UDID NAME < <(python3 - "$TMP/devices.json" <<'P'
import json, sys
for d in json.load(open(sys.argv[1]))["result"]["devices"]:
    h, c, p = d["hardwareProperties"], d["connectionProperties"], d["deviceProperties"]
    if h.get("deviceType") == "iPhone" and c.get("pairingState") == "paired" and c.get("tunnelState") != "unavailable":
        print(d["identifier"], h["udid"], p["name"]); break
else:
    print("- - -")
P
)
if [[ "$DEVICE" == "-" ]]; then
	echo "つながる iPhone が見つからない。ケーブルでつなぎ、ロックを外して「信頼」を押す" >&2; exit 1
fi
xcrun devicectl device info details --device "$DEVICE" --json-output "$TMP/info.json" >/dev/null
if ! grep -qE '"developerModeStatus" *: *"enabled"' "$TMP/info.json"; then
	echo "$NAME のデベロッパモードがオフ。設定 → プライバシーとセキュリティ → デベロッパモード をオンにして再起動する" >&2; exit 1
fi

TEAM="${BLADE_TEAM:-}"
if [[ -z "$TEAM" ]]; then
	defaults export com.apple.dt.Xcode "$TMP/xcode.plist"
	TEAM=$(python3 - "$TMP/xcode.plist" <<'P'
import plistlib, sys
d = plistlib.load(open(sys.argv[1], "rb"))
free = {}
for key in ("IDEProvisioningTeamByIdentifier", "IDEProvisioningTeams"):
    for teams in d.get(key, {}).values():
        for t in teams:
            if t.get("isFreeProvisioningTeam"): free[t["teamID"]] = t["teamName"]
if len(free) == 1: print(next(iter(free)))
else:
    for i, n in free.items(): print(f"  {i}  {n}", file=sys.stderr)
P
)
	if [[ -z "$TEAM" ]]; then
		echo "署名のチームが1つに決まらない。上から選び、BLADE_TEAM=チームID ios/run-device.sh と打つ（空なら Xcode → Settings → Accounts に Apple ID を足す）" >&2; exit 1
	fi
fi

echo "== 素材の書き出し"
node "$ROOT/outputs/blade-of-lumia/scripts/export-ios-assets.mjs" >/dev/null
echo "== ビルド（$NAME・チーム $TEAM）"
xcodebuild -project "$ROOT/ios/BladeOfLumia.xcodeproj" -scheme BladeOfLumia -destination "platform=iOS,id=$UDID" \
	-derivedDataPath "$DERIVED" -allowProvisioningUpdates DEVELOPMENT_TEAM="$TEAM" -quiet build
echo "== 実機へ入れて起動"
xcrun devicectl device install app --device "$DEVICE" "$DERIVED/Build/Products/Debug-iphoneos/BladeOfLumia.app" >/dev/null
xcrun devicectl device process launch --terminate-existing --device "$DEVICE" -- local.dev.bladeoflumia "$@" >/dev/null
echo "起動した。iPhone を横に持つ"
