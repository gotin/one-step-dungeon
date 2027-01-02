// 段18-2の番人：目的地の印（MapMarks・MarkGuide・MarkScroll）と、地図に描く点。
//   ① 会話の印は新しい物を選ぶ・教え直しでは選び替えない／村の印は空のときだけ選ぶ
//   ② ↑↓ は「選択なし」を含めて回る・ほかの層の印は数えない
//   ③ 8方向の矢印と距離の段（手で書いた表）
//   ④ 一覧は選んだ行が見える所へ送る
//   ⑤ 地図の点は行っていない画面にも出る

import XCTest
@testable import BladeOfLumia

final class MarksTests: XCTestCase {
	private func mark(_ stage: String, _ label: String = "x", layer: String = "field") -> Mark {
		Mark(layer: layer, stage: stage, label: label, kind: "town")
	}

	func test_選び方() {
		var m = MapMarks()
		XCTAssertEqual(m.commit([mark("1,1"), mark("2,2")]).count, 2)
		XCTAssertEqual(m.selected, "field:2,2", "最後に教わった物を選ぶ")
		m.select("field:1,1")
		XCTAssertEqual(m.commit([mark("2,2", "新しい名前")]), [])
		XCTAssertEqual(m.selected, "field:1,1", "教え直しでは選び替えない")
		XCTAssertEqual(m.items.map(\.label), ["x", "新しい名前"])
		XCTAssertTrue(m.grant(mark("3,3")))
		XCTAssertEqual(m.selected, "field:1,1", "村の印は選び替えない")
		m.select("")
		XCTAssertFalse(m.grant(mark("3,3")))
		XCTAssertEqual(m.selected, "field:3,3", "何も選んでいなければ選ぶ")
		m.select("")
		m.commit([mark("1,1")])
		XCTAssertEqual(m.selected, "field:1,1")
		m.select("field:9,9")
		XCTAssertEqual(m.selected, "field:1,1", "無い印は選べない")
	}

	func test_上下で回る() {
		var m = MapMarks()
		XCTAssertFalse(m.step(1, layer: "field"))
		m.commit([mark("1,1"), mark("2,2"), mark("0,0", layer: "cave")])
		m.select("")
		XCTAssertEqual((0..<4).map { _ in _ = m.step(1, layer: "field"); return m.selected }, ["field:1,1", "field:2,2", "", "field:1,1"])
		XCTAssertTrue(m.step(-1, layer: "field"))
		XCTAssertEqual(m.selected, "")
	}

	func test_実データ_矢印と距離の段() throws {
		let file = try load(TalkFile.self, "talks")
		func g(_ to: String) -> String {
			MarkGuide(from: "7,7", to: to, bands: file.markBands).map { "\($0.arrow)\($0.band)" } ?? "-"
		}
		XCTAssertEqual(["7,7", "8,7", "9,9", "7,10", "1,13", "7,0", "14,0", "0,7", "0,0", "-"].map(g),
					   ["◎here", "→near", "↘mid", "↓mid", "↙far", "↑far", "↗distant", "←far", "↖distant", "-"])
		XCTAssertEqual(file.fieldMapMark.id, "field:7,14")
		for t in file.stages.values.flatMap(\.values) {
			for m in t.marks + t.variants.flatMap({ $0.marks ?? [] }) { XCTAssertNotNil(file.markColors[m.kind], m.label) }
		}
	}

	func test_一覧の送り() {
		var s = MarkScroll()
		s.show(7, count: 10, visible: 4)
		XCTAssertEqual(s.top, 4)
		s.show(5, count: 10, visible: 4)
		XCTAssertEqual(s.top, 4, "見えていれば動かさない")
		s.show(0, count: 10, visible: 4)
		XCTAssertEqual(s.top, 0)
		s.move(99, count: 10, visible: 4)
		XCTAssertEqual(s.top, 6)
		s.move(-99, count: 3, visible: 4)
		XCTAssertEqual(s.top, 0)
	}

	func test_地図の点は行っていない画面にも出る() throws {
		let file = ChartsFile(colors: ["#112233"], layers: ["field": .init(title: "地図", glance: [
			"0,0": Array(repeating: 0, count: 120), "1,0": Array(repeating: 0, count: 120),
		], rooms: nil, boss: nil)])
		let m = try XCTUnwrap(ChartImage(file, layer: "field", stage: "0,0", rows: 10, cols: 12, visited: [], compass: false,
										  dots: [("1,0", "#ff6060")]))
		// 画面の真ん中の5点＝(12+4, 3)〜(12+8, 7)・まわり1点が暗い縁
		XCTAssertEqual([m.pixels.color(16, 3), m.pixels.color(20, 7)], ["#ff6060", "#ff6060"])
		XCTAssertEqual([m.pixels.color(15, 2), m.pixels.color(21, 8)], ["#0a1418", "#0a1418"])
		XCTAssertEqual(m.pixels.color(22, 5), "#000000")
	}

	private func load<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
		let url = try XCTUnwrap(Bundle(for: GameScene.self).url(forResource: name, withExtension: "json"))
		return try JSONDecoder().decode(type, from: Data(contentsOf: url))
	}
}
