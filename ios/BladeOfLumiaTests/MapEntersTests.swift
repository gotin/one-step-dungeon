// 段14の番人：入口から別の層へ出入りする決まり（EntersFile）。Web 版 game/game.js checkStageTransition の MAP_ENTER と同じか。
//   ① 実データ：草原の洞窟（field 6,13 の (8,8)）へ西から歩いて入り、着いた所から出ると元の入口へ戻る
//   ② 着いてから 1.5 秒は入らない・ちょうど 1.5 秒で入れる
//   ③ 条件で隠れている入口には入れない（field 6,13 の (6,11)・9,15 の (8,10)）
//   ④ 入口のセルに居るか＝半マス手前（左・上の半分）から入り、半マス過ぎると外れる
//   ⑤ 実データ：すべての行き先が実在し、着いたセルに立てて、どこかへ1歩動ける。動けない所は、隣が開く物
//      （鍵扉・門＝塔の上り階段など、自分で開けて通った後に戻ってくる所）に限る
// 歯の確認（2027-01-02）：待ち時間を見ない・隠れた入口を通す・セルを切り捨てで決める・行と列を取り違える → それぞれ②・③・④・①が赤

import XCTest
@testable import BladeOfLumia

final class MapEntersTests: XCTestCase {
	private func load<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
		let url = try XCTUnwrap(Bundle(for: GameScene.self).url(forResource: name, withExtension: "json"))
		return try JSONDecoder().decode(type, from: Data(contentsOf: url))
	}

	private func at(_ x2: Int, _ y2: Int) -> Walker {
		let s = MapFile.Stage(rows: 5, cols: 5, tiles: Array(repeating: Array(repeating: ".", count: 5), count: 5), bgTiles: nil)
		return Walker(stage: s, rules: WalkRules(footSolid: [], closedAtStart: [], door: "D", water: "~", arrivalWall: []), x2: x2, y2: y2, dir: .right)
	}

	private let cave = EntersFile.Dest(layer: "cave", stage: "0,0", row: 1, col: 1)
	private func file(hidden: [String] = []) -> EntersFile {
		EntersFile(cooldownMs: 1500, stages: ["f/0,0": ["2,2": cave]], hidden: ["f/0,0": hidden])
	}

	func test_実データ_草原の洞窟へ入って出る() throws {
		let map = try load(MapFile.self, "map"), rules = try load(WalkRules.self, "rules"), enters = try load(EntersFile.self, "enters")
		let field = try XCTUnwrap(map.layers["field"]?.stages["6,13"])
		var w = Walker(stage: field, rules: rules, row: 8, col: 6)
		var found: EntersFile.Dest?
		for _ in 0..<4 where found == nil {
			XCTAssertTrue(w.step(.right))
			found = enters.destination(under: w, in: "field/6,13", now: 0, closedUntil: 0)
		}
		let d = try XCTUnwrap(found)
		XCTAssertEqual(d, .init(layer: "dungeon_1", stage: "1,3", row: 7, col: 2))
		let room = try XCTUnwrap(map.layers[d.layer]?.stages[d.stage])
		let inside = Walker(stage: room, rules: rules, row: d.row, col: d.col)
		XCTAssertEqual(enters.destination(under: inside, in: "dungeon_1/1,3", now: 1500, closedUntil: 1500),
					   .init(layer: "field", stage: "6,13", row: 8, col: 8))
	}

	func test_着いてしばらくは入り直さない() {
		XCTAssertNil(file().destination(under: at(4, 4), in: "f/0,0", now: 2499, closedUntil: 2500))
		XCTAssertEqual(file().destination(under: at(4, 4), in: "f/0,0", now: 2500, closedUntil: 2500), cave)
		XCTAssertNil(file().destination(under: at(4, 4), in: "f/1,0", now: 2500, closedUntil: 0), "ほかの画面の入口")
	}

	func test_隠れている入口には入れない() throws {
		XCTAssertNil(file(hidden: ["2,2"]).destination(under: at(4, 4), in: "f/0,0", now: 0, closedUntil: 0))
		let enters = try load(EntersFile.self, "enters")
		for (id, cell) in [("field/6,13", "6,11"), ("field/9,15", "8,10")] {
			XCTAssertNotNil(enters.stages[id]?[cell], id)
			XCTAssertTrue(enters.hiddenCells(in: id).contains(cell), id)
		}
		XCTAssertFalse(enters.hiddenCells(in: "field/6,13").contains("8,8"), "草原の洞窟は始めから見えている")
	}

	func test_半マスの位置でどのセルに居るか() {
		func hit(_ x2: Int, _ y2: Int) -> Bool { file().destination(under: at(x2, y2), in: "f/0,0", now: 0, closedUntil: 0) != nil }
		XCTAssertEqual([2, 3, 4, 5].map { hit($0, 4) }, [false, true, true, false])
		XCTAssertEqual([2, 3, 4, 5].map { hit(4, $0) }, [false, true, true, false])
	}

	func test_実データ_すべての行き先に立てて動ける() throws {
		let map = try load(MapFile.self, "map"), rules = try load(WalkRules.self, "rules"), enters = try load(EntersFile.self, "enters")
		var count = 0
		for (id, cells) in enters.stages {
			for (cell, d) in cells {
				let at = "\(id) (\(cell)) → \(d.layer)/\(d.stage)"
				let st = try XCTUnwrap(map.layers[d.layer]?.stages[d.stage], at)
				let w = Walker(stage: st, rules: rules, row: d.row, col: d.col)
				XCTAssertTrue(w.canStand(x2: w.x2, y2: w.y2), at)
				let canMove = Dir.allCases.contains { var n = w; return n.step($0) && n.step($0) }
				let opens = Set(rules.closedAtStart + [rules.door])
				let besideDoor = Dir.allCases.contains {
					let r = d.row + $0.delta.dy, c = d.col + $0.delta.dx
					return st.tiles.indices.contains(r) && st.tiles[r].indices.contains(c) && opens.contains(st.tiles[r][c])
				}
				XCTAssertTrue(canMove || besideDoor, "\(at)：着いた所から動けない")
				count += 1
			}
		}
		XCTAssertGreaterThan(count, 40)
	}
}
