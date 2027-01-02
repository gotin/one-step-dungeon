// 段10の番人：落とし物の決まり（DropRules・FloorDrops）。Web 版 game/combat.js killEnemy・cutBush／game/game.js spawnFloorDrop と同じか。
//   ① 敵：確率の境目（当たり・外れ）と、ハート／ルピーの分かれ目
//   ② 茂み：ハート・ルピー・何も無しの境目
//   ③ 寿命：手前では残り、ちょうどで消える
//   ④ 同じマスに落ちたら隣へずらす・全部ふさがっていれば元のマス
//   ⑤ 踏んだセルの1つだけを拾う（半マスの丸めも）・離れていれば拾わない
//   ⑥ ハートの回復は満タンまで／床のルピーは額面どおり・拾った物は出ない

import XCTest
@testable import BladeOfLumia

final class DropsTests: XCTestCase {
	private var drops: DropRules!
	private let walk = WalkRules(footSolid: ["M"], closedAtStart: [], door: "D", water: "~", arrivalWall: [], rupeeItems: ["r": 1, "R": 5])

	override func setUpWithError() throws {
		let url = try XCTUnwrap(Bundle(for: GameScene.self).url(forResource: "combat", withExtension: "json"))
		drops = try JSONDecoder().decode(CombatRules.self, from: Data(contentsOf: url)).drops
	}

	private func rolls(_ v: Double...) -> () -> Double {
		var i = 0
		return { defer { i += 1 }; return v[min(i, v.count - 1)] }
	}

	private func hero(_ rows: [String], x2: Int, y2: Int) -> Walker {
		let s = MapFile.Stage(rows: rows.count, cols: rows[0].count, tiles: rows.map { $0.map(String.init) }, bgTiles: nil)
		return Walker(stage: s, rules: walk, x2: x2, y2: y2, dir: .down)
	}

	func test_敵の落とし物の確率の境目() {
		XCTAssertNil(drops.fromEnemy(rolls(drops.enemyRate)), "ちょうどは外れ")
		let split = drops.enemyWeights.heart / (drops.enemyWeights.heart + drops.enemyWeights.rupee)
		XCTAssertEqual(drops.fromEnemy(rolls(drops.enemyRate - 0.001, split - 0.001)), .heart)
		XCTAssertEqual(drops.fromEnemy(rolls(0, split + 0.001)), .rupee)
	}

	func test_茂みから出る確率の境目() {
		let h = drops.bushRates.heart, all = h + drops.bushRates.rupee
		XCTAssertEqual(drops.fromBush(rolls(h - 0.001)), .heart)
		XCTAssertEqual(drops.fromBush(rolls(h)), .rupee)
		XCTAssertEqual(drops.fromBush(rolls(all - 0.001)), .rupee)
		XCTAssertNil(drops.fromBush(rolls(all)))
	}

	func test_時間がたつと消える() {
		var f = FloorDrops()
		f.spawn(.heart, r: 1, c: 1, now: 1000, rules: drops)
		XCTAssertEqual(f.expire(now: 1000 + drops.lifeMs - 1), [])
		XCTAssertEqual(f.expire(now: 1000 + drops.lifeMs).count, 1)
		XCTAssertTrue(f.items.isEmpty)
	}

	func test_同じマスに落ちたら隣へずらす() {
		var f = FloorDrops()
		let cells = (0..<10).map { _ in f.spawn(.rupee, r: 5, c: 5, now: 0, rules: drops) }.map { [$0.r, $0.c] }
		XCTAssertEqual(Array(cells.prefix(3)), [[5, 5], [5, 6], [6, 5]])
		XCTAssertEqual(Set(cells.prefix(9)).count, 9)
		XCTAssertEqual(cells[9], [5, 5], "9 マス全部ふさがっていたら元のマス")
	}

	func test_踏んだ1つだけを拾う() {
		var f = FloorDrops()
		f.spawn(.heart, r: 1, c: 1, now: 0, rules: drops)
		f.spawn(.rupee, r: 1, c: 1, now: 0, rules: drops)   // (1,2) へずれる
		let rows = ["....", "....", "...."]
		XCTAssertNil(f.pick(under: hero(rows, x2: 0, y2: 2)), "隣のセル")
		XCTAssertNil(f.pick(under: hero(rows, x2: 2, y2: 3)), "下から半マスではまだ下のセル")
		XCTAssertEqual(f.pick(under: hero(rows, x2: 1, y2: 2))?.kind, .heart, "左から半マスで届く")
		XCTAssertEqual(f.items.map(\.kind), [.rupee])
	}

	func test_回復は満タンまで_床のルピー() {
		var h = HeroHealth(maxHp: 6)
		XCTAssertFalse(h.heal(1), "満タン")
		XCTAssertTrue(h.takeDamage(1, now: 0, invincibleMs: 0))
		XCTAssertTrue(h.heal(3))
		XCTAssertEqual(h.hp, 6)

		let rows = ["rR."]
		XCTAssertEqual(FloorItems.rupee(under: hero(rows, x2: 0, y2: 0), rules: walk, picked: [])?.value, 1)
		XCTAssertEqual(FloorItems.rupee(under: hero(rows, x2: 2, y2: 0), rules: walk, picked: [])?.value, 5)
		XCTAssertNil(FloorItems.rupee(under: hero(rows, x2: 2, y2: 0), rules: walk, picked: ["0,1"]), "もう拾った")
		XCTAssertNil(FloorItems.rupee(under: hero(rows, x2: 4, y2: 0), rules: walk, picked: []), "ルピーでない")
	}
}
