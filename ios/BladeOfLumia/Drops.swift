// 段10：落とし物（ハート・ルピー）の決まり。描画から切り離す（XCTest で確かめられるように）。
// Web 版 game/combat.js killEnemy・cutBush と game/game.js spawnFloorDrop・applyFloorDropEffect と同じ：
//   ・雑魚を倒すと、決まった確率で床に1つ落ちる。踏むと拾える。時間がたつと消える（ゲームの時間で数える）
//   ・落ちる場所に別の落とし物があれば、隣のマスへずらす
//   ・茂みを切ったときは床に落ちず、その場で手に入る
//   ・ハートは体力 1（ハート半分）・ルピーは 1。画面を移る・やり直すと床の落とし物は消える
// 確率・寿命は combat.json（書き出し）から読む＝ここに写さない。
//   ・爆弾は、手に入れた後だけ混ざる。少ないほど出やすく、満タンなら出ない。1つで 3 個（段23）
// まだ移していない物：矢（弓を手に入れる段で足す。Web 版も手に入れるまでは落ちない）・音。

import Foundation

enum DropKind: String {
	case heart, rupee
	case bomb = "bombItem"
}

struct DropRules: Decodable {
	struct Pair: Decodable {
		let heart: Double
		let rupee: Double
	}
	struct Bomb: Decodable {
		/// 出やすさ：持てる数の半分より少ない・それ以上
		let few: Double
		let some: Double
		let count: Int
	}
	let enemyRate: Double
	let enemyWeights: Pair
	let bushRates: Pair
	let lifeMs: Int
	/// 落ちる場所がふさがっているときにずらす順（[行, 列]）
	let offsets: [[Int]]
	let bomb: Bomb

	/// 爆弾の出やすさ。held＝持っている数（手に入れていなければ nil）
	func bombWeight(held: Int?, limit: Int) -> Double {
		guard let held, held < limit else { return 0 }
		return held * 2 < limit ? bomb.few : bomb.some
	}

	/// 雑魚を倒したとき何が落ちるか（落ちなければ nil）。random＝0 以上 1 未満
	func fromEnemy(bombWeight: Double = 0, _ random: () -> Double) -> DropKind? {
		guard random() < enemyRate else { return nil }
		let v = random() * (bombWeight + enemyWeights.heart + enemyWeights.rupee)
		if v < bombWeight { return .bomb }
		return v < bombWeight + enemyWeights.heart ? .heart : .rupee
	}

	/// 茂みを切ったとき何が出るか（出なければ nil）
	func fromBush(_ random: () -> Double) -> DropKind? {
		let v = random()
		if v < bushRates.heart { return .heart }
		return v < bushRates.heart + bushRates.rupee ? .rupee : nil
	}
}

/// 今の画面の床に落ちている物
struct FloorDrops {
	struct Drop: Equatable {
		let id: Int
		let kind: DropKind
		let r: Int
		let c: Int
		/// 消える時刻（論理時刻・ミリ秒）
		let until: Int
	}

	private(set) var items: [Drop] = []
	private var nextId = 0

	@discardableResult
	mutating func spawn(_ kind: DropKind, r: Int, c: Int, now: Int, rules: DropRules) -> Drop {
		let free = rules.offsets.first { o in !items.contains { $0.r == r + o[0] && $0.c == c + o[1] } } ?? [0, 0]
		let d = Drop(id: nextId, kind: kind, r: r + free[0], c: c + free[1], until: now + rules.lifeMs)
		nextId += 1
		items.append(d)
		return d
	}

	/// 時間切れの物を消して返す
	mutating func expire(now: Int) -> [Drop] {
		let gone = items.filter { now >= $0.until }
		items.removeAll { now >= $0.until }
		return gone
	}

	/// 勇者が今いるセルの落とし物を拾う（1歩で1つ）
	mutating func pick(under w: Walker) -> Drop? {
		pick(r: Sword.tileIndex(w.y2), c: Sword.tileIndex(w.x2))
	}

	/// そのセルの落とし物を取る（ブーメランが通ったときもここ）
	mutating func pick(r: Int, c: Int) -> Drop? {
		guard let i = items.firstIndex(where: { $0.r == r && $0.c == c }) else { return nil }
		return items.remove(at: i)
	}

	mutating func clear() { items = [] }
}
