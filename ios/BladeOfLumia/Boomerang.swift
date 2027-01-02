// 段24：勇者のブーメランの決まり。描画から切り離す（XCTest で確かめられるように）。
// Web 版 game/game.js useSubItem の boomerang・game/projectile.js boomerangStep・checkProjHit・collectAlongBoomerang と同じ：
//   ・半マス先に現れてまっすぐ飛び、届く距離を越えるか壁に当たると、勇者の居る所へ戻ってくる。飛んでいる間は次を投げられない
//   ・1刻みの移動は 0.4 マス以下に割って、そのつど 敵 → 床の物 → 壁 の順に見る（銀・星は速い∴割らないとすり抜ける）
//   ・「折り返す」「受け取る」は刻みの始めの位置で決める（割った途中で決めると、届く距離が変わる）
//   ・行きは最初の敵に当たって折り返し、帰りは通り道の敵すべてに当たる。同じ敵には1度だけ
//   ・当たった敵は 1.5 秒気絶する（EnemyField.touch）
//   ・通ったセルの鍵・ルピー・回復薬・落とし物をくっつけて戻り、受け取ったときに手に入る
// スイッチは叩かない（Web 版も同じ。叩けるのは矢と剣ビーム）。
// まだ移していない物：火を運ぶ（段26）・打ち返す敵・二周目の倍の速さ（段39）・音（段40）。

import Foundation

struct BoomerangTier: Decodable, Equatable {
	let name: String
	let atk: Int
	/// 速さ（1刻みに speed × 0.5 マス）
	let speed: Double
	/// 折り返す距離（マス）
	let range: Double
	let pal: String
}

struct Boomerang {
	/// くっつけて運んでいる物。床の物は、受け取るまで「拾った」と記録しない＝途中で画面を移れば床に残る
	enum Cargo: Equatable {
		case key(cell: String)
		case rupee(cell: String, value: Int)
		case potion(cell: String, id: String)
		case drop(DropKind)

		/// 持ってきた床のセル（落とし物は nil＝元の場所へは戻らない）
		var cell: String? {
			switch self {
			case let .key(cell), let .rupee(cell, _), let .potion(cell, _): return cell
			case .drop: return nil
			}
		}
	}

	static let hitRadius = 0.6

	let tier: BoomerangTier
	/// 体の左上（セル単位。勇者・敵の位置と同じ基準）
	private(set) var x: Double
	private(set) var y: Double
	private let startX: Double
	private let startY: Double
	private let dx: Double
	private let dy: Double
	private(set) var returning = false
	/// もう当たった敵
	private(set) var hits: Set<String> = []
	private(set) var cargo: [Cargo] = []

	init(from w: Walker, tier: BoomerangTier) {
		self.tier = tier
		(startX, startY) = (w.col, w.row)
		(dx, dy) = (Double(w.dir.delta.dx), Double(w.dir.delta.dy))
		(x, y) = (w.col + dx * 0.5, w.row + dy * 0.5)
	}

	var cell: (r: Int, c: Int) { (Int((y + 0.5).rounded(.down)), Int((x + 0.5).rounded(.down))) }
	var cargoCells: Set<String> { Set(cargo.compactMap(\.cell)) }

	/// 1回転の秒数＝行って帰る間に4回まわる（Web 版 boomerangSpinMs）
	func spinSeconds(tickMs: Int) -> Double {
		max(0.06, 2 * tier.range / (tier.speed * EnemyShots.moveStep) * Double(tickMs) / 1000 / 4)
	}

	/// 1刻み進める。勇者の手に戻ったら true。
	/// touch＝いまの位置で敵に当てて、当たった敵の id を返す（first＝1体だけ）。collect＝いまのセルの物を取る
	mutating func tick(hero: Walker, blockedBy walls: Set<String>, touch: (_ b: Boomerang, _ first: Bool) -> [String], collect: (_ b: Boomerang) -> [Cargo]) -> Bool {
		let step = tier.speed * EnemyShots.moveStep
		let subs = max(1, Int((step / 0.4).rounded(.up)))
		let from = (x: x, y: y)
		// 位置は「刻みの始め＋進んだ割合」で出す（足し込むと端数でセルが1つずれる）
		func move(_ ux: Double, _ uy: Double, _ i: Int) -> (Double, Double) {
			let t = Double(i) / Double(subs)
			return (from.x + ux * step * t, from.y + uy * step * t)
		}
		func act(_ b: inout Boomerang) {
			let hit = touch(b, !b.returning)
			b.hits.formUnion(hit)
			if !hit.isEmpty { b.returning = true }
			b.cargo += collect(b)
		}

		if !returning {
			let gone = hypot(x - startX, y - startY)
			for i in 1...subs {
				(x, y) = move(dx, dy, i)
				let wall = EnemyShots.isBlocked(x: x, y: y, hero: hero, walls: walls)
				act(&self)
				if wall {
					returning = true
					return false
				}
			}
			if gone >= tier.range { returning = true }
			return false
		}
		let vx = hero.col - x, vy = hero.row - y, d = hypot(vx, vy)
		if d < step + 0.3 { return true }
		for i in 1...subs {
			(x, y) = move(vx / d, vy / d, i)
			act(&self)
		}
		return false
	}
}

extension FloorItems {
	/// ブーメランが運べる床の物（鍵・ルピー・回復薬）。剣・爆弾・地図・コンパスは運べない。hidden＝まだ現れていない物のセル
	static func cargo(r: Int, c: Int, in stage: MapFile.Stage, rules: WalkRules, picked: Set<String>, hidden: Set<String>) -> Boomerang.Cargo? {
		let key = "\(r),\(c)"
		guard let t = stage.tile(r, c), !picked.contains(key), !hidden.contains(key) else { return nil }
		if t == rules.keyItem { return .key(cell: key) }
		if let value = rules.rupeeItems[t] { return .rupee(cell: key, value: value) }
		return rules.potionItems[t].map { .potion(cell: key, id: $0) }
	}
}
