// 段6：剣の決まり。描画から切り離す（XCTest で確かめられるように）。
// Web 版 game/combat.js swordAttack のうち、段6の範囲（茂みを切る）だけを移す：
//   ・振る相手は「目の前のセル」（frontCell）。Web 版と同じ丸め＝toTileIndex(v) = floor(v + 0.5)
//     ∴半マスずれて立っているとき、下・右の目の前は1マス半先、上・左は半マス先のセルになる（Web 版と同じ非対称）
//   ・茂み（rules.bush）を切ると、そのセルは歩ける（Web 版 ss.cutBushes）。
//     水に立つ葦（茂みの下地が水）は剣では刈れない（Web 版 キュー93）。
//   ・構え（攻撃ポーズ）の間は歩けない・向きも変わらない（Web 版 movePlayer の _atkUntil）。
// Web 版の時間は論理時間（TICK_MS 120ms 刻み）でしか進まない∴実際の長さは tick に丸まった値：
//   構え ATTACK_POSE_MS 180ms → 2 tick＝240ms で戻る／連打の間隔 SWORD_COOLDOWN_MS 300ms → 3 tick＝360ms ごと。
//   iPhone 版は実時間で動く∴丸めた後の値をそのまま使う（遊んだ感触を Web 版に合わせる）。
// 人・看板と話すのは Talk.swift（段13）。スイッチを叩くのは Switches.swift（段21）。まだ移していない物：音（後の段）。

import Foundation

enum Sword {
	/// 構えている長さ（Web 版 ATTACK_POSE_MS を tick に丸めた値）
	static let poseSeconds: TimeInterval = 0.24
	/// 次に振れるまでの間隔（Web 版 SWORD_COOLDOWN_MS を tick に丸めた値）
	static let cooldownSeconds: TimeInterval = 0.36

	/// 目の前のセル（Web 版 combat.js frontCell）。位置は半マス単位＝y = y2 / 2、目の前は1マス先
	static func frontCell(_ w: Walker) -> (r: Int, c: Int) {
		let d = w.dir.delta
		// toTileIndex(y2/2 + dy) = floor((y2 + 2·dy + 1) / 2)
		return (floorHalf(w.y2 + 2 * d.dy + 1), floorHalf(w.x2 + 2 * d.dx + 1))
	}

	/// 半マス単位の位置 → いるセル（Web 版 toTileIndex(v2/2) = floor((v2 + 1) / 2)）
	static func tileIndex(_ v2: Int) -> Int { floorHalf(v2 + 1) }

	private static func floorHalf(_ v: Int) -> Int { Int((Double(v) / 2).rounded(.down)) }

	enum CutResult: Equatable {
		/// 切った（このセルを cleared へ入れる）
		case cut
		/// 水に立つ葦＝剣では刈れない
		case reedInWater
		/// 切る物が無い（茂みでない・もう切った・盤の外）
		case nothing
	}

	/// セル (r, c) の茂みを切れるか（Web 版 combat.js cutBush）
	static func cut(stage: MapFile.Stage, rules: WalkRules, cleared: Set<String>, r: Int, c: Int) -> CutResult {
		guard r >= 0, r < stage.rows, c >= 0, c < stage.cols else { return .nothing }
		let key = "\(r),\(c)"
		guard stage.tiles[r][c] == rules.bush, !cleared.contains(key) else { return .nothing }
		if stage.bgTiles?[key] == rules.water { return .reedInWater }
		return .cut
	}
}

/// 振る間合いの時計（構えの窓と連打の間隔）。時刻は秒（SKScene の update の currentTime と同じ物差し）
struct SwordClock {
	private(set) var lastSwing: TimeInterval = -.infinity
	private(set) var poseUntil: TimeInterval = -.infinity

	/// 構えている間か（歩けない・向きも変わらない）
	func posing(at now: TimeInterval) -> Bool { now < poseUntil }

	/// 振れるなら振って true（Web 版 readySwing のクールダウン）
	mutating func trySwing(at now: TimeInterval) -> Bool {
		// 1e-9＝浮動小数の誤差（10.36 − 10 が 0.3599… になる）でちょうどの時刻を弾かないため
		guard now - lastSwing >= Sword.cooldownSeconds - 1e-9 else { return false }
		lastSwing = now
		poseUntil = now + Sword.poseSeconds
		return true
	}
}
