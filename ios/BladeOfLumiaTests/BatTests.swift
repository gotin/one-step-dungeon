// 段15の番人：コウモリ群（タイル ξ）の飛び方。Web 版 game/enemy-ai.js enemyZigzagFly・game/passable.js の 'air' と同じか。
//   ① 進む跡が Web 版と1手も違わない（3か所の置き場所・半マスの勇者も）
//   ② 下地の水・tiles の水・溶岩・空は越える。壁・穴・閉じた門は越えない。巡回兵は水を越えない
//   ③ 絵は勇者が左に居るときだけ反転する（横向きの絵を持つ敵だけ）
//   ④ 実データ：第1ダンジョンの 2,3 に4体・3,3 に6体。3,3 の泉の上からも、土手道の勇者まで全部届く
//   ⑤ 木の剣1振りで倒れ、体当たりはハート半分
// ①の期待値は、Web 版の関数を enemy-ai.js から取り出して動かした跡（2027-01-02・始まりの時刻 10000）。
// Web 版の飛び方か数値（speed・zigzag）を変えたら取り直す。

import XCTest
@testable import BladeOfLumia

final class BatTests: XCTestCase {
	private var rules: CombatRules!
	private var walk: WalkRules!
	private var map: MapFile!

	override func setUpWithError() throws {
		func load<T: Decodable>(_ t: T.Type, _ name: String) throws -> T {
			let url = try XCTUnwrap(Bundle(for: GameScene.self).url(forResource: name, withExtension: "json"))
			return try JSONDecoder().decode(t, from: Data(contentsOf: url))
		}
		rules = try load(CombatRules.self, "combat")
		walk = try load(WalkRules.self, "rules")
		map = try load(MapFile.self, "map")
	}

	private func stage(_ rows: [String], bg: [String: String]? = nil) -> MapFile.Stage {
		MapFile.Stage(rows: rows.count, cols: rows[0].count, tiles: rows.map { $0.map(String.init) }, bgTiles: bg)
	}

	/// 予告が始まる（＝勇者に届いた）か limit 刻みまで進める。通った位置を返す
	private func fly(_ s: MapFile.Stage, to h: Walker, only id: String? = nil, limit: Int) -> (path: [HalfPos], reached: Bool) {
		let all = EnemyField(stage: s, rules: rules).enemies.map(\.id)
		var f = EnemyField(stage: s, rules: rules, defeated: Set(all.filter { id != nil && $0 != id }))
		var path: [HalfPos] = [], now = 10_000
		for _ in 0..<limit {
			now += rules.tickMs
			let before = f.enemies[0].pos
			let events = f.tick(now: now, hero: h)
			if f.enemies[0].pos != before { path.append(f.enemies[0].pos) }
			if events.contains(where: { if case .windupStarted = $0 { true } else { false } }) { return (path, true) }
		}
		return (path, false)
	}

	private let webPaths: [(r: Int, c: Int, heroY2: Int, heroX2: Int, path: String)] = [
		(r: 1, c: 3, heroY2: 16, heroX2: 8, path: "7,2 7,3 6,3 6,4 6,5 6,6 6,7 6,8 6,9 6,10 6,11 6,12 7,12 7,13"),
		(r: 5, c: 0, heroY2: 8, heroX2: 26, path: "0,9 1,9 1,8 2,8 2,7 3,7 3,8 4,8 4,9 5,9 5,10 6,10 7,10 8,10 8,9 9,9 9,8 10,8 10,7 11,7 11,6 12,6 12,7 13,7 13,8 14,8 14,9 15,9 15,10 16,10 16,9 17,9 17,8 18,8 18,7 19,7 19,6 20,6 21,6 22,6 22,7"),
		(r: 8, c: 14, heroY2: 13, heroX2: 4, path: "28,15 27,15 27,14 26,14 26,15 25,15 24,15 23,15 22,15 21,15 20,15 19,15 18,15 17,15 17,14 16,14 16,13 15,13 15,12 14,12 14,11 13,11 13,12 12,12 12,13 11,13 11,14 10,14 10,15 9,15 9,14 8,14 8,13 7,13"),
	]

	func test_進む跡がWeb版と同じ() {
		for w in webPaths {
			var rows = Array(repeating: Array(repeating: ".", count: 16), count: 10)
			rows[w.r][w.c] = "ξ"
			let s = stage(rows.map { $0.joined() })
			let got = fly(s, to: Walker(stage: s, rules: walk, x2: w.heroX2, y2: w.heroY2, dir: .down), limit: 60)
			XCTAssertEqual(got.path.map { "\($0.x2),\($0.y2)" }.joined(separator: " "), w.path, "置き場所 \(w.r),\(w.c)")
		}
	}

	func test_水と溶岩と空は越え_壁と穴と閉じた門は越えない() {
		func reaches(_ enemy: String, _ tile: String, bg: Bool = false) -> Bool {
			let s = stage(Array(repeating: ".....\(bg ? "." : tile).....", count: 3).enumerated().map { $0 == 1 ? enemy + $1.dropFirst() : $1 },
						  bg: bg ? ["0,5": tile, "1,5": tile, "2,5": tile] : nil)
			return fly(s, to: Walker(stage: s, rules: walk, row: 1, col: 9), limit: 300).reached
		}
		XCTAssertEqual(walk.airOver.count, 3)
		for t in walk.airOver { XCTAssertTrue(reaches("ξ", t), "越える \(t)") }
		XCTAssertTrue(reaches("ξ", "~", bg: true), "下地の水")
		for t in ["#", "x", "T", "D"] { XCTAssertFalse(reaches("ξ", t), "越えない \(t)") }
		XCTAssertTrue(reaches("C", "."))
		XCTAssertFalse(reaches("C", "~", bg: true), "歩く敵は水を越えない")
	}

	func test_絵は勇者が左に居るときだけ反転する() {
		let f = EnemyField(stage: stage(["..ξ..", "..C.."]), rules: rules)
		XCTAssertEqual([3, 4, 5].map { f.enemies[0].facesLeft(toward: HalfPos(x2: $0, y2: 0)) }, [true, false, false])
		XCTAssertFalse(f.enemies[1].facesLeft(toward: HalfPos(x2: 0, y2: 2)), "正面の絵の敵")
	}

	func test_実データ_第1ダンジョンのコウモリは全部届く() throws {
		let d = try XCTUnwrap(map.layers["dungeon_1"])
		XCTAssertEqual(EnemyField(stage: try XCTUnwrap(d.stages["2,3"]), rules: rules).enemies.count, 4)
		let nest = try XCTUnwrap(d.stages["3,3"])
		let bats = EnemyField(stage: nest, rules: rules).enemies
		XCTAssertEqual(bats.count, 6)
		for b in bats {
			XCTAssertTrue(fly(nest, to: Walker(stage: nest, rules: walk, row: 5, col: 5), only: b.id, limit: 200).reached, b.id)
		}
	}

	func test_木の剣1振りで倒れ_体当たりはハート半分() {
		let s = stage(["ξ."])
		var f = EnemyField(stage: s, rules: rules)
		let h = Walker(stage: s, rules: walk, x2: 2, y2: 0, dir: .left)
		var hits: [EnemyField.Event] = []
		for i in 1...6 { hits += f.tick(now: 10_000 + i * rules.tickMs, hero: h).filter { if case .hitHero = $0 { true } else { false } } }
		XCTAssertEqual(hits, [.hitHero(atk: 1)])
		XCTAssertEqual(rules.hpPerHeart, 2)
		XCTAssertEqual(f.strike(by: h, atk: rules.swords[0].atk, reach: rules.swordReach, now: 20_000)?.killed, true)
	}
}
