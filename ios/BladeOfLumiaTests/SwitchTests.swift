// 段21の番人：スイッチ類と門（Switches.swift・StageTravel・BoardNode・ChestsFile・SaveData）。Web 版 conditions.js refreshGates・
// player.js toggleSwitch / setActiveColor / checkSwitchOff・combat.js hitSwitch と同じか。
//   ① レバーは叩くたびに入／切。つながりの先だけが開く・複数のスイッチがつながる門は、どれか1つが入なら開く
//   ② 床ボタンは乗っている間だけ。ボタンのある画面の門は全部のボタンで開き、つながりは潮の門にだけ効く
//   ③ 色スイッチは叩いた色の門だけを開く・同じ色をもう一度叩いても変わらない
//   ④ 閉じる門に半分でも重なっていたら切り替わらない
//   ⑤ 半マス先のスイッチを先に叩く・届かない物は叩かない
//   ⑥ 画面ごとに覚える・隣の画面の開いた門には着ける
//   ⑦ スイッチで現れる物・開いた門の上の記録から始まる
//   ⑧ 絵：開いた門は消えて床の色・水門は枠が残る・閉じると戻る・スイッチは2コマ目
//   ⑨ 実データ：第1ダンジョン 0,2 のレバーで門が開いて奥へ抜けられる

import SpriteKit
import XCTest
@testable import BladeOfLumia

final class SwitchTests: XCTestCase {
	private let rules = WalkRules(footSolid: ["#"], closedAtStart: ["T", "=", "(", ")"], door: "D", water: "~", arrivalWall: ["Y", "[", "]"])
	private var t: SwitchTiles { rules.switches }

	private func stage(_ rows: [String], _ links: [(String, String)] = []) -> MapFile.Stage {
		MapFile.Stage(rows: rows.count, cols: rows[0].count, tiles: rows.map { $0.map(String.init) }, bgTiles: nil,
					  links: links.map { .init(switchId: $0.0, gateId: $0.1) })
	}

	private func at(_ s: MapFile.Stage, _ x2: Int, _ y2: Int, _ d: Dir) -> Walker { Walker(stage: s, rules: rules, x2: x2, y2: y2, dir: d) }

	func test_レバーは叩くたびに替わり_つながりの先だけ開く() {
		let s = stage(["Y.T", "Y.T", "..="], [("0,0", "0,2"), ("1,0", "0,2"), ("1,0", "2,2")])
		let up = at(s, 2, 0, .left), low = at(s, 2, 2, .left)
		var log = SwitchLog()
		XCTAssertEqual(log.openGates(in: "a", s, t), [])
		XCTAssertEqual(log.hit(by: up, in: "a", t), .switched)
		XCTAssertEqual(log.openGates(in: "a", s, t), ["0,2"])
		XCTAssertEqual(log.hit(by: low, in: "a", t), .switched)
		XCTAssertEqual(log.openGates(in: "a", s, t), ["0,2", "2,2"])
		XCTAssertEqual(log.hit(by: up, in: "a", t), .switched)
		XCTAssertEqual(log.openGates(in: "a", s, t), ["0,2", "2,2"], "もう1本が入のあいだは開いたまま")
		XCTAssertEqual(log.hit(by: low, in: "a", t), .switched)
		XCTAssertEqual(log.openGates(in: "a", s, t), [])
	}

	func test_床ボタンは乗っている間だけ() {
		let one = stage(["S.T", "..T"]), two = stage(["S.T", "S.="], [("0,0", "0,2"), ("0,0", "1,2")])
		let log = SwitchLog()
		XCTAssertEqual(SwitchLog.pressed(by: at(one, 0, 0, .down), t), ["0,0"])
		XCTAssertEqual(SwitchLog.pressed(by: at(one, 2, 0, .down), t), [])
		XCTAssertEqual(SwitchLog.pressed(by: at(one, -1, 0, .down), t), ["0,0"], "半マス外へ出た途中")
		XCTAssertEqual(SwitchLog.pressed(by: at(one, -2, 0, .down), t), [], "盤の外")
		XCTAssertEqual(log.openGates(in: "a", one, t, pressed: ["0,0"]), ["0,2", "1,2"])
		XCTAssertEqual(log.openGates(in: "a", one, t), [])
		XCTAssertEqual(log.openGates(in: "a", two, t, pressed: ["0,0"]), ["1,2"], "門は全部のボタン・潮の門はつながり")
		XCTAssertEqual(log.openGates(in: "a", two, t, pressed: ["0,0", "1,0"]), ["0,2", "1,2"])
	}

	func test_色スイッチは叩いた色の門だけ開く() {
		let s = stage(["[.(", "].)"])
		var log = SwitchLog()
		for _ in 0..<2 {
			XCTAssertEqual(log.hit(by: at(s, 2, 0, .left), in: "a", t), .switched)
			XCTAssertEqual(log.openGates(in: "a", s, t), ["0,2"])
			XCTAssertEqual(log.lit(in: "a", s, t, pressed: []), ["0,0"])
		}
		XCTAssertEqual(log.hit(by: at(s, 2, 2, .left), in: "a", t), .switched)
		XCTAssertEqual(log.openGates(in: "a", s, t), ["1,2"])
		XCTAssertEqual(log.lit(in: "a", s, t, pressed: []), ["1,0"])
	}

	func test_閉じる門に重なっていたら替わらない() {
		let lever = stage(["YT.."], [("0,0", "0,1")]), color = stage(["](.", "[.."])
		var log = SwitchLog()
		_ = log.hit(by: at(lever, 2, 0, .left), in: "a", t)
		_ = log.hit(by: at(color, 2, 2, .left), in: "b", t)
		let before = log
		for x2 in [2, 3] {
			XCTAssertEqual(log.hit(by: at(lever, x2, 0, .left), in: "a", t), x2 == 2 ? .denied : .nothing)
			XCTAssertEqual(log, before)
		}
		XCTAssertEqual(log.hit(by: at(color, 2, 0, .left), in: "b", t), .denied)
		XCTAssertEqual(log.hit(by: at(color, 2, 1, .left), in: "b", t), .switched, "目の前は赤＝もう赤なので何も閉じない")
		XCTAssertEqual(log, before)
		// 半マスだけ門に掛かって叩く
		let half = stage(["Y..", "T.."], [("0,0", "1,0")])
		_ = log.hit(by: at(half, 2, 0, .left), in: "c", t)
		XCTAssertEqual(log.hit(by: at(half, 0, 1, .up), in: "c", t), .denied)
	}

	func test_半マス先を先に叩く() {
		let s = stage(["Y.Y.Y"])
		func hit(_ x2: Int, _ d: Dir) -> Set<String> {
			var log = SwitchLog()
			_ = log.hit(by: at(s, x2, 0, d), in: "a", t)
			return log.on(in: "a", pressed: [])
		}
		XCTAssertEqual(hit(2, .right), ["0,2"])
		XCTAssertEqual(hit(3, .right), ["0,2"], "半分重なったスイッチ")
		XCTAssertEqual(hit(2, .left), ["0,0"])
		XCTAssertEqual(hit(2, .down), [])
		// 半マス先と1マス先の両方がスイッチ＝近い方
		let pair = stage([".YY"])
		var log = SwitchLog()
		_ = log.hit(by: at(pair, 1, 0, .right), in: "a", t)
		XCTAssertEqual(log.on(in: "a", pressed: []), ["0,1"])
	}

	func test_画面ごとに覚える_隣の開いた門に着ける() {
		let here = stage(["..", ".."]), next = stage(["T.Y"], [("0,2", "0,0")])
		let layer = MapFile.Layer(stages: ["0,0": here, "1,0": next])
		var log = SwitchLog()
		func land() -> StageTravel.Result? {
			StageTravel(layer: layer, rules: rules) { [log, t] k in log.openGates(in: "f/\(k)", layer.stages[k]!, t) }.resolve(stageKey: "0,0", walker: at(here, 4, 0, .right))
		}
		XCTAssertEqual(land(), .pushBack(x2: 2, y2: 0))
		_ = log.hit(by: at(next, 2, 0, .right), in: "f/0,0", t)
		XCTAssertEqual(land(), .pushBack(x2: 2, y2: 0), "別の画面のレバー")
		_ = log.hit(by: at(next, 2, 0, .right), in: "f/1,0", t)
		XCTAssertEqual(land(), .move(stage: "1,0", x2: 0, y2: 0))

		var save = SaveData()
		save.switches = log
		save.place = .init(layer: "f", stage: "1,0", x2: 0, y2: 0, dir: .left)
		let map = MapFile(startPos: .init(layer: "f", stage: "0,0", row: 1, col: 1), layers: ["f": layer])
		XCTAssertEqual(save.walker(in: map, rules: rules)?.stage, "1,0", "開いた門の上の記録")
		save.switches = SwitchLog()
		XCTAssertEqual(save.walker(in: map, rules: rules)?.stage, "0,0")
	}

	func test_スイッチで現れる物() {
		let f = ChestsFile(stages: [:], killAll: [:], switchOn: ["a": ["1,1": "0,0", "2,2": "0,0", "3,3": "0,5"]])
		XCTAssertEqual(f.appearing(in: "a", on: ["0,0"], appeared: ["2,2"]), ["1,1"])
		XCTAssertEqual(f.appearing(in: "a", on: [], appeared: []), [])
		XCTAssertEqual(f.appearing(in: "b", on: ["0,0"], appeared: []), [])
	}

	func test_門とスイッチの絵() throws {
		let json = ##"{"looks":[{"base":"#1a2c40","openBase":"#1a2228","obj":["gateG","gateG"],"stateful":1},{"obj":["water","frozenTide"],"openObj":["sluiceFrame","frozenTide"],"stateful":1},{"obj":["lever","lever"],"objFrames":[0],"stateful":1}],"stages":{"s":{"rows":1,"cols":3,"cells":[[0,1,2]]}}}"##
		let file = try JSONDecoder().decode(CellsFile.self, from: Data(json.utf8))
		let atlas = try SpriteAtlas(bundle: Bundle(for: GameScene.self))
		let b = BoardNode(stage: try XCTUnwrap(file.stages["s"]), looks: file.looks, atlas: atlas, cell: 32)
		let frame = try XCTUnwrap(atlas.texture("sluiceFrame", palette: "frozenTide"))
		func seen(_ c: Int) -> [SKSpriteNode] {
			b.children.compactMap { $0 as? SKSpriteNode }.filter { !$0.isHidden && $0.position == b.center(r: 0, c: CGFloat(c)) }
		}
		for open in [false, true, false, true] {
			for c in 0..<2 { b.setGate(r: 0, c: c, open: open) }
			XCTAssertEqual(b.objNode(r: 0, c: 0)?.isHidden, open)
			// 色は小数の丸めで同じにならない∴緑だけを近さで比べる
			var green: CGFloat = 0
			seen(0).first?.color.getRed(nil, green: &green, blue: nil, alpha: nil)
			XCTAssertEqual(green * 255, open ? 0x22 : 0x2c, accuracy: 0.5)
			XCTAssertEqual(b.objNode(r: 0, c: 1)?.isHidden, open)
			XCTAssertEqual(seen(1).filter { $0.texture === frame }.count, open ? 1 : 0)
		}
		for lit in [true, false] {
			b.setSwitch(r: 0, c: 2, lit: lit, part: ("lever", "lever"))
			b.setAnimFrame(1)
			XCTAssert(b.objNode(r: 0, c: 2)?.texture === atlas.texture("lever", palette: "lever", frame: lit ? 1 : 0))
		}
	}

	func test_実データ_第1ダンジョンのレバーの門() throws {
		func load<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
			let url = try XCTUnwrap(Bundle(for: GameScene.self).url(forResource: name, withExtension: "json"))
			return try JSONDecoder().decode(type, from: Data(contentsOf: url))
		}
		let map = try load(MapFile.self, "map"), rules = try load(WalkRules.self, "rules")
		let s = try XCTUnwrap(map.layers["dungeon_1"]?.stages["0,2"])
		var w = Walker(stage: s, rules: rules, row: 4, col: 7), log = SwitchLog()
		XCTAssertFalse(w.step(.right))
		let front = Walker(stage: s, rules: rules, x2: 10, y2: 10, dir: .left)
		XCTAssertEqual(log.hit(by: front, in: "d", rules.switches), .switched)
		w.cleared = log.openGates(in: "d", s, rules.switches)
		XCTAssertEqual(w.cleared, ["4,8"])
		for _ in 0..<4 { XCTAssertTrue(w.step(.right)) }
	}
}
