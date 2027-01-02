// 段23：爆弾と壊せる壁の決まり。描画から切り離す（XCTest で確かめられるように）。
// Web 版 game/projectile.js placeBomb・bombTick・explodeAt・blastCells と同じ：
//   ・足元のセルに置く。2 秒で爆発する（ゲームの中の時間＝会話やポーズの間は進まない）。画面を移ると消える
//   ・届くのは、真ん中からの距離が 2 マス以内のセル＝上下左右は 2 マス先まで、斜めは隣だけ。壁も水も挟んで届く
//   ・届いたセルの壊せる壁は壊れ、ずっと戻らない。敵は1回の爆発で1度だけ傷む。勇者は傷まない
//   ・いがぐりは転がる（Stones.swift の roll）
// 壊せる壁の硬さ（breakDef）はどれも爆弾の力より下＝書き出しの番人（tests/ios-export.spec.js ⑭）が見る。ここでは読まない。
// まだ移していない物：枯れ木を倒す（段28）・爆弾を投げる敵（段35）・音（段40）。

import Foundation

struct BombRules: Decodable {
	let fuseMs: Int
	let radius: Int
	let damage: Int
}

/// 今の画面に置いてある爆弾
struct Bombs {
	struct Bomb: Equatable {
		let id: Int
		let r: Int
		let c: Int
		/// 爆発する時刻（論理時刻・ミリ秒）
		let until: Int
	}

	private(set) var items: [Bomb] = []
	private var nextId = 0

	/// 勇者の居るセルに置く
	mutating func place(under w: Walker, now: Int, rules: BombRules) -> Bomb {
		let b = Bomb(id: nextId, r: Sword.tileIndex(w.y2), c: Sword.tileIndex(w.x2), until: now + rules.fuseMs)
		nextId += 1
		items.append(b)
		return b
	}

	/// 時間の来た爆弾を取り出す（置いた順）
	mutating func due(now: Int) -> [Bomb] {
		let out = items.filter { now >= $0.until }
		items.removeAll { now >= $0.until }
		return out
	}

	mutating func clear() { items = [] }
}

enum Blast {
	/// 爆風が届くセル（盤の外は除く）。distance＝真ん中からの距離（絵を内側から順に灯す）
	static func cells(r: Int, c: Int, radius: Int, in stage: MapFile.Stage) -> [(r: Int, c: Int, distance: Double)] {
		(-radius...radius).flatMap { dr in
			(-radius...radius).compactMap { dc in
				guard dr * dr + dc * dc <= radius * radius, stage.tile(r + dr, c + dc) != nil else { return nil }
				return (r + dr, c + dc, hypot(Double(dr), Double(dc)))
			}
		}
	}

	/// 新しく壊れる壁のセル
	static func breaks(_ cells: [(r: Int, c: Int, distance: Double)], in stage: MapFile.Stage, broken: Set<String>, rules: WalkRules) -> [String] {
		cells.filter { stage.tile($0.r, $0.c) == rules.breakable }.map { "\($0.r),\($0.c)" }.filter { !broken.contains($0) }
	}
}
