// 段16の番人：宝箱・全滅で現れる物・防具と盾（Chests.swift）。Web 版 openChest・grantReward・killAll・盾と同じか。
//   ① 宝箱のセルに乗ると見つかる・開けた宝箱は見つからない
//   ② 実データ：第1ダンジョン 3,3 はコウモリを全滅させた瞬間にだけ宝箱が現れる・現れた物は二度出ない
//   ③ 現れた入口には入れる（隠れたままなら入れない）
//   ④ 防具・盾は上の段階だけ持ち替える。守りはダメージから引く（最低 1）
//   ⑤ 盾は正面から来る槍だけ防ぐ・構えている間と盾なしは防がない
//   ⑥ ハートの器で最大が増えて満タン・かけらは決まった数で器になる
//   ⑦ 実データ：中身の段階が表の中にある・盾の段階0は渡せて、打ち返す盾は渡さない
//   ⑧ 疾風の靴を持つまで走れず、走るボタンも出ない・実データ：靴の宝箱は開き、笛を移すまで隠れたまま

import XCTest
@testable import BladeOfLumia

final class ChestTests: XCTestCase {
	private let rules = WalkRules(footSolid: [], closedAtStart: [], door: "D", water: "~", arrivalWall: [])

	private func load<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
		let url = try XCTUnwrap(Bundle(for: GameScene.self).url(forResource: name, withExtension: "json"))
		return try JSONDecoder().decode(type, from: Data(contentsOf: url))
	}

	private func at(_ x2: Int, _ y2: Int, _ dir: Dir = .right) -> Walker {
		let s = MapFile.Stage(rows: 9, cols: 9, tiles: Array(repeating: Array(repeating: ".", count: 9), count: 9), bgTiles: nil)
		return Walker(stage: s, rules: rules, x2: x2, y2: y2, dir: dir)
	}

	func test_乗ると見つかり_開けたら見つからない() {
		let chest = ChestsFile.Chest(kind: .rupee, name: "", value: 5, sprite: "rupee", palette: "rupee", ready: true)
		let f = ChestsFile(stages: ["f/0,0": ["2,3": chest]], killAll: [:])
		XCTAssertEqual(f.chest(under: at(6, 4), in: "f/0,0", opened: [])?.key, "2,3")
		XCTAssertNil(f.chest(under: at(4, 6), in: "f/0,0", opened: []), "行と列の取り違え")
		XCTAssertNil(f.chest(under: at(6, 4), in: "f/0,0", opened: ["2,3"]))
		XCTAssertNil(f.chest(under: at(6, 4), in: "f/1,0", opened: []))
	}

	func test_実データ_コウモリを全滅させると宝箱が現れる() throws {
		let map = try load(MapFile.self, "map"), combat = try load(CombatRules.self, "combat")
		let chests = try load(ChestsFile.self, "chests"), enters = try load(EntersFile.self, "enters")
		let id = "dungeon_1/3,3"
		let room = try XCTUnwrap(map.layers["dungeon_1"]?.stages["3,3"])
		let count = EnemyField(stage: room, rules: combat).enemies.count
		XCTAssertEqual(count, 6)
		XCTAssertTrue(enters.hiddenCells(in: id).contains("4,8"))
		for left in 1...count { XCTAssertEqual(chests.appearing(in: id, enemiesLeft: left, appeared: []), []) }
		XCTAssertEqual(chests.appearing(in: id, enemiesLeft: 0, appeared: []), ["4,8"])
		XCTAssertEqual(chests.appearing(in: id, enemiesLeft: 0, appeared: ["4,8"]), [])
		XCTAssertEqual(chests.stages[id]?["4,8"]?.kind, .heart)
		// 移していない敵が居る部屋（中ボスの布の服）は、戦わずに現れてはいけない
		XCTAssertNil(chests.killAll["dungeon_1/3,0"])
	}

	func test_現れた入口には入れる() {
		let d = EntersFile.Dest(layer: "cave", stage: "0,0", row: 1, col: 1)
		let f = EntersFile(cooldownMs: 1500, stages: ["f/0,0": ["2,2": d]], hidden: ["f/0,0": ["2,2"]])
		XCTAssertNil(f.destination(under: at(4, 4), in: "f/0,0", now: 0, closedUntil: 0))
		XCTAssertEqual(f.destination(under: at(4, 4), in: "f/0,0", now: 0, closedUntil: 0, appeared: ["2,2"]), d)
	}

	func test_防具と盾は上の段階だけ_守りは引く() throws {
		let combat = try load(CombatRules.self, "combat")
		var g = HeldGear()
		XCTAssertEqual(g.defense(combat), 0)
		XCTAssertTrue(g.equipArmor(1))
		XCTAssertFalse(g.equipArmor(1))
		XCTAssertFalse(g.equipArmor(0))
		XCTAssertEqual(g.defense(combat), 2)
		XCTAssertTrue(g.equipShield(0))
		XCTAssertFalse(g.equipShield(0))
		var h = HeroHealth(maxHp: 6)
		XCTAssertTrue(h.takeDamage(3, def: 2, now: 0, invincibleMs: 0))
		XCTAssertEqual(h.hp, 5)
		XCTAssertTrue(h.takeDamage(1, def: 2, now: 0, invincibleMs: 0))
		XCTAssertEqual(h.hp, 4, "最低 1 は減る")
	}

	func test_靴を持つまで走れない_ボタンも出ない() throws {
		var g = HeldGear()
		XCTAssertFalse(g.dashes(pressed: true))
		XCTAssertEqual(g.buttons, [.sword])
		g.hasBoots = true
		XCTAssertTrue(g.dashes(pressed: true))
		XCTAssertFalse(g.dashes(pressed: false))
		XCTAssertEqual(g.buttons, [.sword, .dash])

		let chests = try load(ChestsFile.self, "chests"), enters = try load(EntersFile.self, "enters")
		let boots = chests.stages.flatMap { id, cells in cells.filter { $0.value.kind == .boots }.map { (id, $0.key, $0.value.ready) } }
		XCTAssertEqual(boots.count, 1)
		XCTAssertEqual(boots.first?.0, "field/15,19")
		XCTAssertEqual(boots.first?.2, true)
		XCTAssertTrue(enters.hiddenCells(in: "field/15,19").contains("6,7"))
	}

	func test_盾は正面の槍だけ防ぐ() {
		var g = HeldGear()
		XCTAssertNil(g.guarding(.left, posing: false), "盾が無い")
		_ = g.equipShield(0)
		XCTAssertNil(g.guarding(.left, posing: true), "剣を構えている間")
		// 勇者 (4,4) へ、それぞれの向きに飛ぶ槍。防げるのは向かい合ったときだけ
		for flying in Dir.allCases {
			let d = flying.delta
			for facing in Dir.allCases {
				var shots = EnemyShots()
				shots.fire(from: HalfPos(x2: 8 - d.dx * 2, y2: 8 - d.dy * 2), dx: d.dx, dy: d.dy, speed: 1, atk: 3)
				let events = shots.tick(hero: at(8, 8, facing), blockedBy: [], shield: g.guarding(facing, posing: false))
				let opposite = facing.delta.dx == -d.dx && facing.delta.dy == -d.dy
				XCTAssertEqual(events.first, opposite ? .blocked : .hitHero(atk: 3), "\(flying) へ飛ぶ槍・\(facing) 向き")
				XCTAssertEqual(events.count, 2)
				XCTAssertTrue(shots.items.isEmpty)
			}
		}
	}

	func test_ハートの器とかけら() {
		var h = HeroHealth(maxHp: 6)
		_ = h.takeDamage(4, now: 0, invincibleMs: 0)
		h.addHeart(hpPerHeart: 2)
		XCTAssertEqual([h.maxHp, h.hp], [8, 8])
		XCTAssertEqual(h.hearts(hpPerHeart: 2).count, 4)
		var p = HeartPieces()
		XCTAssertEqual((0..<8).map { _ in p.add(perHeart: 4) }, [false, false, false, true, false, false, false, true])
	}

	func test_実データ_渡せる中身() throws {
		let chests = try load(ChestsFile.self, "chests"), combat = try load(CombatRules.self, "combat")
		for (id, cells) in chests.stages {
			for (key, c) in cells {
				if c.kind == .armor { XCTAssertTrue(combat.armors.indices.contains(c.value), "\(id) \(key)") }
				if c.kind == .shield { XCTAssertEqual(c.value, 0, "\(id) \(key)") }
				XCTAssertEqual(c.ready, c.kind != .other, "\(id) \(key)")
				if !c.ready { XCTAssertFalse(c.name.isEmpty, "\(id) \(key)") }
			}
		}
		XCTAssertEqual(chests.stages["dungeon_1/1,1"]?["3,5"]?.kind, .shield)
		XCTAssertEqual(chests.stages["field/15,19"]?["6,7"]?.ready, true, "疾風の靴の宝箱は開く")
	}
}
