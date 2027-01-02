// 段17：持っている道具（回復薬の小・大と、段23 の爆弾・段24 のブーメラン）。描画から切り離す（XCTest で確かめられるように）。
// Web 版 game/player.js giveSubItem と game/game.js useSubItem（consumable）と同じ：
//   ・持てる数に上限がある（薬は小・大とも1本）。持てないときは拾わない＝宝箱も床の薬もその場に残る
//   ・始めに手に入れた道具が選ばれる。後から手に入れても選んでいる物は変わらない
//   ・体力が満タンなら薬は減らない。使い切ったら、残っている道具のうち先に手に入れた物を選ぶ
//   ・ブーメランは減らない。木・銀・星の段階があり、上の段階だけに替わる
//   ・爆弾は使い切っても持ったまま（0 個）＝落とし物や床の爆弾で補える。爆弾袋で持てる数が増える
// 替えるのは一覧から選ぶ（ToolPicker.swift）。
// 名前・回復の量・上限は combat.json（書き出し）から読む＝ここに写さない。

import Foundation

struct ToolRules: Decodable {
	var name: String
	let heal: Int
	let max: Int
	/// 始めて手に入れたときの数
	var first: Int? = nil
	/// 床に置いて使う（爆弾）
	var placed: Bool? = nil
	let sprite: String
	var pal: String
}

struct HeldTools: Codable, Equatable {
	enum Use: Equatable { case none, full, healed, placed, thrown, empty }

	/// 持っている道具（手に入れた順）と数
	private(set) var ids: [String] = []
	private(set) var counts: [String: Int] = [:]
	private(set) var active: String?
	/// 袋で増えた、持てる数（段23）
	private var extra: [String: Int] = [:]

	/// ブーメランの段階（-1＝持っていない）
	private(set) var boomerang = -1

	init() {}

	init(from decoder: Decoder) throws {
		let c = try decoder.container(keyedBy: CodingKeys.self)
		ids = try c.decode([String].self, forKey: .ids)
		counts = try c.decode([String: Int].self, forKey: .counts)
		active = try c.decodeIfPresent(String.self, forKey: .active)
		extra = try c.decodeIfPresent([String: Int].self, forKey: .extra) ?? [:]
		boomerang = try c.decodeIfPresent(Int.self, forKey: .boomerang) ?? -1
	}

	/// 手に入れたことがあるか（爆弾は 0 個でも持っている）
	func owns(_ id: String) -> Bool { counts[id] != nil }
	func limit(_ id: String, _ rules: [String: ToolRules]) -> Int { rules[id].map { $0.max + extra[id, default: 0] } ?? 0 }
	func isFull(_ id: String, _ rules: [String: ToolRules]) -> Bool { counts[id, default: 0] >= limit(id, rules) }

	/// n 個足す（持てる数まで）。1つも持てなければ false
	mutating func add(_ id: String, _ rules: [String: ToolRules], count n: Int = 1) -> Bool {
		guard !isFull(id, rules) else { return false }
		if counts[id] == nil { ids.append(id) }
		counts[id] = min(counts[id, default: 0] + n, limit(id, rules))
		if active == nil { active = id }
		return true
	}

	/// 宝箱から受け取る。始めて手に入れるときは、1組ぶんより少なくならない（Web 版 grantReward）
	mutating func addFromChest(_ id: String, _ rules: [String: ToolRules], count n: Int) -> Bool {
		add(id, rules, count: owns(id) ? n : max(n, rules[id]?.first ?? 1))
	}

	/// ブーメランを手に入れた。今より上の段階なら替えて true
	mutating func equipBoomerang(_ tier: Int) -> Bool {
		guard tier > boomerang else { return false }
		boomerang = tier
		if !owns("boomerang") {
			ids.append("boomerang")
			counts["boomerang"] = 1
		}
		if active == nil { active = "boomerang" }
		return true
	}

	/// 画面に出す名前と絵（ブーメランは段階で替わる）
	func look(_ id: String, _ combat: CombatRules) -> ToolRules? {
		guard var t = combat.tools[id] else { return nil }
		if id == "boomerang", combat.boomerang.tiers.indices.contains(boomerang) {
			t.name = combat.boomerang.tiers[boomerang].name
			t.pal = combat.boomerang.tiers[boomerang].pal
		}
		return t
	}

	/// 袋を手に入れた＝持てる数が増える
	mutating func widen(_ id: String, by n: Int) { extra[id, default: 0] += n }

	/// 選んでいる道具を使う
	mutating func use(_ rules: [String: ToolRules], on health: inout HeroHealth) -> Use {
		guard let id = active, let tool = rules[id] else { return .none }
		if id == "boomerang" { return .thrown }
		if tool.placed == true {
			guard counts[id, default: 0] > 0 else { return .empty }
			counts[id, default: 0] -= 1
			return .placed
		}
		guard health.heal(tool.heal) else { return .full }
		counts[id, default: 0] -= 1
		if counts[id, default: 0] <= 0 {
			counts[id] = nil
			ids.removeAll { $0 == id }
			active = ids.first
		}
		return .healed
	}

	/// 持っている道具のうち i 番目（手に入れた順）へ持ち替える。替わったら true
	mutating func select(_ i: Int) -> Bool {
		guard ids.indices.contains(i), ids[i] != active else { return false }
		active = ids[i]
		return true
	}

	/// 画面に出すボタン＝使う物・替える相手があるときだけ
	var buttons: Set<ScreenLayout.Button> {
		ids.isEmpty ? [] : ids.count == 1 ? [.useTool] : [.useTool, .switchTool]
	}
}
