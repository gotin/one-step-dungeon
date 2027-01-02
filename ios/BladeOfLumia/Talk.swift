// 段13：人・看板と話す決まり。描画から切り離す（XCTest で確かめられるように）。
// 会話のデータは talks.json（scripts/export-ios-assets.mjs）＝盤面に居る人・看板・石碑・店だけ。
// Web 版と同じ規則：
//   ・目の前のセル（Sword.frontCell）に人・看板があれば、剣を振る代わりに話す・読む（game/combat.js talkOrRead）。剣が無くても話せる
//   ・看板だけは、剣を持っていて敵が 2 マス以内に居るあいだは読まずに剣を振る（同 enemyNearby）
//   ・台詞と教える目的地は、成り立つ「版」のうち一番下の物（game/ui.js pickDialogVariant）。無ければ基本の台詞
//   ・まだ来ていない人・もう去った人（showWhen・hideWhen）は、描かない・話せない・通れる（shared/story-events.js npcPresent）
//   ・読み終えたら、教わった目的地を覚える＝未読の印（吹き出し・光）が消える（同 unreadMarkKindAt）
// まだ移していない物：店の品・転移の石碑の行き先・歩いて話しかけに来る人（approach）と出来事（setsFlag）・
//   本文だけの未読の印（notifyAfterBoss）。どれも版の条件（ボス・道具）が iPhone 版に来てから要る。

import Foundation

struct TalkFile: Decodable {
	/// 本文の `{{key}}` に入れる絵（絵のうち不透明な所だけ＝行 r・列 c から w×h ドット）
	struct Icon: Decodable {
		let sprite: String
		let palette: String
		let r: Int
		let c: Int
		let w: Int
		let h: Int
	}
	let icons: [String: Icon]
	/// 目的地の印の種類の色・距離の段・地図を拾ったら立つ村の印（段18-2・Marks.swift）
	let markColors: [String: String]
	let markBands: [MarkGuide.Band]
	let fieldMapMark: Mark
	/// 画面 "層/列,行" → セル "行,列" → 会話
	let stages: [String: [String: Talk]]
}

struct Talk: Decodable {
	enum Kind: String, Decodable {
		case npc, sign, shop
	}
	/// 進行で替わる台詞。並びが優先順＝下ほど強い
	struct Variant: Decodable {
		let key: String
		let lines: [String]
		let marks: [Mark]?
	}
	let kind: Kind
	let name: String
	let lines: [String]
	/// 教える目的地
	let marks: [Mark]
	/// 遊び始めに向こうから話しかけてくるときだけ、後ろに足す台詞
	let intro: [String]
	let variants: [Variant]
	let showWhen: [String]
	let hideWhen: [String]
}

/// 物語の進み具合
struct Story: Codable, Equatable {
	/// 成り立っている条件のキー（ボスのタイル文字・"item:道具"・"flag:出来事"・"after"・"default"・"queen"）。
	/// iPhone 版にはまだどれも無い＝空。ボス・道具を移す段で、手に入れたときに足す
	var keys: Set<String> = []
	/// 教わった目的地と、選んでいる印
	var marks = MapMarks()

	func isPresent(_ t: Talk) -> Bool {
		t.showWhen.allSatisfy(keys.contains) && !t.hideWhen.contains(where: keys.contains)
	}

	func lines(of t: Talk) -> [String] {
		t.variants.last { keys.contains($0.key) && !$0.lines.isEmpty }?.lines ?? t.lines
	}

	func marks(of t: Talk) -> [Mark] {
		t.variants.last { keys.contains($0.key) && $0.marks != nil }?.marks ?? t.marks
	}

	/// まだ教わっていない目的地を教えてくれるか（吹き出し・光を出すか）
	func hasUnread(_ t: Talk) -> Bool {
		isPresent(t) && marks(of: t).contains { !marks.known.contains($0.id) }
	}
}

enum TalkRules {
	/// 看板より剣を優先する、敵との近さ（マス・Web 版 SIGN_SUPPRESS_RANGE）
	static let signSuppressRange = 2.0

	/// 目の前の話せる相手（居なければ nil＝剣を振る番）
	static func target(of w: Walker, talks: [String: Talk], story: Story, swordHeld: Bool, enemies: [HalfPos]) -> Talk? {
		let f = Sword.frontCell(w)
		guard let t = talks["\(f.r),\(f.c)"], story.isPresent(t) else { return nil }
		if t.kind == .sign, swordHeld, enemies.contains(where: { distance(w.pos, $0) <= signSuppressRange }) { return nil }
		return t
	}

	private static func distance(_ a: HalfPos, _ b: HalfPos) -> Double {
		hypot(Double(a.x2 - b.x2), Double(a.y2 - b.y2)) / 2
	}
}

/// 開いている会話
struct Conversation {
	let name: String
	let pages: [String]
	/// 読み終えたら覚える目的地
	let marks: [Mark]
	private(set) var index = 0

	init(_ t: Talk, story: Story, withIntro: Bool = false) {
		name = t.name
		pages = story.lines(of: t) + (withIntro ? t.intro : [])
		marks = story.marks(of: t)
	}

	var isLast: Bool { index >= pages.count - 1 }

	/// 次のページへ。最後のページだったら false（＝閉じる）
	mutating func advance() -> Bool {
		guard !isLast else { return false }
		index += 1
		return true
	}
}
