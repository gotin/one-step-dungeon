// 段23の番人：爆弾・壊せる壁・いがぐり（Bombs.swift・Stones.roll・HeldTools・DropRules・EnemyField.blast・SaveData）。
// Web 版 projectile.js placeBomb・explodeAt・rollBurrsFromBlast、player.js giveSubItem・grantReward、combat.js の落とし物の重みと同じか。
//   ① 足元に置く・時間が来た物だけ爆発する
//   ② 届くのは上下左右2マス・斜め1マスの 13 セル・盤の外は除く
//   ③ 壊れるのは、まだ壊れていない壊せる壁だけ。壊れた跡は歩ける・槍も通る。下が水なら水のまま
//   ④ 敵は1体に1度・届かない敵は傷まない・何体でも倒せる
//   ⑤ 爆弾は使い切っても持ったまま・袋で持てる数が増える・宝箱の数・袋の欄の無い記録も読める
//   ⑥ 落とし物：持っていなければ出ない・少ないほど出やすい・満タンなら出ない
//   ⑦ いがぐりは手でも敵でも押せない
//   ⑧ いがぐりは爆心から遠ざかって、止まるまで転がる。斜め・遠い物は動かない・外周と物の手前で止まる・遠い方から
//   ⑨ いがぐりがボタンに載ると固まる・固まった後は転がらない・出ると戻る
//   ⑩ 壁が壊れると現れる物・床の爆弾・出ると戻る部屋
//   ⑪ 壊れた壁の上から続きを始められる
//   ⑫ 実データ：第6ダンジョン 1,2 の壁2枚が1つの爆弾で壊れて通れる・4,2 のいがぐりが転がる
//   ⑬ 絵：壊れた壁は絵が消えて床の色になる

import SpriteKit
import XCTest
@testable import BladeOfLumia

final class BombTests: XCTestCase {
	private let rules = WalkRules(footSolid: ["#", "l"], closedAtStart: ["T", "!", "*", "¤"], door: "D", water: "~", arrivalWall: [])

	private func stage(_ rows: [String], bg: [String: String] = [:]) -> MapFile.Stage {
		MapFile.Stage(rows: rows.count, cols: rows[0].count, tiles: rows.map { $0.map(String.init) }, bgTiles: bg)
	}
	private func at(_ s: MapFile.Stage, _ r: Int, _ c: Int) -> Walker { Walker(stage: s, rules: rules, row: r, col: c) }
	private func load<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
		let url = try XCTUnwrap(Bundle(for: GameScene.self).url(forResource: name, withExtension: "json"))
		return try JSONDecoder().decode(type, from: Data(contentsOf: url))
	}
	private func keys(_ cells: [(r: Int, c: Int, distance: Double)]) -> Set<String> { Set(cells.map { "\($0.r),\($0.c)" }) }

	func test_足元に置き_時間が来ると爆発する() {
		let rule = BombRules(fuseMs: 2000, radius: 2, damage: 20)
		var b = Bombs()
		let first = b.place(under: Walker(stage: stage(["...", "..."]), rules: rules, x2: 1, y2: 2, dir: .up), now: 100, rules: rule)
		XCTAssertEqual([first.r, first.c, first.until], [1, 1, 2100])
		let second = b.place(under: at(stage(["..."]), 0, 0), now: 500, rules: rule)
		XCTAssertEqual(b.due(now: 2099), [])
		XCTAssertEqual(b.due(now: 2100), [first])
		XCTAssertEqual(b.items, [second])
		b.clear()
		XCTAssertEqual(b.due(now: 9999), [])
	}

	func test_爆風の届くセル() {
		let s = stage(Array(repeating: ".......", count: 7))
		XCTAssertEqual(keys(Blast.cells(r: 3, c: 3, radius: 2, in: s)),
					   ["1,3", "2,2", "2,3", "2,4", "3,1", "3,2", "3,3", "3,4", "3,5", "4,2", "4,3", "4,4", "5,3"])
		XCTAssertEqual(keys(Blast.cells(r: 0, c: 0, radius: 2, in: s)), ["0,0", "0,1", "0,2", "1,0", "1,1", "2,0"])
	}

	func test_壁が壊れて通れる() {
		let s = stage([".!!#!"], bg: ["0,2": "~"])
		XCTAssertEqual(Blast.breaks(Blast.cells(r: 0, c: 0, radius: 2, in: s), in: s, broken: [], rules: rules), ["0,1", "0,2"])
		XCTAssertEqual(Blast.breaks(Blast.cells(r: 0, c: 0, radius: 2, in: s), in: s, broken: ["0,1"], rules: rules), ["0,2"])
		var w = at(s, 0, 0)
		XCTAssertFalse(w.cellWalkable(0, 1))
		w.cleared = ["0,1", "0,2"]
		XCTAssertTrue(w.cellWalkable(0, 1))
		XCTAssertFalse(w.cellWalkable(0, 2), "壁の下が水")
		// 槍：壊す前は壁で消え、壊した跡は通る
		for (cleared, hits) in [(Set<String>(), false), (["0,1", "0,2"], true)] {
			var hero = at(stage([".!.."]), 0, 3), shots = EnemyShots(), hit = false
			hero.cleared = cleared
			shots.fire(from: HalfPos(x2: -2, y2: 0), dx: 1, dy: 0, speed: 1, atk: 1)
			shots.clear()
			shots.fire(from: HalfPos(x2: 0, y2: 0), dx: 1, dy: 0, speed: 1, atk: 1)
			for _ in 0..<8 { if shots.tick(hero: hero, blockedBy: ["#", "!"]).contains(.hitHero(atk: 1)) { hit = true } }
			XCTAssertEqual(hit, hits)
		}
	}

	func test_爆風は敵に1度ずつ当たる() throws {
		let combat = try load(CombatRules.self, "combat")
		var f = EnemyField(stage: stage(["EE...", "....E"]), rules: combat)
		let hits = f.blast(["0,0", "0,1", "1,0"], atk: 1, now: 0)
		XCTAssertEqual(Set(hits.map(\.id)), ["0,0", "0,1"])
		XCTAssertEqual(hits.map(\.damage), [1, 1])
		XCTAssertEqual(f.enemies.map(\.noticed), [true, true, false])
		XCTAssertEqual(f.blast(["0,0", "0,1"], atk: combat.bomb.damage, now: 0).filter(\.killed).count, 2)
		XCTAssertEqual(f.enemies.map(\.id), ["1,4"])
	}

	func test_爆弾の数と袋() throws {
		let t = try load(CombatRules.self, "combat").tools
		var h = HeldTools(), hp = HeroHealth(maxHp: 6)
		XCTAssertFalse(h.owns("bomb"))
		XCTAssertTrue(h.addFromChest("bomb", t, count: 1))
		XCTAssertEqual(h.counts["bomb"], 3, "始めは1組")
		for left in [2, 1, 0] {
			XCTAssertEqual(h.use(t, on: &hp), .placed)
			XCTAssertEqual(h.counts["bomb"], left)
		}
		XCTAssertEqual(h.use(t, on: &hp), .empty)
		XCTAssertEqual([h.active, h.ids.first], ["bomb", "bomb"])
		XCTAssertTrue(h.owns("bomb"), "使い切っても持ったまま")
		XCTAssertTrue(h.addFromChest("bomb", t, count: 1))
		XCTAssertEqual(h.counts["bomb"], 1, "2回目からは書いてある数")
		XCTAssertTrue(h.add("bomb", t, count: 99))
		XCTAssertEqual(h.counts["bomb"], 8)
		XCTAssertFalse(h.add("bomb", t, count: 1))
		h.widen("bomb", by: 8)
		XCTAssertEqual(h.limit("bomb", t), 16)
		XCTAssertTrue(h.add("bomb", t, count: 3))
		XCTAssertEqual(h.counts["bomb"], 11)
		XCTAssertEqual(try JSONDecoder().decode(HeldTools.self, from: JSONEncoder().encode(h)), h)
		var five = HeldTools()
		_ = five.addFromChest("bomb", t, count: 5)
		XCTAssertEqual(five.counts["bomb"], 5)
		let old = try JSONDecoder().decode(HeldTools.self, from: Data(#"{"ids":["bomb"],"counts":{"bomb":2},"active":"bomb"}"#.utf8))
		XCTAssertEqual(old.limit("bomb", t), 8)
	}

	func test_爆弾の落とし物() throws {
		let d = try load(CombatRules.self, "combat").drops
		XCTAssertEqual(d.bombWeight(held: nil, limit: 8), 0)
		XCTAssertEqual([0, 3, 4, 7, 8].map { d.bombWeight(held: $0, limit: 8) }, [4, 4, 2, 2, 0])
		func roll(_ weight: Double, _ v: Double) -> DropKind? {
			var first = true
			return d.fromEnemy(bombWeight: weight) { defer { first = false }; return first ? 0 : v }
		}
		// 爆弾 4・ハート 2・ルピー 2
		XCTAssertEqual([0, 0.49, 0.51, 0.74, 0.76].map { roll(4, $0) }, [.bomb, .bomb, .heart, .heart, .rupee])
		XCTAssertEqual(roll(0, 0), .heart)
	}

	func test_いがぐりは押せない() {
		let s = stage([".¤..", "...."])
		var log = StoneLog(), w = at(s, 0, 0)
		XCTAssertEqual(log.push(&w, .right, in: "a", rules), .prickly)
		XCTAssertEqual([w.x2, w.dir == .right ? 1 : 0], [0, 1])
		XCTAssertNil(log.enemyPush(from: HalfPos(x2: 0, y2: 0), .right, others: [], hero: &w, in: "a", rules))
		XCTAssertEqual(log, StoneLog())
	}

	/// 爆心 (r, c) で転がした結果
	private func roll(_ rows: [String], _ r: Int, _ c: Int, hero: (Int, Int), enemies: [HalfPos] = [], bg: [String: String] = [:]) -> [String: String] {
		var log = StoneLog(), w = at(stage(rows, bg: bg), hero.0, hero.1)
		let out = log.roll(r: r, c: c, radius: 2, enemies: enemies, hero: &w, in: "a", rules)
		XCTAssertEqual(w.stones, Set(out.map(\.to)))
		for p in out { XCTAssertTrue(w.cleared.contains(p.stone)) }
		return log.positions(in: "a")
	}

	func test_いがぐりが転がる() {
		let wall = "#########", far = (1, 1)
		func row(_ s: String, _ c: Int) -> [String: String] { roll([wall, s, wall], 1, c, hero: far) }
		XCTAssertEqual(row("#..¤....#", 2), ["1,3": "1,7"], "壁まで")
		XCTAssertEqual(row("...¤.....", 2), ["1,3": "1,7"], "外周の口には入らない")
		XCTAssertEqual(row("#...¤...#", 2), ["1,4": "1,7"], "2マス先まで届く")
		XCTAssertEqual(row("#....¤..#", 2), [:], "3マス先は届かない")
		for stop in ["#", "*", "B", "[", "]", "l", "T", "!", "~"] { XCTAssertEqual(row("#..¤..\(stop).#", 2), ["1,3": "1,5"], stop) }
		XCTAssertEqual(row("#..¤#...#", 2), [:], "すぐ先が壁")
		XCTAssertEqual(row("#..¤¤...#", 2), ["1,4": "1,7", "1,3": "1,6"], "遠い方から")
		XCTAssertEqual(roll([wall, "#..¤....#", wall], 1, 4, hero: (1, 6)), ["1,3": "1,1"], "反対側へ")
		XCTAssertEqual(roll([wall, "#..¤....#", wall], 1, 2, hero: (1, 6)), ["1,3": "1,5"], "勇者の手前")
		XCTAssertEqual(roll([wall, "#..¤....#", wall], 1, 2, hero: far, enemies: [HalfPos(x2: 12, y2: 2)]), ["1,3": "1,5"], "敵の手前")
		XCTAssertEqual(roll([wall, "#.......#", "#..¤....#", "#.......#", wall], 1, 2, hero: far), [:], "斜めは動かない")
		XCTAssertEqual(roll([wall, "#.......#", "#..¤....#", "#.......#", "#.......#", wall], 1, 3, hero: far), ["2,3": "4,3"], "縦")
		XCTAssertEqual(roll([wall, "#..¤....#", wall], 1, 2, hero: far, bg: ["1,6": "~"]), ["1,3": "1,5"], "下地の水の手前")
	}

	func test_ボタンに載ると固まる_載らなければ戻る() {
		let s = stage(["######", "#.¤.S#", "######"])
		var log = StoneLog(), w = at(s, 1, 1)
		XCTAssertEqual(log.roll(r: 1, c: 1, radius: 2, enemies: [], hero: &w, in: "a", rules), [.init(stone: "1,2", to: "1,4", cells: 2)])
		XCTAssertTrue(log.isLocked("a"))
		XCTAssertEqual(log.holding(in: "a", s, rules.switches), ["1,4"])
		log.left("a", s)
		XCTAssertEqual(log.roll(r: 1, c: 5, radius: 2, enemies: [], hero: &w, in: "a", rules), [], "固まった後")
		XCTAssertEqual(log.positions(in: "a"), ["1,2": "1,4"])
		let open = stage(["######", "#.¤..#", "#...S#", "######"])
		var free = StoneLog(), v = at(open, 1, 1)
		_ = free.roll(r: 1, c: 1, radius: 2, enemies: [], hero: &v, in: "a", rules)
		// 動いた後も、同じ名前で転がせる
		XCTAssertEqual(free.roll(r: 1, c: 5, radius: 2, enemies: [], hero: &v, in: "a", rules), [.init(stone: "1,2", to: "1,2", cells: 2)])
		free.left("a", open)
		XCTAssertEqual(free.positions(in: "a"), [:])
	}

	func test_現れる物と床の爆弾() throws {
		let chests = try load(ChestsFile.self, "chests")
		XCTAssertEqual(chests.appearing(in: "dungeon_6/3,2", broken: [], appeared: []), [])
		XCTAssertEqual(chests.appearing(in: "dungeon_6/3,2", broken: ["4,4"], appeared: []), ["1,10"])
		XCTAssertEqual(chests.appearing(in: "dungeon_6/3,2", broken: ["4,4"], appeared: ["1,10"]), [])
		let map = try load(MapFile.self, "map"), real = try load(WalkRules.self, "rules")
		let s = try XCTUnwrap(map.layers["dungeon_8"]?.stages["4,4"]), w = Walker(stage: s, rules: real, row: 6, col: 1)
		XCTAssertEqual(FloorItems.bomb(under: w, rules: real, picked: [])?.count, 5)
		XCTAssertNil(FloorItems.bomb(under: w, rules: real, picked: ["6,1"]))
		XCTAssertEqual(FloorItems.kept(["6,1", "1,1"], leaving: s, rules: real), ["1,1"])
		let tower = try XCTUnwrap(map.layers["dark_tower"]?.stages["2,0"])
		let key = try XCTUnwrap(SwitchLog.cells(of: real.bombItem, in: tower).first)
		XCTAssertEqual(FloorItems.kept([key], leaving: tower, rules: real), [key], "戻らない部屋")
	}

	func test_壊れた壁の上から続きを始める() {
		let map = MapFile(startPos: .init(layer: "f", stage: "0,0", row: 0, col: 0), layers: ["f": .init(stages: ["0,0": stage([".!."])])])
		var s = SaveData()
		s.place = .init(layer: "f", stage: "0,0", x2: 2, y2: 0, dir: .left)
		XCTAssertEqual(s.walker(in: map, rules: rules)?.walker.x2, 0)
		s.brokenWalls = ["f/0,0": ["0,1"]]
		XCTAssertEqual(s.walker(in: map, rules: rules)?.walker.x2, 2)
	}

	func test_実データ_第6ダンジョン() throws {
		let map = try load(MapFile.self, "map"), real = try load(WalkRules.self, "rules"), bomb = try load(CombatRules.self, "combat").bomb
		let d = try XCTUnwrap(map.layers["dungeon_6"])
		let s = try XCTUnwrap(d.stages["1,2"])
		XCTAssertEqual(Set(Blast.breaks(Blast.cells(r: 3, c: 5, radius: bomb.radius, in: s), in: s, broken: [], rules: real)), ["1,5"])
		XCTAssertEqual(Set(Blast.breaks(Blast.cells(r: 2, c: 5, radius: bomb.radius, in: s), in: s, broken: [], rules: real)), ["1,5", "1,6"])
		let b = try XCTUnwrap(d.stages["4,2"])
		var log = StoneLog(), w = Walker(stage: b, rules: real, row: 8, col: 5)
		XCTAssertEqual(SwitchLog.cells(of: real.stones.burr, in: b), ["4,5", "4,7"])
		let moved = log.roll(r: 3, c: 5, radius: bomb.radius, enemies: [], hero: &w, in: "x", real)
		XCTAssertEqual(moved.map(\.stone), b.bgTiles?["5,5"] == "~" ? [] : ["4,5"])
	}

	func test_壊れた壁の絵() throws {
		let cells = try load(CellsFile.self, "cells"), atlas = try SpriteAtlas(bundle: Bundle(for: GameScene.self))
		let b = BoardNode(stage: try XCTUnwrap(cells.stages["dungeon_6/1,2"]), looks: cells.looks, atlas: atlas, cell: 32)
		func base() -> SKColor? { b.children.compactMap { $0 as? SKSpriteNode }.first { $0.texture == nil && $0.position == b.center(r: 1, c: 5) }?.color }
		let before = base()
		XCTAssertNotNil(b.objNode(r: 1, c: 5))
		b.breakWall(r: 1, c: 5)
		XCTAssertNil(b.objNode(r: 1, c: 5))
		XCTAssertNotNil(before)
		XCTAssertNotEqual(base(), before)
		XCTAssertNotNil(b.objNode(r: 1, c: 6))
	}
}
