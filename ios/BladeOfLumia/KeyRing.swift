// 段19：鍵と鍵扉の決まり。描画から切り離す（XCTest で確かめられるように）。
// Web 版 game/player.js の tryOpenDoor・collectDoorRun と同じ：
//   ・鍵の数は1つ（層や画面ごとではない）。倒れても減らない
//   ・進もうとした先が歩けず、そこに閉じた扉があれば、鍵を1個使って開ける
//   ・縦横につながった扉は1枚の扉＝鍵1個でまとめて開く（画面をまたいではつながらない）
//   ・開いた扉は画面ごとに覚える。二度と閉じない
// まだ移していない物：ブーメランで鍵を取る（段24）・セーブ（段20）・音（段40）。

import Foundation

struct KeyRing: Equatable {
	enum Attempt: Equatable {
		/// 扉に当たっていない（進めるか、ほかの物に当たっている）
		case noDoor
		case noKey
		/// いま開いた扉のセル（並びは行・列の順）
		case opened([String])
	}

	private(set) var count = 0
	/// 開いた扉（画面 "層/列,行" → セル "行,列" の集合）
	private var doors: [String: Set<String>] = [:]

	mutating func add(_ n: Int = 1) { count += n }

	func opened(in stageId: String) -> Set<String> { doors[stageId] ?? [] }

	/// 勇者が d へ半マス進もうとしたときに、行く手の扉を開ける
	mutating func tryOpen(_ w: Walker, _ d: Dir, in stageId: String, door: String) -> Attempt {
		let x2 = w.x2 + d.delta.dx, y2 = w.y2 + d.delta.dy
		guard !w.canStand(x2: x2, y2: y2) else { return .noDoor }
		let tiles = w.stage.tiles
		func isDoor(_ r: Int, _ c: Int) -> Bool { tiles.indices.contains(r) && tiles[r].indices.contains(c) && tiles[r][c] == door }
		guard let hit = Walker.cells(x2: x2, y2: y2).first(where: { isDoor($0.r, $0.c) && !w.cleared.contains("\($0.r),\($0.c)") }) else { return .noDoor }
		guard count > 0 else { return .noKey }
		count -= 1
		var run: [(r: Int, c: Int)] = [], stack = [hit], seen: Set<String> = []
		while let (r, c) = stack.popLast() {
			guard isDoor(r, c), seen.insert("\(r),\(c)").inserted else { continue }
			run.append((r, c))
			stack += [(r - 1, c), (r + 1, c), (r, c - 1), (r, c + 1)]
		}
		doors[stageId, default: []].formUnion(seen)
		return .opened(run.sorted { ($0.r, $0.c) < ($1.r, $1.c) }.map { "\($0.r),\($0.c)" })
	}
}
