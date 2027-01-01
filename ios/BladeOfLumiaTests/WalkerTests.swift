// 段4の番人：歩く決まり（Walker）。Web 版 game/passable.js の isPassable と同じ規則か。
//   ① 1歩＝半マス・押した向きへ向く（進めなくても向きは変わる）
//   ② 木・山・人・看板の上には立てない。半マスずれた位置では2セルとも歩けるときだけ進める
//   ③ 水は tiles でも bgTiles（下地）でも立てない
//   ④ 始めの画面（field 7,14）の実データ：開始 (2,2) から北は山で止まる・東へは歩ける
// 歯の確認（2027-01-01）：canStand の「重なる2セル目」を見ない版にすると4本とも赤（盤の端・木・水・実データのどれも半マスずれた位置で2セル目を見ている）。

import XCTest
@testable import BladeOfLumia

final class WalkerTests: XCTestCase {
	private let rules = WalkRules(footSolid: ["M", "t", "a", "i"], closedAtStart: ["u"], door: "D", water: "~", arrivalWall: ["Y"])

	private func stage(_ rows: [String], bg: [String: String]? = nil) -> MapFile.Stage {
		MapFile.Stage(rows: rows.count, cols: rows[0].count, tiles: rows.map { $0.map(String.init) }, bgTiles: bg)
	}

	func test_一歩は半マスで向きも変わる() {
		var w = Walker(stage: stage(["...", "...", "..."]), rules: rules, row: 1, col: 1)
		XCTAssertTrue(w.step(.right))
		XCTAssertEqual(w.col, 1.5)
		XCTAssertEqual(w.dir, .right)
		XCTAssertTrue(w.step(.right))
		XCTAssertEqual(w.col, 2.0)
		// 盤の外（画面の端）へは出られる＝行き先は StageTravel が決める（段5）
		XCTAssertNil(w.exit)
		XCTAssertTrue(w.step(.right))
		XCTAssertEqual(w.col, 2.5)
		XCTAssertNil(w.exit)          // 右は1マス出たときに出口（Web 版 x >= cols）
		XCTAssertTrue(w.step(.right))
		XCTAssertEqual(w.exit, .right)
	}

	func test_木の手前で止まり半マスずれた位置は2セルとも見る() {
		var w = Walker(stage: stage([".t.", "...", "..."]), rules: rules, row: 2, col: 1)
		XCTAssertTrue(w.step(.up))   // (1.5, 1)＝行1と行2に重なる
		XCTAssertTrue(w.step(.up))   // (1, 1)
		XCTAssertFalse(w.step(.up))  // 行0 は木
		XCTAssertEqual(w.row, 1.0)
		XCTAssertEqual(w.dir, .up)
		// 横に半マスずれると、上の行は (0,0) と (0,1)＝木を含む＝上がれない
		var w2 = Walker(stage: stage(["..t", "...", "..."]), rules: rules, row: 1, col: 1)
		XCTAssertTrue(w2.step(.right))  // col 1.5＝列1と列2
		XCTAssertFalse(w2.step(.up))    // (0.5 行)＝行0 の列2 が木
		XCTAssertTrue(w2.step(.left))
		XCTAssertTrue(w2.step(.up))     // 列1だけ＝行0 の列1 は歩ける
	}

	func test_水は下地でも立てない_閉じた開閉タイルも() {
		var w = Walker(stage: stage(["...", "...", "..."], bg: ["1,2": "~"]), rules: rules, row: 1, col: 0)
		XCTAssertTrue(w.step(.right))
		XCTAssertTrue(w.step(.right))
		XCTAssertFalse(w.step(.right))  // 列2 の下地は水
		var w2 = Walker(stage: stage([".u."]), rules: rules, row: 0, col: 0)
		XCTAssertFalse(w2.step(.right)) // 茂み（始めは閉じている）
	}

	func test_始めの画面の実データ() throws {
		let bundle = Bundle(for: GameScene.self)
		let map = try JSONDecoder().decode(MapFile.self, from: Data(contentsOf: XCTUnwrap(bundle.url(forResource: "map", withExtension: "json"))))
		let rules = try JSONDecoder().decode(WalkRules.self, from: Data(contentsOf: XCTUnwrap(bundle.url(forResource: "rules", withExtension: "json"))))
		let st = try XCTUnwrap(map.layers["field"]?.stages["7,14"])
		var w = Walker(stage: st, rules: rules, row: 2, col: 2)
		// 北へ：行1 は草・行0 は山＝行1 で止まる
		while w.step(.up) {}
		XCTAssertEqual(w.row, 1.0)
		// 東へ：行1 の列5 が木（"M....t1ttt.."）＝列4 で止まる
		while w.step(.right) {}
		XCTAssertEqual(w.col, 4.0)
	}
}
