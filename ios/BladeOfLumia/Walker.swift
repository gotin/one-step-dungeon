// 段4：歩く決まり。描画から切り離す（XCTest で確かめられるように）。
// Web 版 game/passable.js の isPassable / tilePassable の「状態の無い」部分と同じ規則：
//   ・キャラは 1×1 セル。居られる位置はセルの中央か半セルの位置だけ（1歩＝半マス＝MOVE_STEP 0.5）
//   ・キャラが重なるセル（x が半端なら左右2列・y が半端なら上下2行）がすべて歩けるなら進める
//   ・歩けないセル＝FOOT_SOLID_TILES・水（tiles でも bgTiles でも）・始めは閉じている開閉タイル・鍵扉
//   ・盤の外のセルは「画面の端」＝歩ける（Web 版 isPassable と同じ）。出た後の行き先は StageTravel が決める
// 状態のうち切った茂み（cleared）は段6、開いた鍵扉は段19、開いた門は段21・押した石は段22・壊れた壁は段23で足した。はしご・羽衣は後の段で足す。

import Foundation

struct MapFile: Decodable {
	struct Stage: Decodable {
		let rows: Int
		let cols: Int
		let tiles: [[String]]
		let bgTiles: [String: String]?
		/// 切った茂みが、画面を出ると戻る部屋（Web 版 stage.regrowBushes・キュー95）
		var regrowBushes: Bool? = nil
		/// 敵の動きの指定（段7・Web 版 shared/enemy-alert.js）：部屋まるごと追う／この配置は追う／持ち場を動かない
		var enemiesAlert: Bool? = nil
		var enemyChase: [String: Bool]? = nil
		var enemyHold: [String: Bool]? = nil
		/// 床に落ちている物の指定（"行,列" → 段階など。段9 は剣だけ読む）
		var floorItems: [String: FloorItem]? = nil
		/// スイッチと門のつながり（段21）
		var links: [Link]? = nil
		/// 動かした石が、画面を出ても戻らない部屋（段22）
		var keepStonesOnExit: Bool? = nil
		/// 乗ると石が固まるセル（段22-2）
		var lockStonesAt: [String]? = nil
		/// 拾った床の爆弾が、画面を出ると戻る部屋（段23）
		var restockFloorItems: Bool? = nil

		/// 盤の外は nil
		func tile(_ r: Int, _ c: Int) -> String? {
			tiles.indices.contains(r) && tiles[r].indices.contains(c) ? tiles[r][c] : nil
		}
	}
	struct Link: Decodable {
		let switchId: String
		let gateId: String
	}
	struct FloorItem: Decodable {
		let swordTier: Int?
		var count: Int? = nil
	}
	struct Layer: Decodable {
		let stages: [String: Stage]
	}
	struct StartPos: Decodable {
		let layer: String
		let stage: String
		let row: Int
		let col: Int
	}
	let startPos: StartPos
	let layers: [String: Layer]
}

struct WalkRules: Decodable {
	let footSolid: [String]
	let closedAtStart: [String]
	let door: String
	let water: String
	/// 画面を移ったときの着地だけで壁になるタイル（スイッチ類＝部屋の中では踏める）
	let arrivalWall: [String]
	/// 剣で切れる茂み（段6）
	var bush: String = "u"
	/// 床に落ちている剣（段9）
	var swordItem: String = "1"
	/// 床のルピー → 額面（段10）
	var rupeeItems: [String: Int] = [:]
	/// 床の回復薬 → 道具の id（段17）
	var potionItems: [String: String] = [:]
	/// 床の爆弾・爆弾で壊れる壁（段23）
	var bombItem: String = "5"
	var breakable: String = "!"
	/// 床の地図・コンパス（段18）
	var mapItem: String = "m"
	var compassItem: String = "n"
	/// 床の鍵（段19）
	var keyItem: String = "K"
	/// スイッチ類と門（段21）
	var switches = SwitchTiles(button: "S", lever: "Y", gate: "T", tide: "=", red: "[", blue: "]", gateRed: "(", gateBlue: ")")
	/// 押す石（段22）
	var stones = StoneRules(tile: "*", burr: "¤", stops: ["[", "]", "B"], ice: "k", lava: "l", mud: "w", pushMs: 600)
	/// 飛ぶ物を止めるタイル（段12）。木・山・水は飛び越える
	var shotWalls: [String] = []
	/// 飛ぶ敵が越えるタイル（段15）＝水・溶岩・空
	var airOver: [String] = []

	var blocked: Set<String> { Set(footSolid).union(closedAtStart).union([door, water]) }
	/// 着地で立てないタイル（Web 版 game/game.js arrivalTileBlocked の「状態の無い」部分）
	var arrivalBlocked: Set<String> { blocked.union(arrivalWall) }
}

enum Dir: String, CaseIterable, Codable {
	case up, down, left, right

	/// 半マス単位の (dx, dy)
	var delta: (dx: Int, dy: Int) {
		switch self {
		case .up: return (0, -1)
		case .down: return (0, 1)
		case .left: return (-1, 0)
		case .right: return (1, 0)
		}
	}
}

/// 半マス単位の位置（1×1 セルの体の左上）
struct HalfPos: Equatable {
	var x2: Int
	var y2: Int

	/// 1×1 の体どうしの重なりの面積（半マス四方＝1。0 なら重なっていない）
	func overlap(_ o: HalfPos) -> Int {
		max(0, 2 - abs(x2 - o.x2)) * max(0, 2 - abs(y2 - o.y2))
	}

	/// here からここへ動くと body との重なりが残る・増えるか（Web 版 passable.js の next >= cur）
	func deepens(from here: HalfPos, over body: HalfPos) -> Bool {
		let next = overlap(body)
		return next > 0 && next >= here.overlap(body)
	}
}

/// 歩く・走るの速さ（1歩＝半マスにかける秒数）
enum Pace {
	/// Web 版の1刻み（TICK_MS 120ms）に1歩
	static let walk = 0.12
	/// 走っている間は1刻みに2歩（Web 版 DASH_SPEED）。止まれる位置は変わらない＝半マスごとに壁・床・入口を見る
	static let dash = walk / 2

	static func step(dashing: Bool) -> Double { dashing ? dash : walk }
}

struct Walker {
	/// 位置は半マス単位（x2 = 列 × 2）。セルの中央＝偶数・半セル＝奇数
	var x2: Int
	var y2: Int
	var dir: Dir = .down
	let stage: MapFile.Stage
	private let blocked: Set<String>
	private let airOver: Set<String>
	/// 切った茂み・開いた扉・開いた門・石が沈んだ溶岩・壊れた壁のセル（"行,列"）＝歩ける（Web 版 ss.cutBushes・ss.openedDoors・ss.openGates）
	var cleared: Set<String> = []
	/// 動かした石が今いるセル＝歩けない（cleared より強い）
	var stones: Set<String> = []

	init(stage: MapFile.Stage, rules: WalkRules, row: Int, col: Int) {
		self.stage = stage
		self.blocked = rules.blocked
		airOver = Set(rules.airOver)
		x2 = col * 2
		y2 = row * 2
	}

	/// 半マス単位の位置で置く（画面を移ったとき＝着地の列/行が半マスのこともある）
	init(stage: MapFile.Stage, rules: WalkRules, x2: Int, y2: Int, dir: Dir) {
		self.stage = stage
		self.blocked = rules.blocked
		airOver = Set(rules.airOver)
		self.x2 = x2
		self.y2 = y2
		self.dir = dir
	}

	/// セル (r, c) に立てるか（盤の外は「画面の端」＝立てる。出たら StageTravel が隣の画面へ移す）
	func cellWalkable(_ r: Int, _ c: Int) -> Bool { !stones.contains("\(r),\(c)") && groundOpen(r, c) }

	/// 石を見ずに、セル (r, c) の床や物だけで立てるか
	func groundOpen(_ r: Int, _ c: Int) -> Bool {
		guard r >= 0, r < stage.rows, c >= 0, c < stage.cols else { return true }
		// 下地が水なら、上の物（壁・いがぐり）が無くなっても水＝歩けない
		if stage.bgTiles?["\(r),\(c)"] == "~" { return false }
		return cleared.contains("\(r),\(c)") || !blocked.contains(stage.tiles[r][c])
	}

	/// 飛ぶ敵がセル (r, c) に居られるか＝水（下地の水も）・溶岩・空は越える。ほかは歩く物と同じ
	private func cellFlyable(_ r: Int, _ c: Int) -> Bool {
		if stage.bgTiles?["\(r),\(c)"] == "~" { return true }
		if r >= 0, r < stage.rows, c >= 0, c < stage.cols, airOver.contains(stage.tiles[r][c]) { return true }
		return cellWalkable(r, c)
	}

	/// 半マス単位の位置 (x2, y2) に体を置けるか＝重なるセルがすべて歩けるか（flying＝飛んで居られるか）
	func canStand(x2: Int, y2: Int, flying: Bool = false) -> Bool {
		Self.cells(x2: x2, y2: y2).allSatisfy { flying ? cellFlyable($0.r, $0.c) : cellWalkable($0.r, $0.c) }
	}

	/// 半マス単位の位置 (x2, y2) に置いた体が重なるセル
	static func cells(x2: Int, y2: Int) -> [(r: Int, c: Int)] {
		let c0 = Int(floor(Double(x2) / 2)), c1 = x2 % 2 == 0 ? c0 : c0 + 1
		let r0 = Int(floor(Double(y2) / 2)), r1 = y2 % 2 == 0 ? r0 : r0 + 1
		return (r0...r1).flatMap { r in (c0...c1).map { (r, $0) } }
	}

	/// 1歩（半マス）。向きは進めなくても変わる（Web 版 movePlayer と同じ）。進めたら true。
	/// enemies＝敵の位置。重なる所へは進めない（すでに重なっていれば、重なりが減る動きだけ通す）
	@discardableResult
	mutating func step(_ d: Dir, enemies: [HalfPos] = []) -> Bool {
		dir = d
		let nx = x2 + d.delta.dx, ny = y2 + d.delta.dy
		guard canStand(x2: nx, y2: ny) else { return false }
		let here = pos, next = HalfPos(x2: nx, y2: ny)
		for e in enemies where next.deepens(from: here, over: e) { return false }
		x2 = nx
		y2 = ny
		return true
	}

	/// 画面の外へ出たか（Web 版 checkStageTransition の判定＝y < 0・y >= rows・x < 0・x >= cols）。
	/// 上と左は半マス出た時点、下と右は1マス出た時点で出たことになる（Web 版と同じ非対称）
	var exit: Dir? {
		if y2 < 0 { return .up }
		if y2 >= stage.rows * 2 { return .down }
		if x2 < 0 { return .left }
		if x2 >= stage.cols * 2 { return .right }
		return nil
	}

	var pos: HalfPos { HalfPos(x2: x2, y2: y2) }

	/// セル単位の位置（描画用。半セルは .5）
	var row: Double { Double(y2) / 2 }
	var col: Double { Double(x2) / 2 }
}
