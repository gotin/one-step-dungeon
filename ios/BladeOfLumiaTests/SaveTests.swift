// 段20の番人：遊びの記録（SaveData.swift）。
//   ① 全部の欄が、書いて読み戻しても同じ
//   ② 記録が無ければ nil・壊れた記録は消さずに別名で残す・消したら無い
//   ③ 最初の版の記録（文字列で固定）が読める・無い欄は既定の値になる
//   ④ 歩くだけ・体力が減るだけでは進み具合は同じ。画面を移る・物が増えると違う
//   ⑤ 記録の位置から始まる（開けた扉の上でも）。立てない位置・無い画面・盤の外なら始めの場所
//   ⑥ はじめからは確かめてから・やめると戻る

import XCTest
@testable import BladeOfLumia

final class SaveTests: XCTestCase {
	private var store: SaveStore!
	private let rules = WalkRules(footSolid: ["#"], closedAtStart: [], door: "D", water: "~", arrivalWall: [])

	override func setUp() { store = SaveStore(folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)) }
	override func tearDown() { try? FileManager.default.removeItem(at: store.folder) }

	private var map: MapFile {
		let st = MapFile.Stage(rows: 2, cols: 3, tiles: [[".", "#", "D"], [".", ".", "."]], bgTiles: nil)
		return MapFile(startPos: .init(layer: "f", stage: "0,0", row: 1, col: 1), layers: ["f": .init(stages: ["0,0": st, "1,0": st])])
	}

	private func full() throws -> SaveData {
		let potion = try JSONDecoder().decode([String: ToolRules].self, from: Data(#"{"p":{"name":"薬","heal":5,"max":2,"sprite":"p","pal":"p"},"q":{"name":"大","heal":9,"max":1,"sprite":"q","pal":"q"}}"#.utf8))
		var s = SaveData()
		s.place = .init(layer: "f", stage: "1,0", x2: 3, y2: 2, dir: .left)
		var h = HeroHealth(maxHp: 8)
		_ = h.takeDamage(3, now: 0, invincibleMs: 0)
		s.health = h
		_ = s.sword.equip(1)
		_ = s.gear.equipArmor(1)
		_ = s.gear.equipShield(0)
		s.gear.hasBoots = true
		_ = s.heartPieces.add(perHeart: 4)
		_ = s.tools.add("p", potion)
		_ = s.tools.add("q", potion)
		_ = s.tools.select(1)
		s.keys.add(2)
		_ = s.keys.tryOpen(Walker(stage: map.layers["f"]!.stages["0,0"]!, rules: rules, row: 1, col: 2), .up, in: "f/0,0", door: "D")
		s.charts.add(.map, layer: "f")
		s.charts.add(.compass, layer: "d")
		s.story.keys = ["item:shield"]
		s.story.marks.commit([Mark(layer: "f", stage: "1,0", label: "村", kind: "town")])
		s.rupees = 42
		s.visited = ["f/0,0"]
		s.cutBushes = ["f/0,0": ["1,1"]]
		s.pickedItems = ["f/0,0": ["1,2"]]
		s.openedChests = ["f/1,0": ["0,0"]]
		s.appeared = ["f/1,0": ["0,1"]]
		s.defeats.moved(to: "f/0,0", isField: true, respawnMoves: 8)
		s.defeats.record("1,1", in: "f/0,0")
		let lever = MapFile.Stage(rows: 1, cols: 2, tiles: [[".", "Y"]], bgTiles: nil)
		_ = s.switches.hit(by: Walker(stage: lever, rules: rules, x2: 0, y2: 0, dir: .right), in: "f/0,0", rules.switches)
		let stone = MapFile.Stage(rows: 1, cols: 3, tiles: [[".", "*", "S"]], bgTiles: nil)
		var w = Walker(stage: stone, rules: rules, row: 0, col: 0)
		_ = s.stones.push(&w, .right, in: "f/2,0", rules)
		s.brokenWalls = ["f/0,0": ["0,1"]]
		return s
	}

	func test_書いて読み戻すと同じ() throws {
		let s = try full()
		XCTAssertTrue(store.write(s))
		let back = try XCTUnwrap(store.load())
		XCTAssertEqual(back, s)
		XCTAssertEqual(back.health?.hp, 5)
		XCTAssertEqual(back.tools.active, "q")
		XCTAssertEqual(back.keys.count, 1)
		XCTAssertEqual(back.keys.opened(in: "f/0,0"), ["0,2"])
		XCTAssertEqual(back.defeats.stageMoves, 1)
		XCTAssertEqual(back.defeats.defeated(in: "f/0,0"), ["1,1"])
		// 1つでも欄を書き忘れると、既定の値のまま残る
		let a = Mirror(reflecting: back).children, b = Dictionary(uniqueKeysWithValues: Mirror(reflecting: SaveData()).children.map { ($0.label!, "\($0.value)") })
		for c in a { XCTAssertNotEqual("\(c.value)", b[c.label!], "試す値が既定のまま: \(c.label!)") }
	}

	func test_壊れた記録は別名で残す() throws {
		XCTAssertNil(store.load())
		store.write(SaveData())
		XCTAssertNotNil(store.load())
		try Data("{\"rupees\":\"x\"}".utf8).write(to: store.folder.appending(path: "save.json"))
		XCTAssertNil(store.load())
		XCTAssertEqual(try String(contentsOf: store.folder.appending(path: "save-broken.json"), encoding: .utf8), "{\"rupees\":\"x\"}")
		store.write(SaveData())
		store.delete()
		XCTAssertNil(store.load())
	}

	func test_最初の版の記録が読める() throws {
		let v1 = #"{"place":{"layer":"f","stage":"1,0","x2":3,"y2":2,"dir":"left"},"health":{"maxHp":8,"hp":5},"sword":{"tier":1},"gear":{"armorTier":1,"shieldTier":0,"hasBoots":true},"heartPieces":{"count":1},"tools":{"ids":["p","q"],"counts":{"p":1,"q":1},"active":"q"},"keys":{"count":1,"doors":{"f/0,0":["0,2"]}},"charts":{"maps":["f"],"compasses":["d"]},"story":{"keys":["item:shield"],"marks":{"items":[{"layer":"f","stage":"1,0","label":"村","kind":"town"}],"selected":"f:1,0"}},"rupees":42,"visited":["f/0,0"],"cutBushes":{"f/0,0":["1,1"]},"pickedItems":{"f/0,0":["1,2"]},"openedChests":{"f/1,0":["0,0"]},"appeared":{"f/1,0":["0,1"]},"defeats":{"defeated":{"f/0,0":["1,1"]},"lastKillMove":{"f/0,0":1},"stageMoves":1}}"#
		var want = try full()
		want.switches = SwitchLog()   // 段21 で足した欄
		want.stones = StoneLog()   // 段22 で足した欄
		want.brokenWalls = [:]   // 段23 で足した欄
		XCTAssertEqual(try JSONDecoder().decode(SaveData.self, from: Data(v1.utf8)), want)
		XCTAssertEqual(try JSONDecoder().decode(SaveData.self, from: Data("{}".utf8)), SaveData())
	}

	func test_進み具合が変わったか() throws {
		let s = try full()
		var t = s
		t.place = .init(layer: "f", stage: "1,0", x2: 0, y2: 0, dir: .up)
		_ = t.health?.takeDamage(1, now: 0, invincibleMs: 0)
		XCTAssertTrue(t.sameProgress(as: s))
		t.place = .init(layer: "f", stage: "0,0", x2: 0, y2: 0, dir: .up)
		XCTAssertFalse(t.sameProgress(as: s))
		t = s
		t.rupees += 1
		XCTAssertFalse(t.sameProgress(as: s))
	}

	func test_記録の位置から始まる() throws {
		var s = SaveData()
		func at(_ stage: String, _ x2: Int, _ y2: Int) throws -> [String] {
			s.place = .init(layer: "f", stage: stage, x2: x2, y2: y2, dir: .left)
			let g = try XCTUnwrap(s.walker(in: map, rules: rules))
			return [g.stage, "\(g.walker.x2),\(g.walker.y2)", g.walker.dir.rawValue]
		}
		let start = ["0,0", "2,2", "down"]
		XCTAssertEqual(try at("1,0", 1, 2), ["1,0", "1,2", "left"])
		XCTAssertEqual(try at("1,0", 2, 0), start, "壁の中")
		XCTAssertEqual(try at("9,9", 0, 0), start, "無い画面")
		XCTAssertEqual(try at("1,0", -1, 2), start, "盤の外")
		XCTAssertEqual(try at("1,0", 4, 0), start, "閉じた扉の中")
		s.keys = try full().keys
		XCTAssertEqual(try at("0,0", 4, 0), ["0,0", "4,0", "left"], "開けた扉の上")
	}

	func test_はじめからは確かめてから() {
		var m = TitleMenu()
		XCTAssertEqual(m.press(0), .resume)
		XCTAssertNil(m.press(1))
		XCTAssertTrue(m.confirming)
		XCTAssertEqual(m.selected, 0, "確かめる画面では「やめる」から")
		XCTAssertNil(m.press(0))
		XCTAssertFalse(m.confirming)
		_ = m.press(1)
		XCTAssertEqual(m.press(1), .restart)
	}
}
