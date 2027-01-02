// 段24の番人：ブーメラン（Boomerang.swift・EnemyField.touch・HeldTools.equipBoomerang・FloorItems.cargo・FloorDrops.pick）。
// Web 版 projectile.js boomerangStep・checkProjHit・collectAlongBoomerang、player.js equipBoomerangTier・collectFieldItem と同じか。
//   ① 木：3マスを越えてから折り返し、手元へ戻る。壁では手前で折り返す
//   ② 銀：速くても、通り道のセルを飛ばさない
//   ③ 戻り先は勇者の今の位置
//   ④ 行きは最初の1体で折り返し・帰りは通り道の全員・同じ敵に1度だけ・当たると気絶
//   ⑤ 気絶している間は動かず、構えた体当たりも捨てる。明けると動く
//   ⑥ 運べる物と運べない物・拾った物・隠れている物
//   ⑦ 段階：上だけに替わる・減らない・名前と色・前の版の記録も読める
//   ⑧ 落とし物をセルで取る

import XCTest
@testable import BladeOfLumia

final class BoomerangTests: XCTestCase {
	private let rules = WalkRules(footSolid: ["#"], closedAtStart: [], door: "D", water: "~", arrivalWall: [])
	private func stage(_ rows: [String]) -> MapFile.Stage {
		MapFile.Stage(rows: rows.count, cols: rows[0].count, tiles: rows.map { $0.map(String.init) }, bgTiles: [:])
	}
	private func load<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
		let url = try XCTUnwrap(Bundle(for: GameScene.self).url(forResource: name, withExtension: "json"))
		return try JSONDecoder().decode(type, from: Data(contentsOf: url))
	}
	private func tier(_ i: Int) throws -> BoomerangTier { try load(CombatRules.self, "combat").boomerang.tiers[i] }

	/// 右へ投げて戻るまで。xs＝刻みごとの位置・cells＝通ったセルの列
	private func fly(_ row: String, from col: Int, _ tier: BoomerangTier, heroMoves: Int? = nil) -> (xs: [Double], cells: [Int]) {
		var w = Walker(stage: stage([row]), rules: rules, x2: col * 2, y2: 0, dir: .right)
		var b = Boomerang(from: w, tier: tier), xs: [Double] = [], cells: [Int] = []
		if let heroMoves { w.x2 = heroMoves * 2 }
		for _ in 0..<60 {
			if b.tick(hero: w, blockedBy: ["#"], touch: { _, _ in [] }, collect: { cells.append($0.cell.c); return [] }) { return (xs, cells) }
			xs.append(b.x)
		}
		XCTFail("戻らない")
		return (xs, cells)
	}

	func test_木は届く距離を越えて折り返す() throws {
		// 1刻みに1マス。刻みの始めに3マス以上離れていたら折り返す
		XCTAssertEqual(fly("..........", from: 0, try tier(0)).xs, [1.5, 2.5, 3.5, 4.5, 3.5, 2.5, 1.5, 0.5])
		XCTAssertEqual(fly("...#......", from: 0, try tier(0)).cells.max(), 3, "壁のセルで折り返す")
		XCTAssertEqual(fly("...", from: 0, try tier(0)).cells.max(), 3, "盤の外")
	}

	func test_銀は通り道のセルを飛ばさない() throws {
		let cells = fly("..............", from: 0, try tier(1)).cells
		XCTAssertEqual(Set(cells), Set(1...cells.max()!))
		XCTAssertGreaterThan(cells.max()!, 6)
	}

	func test_勇者の今の位置へ戻る() throws {
		let b = fly("..............", from: 4, try tier(0), heroMoves: 0)
		XCTAssertLessThan(try XCTUnwrap(b.xs.last), 1.6)
	}

	func test_敵に当たる() throws {
		let combat = try load(CombatRules.self, "combat"), s = stage([".E.EE....."])
		var f = EnemyField(stage: s, rules: combat)
		var w = Walker(stage: s, rules: rules, x2: 4, y2: 0, dir: .right)
		var b = Boomerang(from: w, tier: BoomerangTier(name: "", atk: 1, speed: 2, range: 3, pal: ""))
		var log: [[String]] = []
		w.x2 = 0
		for _ in 0..<20 where !b.tick(hero: w, blockedBy: ["#"], touch: { b, first in
			let hits = f.touch(b, first: first, now: 0, stunMs: 1500).map(\.id)
			if !hits.isEmpty { log.append(hits) }
			return hits
		}, collect: { _ in [] }) {}
		XCTAssertEqual(log.first, ["0,3"], "行きは1体だけ")
		XCTAssertEqual(log.flatMap { $0 }.sorted(), ["0,1", "0,3", "0,4"], "どの敵にも1度だけ")
		XCTAssertEqual(f.enemies.map(\.stunUntil), [1500, 1500, 1500])
		XCTAssertEqual(f.enemies.map(\.noticed), [true, true, true])
		XCTAssertEqual(f.touch(b, first: false, now: 0, stunMs: 1500), [], "もう当たった敵")
	}

	func test_気絶している間は動かない() throws {
		let combat = try load(CombatRules.self, "combat"), s = stage([".....", "..E..", "....."])
		var f = EnemyField(stage: s, rules: combat)
		let near = Walker(stage: s, rules: rules, x2: 2, y2: 2, dir: .right)
		var now = 100_000
		func ticks(_ n: Int) -> [EnemyField.Event] { (0..<n).flatMap { _ in now += 120; return f.tick(now: now, hero: near) } }
		// 構えるまで進めてから当てる
		for _ in 0..<60 where f.enemies[0].slamAt == nil { _ = ticks(1) }
		XCTAssertNotNil(f.enemies[0].slamAt)
		_ = f.touch(Boomerang(from: near, tier: BoomerangTier(name: "", atk: 1, speed: 2, range: 3, pal: "")), first: true, now: now, stunMs: 1500)
		let at = f.enemies[0].pos
		XCTAssertEqual(ticks(12), [.windupEnded("1,2")], "構えを捨て、動かず、当たらない")
		XCTAssertNil(f.enemies[0].slamAt)
		XCTAssertEqual(f.enemies[0].pos, at)
		XCTAssertFalse(ticks(40).isEmpty, "明けると動く")
	}

	func test_運べる物() throws {
		let real = try load(WalkRules.self, "rules")
		let rupee = try XCTUnwrap(real.rupeeItems.first), potion = try XCTUnwrap(real.potionItems.first)
		let s = stage([real.keyItem + rupee.key + potion.key + real.swordItem + real.bombItem + real.mapItem + real.compassItem + "."])
		func at(_ c: Int, picked: Set<String> = [], hidden: Set<String> = []) -> Boomerang.Cargo? { FloorItems.cargo(r: 0, c: c, in: s, rules: real, picked: picked, hidden: hidden) }
		XCTAssertEqual(at(0), .key(cell: "0,0"))
		XCTAssertEqual(at(1), .rupee(cell: "0,1", value: rupee.value))
		XCTAssertEqual(at(2), .potion(cell: "0,2", id: potion.value))
		for c in 3...8 { XCTAssertNil(at(c), "\(c)") }
		XCTAssertNil(at(0, picked: ["0,0"]))
		XCTAssertNil(at(0, hidden: ["0,0"]), "まだ現れていない鍵")
		var b = Boomerang(from: Walker(stage: s, rules: rules, row: 0, col: 0), tier: try tier(0))
		_ = b.tick(hero: Walker(stage: s, rules: rules, row: 0, col: 0), blockedBy: [], touch: { _, _ in [] }, collect: { _ in [.key(cell: "0,1"), .drop(.heart)] })
		XCTAssertEqual(b.cargoCells, ["0,1"])
		XCTAssertEqual(b.cargo.prefix(2), [.key(cell: "0,1"), .drop(.heart)])
	}

	func test_段階() throws {
		let combat = try load(CombatRules.self, "combat")
		var h = HeldTools(), hp = HeroHealth(maxHp: 6)
		XCTAssertTrue(h.equipBoomerang(1))
		XCTAssertFalse(h.equipBoomerang(0))
		XCTAssertFalse(h.equipBoomerang(1))
		XCTAssertEqual([h.look("boomerang", combat)?.name, h.look("boomerang", combat)?.pal], ["銀のブーメラン", "boomerangSilver"])
		XCTAssertTrue(h.equipBoomerang(2))
		XCTAssertEqual(h.ids, ["boomerang"])
		for _ in 0..<3 { XCTAssertEqual(h.use(combat.tools, on: &hp), .thrown) }
		XCTAssertTrue(h.owns("boomerang"))
		XCTAssertEqual(try JSONDecoder().decode(HeldTools.self, from: JSONEncoder().encode(h)), h)
		let old = try JSONDecoder().decode(HeldTools.self, from: Data(#"{"ids":["bomb"],"counts":{"bomb":2},"active":"bomb"}"#.utf8))
		XCTAssertEqual(old.boomerang, -1)
	}

	func test_落とし物をセルで取る() throws {
		let rule = try load(CombatRules.self, "combat").drops
		var d = FloorDrops()
		d.spawn(.rupee, r: 2, c: 3, now: 0, rules: rule)
		XCTAssertNil(d.pick(r: 3, c: 2))
		XCTAssertNil(d.pick(r: 2, c: 2), "隣の列")
		XCTAssertNil(d.pick(r: 3, c: 3), "隣の行")
		XCTAssertEqual(d.pick(r: 2, c: 3)?.kind, .rupee)
		XCTAssertNil(d.pick(r: 2, c: 3))
	}
}
