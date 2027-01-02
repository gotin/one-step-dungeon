// 段22：押す石の決まり。描画から切り離す（XCTest で確かめられるように）。
// Web 版 game/player.js movePlayer の石の節・game/enemy-ai.js tryEnemyPushStone・game/game.js enterStage の石の節と同じ：
//   ・石へ向かって歩くと1マス押し、勇者は石の居たセルへ入る。半マスずれて立っていても、石のある列・行へ寄って押す
//   ・石の行き先に歩けない物・ほかの石・色スイッチ・宝箱があれば動かない。石の下の門が閉じていても動かない
//   ・氷の床では、次のセルへ入れなくなるか氷でない床に乗るまで滑る（勇者は滑らない）
//   ・全部の床ボタンに石が載ったら固まる＝もう押せず、画面を出ても戻らない
//   ・固まっていなければ、画面を出ると元の位置へ戻る（keepStonesOnExit の部屋は戻らない。着いたセルに石が居れば戻す）
//   ・追いかけてくる敵も、行く手の石を1マス押す
//   ・勇者が溶岩へ押した石は沈み、そのセルは床になる（段22-2）。沈んだ石は盤の上に居ない＝押せず、ボタンにも載らない。
//     石が戻れば溶岩も戻る。氷を滑ってきた石は溶岩の手前で止まり、敵は溶岩へ押さない
//   ・lockStonesAt のセル（沈めた石を渡らないと着けない所）に乗っても固まる
//   ・いがぐりは手でも敵でも押せない。爆風で、爆心から遠ざかる向きへ止まるまで転がる（段23・下の roll）。
//     ほかは石と同じ＝ボタンを押す・全部のボタンに載ると固まる・固まっていなければ画面を出ると戻る
// 石の位置は途中でも記録に残す（Web 版は読み込みで戻す）＝勇者が石の元のセルに立ったまま記録されても、石に埋まらない。
// まだ移していない物：火で爆ぜるいがぐり（段26）・笛で戻す（段27）・音（段40）。

import Foundation

struct StoneRules: Decodable {
	let tile: String
	/// いがぐり
	let burr: String
	/// 歩けるけれど石は入れないタイル（色スイッチ・宝箱）
	let stops: [String]
	let ice: String
	/// 石が沈むタイルと、それが底なし沼になる下地（泥）
	let lava: String
	let mud: String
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
		/// 溶岩・底なし沼に沈んだ
		var sinks = false
	}
	enum Outcome: Equatable {
		case noStone
		case stuck
		/// いがぐり＝とげで押せない
		case prickly
		case pushed(Push)
	}

	/// 画面 "層/列,行" → 石の元のセル → 今のセル（動かしていない石は入っていない）
	private var moved: [String: [String: String]] = [:]
	private var locked: Set<String> = []
	/// 画面 → 石の元のセル → 沈んだセル。沈んだ石は moved から外す
	private var sunk: [String: [String: String]] = [:]

	init() {}

	init(from decoder: Decoder) throws {
		let c = try decoder.container(keyedBy: CodingKeys.self)
		moved = try c.decode([String: [String: String]].self, forKey: .moved)
		locked = try c.decode(Set<String>.self, forKey: .locked)
		sunk = try c.decodeIfPresent([String: [String: String]].self, forKey: .sunk) ?? [:]
	}

	/// 盤の上に居る石だけ（沈んだ石は入っていない）
	func positions(in id: String) -> [String: String] { moved[id] ?? [:] }
	func sunk(in id: String) -> [String: String] { sunk[id] ?? [:] }
	func isLocked(_ id: String) -> Bool { locked.contains(id) }

	/// 動かした石が今いるセル（歩けない）
	func occupied(in id: String) -> Set<String> { Set(positions(in: id).values) }
	/// 石を動かして歩けるようになったセル＝石が居なくなった元のセルと、石が沈んだ溶岩
	func opened(in id: String) -> Set<String> {
		Set(positions(in: id).keys).union(sunk(in: id).keys).union(sunk(in: id).values)
	}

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
			if isBurr(stone, w.stage, rules) { return .prickly }
			guard ready, let p = slide(stone, from: at, d, &w, in: id, rules, byHero: true) else { return .stuck }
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
		guard let stone = stone(at: at, in: id, hero.stage, rules), !isBurr(stone, hero.stage, rules) else { return nil }
		let to = (r: at.r + d.delta.dy, c: at.c + d.delta.dx)
		for o in others + [hero.pos] where Sword.tileIndex(o.y2) == to.r && Sword.tileIndex(o.x2) == to.c { return nil }
		return slide(stone, from: at, d, &hero, in: id, rules, byHero: false)
	}

	private func stone(at p: (r: Int, c: Int), in id: String, _ stage: MapFile.Stage, _ rules: WalkRules) -> String? {
		let key = "\(p.r),\(p.c)", here = positions(in: id)
		if here[key] == nil, sunk(in: id)[key] == nil, let t = stage.tile(p.r, p.c), t == rules.stones.tile || t == rules.stones.burr { return key }
		return here.first { $0.value == key }?.key
	}

	private func isBurr(_ stone: String, _ stage: MapFile.Stage, _ rules: WalkRules) -> Bool {
		SwitchLog.cells(of: rules.stones.burr, in: stage).contains(stone)
	}

	/// 爆風でいがぐりを転がす（Web 版 rollBurrsFromBlast）。爆心と同じ行か列にあり、radius マス以内の物だけが、
	/// 次のセルへ入れなくなるまで転がる。画面の外周・宝箱・色スイッチ・溶岩・石・勇者・敵の手前で止まる
	mutating func roll(r: Int, c: Int, radius: Int, enemies: [HalfPos], hero w: inout Walker, in id: String, _ rules: WalkRules) -> [Push] {
		guard !isLocked(id) else { return [] }
		let stage = w.stage, burrs = SwitchLog.cells(of: rules.stones.burr, in: stage)
		let bodies = Set((enemies + [w.pos]).map { "\(Sword.tileIndex($0.y2)),\(Sword.tileIndex($0.x2))" })
		var out: [Push] = []
		for d in Dir.allCases {
			// 遠い方から＝近い方は、先に転がった物に当たって止まる
			for far in stride(from: radius, through: 1, by: -1) {
				var at = (r: r + d.delta.dy * far, c: c + d.delta.dx * far), n = 0
				guard let burr = stone(at: at, in: id, stage, rules), burrs.contains(burr) else { continue }
				while true {
					let to = (r: at.r + d.delta.dy, c: at.c + d.delta.dx)
					guard to.r > 0, to.c > 0, to.r < stage.rows - 1, to.c < stage.cols - 1, let t = stage.tile(to.r, to.c),
						  t != rules.stones.lava, !rules.stones.stops.contains(t),
						  w.cellWalkable(to.r, to.c), !bodies.contains("\(to.r),\(to.c)") else { break }
					at = to
					n += 1
				}
				guard n > 0 else { continue }
				put(burr, at: "\(at.r),\(at.c)", &w, in: id, rules)
				out.append(Push(stone: burr, to: "\(at.r),\(at.c)", cells: n))
			}
		}
		return out
	}

	/// 石を置く。全部のボタンに載ったら固まる
	private mutating func put(_ stone: String, at key: String, _ w: inout Walker, in id: String, _ rules: WalkRules) {
		moved[id, default: [:]][stone] = key
		w.cleared.insert(stone)
		w.stones = occupied(in: id)
		let buttons = SwitchLog.cells(of: rules.switches.button, in: w.stage)
		if !buttons.isEmpty, w.stones.isSuperset(of: buttons) { locked.insert(id) }
	}

	private mutating func slide(_ stone: String, from: (r: Int, c: Int), _ d: Dir, _ w: inout Walker, in id: String, _ rules: WalkRules, byHero: Bool) -> Push? {
		let stage = w.stage
		func canEnter(_ r: Int, _ c: Int) -> Bool {
			guard let t = stage.tile(r, c) else { return false }
			return !rules.stones.stops.contains(t) && w.cellWalkable(r, c)
		}
		// 押した人は石の居たセルへ入る＝石をどけた下が閉じた門なら押せない
		guard stage.tile(from.r, from.c) == rules.stones.tile || w.groundOpen(from.r, from.c) else { return nil }
		var r = from.r + d.delta.dy, c = from.c + d.delta.dx, n = 1
		if byHero, stage.tile(r, c) == rules.stones.lava, !sunk(in: id).values.contains("\(r),\(c)") {
			moved[id]?[stone] = nil
			sunk[id, default: [:]][stone] = "\(r),\(c)"
			w.cleared.formUnion([stone, "\(r),\(c)"])
			w.stones = occupied(in: id)
			return Push(stone: stone, to: "\(r),\(c)", cells: 1, sinks: true)
		}
		guard canEnter(r, c) else { return nil }
		while byHero, stage.bgTiles?["\(r),\(c)"] == rules.stones.ice, canEnter(r + d.delta.dy, c + d.delta.dx) {
			r += d.delta.dy
			c += d.delta.dx
			n += 1
		}
		put(stone, at: "\(r),\(c)", &w, in: id, rules)
		return Push(stone: stone, to: "\(r),\(c)", cells: n)
	}

	/// 勇者が乗ると石が固まるセルに着いた。新しく固まったら true
	mutating func stepped(_ w: Walker, in id: String) -> Bool {
		guard !isLocked(id), w.stage.lockStonesAt?.contains("\(Sword.tileIndex(w.y2)),\(Sword.tileIndex(w.x2))") == true else { return false }
		locked.insert(id)
		return true
	}

	// MARK: 画面を移る

	/// 画面を出た
	mutating func left(_ id: String, _ stage: MapFile.Stage) {
		if !isLocked(id), stage.keepStonesOnExit != true { reset(id) }
	}

	/// 画面に着いた。戻らない部屋の石が足元に居たら、その部屋の石を戻す（重なったままだと動けない）
	mutating func arrived(x2: Int, y2: Int, in id: String) {
		let stones = occupied(in: id)
		if !isLocked(id), Walker.cells(x2: x2, y2: y2).contains(where: { stones.contains("\($0.r),\($0.c)") }) { reset(id) }
	}

	private mutating func reset(_ id: String) {
		moved[id] = nil
		sunk[id] = nil
	}
}
