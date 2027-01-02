// 段5：画面の端から隣の画面へ移る決まり。描画から切り離す（XCTest で確かめられるように）。
// Web 版 game/game.js checkStageTransition の「画面の端」の部分と同じ規則：
//   ・画面のキーは "列,行"（例 "7,14"）。上へ出たら行 -1・下へ出たら行 +1・左右は列 ±1（同じ層の中）
//   ・着地は境界のセルそのもの：上へ出たら行き先の最下行・下へ出たら最上行・左右も同じ。
//     出た向きと直交する座標はそのまま持ち越す（半マスのずれも持ち越す）
//   ・着地の足元（重なるセル）に立てない物（山・木・水・スイッチ・閉じた開閉タイル・鍵扉）があれば
//     移らずに、出ようとした軸だけを境界のセルへ戻す（その場で出口が再び立たない）
//   ・隣の画面が無いときも同じく境界へ戻す
//     （Web 版は内側へ半マス寄せる＝飛んで縁に出たとき用。歩きでは境界へ戻すのと見た目が同じ）
// 入口タイル（'>'＝家・洞窟へ入る）は MapEnters.swift（段14）。はしご・羽衣での着地は後の段で足す。

import Foundation

struct StageTravel {
	enum Result: Equatable {
		/// 隣の画面へ移る（半マス単位の着地位置）
		case move(stage: String, x2: Int, y2: Int)
		/// 移らずに境界へ戻す（半マス単位の戻し先）
		case pushBack(x2: Int, y2: Int)
	}

	let layer: MapFile.Layer
	let rules: WalkRules
	/// 画面 "列,行" → 固まった石のセル＝着地できない（段22）
	var stones: (String) -> Set<String> = { _ in [] }
	/// 画面 "列,行" → 今は開いているセル（切った茂み・開いた扉・開いた門）＝着地できる
	var open: (String) -> Set<String> = { _ in [] }

	/// 画面 key の上で walker が画面の外へ出ているなら、移り先か戻し先を返す。出ていなければ nil
	func resolve(stageKey: String, walker w: Walker) -> Result? {
		guard let exit = w.exit else { return nil }
		let rows = w.stage.rows, cols = w.stage.cols
		let back: Result = {
			switch exit {
			case .up: return .pushBack(x2: w.x2, y2: 0)
			case .down: return .pushBack(x2: w.x2, y2: (rows - 1) * 2)
			case .left: return .pushBack(x2: 0, y2: w.y2)
			case .right: return .pushBack(x2: (cols - 1) * 2, y2: w.y2)
			}
		}()
		let parts = stageKey.split(separator: ",").compactMap { Int($0) }
		guard parts.count == 2 else { return back }
		let (sx, sy) = (parts[0], parts[1])
		let nextKey: String
		switch exit {
		case .up: nextKey = "\(sx),\(sy - 1)"
		case .down: nextKey = "\(sx),\(sy + 1)"
		case .left: nextKey = "\(sx - 1),\(sy)"
		case .right: nextKey = "\(sx + 1),\(sy)"
		}
		guard let dest = layer.stages[nextKey] else { return back }
		var x2 = w.x2, y2 = w.y2
		switch exit {
		case .up: y2 = (dest.rows - 1) * 2
		case .down: y2 = 0
		case .left: x2 = (dest.cols - 1) * 2
		case .right: x2 = 0
		}
		let blocked = stones(nextKey)
		if Walker.cells(x2: x2, y2: y2).contains(where: { blocked.contains("\($0.r),\($0.c)") }) { return back }
		if arrivalIsWall(dest, x2: x2, y2: y2, open: open(nextKey)) { return back }
		return .move(stage: nextKey, x2: x2, y2: y2)
	}

	/// 着地の足元に立てない物があるか（Web 版 arrivalIsWall。盤の外のセルは見ない）
	func arrivalIsWall(_ st: MapFile.Stage, x2: Int, y2: Int, open: Set<String> = []) -> Bool {
		let blocked = rules.arrivalBlocked
		for (r, c) in Walker.cells(x2: x2, y2: y2) {
			guard r >= 0, r < st.rows, c >= 0, c < st.cols else { continue }
			if blocked.contains(st.tiles[r][c]), !open.contains("\(r),\(c)") { return true }
			if st.bgTiles?["\(r),\(c)"] == rules.water { return true }
		}
		return false
	}
}
