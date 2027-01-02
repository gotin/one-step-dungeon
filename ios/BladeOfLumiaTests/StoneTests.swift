// 段22の番人：押す石（Stones.swift・Walker・SwitchLog・ChestsFile・StageTravel・EnemyField・BoardNode・SaveData）。
// Web 版 player.js movePlayer の石の節・conditions.js・game.js enterStage・enemy-ai.js tryEnemyPushStone と同じか。
//   ① 1マス押して、勇者は石の居たセルへ。元のセルは床・今のセルは壁。半マスずれていても寄って押す
//   ② 壁・石・宝箱・色スイッチ・盤の外へは動かない。待ち時間の間も動かない。石の下の門が閉じていても動かない
//   ③ 氷の上は滑る。氷でない床・物の手前で止まる
//   ④ 石が載ったボタンは入・全部のボタンに載ると固まる（勇者が踏んだ分は数えない）
//   ⑤ 画面を出ると戻る・固まった石と戻らない部屋は残る・着いた足元の石は戻す・固まった石の上には着けない
//   ⑥ 閉じる門に石が載っていたらスイッチは替わらない
//   ⑦ ボタン・石で現れる物
//   ⑧ 追う敵も石を押す・ほかの敵や勇者の居るセルへは押さない
//   ⑨ 記録：石の元のセルに立ったまま続きから始められる
//   ⑩ 絵：石の絵が動く・印が付く
//   ⑫ 溶岩へ押すと沈んで床になる・2つ目はその先へ沈む・氷から滑っても手前で止まる・敵は沈めない
//   ⑬ 沈んだ石はボタンに載らない・画面を出ると溶岩も戻る・lockStonesAt に乗ると固まって戻らない
//   ⑭ 沈んだ石の記録・欄の無い前の記録も読める・沈んだ絵
//   ⑮ 実データ：第4ダンジョン 2,0 を2つの石で渡る・沼地の神殿 2,4 は泥
//   ⑪ 実データ：第1ダンジョン 2,1 の石をボタンへ押すと門が開いて固まる

import SpriteKit
import XCTest
@testable import BladeOfLumia

final class StoneTests: XCTestCase {
	private let rules = WalkRules(footSolid: ["#", "l"], closedAtStart: ["T", "=", "(", ")", "*"], door: "D", water: "~", arrivalWall: ["Y", "[", "]"])
	private var t: SwitchTiles { rules.switches }

	private func stage(_ rows: [String], ice: [String] = [], links: [(String, String)] = [], keep: Bool? = nil, lockAt: [String]? = nil) -> MapFile.Stage {
		MapFile.Stage(rows: rows.count, cols: rows[0].count, tiles: rows.map { $0.map(String.init) },
					  bgTiles: Dictionary(uniqueKeysWithValues: ice.map { ($0, "k") }),
					  links: links.map { .init(switchId: $0.0, gateId: $0.1) }, keepStonesOnExit: keep, lockStonesAt: lockAt)
	}

	private func at(_ s: MapFile.Stage, _ x2: Int, _ y2: Int) -> Walker { Walker(stage: s, rules: rules, x2: x2, y2: y2, dir: .down) }

	/// 続けて押した後の石の位置（動かなければ途中で止める）
	private func push(_ log: inout StoneLog, _ w: inout Walker, _ dirs: [Dir], id: String = "a") -> [StoneLog.Outcome] {
		dirs.map { log.push(&w, $0, in: id, rules) }
	}

	func test_1マス押して石の居たセルへ入る() {
		let s = stage([".*..", "...."])
		var log = StoneLog(), w = at(s, 0, 0)
		XCTAssertEqual(log.push(&w, .down, in: "a", rules), .noStone)
		XCTAssertEqual(log.push(&w, .right, in: "a", rules), .pushed(.init(stone: "0,1", to: "0,2", cells: 1)))
		XCTAssertEqual([w.x2, w.y2], [2, 0])
		XCTAssertEqual(w.dir, .right)
		XCTAssertTrue(w.cellWalkable(0, 1))
		XCTAssertFalse(w.cellWalkable(0, 2))
		XCTAssertFalse(w.canStand(x2: 4, y2: 1, flying: true), "飛ぶ敵も越えない")
		// 動いた石を、もう一度同じ名前で押す
		XCTAssertEqual(log.push(&w, .right, in: "a", rules), .pushed(.init(stone: "0,1", to: "0,3", cells: 1)))
		XCTAssertEqual(log.positions(in: "a"), ["0,1": "0,3"])
		XCTAssertEqual(log.positions(in: "b"), [:])
	}

	func test_半マスずれていても寄って押す() {
		let s = stage(["....", ".*..", "...."])
		for y2 in [1, 2, 3] {
			var log = StoneLog(), w = at(s, 0, y2)
			XCTAssertEqual(log.push(&w, .right, in: "a", rules), .pushed(.init(stone: "1,1", to: "1,2", cells: 1)))
			XCTAssertEqual([w.x2, w.y2], [2, 2])
		}
		var log = StoneLog(), far = at(s, 0, 4), half = at(s, -1, 2)
		XCTAssertEqual(log.push(&far, .right, in: "a", rules), .noStone)
		XCTAssertEqual(log.push(&half, .right, in: "a", rules), .noStone, "まだ半マス離れている")
		XCTAssertEqual(log, StoneLog())
	}

	func test_入れない所へは動かない() {
		for row in [".*#", ".**", ".*B", ".*[", ".*]", ".*", ".*T", ".*~"] {
			var log = StoneLog(), w = at(stage([row]), 0, 0)
			XCTAssertEqual(log.push(&w, .right, in: "a", rules), .stuck, row)
			XCTAssertEqual([w.x2, w.dir == .right ? 1 : 0], [0, 1], row)
			XCTAssertEqual(log, StoneLog(), row)
		}
		var log = StoneLog(), w = at(stage([".*.."]), 0, 0)
		XCTAssertEqual(log.push(&w, .right, in: "a", rules, ready: false), .stuck)
		// 動かした石も、次の石を止める
		var two = at(stage([".*.*."]), 0, 0)
		XCTAssertEqual(push(&log, &two, [.right, .right]), [.pushed(.init(stone: "0,1", to: "0,2", cells: 1)), .stuck])
	}

	func test_石の下の門が閉じていたら押せない() {
		let s = stage([".*T.."])
		var log = StoneLog(), w = at(s, 0, 0)
		w.cleared = ["0,2"]
		_ = log.push(&w, .right, in: "a", rules)
		var closed = w
		closed.cleared = ["0,1"]
		XCTAssertEqual(log.push(&closed, .right, in: "a", rules), .stuck)
		XCTAssertEqual(log.push(&w, .right, in: "a", rules), .pushed(.init(stone: "0,1", to: "0,3", cells: 1)))
	}

	func test_氷の上は滑る() {
		func to(_ row: String, _ ice: [String]) -> StoneLog.Outcome {
			var log = StoneLog(), w = at(stage([row], ice: ice), 0, 0)
			let out = log.push(&w, .right, in: "a", rules)
			XCTAssertEqual(w.x2, 2, "勇者は滑らない")
			return out
		}
		XCTAssertEqual(to(".*....", ["0,2", "0,3"]), .pushed(.init(stone: "0,1", to: "0,4", cells: 3)), "氷の先の床で止まる")
		XCTAssertEqual(to(".*..#.", ["0,2", "0,3"]), .pushed(.init(stone: "0,1", to: "0,3", cells: 2)))
		XCTAssertEqual(to(".*..*.", ["0,2", "0,3"]), .pushed(.init(stone: "0,1", to: "0,3", cells: 2)))
		XCTAssertEqual(to(".*..", ["0,2", "0,3"]), .pushed(.init(stone: "0,1", to: "0,3", cells: 2)), "盤の外へは出ない")
		XCTAssertEqual(to(".*....", ["0,1", "0,3"]), .pushed(.init(stone: "0,1", to: "0,2", cells: 1)))
	}

	func test_石が載ったボタンと固まる() {
		let s = stage([".*S.T", ".*S.."])
		var log = StoneLog(), w = at(s, 0, 0)
		_ = log.push(&w, .right, in: "a", rules)
		XCTAssertEqual(log.holding(in: "a", s, t), ["0,2"])
		XCTAssertFalse(log.isLocked("a"))
		XCTAssertEqual(SwitchLog().openGates(in: "a", s, t, pressed: log.holding(in: "a", s, t)), [])
		// もう1つのボタンは勇者が踏む＝門は開くが、固まらない
		let onButton = at(s, 4, 2)
		XCTAssertEqual(SwitchLog().openGates(in: "a", s, t, pressed: log.holding(in: "a", s, t).union(SwitchLog.pressed(by: onButton, t))), ["0,4"])
		w = at(s, 0, 2)
		w.stones = log.occupied(in: "a")
		_ = log.push(&w, .right, in: "a", rules)
		XCTAssertTrue(log.isLocked("a"))
		XCTAssertEqual(log.push(&w, .right, in: "a", rules), .noStone, "固まったら押せない")
		XCTAssertFalse(w.step(.right))
		XCTAssertFalse(log.isLocked("b"))
		// ボタンの無い画面は固まらない
		var plain = StoneLog(), p = at(stage([".*.."]), 0, 0)
		_ = plain.push(&p, .right, in: "a", rules)
		XCTAssertFalse(plain.isLocked("a"))
	}

	func test_画面を出ると戻る() {
		let open = stage([".*.."]), solved = stage([".*S."]), keep = stage([".*.."], keep: true)
		var log = StoneLog()
		for (id, s) in [("open", open), ("solved", solved), ("keep", keep)] {
			var w = at(s, 0, 0)
			_ = log.push(&w, .right, in: id, rules)
			log.left(id, s)
		}
		XCTAssertEqual(log.positions(in: "open"), [:])
		XCTAssertEqual(log.positions(in: "solved"), ["0,1": "0,2"])
		XCTAssertEqual(log.positions(in: "keep"), ["0,1": "0,2"])
		log.arrived(x2: 2, y2: 0, in: "keep")
		XCTAssertEqual(log.positions(in: "keep"), ["0,1": "0,2"])
		log.arrived(x2: 3, y2: 0, in: "keep")
		XCTAssertEqual(log.positions(in: "keep"), [:], "半分でも重なれば戻す")
		log.arrived(x2: 4, y2: 0, in: "solved")
		XCTAssertEqual(log.positions(in: "solved"), ["0,1": "0,2"], "固まった石は戻さない")
	}

	func test_固まった石の上と_まだ動かない石の上には着けない() {
		let here = stage([".."]), next = stage(["*."])
		let layer = MapFile.Layer(stages: ["0,0": here, "1,0": next])
		func land(open: Set<String> = [], stones: Set<String> = []) -> StageTravel.Result? {
			StageTravel(layer: layer, rules: rules, stones: { _ in stones }, open: { _ in open }).resolve(stageKey: "0,0", walker: at(here, 4, 0))
		}
		XCTAssertEqual(land(), .pushBack(x2: 2, y2: 0))
		XCTAssertEqual(land(open: ["0,0"]), .move(stage: "1,0", x2: 0, y2: 0))
		XCTAssertEqual(land(open: ["0,0"], stones: ["0,0"]), .pushBack(x2: 2, y2: 0))
	}

	func test_閉じる門に石が載っていたら替わらない() {
		let s = stage(["Y..", "T.S", "=.."], links: [("0,0", "1,0"), ("0,0", "2,0"), ("1,2", "2,0")])
		var log = SwitchLog(), w = at(s, 2, 0)
		w.dir = .left
		XCTAssertEqual(log.hit(by: w, in: "a", t), .switched)
		XCTAssertEqual(log.hit(by: w, in: "a", t, stones: ["2,0"]), .denied)
		XCTAssertEqual(log.hit(by: w, in: "a", t, stones: ["2,0", "1,2"]), .switched, "石が載ったボタンで開いたまま")
	}

	func test_ボタンと石で現れる物() {
		let f = ChestsFile(stages: [:], killAll: [:], allSwitchesOn: ["a": ["1,1"]], stonesPlaced: ["a": ["2,2", "3,3"]])
		func seen(_ pressed: Set<String>, _ held: Set<String>, _ buttons: [String] = ["0,0", "0,1"]) -> [String] {
			f.appearing(in: "a", buttons: buttons, pressed: pressed, held: held, appeared: ["3,3"])
		}
		XCTAssertEqual(seen(["0,0"], ["0,0"]), [])
		XCTAssertEqual(seen(["0,0", "0,1"], ["0,0"]), ["1,1"])
		XCTAssertEqual(seen(["0,0", "0,1"], ["0,0", "0,1"]), ["1,1", "2,2"])
		XCTAssertEqual(seen([], [], []), [], "ボタンの無い画面")
	}

	func test_敵も石を押す() {
		let s = stage(["....", ".*..", "...."])
		func enemy(_ x2: Int, _ y2: Int, _ d: Dir, others: [HalfPos] = [], hero: (Int, Int) = (0, 0)) -> String? {
			var log = StoneLog(), h = at(s, hero.0, hero.1)
			let p = log.enemyPush(from: HalfPos(x2: x2, y2: y2), d, others: others, hero: &h, in: "a", rules)
			XCTAssertEqual(h.cellWalkable(1, 1), p != nil)
			XCTAssertEqual([h.x2, h.y2], [hero.0, hero.1], "勇者は動かない")
			return p?.to
		}
		XCTAssertEqual(enemy(0, 2, .right), "1,2")
		XCTAssertNil(enemy(0, 2, .down))
		XCTAssertNil(enemy(0, 1, .right), "半マスずれた敵は押さない")
		XCTAssertNil(enemy(2, 0, .down, others: [HalfPos(x2: 2, y2: 4)]))
		XCTAssertNil(enemy(0, 2, .right, hero: (4, 2)))
	}

	func test_追う敵が石を押して進む() throws {
		func load<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
			let url = try XCTUnwrap(Bundle(for: GameScene.self).url(forResource: name, withExtension: "json"))
			return try JSONDecoder().decode(type, from: Data(contentsOf: url))
		}
		let combat = try load(CombatRules.self, "combat")
		let s = stage(["C*.....S"])
		var log = StoneLog(), hero = at(s, 12, 0)
		var field = EnemyField(stage: s, rules: combat, defeated: [])
		var firstPush: Int?
		for i in 1...12 {
			_ = field.tick(now: i * 120, hero: hero) { [rules] from, d, others in
				guard log.enemyPush(from: from, d, others: others, hero: &hero, in: "a", rules) != nil else { return nil }
				return hero
			}
			// 石が動いた刻みに、敵も一緒に半マス進む
			if firstPush == nil, !log.positions(in: "a").isEmpty { firstPush = field.positions.first?.x2 }
		}
		XCTAssertEqual(firstPush, 1)
		XCTAssertGreaterThan(try XCTUnwrap(field.positions.first).x2, 2)
		XCTAssertNotEqual(log.positions(in: "a"), [:])
		XCTAssertFalse(log.occupied(in: "a").contains("0,6"), "勇者の居るセルへは押さない")
		// 石を押す口が無ければ、石の前で止まる
		var still = EnemyField(stage: s, rules: combat, defeated: [])
		for i in 1...12 { _ = still.tick(now: i * 120, hero: at(s, 12, 0)) }
		XCTAssertEqual(still.positions.first?.x2, 0)
	}

	func test_石の元のセルに立ったまま続きから() throws {
		let s = stage([".*S.T"]), map = MapFile(startPos: .init(layer: "f", stage: "9,9", row: 0, col: 0), layers: ["f": .init(stages: ["0,0": s])])
		var save = SaveData(), w = at(s, 0, 0)
		_ = save.stones.push(&w, .right, in: "f/0,0", rules)
		func resume(_ x2: Int) -> Int? {
			save.place = .init(layer: "f", stage: "0,0", x2: x2, y2: 0, dir: .right)
			return save.walker(in: map, rules: rules)?.walker.x2
		}
		XCTAssertEqual(resume(2), 2)
		XCTAssertNil(resume(4), "石の中")
		XCTAssertEqual(resume(8), 8, "石が開けた門の上")
		XCTAssertEqual(try JSONDecoder().decode(SaveData.self, from: JSONEncoder().encode(save)), save)
	}

	func test_石の絵() throws {
		let json = ##"{"looks":[{"obj":["block","block"],"stateful":1},{"stateful":0}],"stages":{"s":{"rows":1,"cols":3,"cells":[[0,1,1]]}}}"##
		let file = try JSONDecoder().decode(CellsFile.self, from: Data(json.utf8))
		let b = BoardNode(stage: try XCTUnwrap(file.stages["s"]), looks: file.looks, atlas: try SpriteAtlas(bundle: Bundle(for: GameScene.self)), cell: 32)
		let n = try XCTUnwrap(b.objNode(r: 0, c: 0))
		b.moveStone("0,0", r: 0, c: 2)
		XCTAssertEqual(n.position, b.center(r: 0, c: 2))
		for mark in [BoardNode.StoneMark.onButton, .locked, .locked, .none] {
			b.markStone("0,0", mark)
			XCTAssertEqual(n.children.count, mark == .none ? 0 : 1)
		}
	}

	func test_溶岩へ押すと沈んで床になる() {
		let s = stage([".*.ll.", "......"])
		var log = StoneLog(), w = at(s, 0, 0)
		_ = log.push(&w, .right, in: "a", rules)
		XCTAssertFalse(w.canStand(x2: 6, y2: 0))
		XCTAssertEqual(log.push(&w, .right, in: "a", rules), .pushed(.init(stone: "0,1", to: "0,3", cells: 1, sinks: true)))
		XCTAssertEqual([w.x2, w.y2], [4, 0], "勇者は石の居たセルへ")
		XCTAssertEqual(log.positions(in: "a"), [:])
		XCTAssertEqual(log.sunk(in: "a"), ["0,1": "0,3"])
		XCTAssertEqual(log.occupied(in: "a"), [])
		XCTAssertTrue(w.canStand(x2: 2, y2: 0), "石の元のセルも床のまま")
		XCTAssertTrue(w.canStand(x2: 6, y2: 0))
		XCTAssertFalse(w.canStand(x2: 8, y2: 0), "その先は溶岩")
		XCTAssertEqual(log.push(&w, .right, in: "a", rules), .noStone, "沈んだ石は押せない")
		// 元のセルへ向かって歩いても、そこに石は無い
		var back = at(s, 4, 0)
		back.cleared = log.opened(in: "a")
		XCTAssertEqual(log.push(&back, .left, in: "a", rules), .noStone)
	}

	func test_2つ目の石は足場の上を通ってその先へ沈む() {
		let s = stage([".*.*ll#"])
		var log = StoneLog(), w = at(s, 4, 0)
		XCTAssertEqual(log.push(&w, .right, in: "a", rules), .pushed(.init(stone: "0,3", to: "0,4", cells: 1, sinks: true)))
		w.x2 = 0
		for (to, sinks) in [("0,2", false), ("0,3", false), ("0,4", false), ("0,5", true)] {
			XCTAssertEqual(log.push(&w, .right, in: "a", rules), .pushed(.init(stone: "0,1", to: to, cells: 1, sinks: sinks)))
		}
		XCTAssertTrue(w.step(.right))
		XCTAssertEqual(log.opened(in: "a"), ["0,1", "0,3", "0,4", "0,5"])
	}

	func test_氷から滑った石と敵の押す石は沈まない() {
		var log = StoneLog(), w = at(stage([".*..l"], ice: ["0,2", "0,3"]), 0, 0)
		XCTAssertEqual(log.push(&w, .right, in: "a", rules), .pushed(.init(stone: "0,1", to: "0,3", cells: 2)))
		var foe = StoneLog(), hero = at(stage([".*l..."]), 10, 0)
		XCTAssertNil(foe.enemyPush(from: HalfPos(x2: 0, y2: 0), .right, others: [], hero: &hero, in: "a", rules))
		XCTAssertEqual(foe, StoneLog())
	}

	func test_沈んだ石はボタンに載らず画面を出ると溶岩も戻る() {
		// 全部のボタンに載ると固まる∴ボタンを2つにして、載った石を沈める
		let two = stage([".*Sl", "S..."]), keep = stage([".*l."], keep: true)
		var log = StoneLog(), w = at(two, 0, 0)
		_ = push(&log, &w, [.right, .right])
		XCTAssertEqual(log.holding(in: "a", two, t), [])
		XCTAssertFalse(log.isLocked("a"))
		log.left("a", two)
		XCTAssertEqual(log, StoneLog())
		XCTAssertEqual(log.opened(in: "a"), [])
		var k = at(keep, 0, 0)
		_ = log.push(&k, .right, in: "k", rules)
		log.left("k", keep)
		XCTAssertEqual(log.sunk(in: "k"), ["0,1": "0,2"])
	}

	func test_決まったセルに乗ると石が固まる() {
		let s = stage([".*l..", "....."], lockAt: ["0,3"])
		var log = StoneLog(), w = at(s, 0, 0)
		_ = log.push(&w, .right, in: "a", rules)
		XCTAssertFalse(log.stepped(w, in: "a"))
		w.x2 = 6
		XCTAssertTrue(log.stepped(w, in: "a"))
		XCTAssertFalse(log.stepped(w, in: "a"), "知らせるのは1度だけ")
		XCTAssertTrue(log.isLocked("a"))
		log.left("a", s)
		XCTAssertEqual(log.opened(in: "a"), ["0,1", "0,2"], "足場が残る")
		XCTAssertFalse(log.stepped(at(stage(["....."]), 6, 0), in: "b"))
	}

	func test_足場の上から続きから() throws {
		let s = stage([".*l."]), map = MapFile(startPos: .init(layer: "f", stage: "9,9", row: 0, col: 0), layers: ["f": .init(stages: ["0,0": s])])
		var save = SaveData(), w = at(s, 0, 0)
		_ = save.stones.push(&w, .right, in: "f/0,0", rules)
		save.place = .init(layer: "f", stage: "0,0", x2: 4, y2: 0, dir: .right)
		let read = try JSONDecoder().decode(SaveData.self, from: JSONEncoder().encode(save))
		XCTAssertEqual(read, save)
		XCTAssertEqual(read.walker(in: map, rules: rules)?.walker.x2, 4)
		// 沈む石を足す前の記録
		let old = try JSONDecoder().decode(StoneLog.self, from: Data(##"{"moved":{"a":{"0,1":"0,2"}},"locked":["a"]}"##.utf8))
		XCTAssertEqual(old.positions(in: "a"), ["0,1": "0,2"])
		XCTAssertTrue(old.isLocked("a"))
		XCTAssertEqual(old.sunk(in: "a"), [:])
	}

	func test_沈んだ石の絵() throws {
		let json = ##"{"looks":[{"obj":["block","block"],"stateful":1},{"obj":["water","lava"],"stateful":0}],"stages":{"s":{"rows":1,"cols":2,"cells":[[0,1]]}}}"##
		let file = try JSONDecoder().decode(CellsFile.self, from: Data(json.utf8))
		let atlas = try SpriteAtlas(bundle: Bundle(for: GameScene.self))
		for mire in [false, true] {
			let b = BoardNode(stage: try XCTUnwrap(file.stages["s"]), looks: file.looks, atlas: atlas, cell: 32)
			let n = try XCTUnwrap(b.objNode(r: 0, c: 0))
			b.markStone("0,0", .onButton)
			b.sinkStone("0,0", r: 0, c: 1, mire: mire)
			let crust = try XCTUnwrap(b.childNode(withName: "crust") as? SKSpriteNode)
			XCTAssertEqual(n.position, b.center(r: 0, c: 1))
			XCTAssertEqual(crust.position, n.position)
			XCTAssertLessThan(crust.zPosition, n.zPosition)
			XCTAssertGreaterThan(crust.zPosition, try XCTUnwrap(b.objNode(r: 0, c: 1)).zPosition, "溶岩の上に敷く")
			XCTAssertEqual(n.children.count, 0, "ボタンの印は消える")
		}
		// 届くまでは溶岩のまま
		let b = BoardNode(stage: try XCTUnwrap(file.stages["s"]), looks: file.looks, atlas: atlas, cell: 32)
		b.sinkStone("0,0", r: 0, c: 1, mire: false, seconds: 0.5)
		XCTAssertNil(b.childNode(withName: "crust"))
	}

	func test_実データ_溶岩と底なし沼() throws {
		func load<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
			let url = try XCTUnwrap(Bundle(for: GameScene.self).url(forResource: name, withExtension: "json"))
			return try JSONDecoder().decode(type, from: Data(contentsOf: url))
		}
		let map = try load(MapFile.self, "map"), rules = try load(WalkRules.self, "rules")
		let s = try XCTUnwrap(map.layers["dungeon_4"]?.stages["2,0"])
		var w = Walker(stage: s, rules: rules, row: 8, col: 1), log = StoneLog()
		/// (行,列) に立って d へ n 回押す。最後の1回で沈むか
		func push(_ r: Int, _ c: Int, _ d: Dir, _ n: Int, sinks: Bool) {
			XCTAssertTrue(w.canStand(x2: c * 2, y2: r * 2), "\(r),\(c)")
			(w.x2, w.y2) = (c * 2, r * 2)
			for i in 1...n {
				guard case let .pushed(p) = log.push(&w, d, in: "d", rules) else { return XCTFail("押せない \(r),\(c) \(d) \(i)") }
				XCTAssertEqual(p.sinks, sinks && i == n)
			}
		}
		push(8, 1, .up, 3, sinks: true)
		push(6, 10, .left, 2, sinks: false)
		push(5, 7, .down, 1, sinks: false)
		push(7, 8, .left, 6, sinks: false)
		push(8, 1, .up, 4, sinks: true)
		for _ in 1...4 { XCTAssertTrue(w.step(.up)) }
		XCTAssertEqual([w.x2, w.y2], [2, 4], "溶岩の向こう岸")

		let swamp = try XCTUnwrap(map.layers["dungeon_8"]?.stages["2,4"])
		XCTAssertEqual(swamp.bgTiles?["5,3"], rules.stones.mud)
		XCTAssertNotEqual(s.bgTiles?["4,1"], rules.stones.mud)
		XCTAssertEqual(swamp.lockStonesAt, ["7,6", "8,6"])
	}

	func test_実データ_第1ダンジョンの石とボタン() throws {
		func load<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
			let url = try XCTUnwrap(Bundle(for: GameScene.self).url(forResource: name, withExtension: "json"))
			return try JSONDecoder().decode(type, from: Data(contentsOf: url))
		}
		let map = try load(MapFile.self, "map"), rules = try load(WalkRules.self, "rules")
		let s = try XCTUnwrap(map.layers["dungeon_1"]?.stages["2,1"])
		var w = Walker(stage: s, rules: rules, row: 2, col: 5), log = StoneLog()
		XCTAssertFalse(w.step(.down), "押さなければ壁")
		XCTAssertEqual(log.push(&w, .down, in: "d", rules), .pushed(.init(stone: "3,5", to: "4,5", cells: 1)))
		XCTAssertTrue(log.isLocked("d"))
		XCTAssertEqual(SwitchLog().openGates(in: "d", s, rules.switches, pressed: log.holding(in: "d", s, rules.switches)), ["3,9"])
	}
}
