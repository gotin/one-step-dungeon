#!/bin/zsh
# iPhone の移植版をシミュレータで動かす（キュー120）。
#   1. Web 版から素材を書き出す（マップ・絵を直したら毎回要る）
#   2. ビルドする
#   3. シミュレータ（既定＝iPhone 17 Pro）を起こしてアプリを入れ、起動する
# 使い方：ios/run-sim.sh [シミュレータの名前] [アプリへ渡す起動引数…]
# 例：ios/run-sim.sh -start dungeon_1/0,1/5/5 -keys 1   … 第1ダンジョンの鍵扉の前から、鍵を1個持って始める
# 例：ios/run-sim.sh -dropAlways YES   … 敵と茂みから必ず落とし物が出る（引数の一覧＝GameScene.swift）
set -euo pipefail

ROOT="${0:A:h:h}"
DEVICE_NAME="iPhone 17 Pro"
if [[ $# -gt 0 && "$1" != -* ]]; then DEVICE_NAME="$1"; shift; fi
DERIVED="$ROOT/ios/.build"

# 名前で xcodebuild の行き先を指すと同じ名前の実機に当たる＝シミュレータの id を引いて使う
DEVICE_ID=$(xcrun simctl list devices available | grep -F "    $DEVICE_NAME (" | head -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/')
if [[ -z "$DEVICE_ID" ]]; then
	echo "シミュレータ「$DEVICE_NAME」が見つからない。xcrun simctl list devices available で名前を確かめる" >&2
	exit 1
fi

echo "== 素材の書き出し"
node "$ROOT/outputs/blade-of-lumia/scripts/export-ios-assets.mjs"

echo "== ビルド（$DEVICE_NAME）"
xcodebuild -project "$ROOT/ios/BladeOfLumia.xcodeproj" -scheme BladeOfLumia \
	-destination "platform=iOS Simulator,id=$DEVICE_ID" -derivedDataPath "$DERIVED" \
	-quiet build

echo "== シミュレータで起動"
xcrun simctl boot "$DEVICE_ID" 2>/dev/null || true
open -a Simulator
xcrun simctl bootstatus "$DEVICE_ID" -b >/dev/null
xcrun simctl install "$DEVICE_ID" "$DERIVED/Build/Products/Debug-iphonesimulator/BladeOfLumia.app"
xcrun simctl launch --terminate-running-process "$DEVICE_ID" local.dev.bladeoflumia "$@" >/dev/null
echo "起動した。シミュレータの窓を横向きにする＝⌘→（または ⌘←）"
echo "キーボード：矢印か WASD＝歩く・Shift＝押している間走る（疾風の靴を持ってから。試すなら起動引数 -boots YES）・スペースか Z＝剣／話す／次へ・B＝道具を使う・X を押したまま矢印＝道具を選ぶ（離すと持ち替え）・Escape＝ポーズ画面（←→＝道具・Tab＝持ち物と地図の切り替え・↑↓＝目的地を選ぶ）・Enter＝次へ／もう一度"
echo "効かないとき＝シミュレータの窓を一度押す・メニュー I/O → Keyboard → Connect Hardware Keyboard を入れる"
