// 段18：ポーズ画面の地図。描く中身（どの点を何色にするか）だけ＝SpriteKit に触らない（XCTest で確かめられるように）。
// Web 版 game/ui.js の renderPauseGlanceMap（field）と renderPauseRoomMap（ダンジョン）と同じ：
//   ・field＝1マス1点の見取り図。行っていない画面は真っ黒。今いる画面は白い枠（PauseNode が重ねて点滅させる）
//   ・ダンジョン＝部屋が 24 点の四角・あいだの 3 点に通路の口。地図を持つと、行っていない部屋も暗い色で見える
//     入口の部屋には門の絵・コンパスを持つとボスの部屋が赤い「!」
// 色の答え・通路・入口は maps.json（書き出し）から読む。
// まだ無い物：ボスを倒した後に「!」を消す（ボスをまだ移していない）。

import Foundation

struct ChartsFile: Decodable {
	struct Room: Decodable {
		let right: Bool, down: Bool, left: Bool, up: Bool
		let entrance: Bool
	}
	struct Layer: Decodable {
		let title: String
		/// field だけ：画面 → 左上から行ごとに並べた色の番号
		let glance: [String: [Int]]?
		/// ダンジョンだけ
		let rooms: [String: Room]?
		let boss: String?
	}
	let colors: [String]
	let layers: [String: Layer]
}

/// 持っている地図とコンパス（層ごと＝その層で拾った物はその層だけで効く）
struct HeldCharts: Codable, Equatable {
	enum Kind { case map, compass }
	private(set) var maps: Set<String> = []
	private(set) var compasses: Set<String> = []

	mutating func add(_ kind: Kind, layer: String) {
		switch kind {
		case .map: maps.insert(layer)
		case .compass: compasses.insert(layer)
		}
	}
}

/// 点の絵。原点は左上
struct PixelImage: Equatable {
	let width: Int
	let height: Int
	private(set) var bytes: [UInt8]

	init(width: Int, height: Int, fill css: String) {
		self.width = width
		self.height = height
		bytes = []
		let c = RGBA.parse(css)
		bytes.reserveCapacity(width * height * 4)
		for _ in 0..<(width * height) { bytes += [c.r, c.g, c.b, c.a] }
	}

	mutating func set(_ x: Int, _ y: Int, _ c: RGBA) {
		guard x >= 0, x < width, y >= 0, y < height else { return }
		let o = (y * width + x) * 4
		bytes[o] = c.r; bytes[o + 1] = c.g; bytes[o + 2] = c.b; bytes[o + 3] = c.a
	}

	mutating func fill(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ css: String) {
		let c = RGBA.parse(css)
		for yy in y..<(y + h) { for xx in x..<(x + w) { set(xx, yy, c) } }
	}

	/// その点の色（"#rrggbb"）
	func color(_ x: Int, _ y: Int) -> String {
		let o = (y * width + x) * 4
		return String(format: "#%02x%02x%02x", bytes[o], bytes[o + 1], bytes[o + 2])
	}
}

struct ChartImage: Equatable {
	struct Frame: Equatable { let x: Int, y: Int, w: Int, h: Int }
	let title: String
	let pixels: PixelImage
	/// 今いる画面の枠（見取り図だけ。部屋の格子は部屋の色で示す）
	let here: Frame?
	/// ボスの部屋を示しているか
	let showsBoss: Bool

	static let room = 24, gap = 3

	/// visited＝その層で行った画面（"列,行"）。地図の無い層・今いる画面が載っていないときは nil
	init?(_ file: ChartsFile, layer: String, stage: String, rows: Int, cols: Int, visited: Set<String>, compass: Bool, dots: [(stage: String, color: String)] = []) {
		guard let l = file.layers[layer] else { return nil }
		let keys = Array(l.glance?.keys.map { $0 } ?? l.rooms?.keys.map { $0 } ?? [])
		let at = Dictionary(uniqueKeysWithValues: keys.map { k in (k, k.split(separator: ",").compactMap { Int($0) }) })
		guard let now = at[stage], let minX = at.values.map({ $0[0] }).min(), let maxX = at.values.map({ $0[0] }).max(),
			  let minY = at.values.map({ $0[1] }).min(), let maxY = at.values.map({ $0[1] }).max() else { return nil }
		title = l.title
		let seen = visited.union([stage])

		if let glance = l.glance {
			var p = PixelImage(width: (maxX - minX + 1) * cols, height: (maxY - minY + 1) * rows, fill: "#000000")
			let colors = file.colors.map(RGBA.parse)
			for (key, cells) in glance where seen.contains(key) {
				let ox = (at[key]![0] - minX) * cols, oy = (at[key]![1] - minY) * rows
				for (i, c) in cells.enumerated() { p.set(ox + i % cols, oy + i / cols, colors[c]) }
			}
			// 目的地の点（Web 版 drawGlanceMarks）：画面の真ん中に5点の四角と暗い縁。行っていない画面にも出す
			for d in dots {
				guard let q = at[d.stage] else { continue }
				let x = (q[0] - minX) * cols + cols / 2 - 2, y = (q[1] - minY) * rows + rows / 2 - 2
				p.fill(x - 1, y - 1, 7, 7, "#0a1418")
				p.fill(x, y, 5, 5, d.color)
			}
			pixels = p
			here = Frame(x: (now[0] - minX) * cols, y: (now[1] - minY) * rows, w: cols, h: rows)
			showsBoss = false
			return
		}

		let s = Self.room, g = Self.gap, passage = s * 2 / 5
		var p = PixelImage(width: (maxX - minX + 1) * (s + g) + g, height: (maxY - minY + 1) * (s + g) + g, fill: "#0a0e12")
		// 通路の口は隣の部屋との間に2回（両側の部屋から）描かれる＝後に描いた部屋の色が残る。Web 版と同じくデータの並びでなく、
		// 左上から順に描いて毎回同じ絵にする
		for key in keys.sorted(by: { (at[$0]![1], at[$0]![0]) < (at[$1]![1], at[$1]![0]) }) {
			let r = l.rooms![key]!, isHere = key == stage, isBoss = compass && key == l.boss
			let x = g + (at[key]![0] - minX) * (s + g), y = g + (at[key]![1] - minY) * (s + g)
			let plain = isHere ? "#80c0f0" : seen.contains(key) ? "#3a5060" : "#1a2a38"
			p.fill(x, y, s, s, isHere ? plain : isBoss ? "#c04040" : r.entrance ? "#3f7a4a" : plain)
			let mid = (s - passage) / 2
			if r.right { p.fill(x + s, y + mid, g, passage, plain) }
			if r.down { p.fill(x + mid, y + s, passage, g, plain) }
			if r.left { p.fill(x - g, y + mid, g, passage, plain) }
			if r.up { p.fill(x + mid, y - g, passage, g, plain) }
			if isBoss {
				p.fill(x + 10, y + 5, 4, 9, "#ffffff")
				p.fill(x + 10, y + 16, 4, 4, "#ffffff")
			} else if r.entrance {
				// 白いアーチと暗い口（Web 版 drawRoomGate）
				p.fill(x + 7, y + 8, 10, 12, "#e8f4e0")
				p.fill(x + 8, y + 6, 8, 2, "#e8f4e0")
				p.fill(x + 9, y + 5, 6, 1, "#e8f4e0")
				p.fill(x + 9, y + 10, 6, 10, "#10261a")
				p.fill(x + 10, y + 9, 4, 1, "#10261a")
			} else if isHere {
				p.fill(x + s / 2 - 2, y + s / 2 - 2, 4, 4, "#0a1418")
			}
		}
		pixels = p
		here = nil
		showsBoss = compass && l.boss != nil
	}
}
