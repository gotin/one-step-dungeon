// 段21：スイッチ類（レバー・床ボタン・色スイッチ）と門の決まり。描画から切り離す（XCTest で確かめられるように）。
// Web 版 game/conditions.js refreshGates・evaluateConditions の switchOn と、game/player.js toggleSwitch・setActiveColor・
// checkSwitchOff、game/combat.js hitSwitch と同じ：
//   ・レバーは剣で叩くたびに入／切が替わる。床ボタンは乗っている間だけ入（離れると戻る）
//   ・つながり（links）の先の門・潮の門は、つながるスイッチのどれか1つが入なら開く
//   ・床ボタンのある画面の門は、つながりを見ず、全部のボタンが入の間だけ開く（潮の門はつながりのまま）
//   ・色スイッチは叩いた色に切り替わり、その色の門が開いて反対の色の門が閉じる
//   ・叩くと閉じる門に勇者が半分でも重なっていたら、切り替わらない（門の中に埋まらないように）
//   ・レバーと色は画面ごとに覚える。床ボタンは勇者の位置で決まる∴覚えない
//   ・床ボタンは石が載っている間も入。閉じる門に石が載っていても、切り替わらない（段22・Stones.swift）
// まだ移していない物：矢やブーメランで叩く（段24・25）・
// 笛で色を戻す（段27）・時間で満ち引きする潮（段28）・ボタンを押す敵（段36）・音（段40）。

import Foundation

struct SwitchTiles: Decodable {
	let button: String
	let lever: String
	let gate: String
	let tide: String
	let red: String
	let blue: String
	let gateRed: String
	let gateBlue: String
}

struct SwitchLog: Codable, Equatable {
	enum Color: String, Codable { case red, blue }
	enum Hit: Equatable {
		/// 叩く物が無い（剣は敵か茂みへ）
		case nothing
		case switched
		/// 閉じる門に勇者か石が重なっている
		case denied
	}

	/// 入のレバー・選ばれた色（画面 "層/列,行" ごと）
	private var levers: [String: Set<String>] = [:]
	private var colors: [String: Color] = [:]

	static func cells(of tile: String, in stage: MapFile.Stage) -> [String] {
		stage.tiles.enumerated().flatMap { r, row in row.indices.filter { row[$0] == tile }.map { "\(r),\($0)" } }
	}

	private static func tile(_ stage: MapFile.Stage, _ key: String) -> String? {
		let p = key.split(separator: ",").compactMap { Int($0) }
		guard p.count == 2, stage.tiles.indices.contains(p[0]), stage.tiles[p[0]].indices.contains(p[1]) else { return nil }
		return stage.tiles[p[0]][p[1]]
	}

	/// 勇者が踏んでいる床ボタン
	static func pressed(by w: Walker, _ t: SwitchTiles) -> Set<String> {
		let key = "\(Sword.tileIndex(w.y2)),\(Sword.tileIndex(w.x2))"
		return tile(w.stage, key) == t.button ? [key] : []
	}

	/// 入になっているスイッチ（叩いたレバーと、踏んでいるボタン）
	func on(in id: String, pressed: Set<String>) -> Set<String> { (levers[id] ?? []).union(pressed) }

	/// 開いている門のセル。pressed＝踏んでいるボタン（勇者の居ない画面では空）
	func openGates(in id: String, _ stage: MapFile.Stage, _ t: SwitchTiles, pressed: Set<String> = []) -> Set<String> {
		var open: Set<String> = []
		let on = on(in: id, pressed: pressed)
		let buttons = Self.cells(of: t.button, in: stage)
		if !buttons.isEmpty, pressed.isSuperset(of: buttons) { open.formUnion(Self.cells(of: t.gate, in: stage)) }
		for l in stage.links ?? [] where on.contains(l.switchId) {
			if !buttons.isEmpty, Self.tile(stage, l.gateId) == t.gate { continue }
			open.insert(l.gateId)
		}
		switch colors[id] {
		case .red: open.formUnion(Self.cells(of: t.gateRed, in: stage))
		case .blue: open.formUnion(Self.cells(of: t.gateBlue, in: stage))
		case nil: break
		}
		return open
	}

	/// 2コマ目（入・踏まれた・選ばれた色）で描くスイッチのセル
	func lit(in id: String, _ stage: MapFile.Stage, _ t: SwitchTiles, pressed: Set<String>) -> Set<String> {
		let color = colors[id].map { Self.cells(of: $0 == .red ? t.red : t.blue, in: stage) } ?? []
		return on(in: id, pressed: pressed).union(color)
	}

	/// 剣で叩く。stones＝動かした石が今いるセル。半マス先のセルを先に見る（半分重なって立つと、1マス先はスイッチを飛び越える）
	mutating func hit(by w: Walker, in id: String, _ t: SwitchTiles, stones: Set<String> = []) -> Hit {
		let d = w.dir.delta, front = Sword.frontCell(w)
		let near = "\(Sword.tileIndex(w.y2 + d.dy)),\(Sword.tileIndex(w.x2 + d.dx))"
		guard let key = [near, "\(front.r),\(front.c)"].first(where: { [t.lever, t.red, t.blue].contains(Self.tile(w.stage, $0)) }) else { return .nothing }
		var next = self
		switch Self.tile(w.stage, key) {
		case t.red: next.colors[id] = .red
		case t.blue: next.colors[id] = .blue
		default: next.levers[id, default: []].formSymmetricDifference([key])
		}
		let pressed = Self.pressed(by: w, t).union(stones.intersection(Self.cells(of: t.button, in: w.stage)))
		let closing = openGates(in: id, w.stage, t, pressed: pressed).subtracting(next.openGates(in: id, w.stage, t, pressed: pressed))
		guard closing.isDisjoint(with: stones), Walker.cells(x2: w.x2, y2: w.y2).allSatisfy({ !closing.contains("\($0.r),\($0.c)") }) else { return .denied }
		self = next
		return .switched
	}
}
