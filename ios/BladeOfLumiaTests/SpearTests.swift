// 段12の番人：騎士（F）の槍。投げる条件（EnemyField）と飛び方（EnemyShots）が Web 版 game/enemy-ai.js・projectile.js と同じか。

import XCTest
@testable import BladeOfLumia

final class SpearTests: XCTestCase {
	private let walk = WalkRules(footSolid: ["M", "#"], closedAtStart: [], door: "D", water: "~", arrivalWall: [])
	private let walls: Set<String> = ["#", "B"]
	private var rules: CombatRules!
	private var walkRules: WalkRules!
	private var map: MapFile!
	private var now = 10_000

	override func setUpWithError() throws {
		let bundle = Bundle(for: GameScene.self)
		func load<T: Decodable>(_ t: T.Type, _ name: String) throws -> T {
			try JSONDecoder().decode(t, from: Data(contentsOf: XCTUnwrap(bundle.url(forResource: name, withExtension: "json"))))
		}
		rules = try load(CombatRules.self, "combat")
		walkRules = try load(WalkRules.self, "rules")
		map = try load(MapFile.self, "map")
		now = 10_000
	}

	/// 騎士は持ち場から動かさない（投げる条件だけを見る）
	private func stage(_ rows: [String], hold: [String: Bool]? = nil) -> MapFile.Stage {
		var s = MapFile.Stage(rows: rows.count, cols: rows[0].count, tiles: rows.map { $0.map(String.init) }, bgTiles: nil)
		s.enemyHold = hold
		return s
	}

	private func hero(_ s: MapFile.Stage, x2: Int, y2: Int) -> Walker {
		Walker(stage: s, rules: walk, x2: x2, y2: y2, dir: .down)
	}

	private func thrown(_ s: MapFile.Stage, x2: Int, y2: Int) -> [EnemyField.Event] {
		var f = EnemyField(stage: s, rules: rules)
		now += rules.tickMs
		return f.tick(now: now, hero: hero(s, x2: x2, y2: y2))
	}

	func test_縦か横に揃い射程の中なら投げる_斜めと遠くへは投げない() {
		let open = String(repeating: ".", count: 11)
		let s = stage([open, open, open, open, open, ".....F.....", open, open, open, open, open], hold: ["5,5": true])
		let from = HalfPos(x2: 10, y2: 10)
		func spear(_ dx: Int, _ dy: Int) -> [EnemyField.Event] { [.threwSpear("5,5", from: from, dx: dx, dy: dy)] }
		XCTAssertEqual(thrown(s, x2: 18, y2: 10), spear(1, 0), "右へ4マス＝射程いっぱい")
		XCTAssertEqual(thrown(s, x2: 2, y2: 10), spear(-1, 0))
		XCTAssertEqual(thrown(s, x2: 10, y2: 4), spear(0, -1))
		XCTAssertEqual(thrown(s, x2: 11, y2: 16), spear(0, 1), "半マスのずれは揃っている")
		XCTAssertEqual(thrown(s, x2: 19, y2: 10), [], "4.5 マス")
		XCTAssertEqual(thrown(s, x2: 18, y2: 11), [], "4マス＋半マスずれ＝直線の距離が4を超える")
		XCTAssertEqual(thrown(s, x2: 12, y2: 12), [], "斜めの隣")
		XCTAssertEqual(thrown(s, x2: 11, y2: 11), [], "重なっている＝向きが決まらない")
	}

	func test_次の槍は間隔が空いてから_投げても歩き続ける_触れても痛くない() {
		let s = stage(["F......"])
		let h = hero(s, x2: 8, y2: 0)
		var f = EnemyField(stage: s, rules: rules)
		var times: [Int] = [], moves = 0, arrived = 0
		for i in 1...60 {
			now += rules.tickMs
			for e in f.tick(now: now, hero: h) {
				switch e {
				case .threwSpear: times.append(now)
				case .moved: (moves, arrived) = (moves + 1, i)
				default: XCTFail("槍のほかの攻撃は無い：\(e)")
				}
			}
		}
		XCTAssertEqual(times.count, 3)
		for (a, b) in zip(times, times.dropFirst()) { XCTAssertEqual(b - a, rules.enemies["F"]!.spear!.cooldownMs) }
		XCTAssertEqual(moves, 6, "4マス先の勇者の隣まで3マス歩く")
		XCTAssertEqual(arrived, 12, "1刻み目に投げても足は止まらない（2刻みで半マス）")
		XCTAssertEqual(f.enemies[0].pos, HalfPos(x2: 6, y2: 0))
	}

	func test_槍は0_8マス先から1刻み0_75マスずつ飛び_盤の外で消える() {
		let s = stage(["......"])
		var shots = EnemyShots()
		shots.fire(from: HalfPos(x2: 0, y2: 0), dx: 1, dy: 0, speed: 1.5, atk: 3)
		// 勇者は関係ない所（盤の外の下）に置く
		let h = hero(s, x2: 0, y2: 8)
		var xs: [Double] = []
		for _ in 0..<20 {
			if case let .moved(m)? = shots.tick(hero: h, blockedBy: walls).first { xs.append(m.x) }
		}
		for (x, want) in zip(xs, [1.55, 2.3, 3.05, 3.8, 4.55, 5.3]) { XCTAssertEqual(x, want, accuracy: 1e-9) }
		XCTAssertEqual(xs.count, 6)
		XCTAssertEqual(shots.items, [])
	}

	func test_槍は勇者に当たって消え_半マス横へずれれば避けられる() {
		let s = stage(["......", "......", "......"])
		func fly(heroY2: Int) -> [String] {
			var shots = EnemyShots(), all: [EnemyShots.Event] = []
			let id = shots.fire(from: HalfPos(x2: 0, y2: 2), dx: 1, dy: 0, speed: 1.5, atk: 3).id
			for _ in 0..<12 { all += shots.tick(hero: hero(s, x2: 6, y2: heroY2), blockedBy: walls) }
			return all.compactMap {
				switch $0 {
				case .moved: return nil
				case let .hitHero(atk): return "当たり\(atk)"
				case let .removed(shot): return shot.id == id ? "消えた" : "別の槍"
				case .blocked: return "防いだ"
				}
			}
		}
		XCTAssertEqual(fly(heroY2: 2), ["当たり3", "消えた"])
		XCTAssertEqual(fly(heroY2: 3), ["消えた"], "0.5 マスのずれは当たらない")
		XCTAssertEqual(fly(heroY2: 1), ["消えた"])
	}

	func test_速い槍も勇者をすり抜けない() {
		let s = stage([String(repeating: ".", count: 12)])
		for x2 in 2...20 {
			var shots = EnemyShots(), hit = false
			shots.fire(from: HalfPos(x2: 0, y2: 0), dx: 1, dy: 0, speed: 5, atk: 1)
			for _ in 0..<8 where shots.tick(hero: hero(s, x2: x2, y2: 0), blockedBy: walls).contains(.hitHero(atk: 1)) { hit = true }
			XCTAssertTrue(hit, "勇者の列 \(Double(x2) / 2)")
		}
	}

	func test_壁と壊せる壁で止まり_山と水は飛び越える() {
		XCTAssertEqual(Set(walkRules.shotWalls).count, 2)
		func reaches(_ mid: String) -> Bool {
			let s = stage(["..\(mid).."])
			var shots = EnemyShots(), hit = false
			shots.fire(from: HalfPos(x2: 0, y2: 0), dx: 1, dy: 0, speed: 1.5, atk: 1)
			for _ in 0..<8 where shots.tick(hero: hero(s, x2: 8, y2: 0), blockedBy: Set(walkRules.shotWalls)).contains(.hitHero(atk: 1)) { hit = true }
			return hit
		}
		for w in walkRules.shotWalls { XCTAssertFalse(reaches(w), w) }
		for t in [".", "M", "t", "~"] { XCTAssertTrue(reaches(t), t) }
	}

	func test_騎士は木の剣4振りで倒れる() {
		let s = stage(["F."])
		var f = EnemyField(stage: s, rules: rules)
		let h = Walker(stage: s, rules: walk, x2: 2, y2: 0, dir: .left)
		let kills = (0..<4).map { _ in f.strike(by: h, atk: rules.swords[0].atk, reach: rules.swordReach, now: now)?.killed }
		XCTAssertEqual(kills, [false, false, false, true])
	}

	func test_実データ_9_12に騎士が2体いる() throws {
		let s = try XCTUnwrap(map.layers["field"]?.stages["9,12"])
		let knights = EnemyField(stage: s, rules: rules).enemies.filter { $0.meta.spear != nil }
		XCTAssertEqual(knights.map(\.id), ["4,5", "4,7"])
	}
}
