// 番人：盤面の絵のコマ送り（Board.swift）。状態で絵が決まる物（レバー・燭台）は止まり、ほかは回る。

import SpriteKit
import XCTest
@testable import BladeOfLumia

final class BoardTests: XCTestCase {
	private func board(_ obj: String, _ extra: String = "") throws -> (BoardNode, SpriteAtlas) {
		let json = #"{"looks":[{"obj":["\#(obj)","\#(obj)"],"stateful":0\#(extra)}],"stages":{"s":{"rows":1,"cols":1,"cells":[[0]]}}}"#
		let file = try JSONDecoder().decode(CellsFile.self, from: Data(json.utf8))
		let atlas = try SpriteAtlas(bundle: Bundle(for: GameScene.self))
		let stage = try XCTUnwrap(file.stages["s"])
		return (BoardNode(stage: stage, looks: file.looks, atlas: atlas, cell: 32), atlas)
	}

	private func assertFrames(_ obj: String, _ extra: String, _ want: [Int], line: UInt = #line) throws {
		let (b, atlas) = try board(obj, extra)
		let node = try XCTUnwrap(b.objNode(r: 0, c: 0))
		XCTAssert(node.texture === atlas.texture(obj, palette: obj, frame: want[0]), "始めのコマ", line: line)
		for clock in 0..<12 {
			b.setAnimFrame(clock)
			XCTAssert(node.texture === atlas.texture(obj, palette: obj, frame: want[clock % want.count]), "時計 \(clock)", line: line)
		}
	}

	func test_指定の無い絵は全コマを回す() throws {
		try assertFrames("key", "", [0, 1])
	}

	func test_状態で決まる絵は止まる() throws {
		try assertFrames("lever", #","objFrames":[0]"#, [0])
	}

	func test_点いた燭台は炎のコマだけ回す() throws {
		try assertFrames("torch", #","objFrames":[1,2]"#, [1, 2])
	}
}
