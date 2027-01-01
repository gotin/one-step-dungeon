// 段6の番人：剣の決まり（Sword・SwordClock）。Web 版 game/combat.js swordAttack / frontCell / cutBush と同じか。
//   ① 目の前のセル＝1マス先。半マスずれて立つと、下・右は1マス半先・上・左は半マス先（Web 版 toTileIndex の丸め）
//   ② 茂みを切れる／もう切った茂み・茂みでないセル・盤の外は切らない／水に立つ葦は刈れない
//   ③ 切った茂みは歩ける（Walker.cleared）
//   ④ 構え 240ms の間は構えている・連打の間隔は 360ms（Web 版の 180ms・300ms を tick に丸めた値）
//   ⑤ 実データ：field 8,14 の (4,6) の茂みを (4,5) から右向きに切ると、東へ歩ける
// 歯の確認（2027-01-01）：frontCell の +1（丸め）を外すと①が赤・cut の水の判定を外すと②が赤・
//   cellWalkable の cleared を外すと③⑤が赤・cooldown を poseSeconds にすると④が赤。

import XCTest
@testable import BladeOfLumia

final class SwordTests: XCTestCase {
	private let rules = WalkRules(footSolid: ["M", "t"], closedAtStart: ["u"], door: "D", water: "~", arrivalWall: ["Y"], bush: "u")

	private func stage(_ rows: [String], bg: [String: String]? = nil) -> MapFile.Stage {
		MapFile.Stage(rows: rows.count, cols: rows[0].count, tiles: rows.map { $0.map(String.init) }, bgTiles: bg)
	}

	private func front(_ w: Walker) -> [Int] { let f = Sword.frontCell(w); return [f.r, f.c] }

	func test_目の前のセル_半マスずれると下右は1マス半先_上左は半マス先() {
		let s = stage([".....", ".....", ".....", ".....", "....."])
		var w = Walker(stage: s, rules: rules, row: 2, col: 2)
		for (d, want) in [(Dir.up, [1, 2]), (.down, [3, 2]), (.left, [2, 1]), (.right, [2, 3])] {
			w.dir = d
			XCTAssertEqual(front(w), want, "\(d)")
		}
		// 行 2.5・列 2.5 に立つ（Web 版 y=2.5：下＝floor(3.5+0.5)=4・上＝floor(1.5+0.5)=2）
		w = Walker(stage: s, rules: rules, x2: 5, y2: 5, dir: .down)
		XCTAssertEqual(front(w), [4, 3])
		w.dir = .up
		XCTAssertEqual(front(w), [2, 3])
		w.dir = .right
		XCTAssertEqual(front(w), [3, 4])
		w.dir = .left
		XCTAssertEqual(front(w), [3, 2])
	}

	func test_茂みを切る_切れない物() {
		let s = stage(["u.u"], bg: ["0,2": "~"])
		XCTAssertEqual(Sword.cut(stage: s, rules: rules, cleared: [], r: 0, c: 0), .cut)
		XCTAssertEqual(Sword.cut(stage: s, rules: rules, cleared: ["0,0"], r: 0, c: 0), .nothing, "もう切った")
		XCTAssertEqual(Sword.cut(stage: s, rules: rules, cleared: [], r: 0, c: 1), .nothing, "茂みでない")
		XCTAssertEqual(Sword.cut(stage: s, rules: rules, cleared: [], r: 0, c: 2), .reedInWater, "水に立つ葦")
		XCTAssertEqual(Sword.cut(stage: s, rules: rules, cleared: [], r: -1, c: 0), .nothing, "盤の外")
	}

	func test_切った茂みは歩ける() {
		var w = Walker(stage: stage([".u."]), rules: rules, row: 0, col: 0)
		XCTAssertFalse(w.step(.right))
		w.cleared.insert("0,1")
		XCTAssertTrue(w.step(.right))
		XCTAssertTrue(w.step(.right))
		XCTAssertEqual(w.col, 1)
	}

	func test_構えの窓と連打の間隔() {
		var clock = SwordClock()
		XCTAssertTrue(clock.trySwing(at: 10))
		XCTAssertTrue(clock.posing(at: 10.2))
		XCTAssertFalse(clock.posing(at: 10.25))
		XCTAssertFalse(clock.trySwing(at: 10.3), "360ms 経つまでは振れない")
		XCTAssertTrue(clock.trySwing(at: 10.36))
	}

	func test_実データ_8_14の茂みを切って東へ歩ける() throws {
		let bundle = Bundle(for: GameScene.self)
		let map = try JSONDecoder().decode(MapFile.self, from: Data(contentsOf: XCTUnwrap(bundle.url(forResource: "map", withExtension: "json"))))
		let rules = try JSONDecoder().decode(WalkRules.self, from: Data(contentsOf: XCTUnwrap(bundle.url(forResource: "rules", withExtension: "json"))))
		let s = try XCTUnwrap(map.layers["field"]?.stages["8,14"])
		// 8,14 の行4 は "....α.uBM..."＝列6 が茂み
		var w = Walker(stage: s, rules: rules, row: 4, col: 5)
		XCTAssertFalse(w.step(.right), "切る前は茂みで止まる")
		XCTAssertEqual(front(w), [4, 6])
		XCTAssertEqual(Sword.cut(stage: s, rules: rules, cleared: w.cleared, r: 4, c: 6), .cut)
		w.cleared.insert("4,6")
		XCTAssertTrue(w.step(.right))
		XCTAssertTrue(w.step(.right))
		XCTAssertEqual(w.col, 6)
	}
}
