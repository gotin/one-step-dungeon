// 段9：床に落ちている物を拾う決まり（移したのは剣・ルピー〈段10〉・回復薬〈段17〉・地図とコンパス〈段18〉・鍵〈段19〉・爆弾〈段23〉）。描画から切り離す（XCTest で確かめられるように）。
// Web 版 game/player.js handleTileEvent の ITEM_SWORD・equipSwordTier と同じ：
//   ・歩くたびに「今いるセル」を見る。セルの丸めは toTileIndex(v) = floor(v + 0.5)
//     ∴下から近づくと1マスぶん重なったとき、上から近づくと半マス重なったときに拾う（Web 版と同じ非対称）
//   ・段階は床の指定（floorItems の swordTier・無ければ 0＝木の剣）。今の剣と同じか下なら持ち替えない（拾った物は消える）
//   ・剣が無いあいだは振れない（readySwing の「剣を持っていない！」）
// まだ移していない物：盾・防具・矢束などほかの床の物・音・セーブ。

import Foundation

/// 持っている剣（-1＝剣なし＝Web 版 player.swordTier の初期値）
struct HeldSword: Codable, Equatable {
	private(set) var tier = -1

	var isHeld: Bool { tier >= 0 }

	/// 段階が今より上なら持ち替えて true
	mutating func equip(_ newTier: Int) -> Bool {
		guard newTier > tier else { return false }
		tier = newTier
		return true
	}
}

enum FloorItems {
	/// 勇者が今いるセルに、まだ拾っていない剣があればそのセルと段階を返す。picked＝拾ったセル（"行,列"）
	static func sword(under w: Walker, rules: WalkRules, picked: Set<String>) -> (r: Int, c: Int, tier: Int)? {
		let r = Sword.tileIndex(w.y2), c = Sword.tileIndex(w.x2)
		guard r >= 0, r < w.stage.rows, c >= 0, c < w.stage.cols else { return nil }
		let key = "\(r),\(c)"
		guard w.stage.tiles[r][c] == rules.swordItem, !picked.contains(key) else { return nil }
		return (r, c, w.stage.floorItems?[key]?.swordTier ?? 0)
	}

	/// 勇者が今いるセルに、まだ拾っていない床のルピーがあればそのセルと額面を返す（段10）
	static func rupee(under w: Walker, rules: WalkRules, picked: Set<String>) -> (r: Int, c: Int, value: Int)? {
		let r = Sword.tileIndex(w.y2), c = Sword.tileIndex(w.x2)
		guard r >= 0, r < w.stage.rows, c >= 0, c < w.stage.cols, !picked.contains("\(r),\(c)"),
			  let value = rules.rupeeItems[w.stage.tiles[r][c]] else { return nil }
		return (r, c, value)
	}

	/// 勇者が今いるセルに、まだ拾っていない床の回復薬があればそのセルと道具の id を返す（段17）
	static func potion(under w: Walker, rules: WalkRules, picked: Set<String>) -> (r: Int, c: Int, id: String)? {
		let r = Sword.tileIndex(w.y2), c = Sword.tileIndex(w.x2)
		guard r >= 0, r < w.stage.rows, c >= 0, c < w.stage.cols, !picked.contains("\(r),\(c)"),
			  let id = rules.potionItems[w.stage.tiles[r][c]] else { return nil }
		return (r, c, id)
	}

	/// 勇者が今いるセルに、まだ拾っていない床の爆弾があればそのセルと数を返す（段23）。数の指定が無ければ nil
	static func bomb(under w: Walker, rules: WalkRules, picked: Set<String>) -> (r: Int, c: Int, count: Int?)? {
		let r = Sword.tileIndex(w.y2), c = Sword.tileIndex(w.x2), key = "\(r),\(c)"
		guard w.stage.tile(r, c) == rules.bombItem, !picked.contains(key) else { return nil }
		return (r, c, w.stage.floorItems?[key]?.count)
	}

	/// 画面を出た後も拾ったままの物（restockFloorItems の部屋の爆弾は、出ると元に戻る）
	static func kept(_ picked: Set<String>, leaving stage: MapFile.Stage, rules: WalkRules) -> Set<String> {
		guard stage.restockFloorItems == true else { return picked }
		return picked.subtracting(SwitchLog.cells(of: rules.bombItem, in: stage))
	}

	/// 勇者が今いるセルに、まだ拾っていない鍵があればそのセルを返す（段19）。hidden＝条件がそろうまで見えない物のセル（踏んでも拾えない）
	static func key(under w: Walker, rules: WalkRules, picked: Set<String>, hidden: Set<String>) -> String? {
		let r = Sword.tileIndex(w.y2), c = Sword.tileIndex(w.x2), key = "\(r),\(c)"
		guard r >= 0, r < w.stage.rows, c >= 0, c < w.stage.cols, w.stage.tiles[r][c] == rules.keyItem,
			  !picked.contains(key), !hidden.contains(key) else { return nil }
		return key
	}

	/// 勇者が今いるセルに、まだ拾っていない地図かコンパスがあればそのセルと種類を返す（段18）
	static func chart(under w: Walker, rules: WalkRules, picked: Set<String>) -> (r: Int, c: Int, kind: HeldCharts.Kind)? {
		let r = Sword.tileIndex(w.y2), c = Sword.tileIndex(w.x2)
		guard r >= 0, r < w.stage.rows, c >= 0, c < w.stage.cols, !picked.contains("\(r),\(c)") else { return nil }
		switch w.stage.tiles[r][c] {
		case rules.mapItem: return (r, c, .map)
		case rules.compassItem: return (r, c, .compass)
		default: return nil
		}
	}
}
