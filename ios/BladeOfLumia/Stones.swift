// 段22：押す石の決まり。描画から切り離す（XCTest で確かめられるように）。
// Web 版 game/player.js movePlayer の石の節・game/enemy-ai.js tryEnemyPushStone・game/game.js enterStage の石の節と同じ：
//   ・石へ向かって歩くと1マス押し、勇者は石の居たセルへ入る。半マスずれて立っていても、石のある列・行へ寄って押す
//   ・石の行き先に歩けない物・ほかの石・色スイッチ・宝箱があれば動かない。石の下の門が閉じていても動かない
//   ・氷の床では、次のセルへ入れなくなるか氷でない床に乗るまで滑る（勇者は滑らない）
//   ・全部の床ボタンに石が載ったら固まる＝もう押せず、画面を出ても戻らない
//   ・固まっていなければ、画面を出ると元の位置へ戻る（keepStonesOnExit の部屋は戻らない。着いたセルに石が居れば戻す）
//   ・追いかけてくる敵も、行く手の石を1マス押す
// 石の位置は途中でも記録に残す（Web 版は読み込みで戻す）＝勇者が石の元のセルに立ったまま記録されても、石に埋まらない。
// まだ移していない物：溶岩・泥に沈めて足場にする（段22-2）・いがぐり（段23）・笛で戻す（段27）・音（段40）。

import Foundation

struct StoneRules: Decodable {
	let tile: String
	/// 歩けるけれど石は入れないタイル（色スイッチ・宝箱）
	let stops: [String]
	let ice: String
	/// 押してから次に押せるまで
	let pushMs: Int
}

struct StoneLog: Codable, Equatable {
	struct Push: Equatable {
		/// 石の元のセル（石の名前として使う）
		let stone: String
		let to: String
		/// 動いたマス数（氷の上では 2 以上になる）
		let cells: Int
	}
	enum Outcome: Equatable {
		case noStone
		case stuck
		case pushed(Push)
	}

	/// 画面 "層/列,行" → 石の元のセル → 今のセル（動かしていない石は入っていない）
	private var moved: [String: [String: String]] = [:]
	private var locked: Set<String> = []

	func positions(in id: String) -> [String: String] { moved[id] ?? [:] }
	func isLocked(_ id: String) -> Bool { locked.contains(id) }

	/// 動かした石が今いるセル（歩けない）
	func occupied(in id: String) -> Set<String> { Set(positions(in: id).values) }
	/// 石が居なくなった元のセル（床になる）
	func vacated(in id: String) -> Set<String> { Set(positions(in: id).keys) }

	/// 石が載っている床ボタン
	func holding(in id: String, _ stage: MapFile.Stage, _ t: SwitchTiles) -> Set<String> {
		occupied(in: id).intersection(SwitchLog.cells(of: t.button, in: stage))
	}

	// MARK: 押す

	/// 勇者が d へ押す。押せたら勇者は石の居たセルへ入る。石が無ければ何もしない（ふつうに歩く番）。
	/// ready＝前に押してから時間が経ったか（まだなら stuck）
	mutating func push(_ w: inout Walker, _ d: Dir, in id: String, _ rules: WalkRules, ready: Bool = true) -> Outcome {
		guard !isLocked(id), (d.delta.dx != 0 ? w.x2 : w.y2) % 2 == 0 else { return .noStone }
		for (r, c) in Walker.cells(x2: w.x2, y2: w.y2) {
			let at = (r: r + d.delta.dy, c: c + d.delta.dx)
			guard let stone = stone(at: at, in: id, w.stage, rules) else { continue }
			w.dir = d
			guard ready, let p = slide(stone, from: at, d, &w, in: id, rules, onIce: true) else { return .stuck }
			w.x2 = at.c * 2
			w.y2 = at.r * 2
			return .pushed(p)
		}
		return .noStone
	}

	/// 敵が pos（セルの中央）から d へ押す。others＝ほかの敵。押せたら hero の歩けるセルも直す
	mutating func enemyPush(from pos: HalfPos, _ d: Dir, others: [HalfPos], hero: inout Walker, in id: String, _ rules: WalkRules) -> Push? {
		guard !isLocked(id), pos.x2 % 2 == 0, pos.y2 % 2 == 0 else { return nil }
		let at = (r: pos.y2 / 2 + d.delta.dy, c: pos.x2 / 2 + d.delta.dx)
		guard let stone = stone(at: at, in: id, hero.stage, rules) else { return nil }
		let to = (r: at.r + d.delta.dy, c: at.c + d.delta.dx)
		for o in others + [hero.pos] where Sword.tileIndex(o.y2) == to.r && Sword.tileIndex(o.x2) == to.c { return nil }
		return slide(stone, from: at, d, &hero, in: id, rules, onIce: false)
	}

	private func stone(at p: (r: Int, c: Int), in id: String, _ stage: MapFile.Stage, _ rules: WalkRules) -> String? {
		let key = "\(p.r),\(p.c)", here = positions(in: id)
		if here[key] == nil, stage.tile(p.r, p.c) == rules.stones.tile { return key }
		return here.first { $0.value == key }?.key
	}

	private mutating func slide(_ stone: String, from: (r: Int, c: Int), _ d: Dir, _ w: inout Walker, in id: String, _ rules: WalkRules, onIce: Bool) -> Push? {
		let stage = w.stage
		func canEnter(_ r: Int, _ c: Int) -> Bool {
			guard let t = stage.tile(r, c) else { return false }
			return !rules.stones.stops.contains(t) && w.cellWalkable(r, c)
		}
		// 押した人は石の居たセルへ入る＝石をどけた下が閉じた門なら押せない
		guard stage.tile(from.r, from.c) == rules.stones.tile || w.groundOpen(from.r, from.c) else { return nil }
		var r = from.r + d.delta.dy, c = from.c + d.delta.dx, n = 1
		guard canEnter(r, c) else { return nil }
		while onIce, stage.bgTiles?["\(r),\(c)"] == rules.stones.ice, canEnter(r + d.delta.dy, c + d.delta.dx) {
			r += d.delta.dy
			c += d.delta.dx
			n += 1
		}
		moved[id, default: [:]][stone] = "\(r),\(c)"
		w.cleared.insert(stone)
		w.stones = occupied(in: id)
		let buttons = SwitchLog.cells(of: rules.switches.button, in: stage)
		if !buttons.isEmpty, w.stones.isSuperset(of: buttons) { locked.insert(id) }
		return Push(stone: stone, to: "\(r),\(c)", cells: n)
	}

	// MARK: 画面を移る

	/// 画面を出た
	mutating func left(_ id: String, _ stage: MapFile.Stage) {
		if !isLocked(id), stage.keepStonesOnExit != true { moved[id] = nil }
	}

	/// 画面に着いた。戻らない部屋の石が足元に居たら、その部屋の石を戻す（重なったままだと動けない）
	mutating func arrived(x2: Int, y2: Int, in id: String) {
		let stones = occupied(in: id)
		if !isLocked(id), Walker.cells(x2: x2, y2: y2).contains(where: { stones.contains("\($0.r),\($0.c)") }) { moved[id] = nil }
	}
}
