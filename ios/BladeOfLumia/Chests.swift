// 段16：宝箱を開ける・全滅で現れる・身につけた防具と盾の決まり。描画から切り離す（XCTest で確かめられるように）。
// Web 版 game/player.js openChest・grantReward と game/conditions.js evaluateConditions の killAll、game/projectile.js の盾と同じ：
//   ・宝箱のセルに乗ると開く（セルの丸めは床の物と同じ）。開けた宝箱は消え、二度と開かない
//   ・条件で隠れている宝箱は、セルに乗っても開かない（封印の知らせだけ）
//   ・部屋の敵が居なくなった瞬間に、全滅が条件の物（宝箱・入口・鍵）が現れる。敵が戻っても消えない
//   ・防具・盾は上の段階だけ持ち替える。受けるダメージは「攻撃力 − 守り」（最低 1）
//   ・盾は押さなくても効く＝飛んでくる物を正面で受けると防ぐ。剣を構えている間は効かない。体当たりは防げない
// 中身は chests.json（書き出し）から読む。iPhone 版にまだ無い道具の宝箱（ready = false）は開けずに残す
// ＝道具を移した段で、書き出しの側を直せば開くようになる。
// まだ移していない物：打ち返す盾（鉄・ミラー）・残りの条件（笛・灯すなど）・音。

import Foundation

struct ChestsFile: Decodable {
	enum Kind: String, Decodable {
		case rupee, heart, heartPiece, armor, shield, boots, tool, bombBag, boomerang, other
	}
	struct Chest: Decodable {
		let kind: Kind
		let name: String
		/// ルピーの額・防具と盾とブーメランの段階・道具の数・爆弾袋で増える数（ほかは 0）
		let value: Int
		/// 取った物の絵（知らせの頭に出す）
		let sprite: String
		let palette: String
		/// 中身の働きが iPhone 版にあるか
		let ready: Bool
		/// 道具の id（kind が tool のときだけ）
		var item: String?
	}
	/// 画面 "層/列,行" → 宝箱のセル "行,列" → 中身
	let stages: [String: [String: Chest]]
	/// 敵がすべて居なくなると現れる物のセル。移していない敵が居る部屋は入っていない（すぐ現れてしまうため）
	let killAll: [String: [String]]
	/// スイッチが入ると現れる物のセル → そのスイッチのセル（段21）
	var switchOn: [String: [String: String]] = [:]
	/// 壁が壊れると現れる物のセル → その壁のセル（段23）
	var wallBroken: [String: [String: String]] = [:]
	/// 全部の床ボタンが入ると現れる物・全部の床ボタンに石が載ると現れる物（勇者が踏んだ分は数えない）のセル（段22）
	var allSwitchesOn: [String: [String]] = [:]
	var stonesPlaced: [String: [String]] = [:]

	/// 勇者が今いるセルの、まだ開けていない宝箱
	func chest(under w: Walker, in stageId: String, opened: Set<String>) -> (key: String, chest: Chest)? {
		let key = "\(Sword.tileIndex(w.y2)),\(Sword.tileIndex(w.x2))"
		guard !opened.contains(key), let c = stages[stageId]?[key] else { return nil }
		return (key, c)
	}

	/// 敵の残りを見て、いま新しく現れる物のセル
	func appearing(in stageId: String, enemiesLeft: Int, appeared: Set<String>) -> [String] {
		enemiesLeft == 0 ? (killAll[stageId] ?? []).filter { !appeared.contains($0) } : []
	}

	/// 入になっているスイッチを見て、いま新しく現れる物のセル
	func appearing(in stageId: String, on: Set<String>, appeared: Set<String>) -> [String] {
		(switchOn[stageId] ?? [:]).filter { on.contains($0.value) && !appeared.contains($0.key) }.keys.sorted()
	}

	/// 壊れた壁を見て、いま新しく現れる物のセル
	func appearing(in stageId: String, broken: Set<String>, appeared: Set<String>) -> [String] {
		(wallBroken[stageId] ?? [:]).filter { broken.contains($0.value) && !appeared.contains($0.key) }.keys.sorted()
	}

	/// 床ボタンを見て、いま新しく現れる物のセル。pressed＝入のボタン・held＝そのうち石が載っている物
	func appearing(in stageId: String, buttons: [String], pressed: Set<String>, held: Set<String>, appeared: Set<String>) -> [String] {
		guard !buttons.isEmpty else { return [] }
		let all = pressed.isSuperset(of: buttons) ? allSwitchesOn[stageId] ?? [] : []
		let stones = held.isSuperset(of: buttons) ? stonesPlaced[stageId] ?? [] : []
		return (all + stones).filter { !appeared.contains($0) }
	}
}

/// 身につけた防具と盾（-1＝なし）・疾風の靴
struct HeldGear: Codable, Equatable {
	private(set) var armorTier = -1
	private(set) var shieldTier = -1
	/// 疾風の靴（持つまで走るボタンを出さず、Shift も効かない＝Web 版 hasSwiftBoots）
	var hasBoots = false

	/// 段階が今より上なら持ち替えて true
	mutating func equipArmor(_ tier: Int) -> Bool {
		guard tier > armorTier else { return false }
		armorTier = tier
		return true
	}

	mutating func equipShield(_ tier: Int) -> Bool {
		guard tier > shieldTier else { return false }
		shieldTier = tier
		return true
	}

	/// 走るボタンか Shift を押しているとき、走るか
	func dashes(pressed: Bool) -> Bool { hasBoots && pressed }

	/// 画面に出すボタン（道具のボタンは HeldTools）
	var buttons: Set<ScreenLayout.Button> { hasBoots ? [.sword, .dash] : [.sword] }

	func defense(_ rules: CombatRules) -> Int {
		rules.armors.indices.contains(armorTier) ? rules.armors[armorTier].def : 0
	}

	/// 盾がいま守っている向き（盾が無い・剣を構えている間は nil）
	func guarding(_ facing: Dir, posing: Bool) -> Dir? { shieldTier >= 0 && !posing ? facing : nil }

	/// (dx, dy) の向きに進んでくる攻撃を、facing を向いた盾が正面で受けるか（Web 版 isShieldBlockingDir）
	static func faces(_ facing: Dir?, dx: Double, dy: Double) -> Bool {
		if abs(dx) >= abs(dy) { return (dx > 0 && facing == .left) || (dx < 0 && facing == .right) }
		return (dy > 0 && facing == .up) || (dy < 0 && facing == .down)
	}
}

/// ハートのかけら（決まった数で器1つになる）
struct HeartPieces: Codable, Equatable {
	private(set) var count = 0

	/// 1つ足す。器になったら true
	mutating func add(perHeart: Int) -> Bool {
		count += 1
		guard count >= perHeart else { return false }
		count -= perHeart
		return true
	}
}
