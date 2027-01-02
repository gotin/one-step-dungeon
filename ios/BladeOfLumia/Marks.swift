// 段18-2：目的地の印の決まりだけ（描画なし＝XCTest で確かめられるように）。
// Web 版 game/ui.js の commitDialogMarks・grantMark・pauseMarkStep と shared/marks.js の markGuide と同じ：
//   ・印は1画面に1つ（同じ画面を教え直したら名前と種類を上書き）
//   ・会話で新しく教わった印は、自動で今の目的地になる（教え直しでは選び替えない。何も選んでいなければ選ぶ）
//   ・地図を拾って立つ村の印は、何も選んでいないときだけ選ぶ
//   ・一覧の先頭は「（選択なし）」＝矢印を消す行
// 種類の色・距離の段・村の印は talks.json（書き出し）から読む。

import Foundation

struct Mark: Codable, Equatable {
	let layer: String
	/// "列,行"
	let stage: String
	let label: String
	let kind: String
	var id: String { "\(layer):\(stage)" }
}

struct MapMarks: Codable, Equatable {
	private(set) var items: [Mark] = []
	/// 選んでいる印の id（空＝選択なし）
	private(set) var selected = ""

	var known: Set<String> { Set(items.map(\.id)) }
	var selectedMark: Mark? { items.first { $0.id == selected } }
	func list(layer: String) -> [Mark] { items.filter { $0.layer == layer } }

	/// 新しく足したら true
	private mutating func add(_ m: Mark) -> Bool {
		if let i = items.firstIndex(where: { $0.id == m.id }) {
			items[i] = m
			return false
		}
		items.append(m)
		return true
	}

	/// 会話を読み終えた。新しく足した印を返す
	@discardableResult
	mutating func commit(_ marks: [Mark]) -> [Mark] {
		var added: [Mark] = []
		for m in marks {
			if add(m) { added.append(m) }
			if selected.isEmpty { selected = m.id }
		}
		if let last = added.last { selected = last.id }
		return added
	}

	/// 会話を介さず足す（地図を拾った村の印）
	@discardableResult
	mutating func grant(_ m: Mark) -> Bool {
		let added = add(m)
		if selected.isEmpty { selected = m.id }
		return added
	}

	mutating func select(_ id: String) {
		if id.isEmpty || known.contains(id) { selected = id }
	}

	/// 一覧の並び（先頭の "" ＝選択なし）を上下に回る。印が無ければ何もしない
	mutating func step(_ delta: Int, layer: String) -> Bool {
		let ids = [""] + list(layer: layer).map(\.id)
		guard ids.count > 1 else { return false }
		let cur = ids.firstIndex(of: selected) ?? 0
		selected = ids[((cur + delta) % ids.count + ids.count) % ids.count]
		return true
	}
}

/// 今いる画面から目的の画面への向きと距離。距離は数字で出さず、段に落として矢印の見た目で伝える
struct MarkGuide: Equatable {
	struct Band: Decodable { let band: String, max: Int? }

	let arrow: String
	let band: String
	var here: Bool { band == "here" }

	init?(from: String, to: String, bands: [Band]) {
		let f = from.split(separator: ",").compactMap { Int($0) }, t = to.split(separator: ",").compactMap { Int($0) }
		guard f.count == 2, t.count == 2 else { return nil }
		let dx = t[0] - f[0], dy = t[1] - f[1], screens = abs(dx) + abs(dy)
		guard let b = bands.first(where: { $0.max.map { screens <= $0 } ?? true }) else { return nil }
		band = b.band
		if screens == 0 {
			arrow = "◎"
		} else {
			let i = (Int((atan2(Double(dy), Double(dx)) / (.pi / 4)).rounded()) % 8 + 8) % 8
			arrow = ["→", "↘", "↓", "↙", "←", "↖", "↑", "↗"][i]
		}
	}
}

/// 一覧のうち画面に出す範囲。長いときは指でなぞって送る
struct MarkScroll: Equatable {
	private(set) var top = 0

	mutating func move(_ delta: Int, count: Int, visible: Int) {
		top = max(0, min(count - visible, top + delta))
	}

	/// 選んでいる行が見える所まで送る
	mutating func show(_ index: Int, count: Int, visible: Int) {
		if index < top { top = index }
		if index >= top + visible { top = index - visible + 1 }
		move(0, count: count, visible: visible)
	}
}
