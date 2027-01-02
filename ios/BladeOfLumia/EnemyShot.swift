// 段12：敵が投げる物（今は騎士の槍だけ）の決まり。描画から切り離す（XCTest で確かめられるように）。
// Web 版 game/projectile.js の fireEnemyProjectile・projectileTick・checkProjHit のうち、まっすぐ飛ぶ敵の投擲物が通る道を移した：
//   ・投げた敵の位置から向きへ 0.8 マス先に現れ、1刻みに speed × 0.5 マス進む
//   ・1刻みの移動は 0.4 マス以下に割って、そのつど 盤の外 → 壁 → 勇者 の順に見る（速くてもすり抜けない）
//   ・壁 `#` と壊せる壁で消える（壊れた跡は通る）。木・山・水の上は飛び越える（Web 版と同じ）
//   ・勇者との縦横のずれがどちらも 0.5 マス未満なら当たって消える（無敵の間でも消える）
//   ・盾の正面に当たったときは、防いで消える（段16・Chests.swift の HeldGear）
// まだ移していない物：打ち返す・音・矢と石などほかの投擲物。

import Foundation

struct EnemyShot: Equatable {
	let id: Int
	/// 体の左上（セル単位。勇者・敵の位置と同じ基準）
	var x: Double
	var y: Double
	/// 飛ぶ向き（-1・0・1。縦か横だけ）
	let dx: Int
	let dy: Int
	let speed: Double
	let atk: Int
}

/// 1画面を飛んでいる敵の投擲物
struct EnemyShots {
	enum Event: Equatable {
		case moved(EnemyShot)
		/// 消えた（消えた位置つき＝絵をそこまで飛ばしてから消すため）
		case removed(EnemyShot)
		/// 勇者に当たった（引く前の攻撃力）。続けて removed も出る
		case hitHero(atk: Int)
		/// 盾で防いだ。続けて removed も出る
		case blocked
	}

	static let spawnOffset = 0.8
	static let hitRadius = 0.5
	/// 1歩（MOVE_STEP）＝半マス
	static let moveStep = 0.5

	private(set) var items: [EnemyShot] = []
	private var nextId = 0

	@discardableResult
	mutating func fire(from p: HalfPos, dx: Int, dy: Int, speed: Double, atk: Int) -> EnemyShot {
		let shot = EnemyShot(id: nextId, x: Double(p.x2) / 2 + Double(dx) * Self.spawnOffset,
							 y: Double(p.y2) / 2 + Double(dy) * Self.spawnOffset, dx: dx, dy: dy, speed: speed, atk: atk)
		nextId += 1
		items.append(shot)
		return shot
	}

	mutating func clear() { items = [] }

	/// 1刻み進める（敵が動いた後に呼ぶ＝投げた刻みから飛び始める）。shield＝盾が守っている向き（無ければ nil）
	mutating func tick(hero: Walker, blockedBy walls: Set<String>, shield: Dir? = nil) -> [Event] {
		var events: [Event] = []
		items = items.compactMap { shot in
			var s = shot
			let step = s.speed * Self.moveStep
			let subs = max(1, Int((step / (Self.hitRadius * 0.8)).rounded(.up)))
			for _ in 0..<subs {
				s.x += Double(s.dx) * step / Double(subs)
				s.y += Double(s.dy) * step / Double(subs)
				if Self.isBlocked(x: s.x, y: s.y, hero: hero, walls: walls) {
					events.append(.removed(s))
					return nil
				}
				if abs(hero.col - s.x) < Self.hitRadius, abs(hero.row - s.y) < Self.hitRadius {
					let blocked = HeldGear.faces(shield, dx: Double(s.dx), dy: Double(s.dy))
					events += [blocked ? .blocked : .hitHero(atk: s.atk), .removed(s)]
					return nil
				}
			}
			events.append(.moved(s))
			return s
		}
		return events
	}

	/// 盤の外か、止める壁の上か（いるセルの丸めは Web 版 toTileIndex＝floor(v + 0.5)）
	static func isBlocked(x: Double, y: Double, hero: Walker, walls: Set<String>) -> Bool {
		guard x >= 0, y >= 0 else { return true }
		let r = Int((y + 0.5).rounded(.down)), c = Int((x + 0.5).rounded(.down))
		guard let tile = hero.stage.tile(r, c) else { return true }
		return walls.contains(tile) && !hero.cleared.contains("\(r),\(c)")
	}
}
