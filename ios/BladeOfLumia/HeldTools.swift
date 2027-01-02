// 段17：持っている道具（今は回復薬の小・大だけ）。描画から切り離す（XCTest で確かめられるように）。
// Web 版 game/player.js giveSubItem と game/game.js useSubItem（consumable）と同じ：
//   ・持てる数に上限がある（薬は小・大とも1本）。持てないときは拾わない＝宝箱も床の薬もその場に残る
//   ・始めに手に入れた道具が選ばれる。後から手に入れても選んでいる物は変わらない
//   ・体力が満タンなら薬は減らない。使い切ったら、残っている道具のうち先に手に入れた物を選ぶ
// 替えるのは一覧から選ぶ（ToolPicker.swift）。
// 名前・回復の量・上限は combat.json（書き出し）から読む＝ここに写さない。

import Foundation

struct ToolRules: Decodable {
	let name: String
	let heal: Int
	let max: Int
	let sprite: String
	let pal: String
}

struct HeldTools: Codable, Equatable {
	enum Use: Equatable { case none, full, healed }

	/// 持っている道具（手に入れた順）と数
	private(set) var ids: [String] = []
	private(set) var counts: [String: Int] = [:]
	private(set) var active: String?

	func isFull(_ id: String, _ rules: [String: ToolRules]) -> Bool { counts[id, default: 0] >= rules[id]?.max ?? 0 }

	/// 1つ足す。持てなければ false
	mutating func add(_ id: String, _ rules: [String: ToolRules]) -> Bool {
		guard !isFull(id, rules) else { return false }
		if counts[id] == nil { ids.append(id) }
		counts[id, default: 0] += 1
		if active == nil { active = id }
		return true
	}

	/// 選んでいる道具を使う
	mutating func use(_ rules: [String: ToolRules], on health: inout HeroHealth) -> Use {
		guard let id = active, let tool = rules[id] else { return .none }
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
