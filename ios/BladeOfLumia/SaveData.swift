// 段20：遊びの記録（端末の中だけ）。描画から切り離す（XCTest で確かめられるように）。
// Web 版 game/save.js・game.js saveGame / loadGame と同じ物を残す：勇者の持ち物と体力・画面ごとの記録・居る画面と位置。
//   ・残さない物＝敵の位置と体力・床の落とし物・飛んでいる槍・無敵の残り時間・ゲームの中の時刻
//   ・JSON の1ファイル（Application Support/save.json）。書きかけで残らないよう、書き終えてから差し替える
//   ・読めない記録は消さずに save-broken.json へ移す
// ⚠️ 欄を足すとき：SaveData の欄は無くても読める（既定の値になる）。中に入れた型（HeldGear など）へ欄を足すと、
//    前の版の記録が読めなくなる＝その型の init(from:) で補う。SaveTests の「最初の版の記録」が番人。

import Foundation

struct SaveData: Codable, Equatable {
	struct Place: Codable, Equatable {
		let layer: String
		let stage: String
		let x2: Int
		let y2: Int
		let dir: Dir
	}

	/// nil＝始めの場所
	var place: Place?
	/// nil＝始めの体力
	var health: HeroHealth?
	var sword = HeldSword()
	var gear = HeldGear()
	var heartPieces = HeartPieces()
	var tools = HeldTools()
	var keys = KeyRing()
	var charts = HeldCharts()
	var story = Story()
	var rupees = 0
	var visited: Set<String> = []
	var cutBushes: [String: Set<String>] = [:]
	var pickedItems: [String: Set<String>] = [:]
	var openedChests: [String: Set<String>] = [:]
	var appeared: [String: Set<String>] = [:]
	var defeats = DefeatLog()
	var switches = SwitchLog()
	var stones = StoneLog()
	/// 爆弾で壊した壁（画面 → セル）
	var brokenWalls: [String: Set<String>] = [:]

	init() {}

	init(from decoder: Decoder) throws {
		let c = try decoder.container(keyedBy: CodingKeys.self)
		func get<T: Decodable>(_ key: CodingKeys, _ fallback: T) throws -> T { try c.decodeIfPresent(T.self, forKey: key) ?? fallback }
		place = try c.decodeIfPresent(Place.self, forKey: .place)
		health = try c.decodeIfPresent(HeroHealth.self, forKey: .health)
		sword = try get(.sword, sword)
		gear = try get(.gear, gear)
		heartPieces = try get(.heartPieces, heartPieces)
		tools = try get(.tools, tools)
		keys = try get(.keys, keys)
		charts = try get(.charts, charts)
		story = try get(.story, story)
		rupees = try get(.rupees, rupees)
		visited = try get(.visited, visited)
		cutBushes = try get(.cutBushes, cutBushes)
		pickedItems = try get(.pickedItems, pickedItems)
		openedChests = try get(.openedChests, openedChests)
		appeared = try get(.appeared, appeared)
		defeats = try get(.defeats, defeats)
		switches = try get(.switches, switches)
		stones = try get(.stones, stones)
		brokenWalls = try get(.brokenWalls, brokenWalls)
	}

	/// 位置と体力のほかが同じか（歩くだけ・体力が減っただけでは書かない）
	func sameProgress(as o: SaveData) -> Bool {
		var a = self, b = o
		a.place = nil
		b.place = nil
		a.health = nil
		b.health = nil
		return a == b && health?.maxHp == o.health?.maxHp && place?.layer == o.place?.layer && place?.stage == o.place?.stage
	}

	/// 記録の場所に勇者を置く。画面が無い・立てない（マップが直された）ときは始めの場所
	func walker(in map: MapFile, rules: WalkRules) -> (layer: String, stage: String, walker: Walker)? {
		if let p = place, let st = map.layers[p.layer]?.stages[p.stage],
		   (0...(st.cols - 1) * 2).contains(p.x2), (0...(st.rows - 1) * 2).contains(p.y2) {
			let id = "\(p.layer)/\(p.stage)"
			var w = Walker(stage: st, rules: rules, x2: p.x2, y2: p.y2, dir: p.dir)
			w.cleared = (cutBushes[id] ?? []).union(brokenWalls[id] ?? []).union(keys.opened(in: id))
				.union(switches.openGates(in: id, st, rules.switches, pressed: stones.holding(in: id, st, rules.switches))).union(stones.opened(in: id))
			w.stones = stones.occupied(in: id)
			if w.canStand(x2: p.x2, y2: p.y2) { return (p.layer, p.stage, w) }
		}
		let s = map.startPos
		guard let st = map.layers[s.layer]?.stages[s.stage] else { return nil }
		return (s.layer, s.stage, Walker(stage: st, rules: rules, row: s.row, col: s.col))
	}
}

struct SaveStore {
	let folder: URL

	static var standard: SaveStore { SaveStore(folder: URL.applicationSupportDirectory) }

	private var file: URL { folder.appending(path: "save.json") }

	func load() -> SaveData? {
		guard let data = try? Data(contentsOf: file) else { return nil }
		if let save = try? JSONDecoder().decode(SaveData.self, from: data) { return save }
		let broken = folder.appending(path: "save-broken.json")
		try? FileManager.default.removeItem(at: broken)
		try? FileManager.default.moveItem(at: file, to: broken)
		return nil
	}

	@discardableResult
	func write(_ save: SaveData) -> Bool {
		do {
			try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
			try JSONEncoder().encode(save).write(to: file, options: .atomic)
			return true
		} catch {
			print("記録を書けない: \(error)")
			return false
		}
	}

	func delete() { try? FileManager.default.removeItem(at: file) }
}

/// 「続きから／はじめから」の選び方。はじめからは、消してよいかを確かめてから
struct TitleMenu: Equatable {
	enum Choice: Equatable { case resume, restart }
	private(set) var confirming = false
	private(set) var selected = 0

	var labels: [String] { confirming ? ["やめる", "はじめから"] : ["続きから", "はじめから"] }

	mutating func move() { selected = 1 - selected }

	/// i 番目を押す。決まったら答えを返す
	mutating func press(_ i: Int) -> Choice? {
		if i == 1, confirming { return .restart }
		if i == 0, !confirming { return .resume }
		confirming.toggle()
		selected = 0
		return nil
	}
}
