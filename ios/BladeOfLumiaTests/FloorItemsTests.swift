// 段9の番人：床の剣を拾う決まり（FloorItems・HeldSword）。Web 版 game/player.js handleTileEvent / equipSwordTier と同じか。
//   ① 実データ：開始の画面 field 7,14 の (1,6) の木の剣を、下の (2,6) から上へ歩いて拾う（半マスではまだ・1マスで拾う）
//   ② 上から近づくと半マス重なった時点で拾う（toTileIndex の丸め）
//   ③ 拾った剣はもう拾えない／指定の無い剣は木の剣（0）／剣でないセル・盤の外では拾わない
//   ④ 始めは剣なし・上の段階だけ持ち替える
//   ⑤ 実データ：木の剣1振りで巡回兵が倒れる（Web 版 enemies.js「木の剣1振りで倒せることを教える」）

import XCTest
@testable import BladeOfLumia

final class FloorItemsTests: XCTestCase {
	private let rules = WalkRules(footSolid: ["M", "t"], closedAtStart: [], door: "D", water: "~", arrivalWall: [])

	private func stage(_ rows: [String], items: [String: MapFile.FloorItem]? = nil) -> MapFile.Stage {
		var s = MapFile.Stage(rows: rows.count, cols: rows[0].count, tiles: rows.map { $0.map(String.init) }, bgTiles: nil)
		s.floorItems = items
		return s
	}

	private func load<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
		let url = try XCTUnwrap(Bundle(for: GameScene.self).url(forResource: name, withExtension: "json"))
		return try JSONDecoder().decode(type, from: Data(contentsOf: url))
	}

	func test_実データ_開始の画面の木の剣を下から拾う() throws {
		let map = try load(MapFile.self, "map"), rules = try load(WalkRules.self, "rules")
		let s = try XCTUnwrap(map.layers[map.startPos.layer]?.stages[map.startPos.stage])
		var w = Walker(stage: s, rules: rules, row: 2, col: 6)
		XCTAssertNil(FloorItems.sword(under: w, rules: rules, picked: []))
		XCTAssertTrue(w.step(.up))
		XCTAssertNil(FloorItems.sword(under: w, rules: rules, picked: []), "半マスではまだ下のセル")
		XCTAssertTrue(w.step(.up))
		let item = try XCTUnwrap(FloorItems.sword(under: w, rules: rules, picked: []))
		XCTAssertEqual([item.r, item.c, item.tier], [1, 6, 0])
	}

	func test_上から近づくと半マスで拾う() {
		var w = Walker(stage: stage([".", "1"]), rules: rules, row: 0, col: 0)
		XCTAssertTrue(w.step(.down))
		XCTAssertEqual(FloorItems.sword(under: w, rules: rules, picked: [])?.r, 1)
	}

	func test_拾った剣_段階の指定_剣でないセル() {
		let s = stage(["11."], items: ["0,1": .init(swordTier: 2)])
		let at = { (col: Int) in Walker(stage: s, rules: self.rules, row: 0, col: col) }
		XCTAssertEqual(FloorItems.sword(under: at(0), rules: rules, picked: [])?.tier, 0, "指定が無ければ木の剣")
		XCTAssertEqual(FloorItems.sword(under: at(1), rules: rules, picked: [])?.tier, 2)
		XCTAssertNil(FloorItems.sword(under: at(0), rules: rules, picked: ["0,0"]), "もう拾った")
		XCTAssertNil(FloorItems.sword(under: at(2), rules: rules, picked: []), "剣でない")
		XCTAssertNil(FloorItems.sword(under: at(3), rules: rules, picked: []), "盤の外")
	}

	func test_上の段階だけ持ち替える() {
		var h = HeldSword()
		XCTAssertFalse(h.isHeld, "始めは剣なし")
		XCTAssertTrue(h.equip(0))
		XCTAssertTrue(h.isHeld)
		XCTAssertFalse(h.equip(0), "同じ段階")
		XCTAssertTrue(h.equip(2))
		XCTAssertFalse(h.equip(1), "下の段階")
		XCTAssertEqual(h.tier, 2)
	}

	func test_実データ_木の剣1振りで巡回兵が倒れる() throws {
		let combat = try load(CombatRules.self, "combat")
		var s = stage(["...", ".E.", "..."])
		s.enemyHold = ["1,1": true]
		var field = EnemyField(stage: s, rules: combat, defeated: [])
		let w = Walker(stage: s, rules: rules, x2: 2, y2: 0, dir: .down)
		XCTAssertEqual(field.strike(by: w, atk: combat.swords[0].atk, reach: combat.swordReach, now: 0)?.killed, true)
	}
}
