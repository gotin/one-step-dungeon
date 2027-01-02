// 段18の番人：ポーズ画面の地図（ChartImage・HeldCharts）と並べ方（PauseLayout）。
//   ① 床の地図とコンパスが見つかる（実データ＝全部の層）・拾った物はその層だけで効く・2度は拾えない
//   ② 見取り図：行っていない画面は真っ黒・行った画面と今いる画面だけ色が付く・枠は今いる画面
//   ③ 部屋の格子：今いる部屋／行った部屋／行っていない部屋の色・ボスの「!」はコンパスを持ってから・入口の門・通路の口
//   ④ 並べ方：全機種で、押す物が 44pt 以上・重ならない・島に掛からない・地図が枠に収まる
//   ⑤ 地図の説明を出しているあいだは、道具と操作の切り替えを押せない

import XCTest
@testable import BladeOfLumia

final class PauseTests: XCTestCase {
	private func load<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
		let url = try XCTUnwrap(Bundle(for: GameScene.self).url(forResource: name, withExtension: "json"))
		return try JSONDecoder().decode(type, from: Data(contentsOf: url))
	}

	func test_実データ_床の地図とコンパスを踏むと見つかる() throws {
		let map = try load(MapFile.self, "map"), rules = try load(WalkRules.self, "rules"), file = try load(ChartsFile.self, "maps")
		var held = HeldCharts(), compasses = 0
		for (id, layer) in map.layers {
			for s in layer.stages.values {
				for r in 0..<s.rows {
					for c in 0..<s.cols where [rules.mapItem, rules.compassItem].contains(s.tiles[r][c]) {
						let w = Walker(stage: s, rules: rules, row: r, col: c)
						let item = try XCTUnwrap(FloorItems.chart(under: w, rules: rules, picked: []))
						XCTAssertEqual([item.r, item.c], [r, c])
						XCTAssertEqual(item.kind, s.tiles[r][c] == rules.mapItem ? .map : .compass)
						XCTAssertNil(FloorItems.chart(under: w, rules: rules, picked: ["\(r),\(c)"]))
						held.add(item.kind, layer: id)
						if item.kind == .compass { compasses += 1 }
					}
				}
			}
		}
		XCTAssertEqual(held.maps, Set(file.layers.keys), "地図が拾える層には、描くデータがある")
		XCTAssertEqual(held.maps.count, 10)
		XCTAssertEqual(compasses, 9)
		XCTAssertFalse(held.compasses.contains("field"))
	}

	func test_見取り図は行った所だけ見える() throws {
		let file = ChartsFile(colors: ["#112233", "#aabbcc"], layers: ["field": .init(title: "地図", glance: [
			"3,5": [0, 0, 0, 1], "4,5": [1, 1, 1, 1], "3,6": [0, 1, 1, 0], "4,6": [1, 0, 1, 0],
		], rooms: nil, boss: nil)])
		let m = try XCTUnwrap(ChartImage(file, layer: "field", stage: "4,6", rows: 2, cols: 2, visited: ["3,5"], compass: true))
		XCTAssertEqual([m.pixels.width, m.pixels.height], [4, 4])
		let rows = (0..<4).map { y in (0..<4).map { m.pixels.color($0, y) } }
		let a = "#112233", b = "#aabbcc", k = "#000000"
		XCTAssertEqual(rows, [[a, a, k, k], [a, b, k, k], [k, k, b, a], [k, k, b, a]])
		XCTAssertEqual(m.here, .init(x: 2, y: 2, w: 2, h: 2))
		XCTAssertFalse(m.showsBoss)
		XCTAssertNil(ChartImage(file, layer: "cave_1", stage: "0,0", rows: 2, cols: 2, visited: [], compass: false))
	}

	func test_部屋の格子の色と印() throws {
		func room(_ right: Bool = false, _ left: Bool = false, entrance: Bool = false) -> ChartsFile.Room {
			.init(right: right, down: false, left: left, up: false, entrance: entrance)
		}
		// 左から：ボス・行っていない・行った・今いる・入口
		let file = ChartsFile(colors: [], layers: ["d": .init(title: "地図", glance: nil, rooms: [
			"0,0": room(), "1,0": room(true), "2,0": room(false, true), "3,0": room(), "4,0": room(entrance: true),
		], boss: "0,0")])
		func image(_ stage: String, compass: Bool) throws -> ChartImage {
			try XCTUnwrap(ChartImage(file, layer: "d", stage: stage, rows: 10, cols: 12, visited: ["2,0"], compass: compass))
		}
		/// 部屋 i の左上の隅の色
		func corner(_ m: ChartImage, _ i: Int) -> String { m.pixels.color(3 + i * 27, 3) }
		let m = try image("3,0", compass: false)
		XCTAssertEqual([m.pixels.width, m.pixels.height], [5 * 27 + 3, 30])
		XCTAssertEqual((0..<5).map { corner(m, $0) }, ["#1a2a38", "#1a2a38", "#3a5060", "#80c0f0", "#3f7a4a"])
		XCTAssertEqual(m.pixels.color(3 + 4 * 27 + 8, 3 + 9), "#e8f4e0", "入口の門")
		XCTAssertFalse(m.showsBoss)
		XCTAssertNil(m.here)
		// 通路の口＝部屋のあいだの3点の真ん中だけ（1,0 と 2,0 のあいだ）
		XCTAssertEqual(m.pixels.color(3 + 27 + 25, 15), "#3a5060")
		XCTAssertEqual(m.pixels.color(3 + 27 + 25, 5), "#0a0e12")
		XCTAssertEqual(m.pixels.color(3 + 25, 15), "#0a0e12", "口の無い所は塞がっている")

		let c = try image("3,0", compass: true)
		XCTAssertEqual(corner(c, 0), "#c04040")
		XCTAssertEqual(c.pixels.color(3 + 11, 3 + 6), "#ffffff", "ボスの「!」")
		XCTAssertTrue(c.showsBoss)
		// ボスの部屋・入口に居るときも、今いる部屋の色が勝つ
		XCTAssertEqual(corner(try image("0,0", compass: true), 0), "#80c0f0")
		XCTAssertEqual(corner(try image("4,0", compass: true), 4), "#80c0f0")
	}

	private let phones: [(size: CGSize, inset: CGFloat)] = [
		(CGSize(width: 667, height: 375), 0), (CGSize(width: 812, height: 375), 50), (CGSize(width: 844, height: 390), 47),
		(CGSize(width: 874, height: 402), 62), (CGSize(width: 912, height: 420), 68), (CGSize(width: 956, height: 440), 62),
	]

	func test_押す物は44pt以上で重ならず_島に掛からない() {
		for (size, inset) in phones {
			let safe = CGRect(x: inset, y: 0, width: size.width - inset * 2, height: size.height)
			for n in 0...6 {
				let l = PauseLayout(size: size, inset: inset, toolCount: n)
				XCTAssertTrue(safe.contains(l.box), "\(size)")
				let all: [(CGRect, PauseLayout.Hit)] = [(l.tabs[.items]!, .tab(.items)), (l.tabs[.map]!, .tab(.map)), (l.close, .close), (l.controlStyle, .controlStyle)]
					+ l.slots.enumerated().map { ($0.element, .tool($0.offset)) }
				for (i, a) in all.enumerated() {
					XCTAssertTrue(l.box.contains(a.0), "\(size) \(a.1)")
					XCTAssertGreaterThanOrEqual(min(a.0.width, a.0.height), 44, "\(size) \(a.1)")
					XCTAssertEqual(l.hit(CGPoint(x: a.0.midX, y: a.0.midY), tab: .items), a.1)
					for b in all[(i + 1)...] { XCTAssertFalse(a.0.intersects(b.0), "\(size) \(a.1) と \(b.1)") }
				}
				for s in l.slots { XCTAssertTrue(l.tools.contains(s), "\(size) 道具が装備の側へはみ出す") }
			}
		}
	}

	func test_目的地の一覧が地図の右に収まる() throws {
		let map = try load(MapFile.self, "map"), file = try load(ChartsFile.self, "maps")
		let field = try XCTUnwrap(ChartImage(file, layer: "field", stage: map.startPos.stage, rows: 10, cols: 12, visited: [], compass: false))
		XCTAssertNotNil(map.layers["field"])
		for (size, inset) in phones {
			let l = PauseLayout(size: size, inset: inset, toolCount: 0), px: CGFloat = size.width == 667 ? 2 : 3
			let k = l.chartScale(field.pixels.width, field.pixels.height, screenScale: px)
			let area = l.markList(chartRight: l.content.minX + 2 + CGFloat(field.pixels.width) * k)
			XCTAssertTrue(l.content.contains(area), "\(size)")
			// いちばん長い名前（11文字）と点と矢印が入る幅
			XCTAssertGreaterThanOrEqual(area.width, 185, "\(size)")
			XCTAssertGreaterThanOrEqual(l.markRows, 5, "\(size)")
			XCTAssertLessThanOrEqual(CGFloat(l.markRows) * PauseLayout.markRow, area.height, "\(size)")
		}
	}

	func test_地図を見ている間は道具を押せない() {
		let l = PauseLayout(size: phones[3].size, inset: phones[3].inset, toolCount: 2)
		XCTAssertEqual(l.hit(CGPoint(x: l.slots[0].midX, y: l.slots[0].midY), tab: .map), .nothing)
		XCTAssertEqual(l.hit(CGPoint(x: l.controlStyle.midX, y: l.controlStyle.midY), tab: .map), .nothing)
		XCTAssertEqual(l.hit(CGPoint(x: l.close.midX, y: l.close.midY), tab: .map), .close)
	}

	func test_実データ_どの層の地図も枠に収まる() throws {
		let map = try load(MapFile.self, "map"), file = try load(ChartsFile.self, "maps")
		for id in file.layers.keys {
			let stages = try XCTUnwrap(map.layers[id]?.stages)
			for stage in stages.keys {
				guard id != "field" || stage == map.startPos.stage else { continue }
				let m = try XCTUnwrap(ChartImage(file, layer: id, stage: stage, rows: 10, cols: 12, visited: [], compass: true), "\(id) \(stage)")
				for (size, inset) in phones {
					let l = PauseLayout(size: size, inset: inset, toolCount: 0), px: CGFloat = size.width == 667 ? 2 : 3
					let k = l.chartScale(m.pixels.width, m.pixels.height, screenScale: px)
					XCTAssertLessThanOrEqual(CGFloat(m.pixels.height) * k, l.content.height, "\(id) \(size)")
					XCTAssertLessThanOrEqual(CGFloat(m.pixels.width) * k + 150, l.content.width, "\(id) \(size)")
					XCTAssertGreaterThanOrEqual(k, 1.3, "\(id) \(size) 小さすぎて読めない")
					XCTAssertEqual((k * px).rounded(), k * px, accuracy: 0.001, "点の幅が画素にそろう")
				}
			}
		}
	}
}
