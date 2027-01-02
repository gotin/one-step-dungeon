// 段19の番人：鍵と鍵扉（KeyRing.swift・StageTravel・BoardNode・WalletNode）。Web 版 player.js tryOpenDoor・collectDoorRun・
// handleTileEvent の KEY、game.js arrivalTileBlocked と同じか。
//   ① 鍵のセルに乗ると見つかる・拾った鍵と、まだ現れていない鍵は見つからない
//   ② 鍵が無ければ開かない・あれば1個減って、つながった扉がまとめて開いて歩ける（離れた扉は閉じたまま）
//   ③ 進める向き・扉の無い壁では鍵を使わない
//   ④ 開いた扉は画面ごと（同じ位置でも別の画面の扉は閉じたまま）・開いた扉では2個目を使わない
//   ⑤ 隣の画面の閉じた扉には着けない・開いていれば着ける（切った茂みも同じ）・水の上の物は開いていても着けない
//   ⑥ 実データ：第1ダンジョン 0,1 の2マスの扉は鍵1個で開き、上のボスの部屋へ抜けられる
//   ⑦ 開いた扉は開いた絵になる・作り直しても開いたまま
//   ⑧ 財布と鍵の数は、どの機種でも左の空きに収まる

import SpriteKit
import XCTest
@testable import BladeOfLumia

final class KeyDoorTests: XCTestCase {
	private let rules = WalkRules(footSolid: ["#"], closedAtStart: ["u"], door: "D", water: "~", arrivalWall: [], keyItem: "K")

	private func stage(_ rows: [String], bg: [String: String]? = nil) -> MapFile.Stage {
		MapFile.Stage(rows: rows.count, cols: rows[0].count, tiles: rows.map { $0.map(String.init) }, bgTiles: bg)
	}

	private func load<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
		let url = try XCTUnwrap(Bundle(for: GameScene.self).url(forResource: name, withExtension: "json"))
		return try JSONDecoder().decode(type, from: Data(contentsOf: url))
	}

	func test_鍵に乗ると見つかる_拾った鍵と現れていない鍵は見つからない() {
		let w = Walker(stage: stage(["...", "..K"]), rules: rules, row: 1, col: 2)
		XCTAssertEqual(FloorItems.key(under: w, rules: rules, picked: [], hidden: []), "1,2")
		XCTAssertNil(FloorItems.key(under: w, rules: rules, picked: ["1,2"], hidden: []))
		XCTAssertNil(FloorItems.key(under: w, rules: rules, picked: [], hidden: ["1,2"]))
		XCTAssertNil(FloorItems.key(under: Walker(stage: w.stage, rules: rules, row: 0, col: 2), rules: rules, picked: [], hidden: []))
	}

	func test_鍵1個でつながった扉がまとめて開く() {
		let s = stage(["DD#D", "....", "...."])
		var w = Walker(stage: s, rules: rules, row: 1, col: 0), ring = KeyRing()
		XCTAssertEqual(ring.tryOpen(w, .up, in: "a", door: "D"), .noKey)
		XCTAssertFalse(w.step(.up))
		ring.add()
		XCTAssertEqual(ring.tryOpen(w, .up, in: "a", door: "D"), .opened(["0,0", "0,1"]))
		XCTAssertEqual(ring.count, 0)
		w.cleared = ring.opened(in: "a")
		XCTAssertEqual(w.cleared, ["0,0", "0,1"])
		XCTAssertTrue(w.step(.up))
	}

	func test_進める向きと壁では鍵を使わない() {
		let w = Walker(stage: stage(["D#", "..", ".."]), rules: rules, row: 1, col: 1)
		var ring = KeyRing()
		ring.add()
		for d in [Dir.up, .left, .down, .right] { XCTAssertEqual(ring.tryOpen(w, d, in: "a", door: "D"), .noDoor, "\(d)") }
		XCTAssertEqual(ring.count, 1)
	}

	func test_開いた扉は画面ごと_2個目を使わない() {
		var w = Walker(stage: stage(["D", "."]), rules: rules, row: 1, col: 0)
		var ring = KeyRing()
		ring.add()
		ring.add()
		XCTAssertEqual(ring.tryOpen(w, .up, in: "a", door: "D"), .opened(["0,0"]))
		XCTAssertEqual(ring.opened(in: "b"), [])
		w.cleared = ring.opened(in: "a")
		XCTAssertEqual(ring.tryOpen(w, .up, in: "a", door: "D"), .noDoor)
		XCTAssertEqual(ring.count, 1)
	}

	func test_隣の画面の扉は_開いていれば着ける() {
		let here = stage(["...", "...", "..."])
		let layer = MapFile.Layer(stages: ["0,0": here, "1,0": stage(["D..", "u..", "u.."], bg: ["2,0": "~"])])
		func land(_ row: Int, _ open: Set<String>) -> StageTravel.Result? {
			var w = Walker(stage: here, rules: rules, row: row, col: 2)
			w.step(.right)
			w.step(.right)
			return StageTravel(layer: layer, rules: rules) { $0 == "1,0" ? open : [] }.resolve(stageKey: "0,0", walker: w)
		}
		for row in 0..<3 { XCTAssertEqual(land(row, []), .pushBack(x2: 4, y2: row * 2), "閉じている・行\(row)") }
		for row in 0..<2 { XCTAssertEqual(land(row, ["\(row),0"]), .move(stage: "1,0", x2: 0, y2: row * 2), "開いている・行\(row)") }
		XCTAssertEqual(land(2, ["2,0"]), .pushBack(x2: 4, y2: 4), "下地の水には着けない")
	}

	func test_実データ_第1ダンジョンのボスの扉() throws {
		let map = try load(MapFile.self, "map"), rules = try load(WalkRules.self, "rules")
		let d1 = try XCTUnwrap(map.layers["dungeon_1"])
		var w = Walker(stage: try XCTUnwrap(d1.stages["0,1"]), rules: rules, row: 2, col: 5), ring = KeyRing()
		XCTAssertFalse(w.step(.up))
		ring.add()
		XCTAssertEqual(ring.tryOpen(w, .up, in: "dungeon_1/0,1", door: rules.door), .opened(["1,5", "1,6"]))
		w.cleared = ring.opened(in: "dungeon_1/0,1")
		for _ in 0..<5 { XCTAssertTrue(w.step(.up)) }
		XCTAssertEqual(StageTravel(layer: d1, rules: rules).resolve(stageKey: "0,1", walker: w), .move(stage: "0,0", x2: 10, y2: 18))
	}

	func test_開いた扉は開いた絵になる() throws {
		let cells = try CellsFile.load(bundle: Bundle(for: GameScene.self)), atlas = try SpriteAtlas(bundle: Bundle(for: GameScene.self))
		let s = try XCTUnwrap(cells.stages["dungeon_1/0,1"])
		let b = BoardNode(stage: s, looks: cells.looks, atlas: atlas, cell: 32)
		func check(_ b: BoardNode, _ name: String, line: UInt = #line) {
			XCTAssert(b.objNode(r: 1, c: 5)?.texture === atlas.texture(name, palette: "door", flipX: false), line: line)
			XCTAssert(b.objNode(r: 1, c: 6)?.texture === atlas.texture(name, palette: "door", flipX: true), line: line)
		}
		check(b, "doorL")
		b.openDoor(r: 1, c: 5)
		b.openDoor(r: 1, c: 6)
		check(b, "doorLopen")
		check(BoardNode(stage: s, looks: cells.looks, atlas: atlas, cell: 32, opened: ["1,5", "1,6"]), "doorLopen")
	}

	func test_財布と鍵は左の空きに収まる() throws {
		let wallet = WalletNode(atlas: try SpriteAtlas(bundle: Bundle(for: GameScene.self)))
		wallet.show(9999, keys: 0)
		let alone = wallet.width
		wallet.show(9999, keys: 10)
		XCTAssertGreaterThan(wallet.width, alone)
		XCTAssertLessThanOrEqual(wallet.width, ScreenLayout.minSide)
	}
}
