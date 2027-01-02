// 段13の番人：人・看板と話す決まり（TalkRules・Story・Conversation）。Web 版 game/combat.js talkOrRead・
// game/ui.js pickDialogVariant / unreadMarkKindAt・shared/story-events.js npcPresent と同じか。
//   ① 実データ：開始の画面 field 7,14 で老賢者 (3,3) に下から話せる・横を向くと話せない・剣が無くても話せる
//   ② 看板は、剣を持っていて敵が 2 マス以内なら読まない（剣なし・2 マスより遠い・相手が人なら話す）
//   ③ 版は成り立つうちの一番下・本文の無い版は台詞を替えない・印は印を持つ版だけが替える
//   ④ showWhen は全部・hideWhen はどれか1つ。居ない人とは話せない
//   ⑤ 遊び始めの老賢者の話は、基本の台詞の後に話し方の案内が付く・読み終えると未読の印が消える
//   ⑥ 実データ：居ない人（field 2,4 の (7,10)）は始めは居ない・本文に使う絵がすべて書き出されている

import XCTest
@testable import BladeOfLumia

final class TalkTests: XCTestCase {
	private let rules = WalkRules(footSolid: ["a", "i"], closedAtStart: [], door: "D", water: "~", arrivalWall: [])

	private func load<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
		let url = try XCTUnwrap(Bundle(for: GameScene.self).url(forResource: name, withExtension: "json"))
		return try JSONDecoder().decode(type, from: Data(contentsOf: url))
	}

	private func mark(_ id: String) -> Mark {
		let p = id.split(separator: ":").map(String.init)
		return Mark(layer: p[0], stage: p[1], label: "x", kind: "town")
	}

	private func talk(_ kind: Talk.Kind = .npc, marks: [String] = [], variants: [Talk.Variant] = [], show: [String] = [], hide: [String] = []) -> Talk {
		Talk(kind: kind, name: "村人", lines: ["基本"], marks: marks.map(mark), intro: [], variants: variants, showWhen: show, hideWhen: hide)
	}

	/// 5×5 の空の部屋の (2,2) に立って上を向く＝目の前は (1,2)
	private func walker() -> Walker {
		let s = MapFile.Stage(rows: 5, cols: 5, tiles: Array(repeating: Array(repeating: ".", count: 5), count: 5), bgTiles: nil)
		return Walker(stage: s, rules: rules, x2: 4, y2: 4, dir: .up)
	}

	func test_実データ_老賢者に話しかける() throws {
		let map = try load(MapFile.self, "map"), rules = try load(WalkRules.self, "rules"), file = try load(TalkFile.self, "talks")
		let s = try XCTUnwrap(map.layers["field"]?.stages["7,14"]), talks = try XCTUnwrap(file.stages["field/7,14"])
		var w = Walker(stage: s, rules: rules, row: 4, col: 3)
		XCTAssertFalse(w.step(.up), "人の上には乗れない")
		let t = TalkRules.target(of: w, talks: talks, story: Story(), swordHeld: false, enemies: [])
		XCTAssertEqual(t?.name, "老賢者")
		w.dir = .left
		XCTAssertNil(TalkRules.target(of: w, talks: talks, story: Story(), swordHeld: false, enemies: []))
	}

	func test_看板は敵が近いと読まずに剣を振る() {
		let w = walker()
		func hit(_ kind: Talk.Kind, sword: Bool, _ e: HalfPos) -> Bool {
			TalkRules.target(of: w, talks: ["1,2": talk(kind)], story: Story(), swordHeld: sword, enemies: [e]) != nil
		}
		let near = HalfPos(x2: 8, y2: 4), far = HalfPos(x2: 9, y2: 4)
		XCTAssertFalse(hit(.sign, sword: true, near), "ちょうど 2 マス")
		XCTAssertTrue(hit(.sign, sword: true, far), "2 マス半")
		XCTAssertTrue(hit(.sign, sword: false, near), "剣が無い")
		XCTAssertTrue(hit(.npc, sword: true, near), "人")
	}

	func test_版は成り立つうちの一番下() {
		let t = talk(marks: ["field:1,1"], variants: [
			.init(key: "G", lines: ["G の後"], marks: [mark("field:2,2")]),
			.init(key: "N", lines: ["N の後"], marks: nil),
			.init(key: "J", lines: [], marks: [mark("field:3,3")]),
		])
		func at(_ keys: Set<String>) -> [[String]] { let s = Story(keys: keys); return [s.lines(of: t), s.marks(of: t).map(\.id)] }
		XCTAssertEqual(at([]), [["基本"], ["field:1,1"]])
		XCTAssertEqual(at(["G"]), [["G の後"], ["field:2,2"]])
		XCTAssertEqual(at(["G", "N"]), [["N の後"], ["field:2,2"]], "印を持たない版では上の印が残る")
		XCTAssertEqual(at(["G", "N", "J"]), [["N の後"], ["field:3,3"]], "本文の無い版では上の台詞が残る")
	}

	func test_居ない人とは話せない() {
		let t = talk(show: ["G", "N"], hide: ["J", "A"])
		XCTAssertFalse(Story(keys: ["G"]).isPresent(t))
		XCTAssertTrue(Story(keys: ["G", "N"]).isPresent(t))
		XCTAssertFalse(Story(keys: ["G", "N", "A"]).isPresent(t))
		let target = { (keys: Set<String>) in
			TalkRules.target(of: self.walker(), talks: ["1,2": t], story: Story(keys: keys), swordHeld: false, enemies: [])
		}
		XCTAssertNil(target([]))
		XCTAssertNotNil(target(["G", "N"]))
	}

	func test_実データ_遊び始めの話と未読の印() throws {
		let t = try XCTUnwrap(load(TalkFile.self, "talks").stages["field/7,14"]?["3,3"])
		var story = Story()
		XCTAssertTrue(story.hasUnread(t))
		XCTAssertEqual(Conversation(t, story: story).pages.count, 5)
		var c = Conversation(t, story: story, withIntro: true)
		XCTAssertEqual(c.pages.count, 7)
		XCTAssertTrue(c.pages.last?.contains("迷ったときは") == true)
		for _ in 0..<6 { XCTAssertTrue(c.advance()) }
		XCTAssertTrue(c.isLast)
		XCTAssertFalse(c.advance(), "最後のページの次は閉じる")
		story.marks.commit(c.marks)
		XCTAssertFalse(story.hasUnread(t))
	}

	func test_実データ_居ない人と本文の絵() throws {
		let file = try load(TalkFile.self, "talks"), atlas = try SpriteAtlas()
		XCTAssertFalse(Story().isPresent(try XCTUnwrap(file.stages["field/2,4"]?["7,10"])))
		for (key, i) in file.icons { XCTAssertNotNil(atlas.texture(i.sprite, palette: i.palette), key) }
		var used = 0
		for t in file.stages.values.flatMap(\.values) {
			XCTAssertTrue(t.kind == .shop || !t.lines.isEmpty, t.name)
			for m in (t.lines + t.intro + t.variants.flatMap(\.lines)).joined().matches(of: /\{\{([a-zA-Z]+)\}\}/) {
				XCTAssertNotNil(file.icons[String(m.1)], String(m.1))
				used += 1
			}
		}
		XCTAssertGreaterThan(used, 10)
	}
}
