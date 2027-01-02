// 段17の番人：道具と薬（HeldTools）。Web 版 giveSubItem・useSubItem と同じか。
//   ① 薬は1本まで・持てなければ増えない
//   ② 始めの道具が選ばれ、後から取っても変わらない・使い切ると残りへ移る
//   ③ 満タンなら減らない・小は決まった量だけ、大は満タンまで戻す
//   ④ 替える＝次へ回る。ボタンは、使う物・替える相手があるときだけ出る
//   ⑤ 床の薬を踏むと見つかり、拾った後は見つからない
//   ⑥ 実データ：薬の宝箱はどれも開く・中身の id が道具の表にある

import XCTest
@testable import BladeOfLumia

final class HeldToolsTests: XCTestCase {
	private let small = "healPotion", big = "bigHealPotion"

	private func load<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
		let url = try XCTUnwrap(Bundle(for: GameScene.self).url(forResource: name, withExtension: "json"))
		return try JSONDecoder().decode(type, from: Data(contentsOf: url))
	}
	private func tools() throws -> [String: ToolRules] { try load(CombatRules.self, "combat").tools }

	/// 最大 20・今の体力 hp
	private func health(_ hp: Int) -> HeroHealth {
		var h = HeroHealth(maxHp: 20)
		if hp < 20 { _ = h.takeDamage(20 - hp, now: 0, invincibleMs: 0) }
		return h
	}

	func test_薬は1本まで() throws {
		let t = try tools()
		var h = HeldTools()
		XCTAssertFalse(h.isFull(small, t))
		XCTAssertTrue(h.add(small, t))
		XCTAssertTrue(h.isFull(small, t))
		XCTAssertFalse(h.add(small, t))
		XCTAssertEqual(h.counts, [small: 1])
		XCTAssertTrue(h.add(big, t), "小と大は別に数える")
		XCTAssertFalse(h.add("unknown", t))
	}

	func test_始めの道具が選ばれ_使い切ると残りへ移る() throws {
		let t = try tools()
		var h = HeldTools(), hp = health(1)
		_ = h.add(small, t)
		_ = h.add(big, t)
		XCTAssertEqual(h.active, small)
		XCTAssertEqual(h.use(t, on: &hp), .healed)
		XCTAssertEqual(hp.hp, 6, "小は 5 戻す")
		XCTAssertEqual(h.active, big)
		XCTAssertEqual(h.use(t, on: &hp), .healed)
		XCTAssertEqual(hp.hp, 20, "大は満タンまで")
		XCTAssertNil(h.active)
		XCTAssertEqual(h.use(t, on: &hp), .none)
		XCTAssertTrue(h.add(small, t), "使った後はまた持てる")
	}

	func test_満タンなら減らない() throws {
		let t = try tools()
		var h = HeldTools(), hp = health(20)
		_ = h.add(small, t)
		XCTAssertEqual(h.use(t, on: &hp), .full)
		XCTAssertEqual(h.counts, [small: 1])
	}

	func test_替えると次へ回る_ボタンは要るときだけ() throws {
		let t = try tools()
		var h = HeldTools()
		XCTAssertEqual(h.buttons, [])
		XCTAssertFalse(h.switchNext())
		_ = h.add(big, t)
		XCTAssertEqual(h.buttons, [.useTool])
		XCTAssertFalse(h.switchNext())
		_ = h.add(small, t)
		XCTAssertEqual(h.buttons, [.useTool, .switchTool])
		XCTAssertTrue(h.switchNext())
		XCTAssertEqual(h.active, small)
		XCTAssertTrue(h.switchNext())
		XCTAssertEqual(h.active, big)
	}

	func test_床の薬を踏むと見つかる() throws {
		let map = try load(MapFile.self, "map"), rules = try load(WalkRules.self, "rules"), t = try tools()
		var found = 0
		for layer in map.layers.values {
			for s in layer.stages.values {
				for r in 0..<s.rows {
					for c in 0..<s.cols {
						guard let id = rules.potionItems[s.tiles[r][c]] else { continue }
						found += 1
						let w = Walker(stage: s, rules: rules, row: r, col: c)
						let item = FloorItems.potion(under: w, rules: rules, picked: [])
						XCTAssertEqual(item?.id, id)
						XCTAssertEqual([item?.r, item?.c], [r, c])
						XCTAssertNotNil(t[id])
						XCTAssertNil(FloorItems.potion(under: w, rules: rules, picked: ["\(r),\(c)"]))
					}
				}
			}
		}
		XCTAssertGreaterThan(found, 0)
	}

	func test_実データ_薬の宝箱は開く() throws {
		let t = try tools()
		let all = try load(ChestsFile.self, "chests").stages.values.flatMap(\.values).filter { $0.kind == .tool }
		XCTAssertGreaterThan(all.count, 40)
		for c in all {
			XCTAssertTrue(c.ready)
			XCTAssertNotNil(c.item.flatMap { t[$0] })
		}
	}
}
