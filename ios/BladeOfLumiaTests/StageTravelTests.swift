// 段5の番人：画面の端から隣の画面へ移る決まり（StageTravel）。Web 版 game/game.js checkStageTransition と同じか。
//   ① 上へ半マス出たら、上の画面（行 -1）の最下行へ移る。横の位置（半マスのずれも）は持ち越す
//   ② 下・右は1マス出たときに移る（Web 版の y >= rows・x >= cols）
//   ③ 着地の足元が立てない物（木・水の下地・スイッチ）なら移らずに境界へ戻す
//   ④ 隣の画面が無ければ境界へ戻す
//   ⑤ 始めの画面（field 7,14）の実データ：行2 を東へ出ると 8,14 の列0 に着き、西へ半マスで戻れる
// 歯の確認（2027-01-01）：arrivalIsWall を常に false にすると③が赤・着地の行/列を持ち越す版にすると①②③⑤が赤。

import XCTest
@testable import BladeOfLumia

final class StageTravelTests: XCTestCase {
	private let rules = WalkRules(footSolid: ["M", "t"], closedAtStart: ["u"], door: "D", water: "~", arrivalWall: ["Y"])

	private func stage(_ rows: [String], bg: [String: String]? = nil) -> MapFile.Stage {
		MapFile.Stage(rows: rows.count, cols: rows[0].count, tiles: rows.map { $0.map(String.init) }, bgTiles: bg)
	}

	/// 2×2 に並んだ 3×3 の画面（"0,0" "1,0" / "0,1"）。"1,1" は無い
	private func layer(_ overrides: [String: MapFile.Stage] = [:]) -> MapFile.Layer {
		var stages = ["0,0": stage(["...", "...", "..."]), "1,0": stage(["...", "...", "..."]), "0,1": stage(["...", "...", "..."])]
		for (k, v) in overrides { stages[k] = v }
		return MapFile.Layer(stages: stages)
	}

	func test_上へ半マス出たら上の画面の最下行へ_横のずれは持ち越す() {
		let travel = StageTravel(layer: layer(), rules: rules)
		var w = Walker(stage: stage(["...", "...", "..."]), rules: rules, row: 0, col: 1)
		w.step(.right)                  // 列 1.5
		XCTAssertNil(travel.resolve(stageKey: "0,1", walker: w))
		w.step(.up)                     // 行 -0.5＝上へ出た
		XCTAssertEqual(travel.resolve(stageKey: "0,1", walker: w), .move(stage: "0,0", x2: 3, y2: 4))
	}

	func test_下と右は1マス出たときに移る() {
		let travel = StageTravel(layer: layer(), rules: rules)
		var w = Walker(stage: stage(["...", "...", "..."]), rules: rules, row: 2, col: 1)
		w.step(.down)                   // 行 2.5
		XCTAssertNil(travel.resolve(stageKey: "0,0", walker: w))
		w.step(.down)                   // 行 3
		XCTAssertEqual(travel.resolve(stageKey: "0,0", walker: w), .move(stage: "0,1", x2: 2, y2: 0))
		var r = Walker(stage: stage(["...", "...", "..."]), rules: rules, row: 1, col: 2)
		r.step(.right)
		XCTAssertNil(travel.resolve(stageKey: "0,0", walker: r))
		r.step(.right)
		XCTAssertEqual(travel.resolve(stageKey: "0,0", walker: r), .move(stage: "1,0", x2: 0, y2: 2))
	}

	func test_着地の足元に立てない物があれば境界へ戻す() {
		// 右の画面の列0：行0 は木・行1 の下地は水・行2 はスイッチ（部屋の中では踏めるが着地はできない）
		let travel = StageTravel(layer: layer(["1,0": stage(["t..", "...", "Y.."], bg: ["1,0": "~"])]), rules: rules)
		for row in 0..<3 {
			var w = Walker(stage: stage(["...", "...", "..."]), rules: rules, row: row, col: 2)
			w.step(.right)
			w.step(.right)
			XCTAssertEqual(travel.resolve(stageKey: "0,0", walker: w), .pushBack(x2: 4, y2: row * 2), "行\(row)")
		}
	}

	func test_隣の画面が無ければ境界へ戻す() {
		let travel = StageTravel(layer: layer(), rules: rules)
		var w = Walker(stage: stage(["...", "...", "..."]), rules: rules, row: 0, col: 1)
		w.step(.up)
		XCTAssertEqual(travel.resolve(stageKey: "0,0", walker: w), .pushBack(x2: 2, y2: 0))
	}

	func test_始めの画面の実データ_東の端から8_14へ() throws {
		let bundle = Bundle(for: GameScene.self)
		let map = try JSONDecoder().decode(MapFile.self, from: Data(contentsOf: XCTUnwrap(bundle.url(forResource: "map", withExtension: "json"))))
		let rules = try JSONDecoder().decode(WalkRules.self, from: Data(contentsOf: XCTUnwrap(bundle.url(forResource: "rules", withExtension: "json"))))
		let field = try XCTUnwrap(map.layers["field"])
		let travel = StageTravel(layer: field, rules: rules)
		// 7,14 の行2 は "M.@....tt..."＝列9〜11 が草。列9 から東へ6歩（半マス×6＝列12）で1マス出る
		let start = try XCTUnwrap(field.stages["7,14"])
		var w = Walker(stage: start, rules: rules, row: 2, col: 9)
		for _ in 0..<6 { XCTAssertTrue(w.step(.right)) }
		XCTAssertEqual(travel.resolve(stageKey: "7,14", walker: w), .move(stage: "8,14", x2: 0, y2: 4))
		// 着いた先（8,14 の列0）から西へ半マスで戻る＝7,14 の最右列へ
		var back = Walker(stage: try XCTUnwrap(field.stages["8,14"]), rules: rules, x2: 0, y2: 4, dir: .left)
		XCTAssertTrue(back.step(.left))
		XCTAssertEqual(travel.resolve(stageKey: "8,14", walker: back), .move(stage: "7,14", x2: (start.cols - 1) * 2, y2: 4))
	}
}
