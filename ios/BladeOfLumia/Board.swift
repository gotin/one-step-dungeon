// 段3：1画面の盤面を描く。何を描くかは cells.json（Web 版の describeCell の答えを写した物）が決める
// ＝ここは「下から順に重ねる」だけを持つ（game/render-board.js と同じ順）。
//   ① セルの平色（base）
//   ② 下地：連結部品（groundConnect・不透明なら fill で塗ってから）か、地面の絵（ground）
//   ③ 物：連結部品（objConnect＝橋・家・柵・壁・穴・空）と、物の絵（obj）
// 敵・プレイヤーは cells.json に入っていない（実体として別に描く）。

import SpriteKit

struct CellsFile: Decodable {
	struct Part: Decodable {
		let sprite: String
		let palette: String
		let flipX: Bool
		init(sprite: String, palette: String) {
			self.sprite = sprite
			self.palette = palette
			flipX = false
		}
		init(from decoder: Decoder) throws {
			var c = try decoder.unkeyedContainer()
			sprite = try c.decode(String.self)
			palette = try c.decode(String.self)
			flipX = (try? c.decode(Int.self)) == 1
		}
	}
	struct Connect: Decodable {
		let sprs: [Part]
		let fill: String?
	}
	struct Look: Decodable {
		let base: String?
		let ground: Part?
		let groundConnect: Connect?
		let objConnect: Connect?
		let obj: Part?
		let stateful: Int
		/// 物の絵で回すコマの並び。無ければ全コマ・1つなら静止（状態で絵が決まる物＝書き出しが決める）
		let objFrames: [Int]?
		/// 開いた扉の絵（鍵扉・段19）・干上がった水門に残る枠（段21）
		let openObj: Part?
		/// 門が開いている間の平色（閉じている間と違うときだけ・段21）
		let openBase: String?
	}
	struct Stage: Decodable {
		let rows: Int
		let cols: Int
		let cells: [[Int]]
	}
	let looks: [Look]
	let stages: [String: Stage]

	static func load(bundle: Bundle = .main) throws -> CellsFile {
		guard let url = bundle.url(forResource: "cells", withExtension: "json") else {
			throw NSError(domain: "CellsFile", code: 1, userInfo: [NSLocalizedDescriptionKey: "cells.json が無い（書き出しを回したか）"])
		}
		return try JSONDecoder().decode(CellsFile.self, from: Data(contentsOf: url))
	}
}

extension SKColor {
	static func css(_ s: String?) -> SKColor {
		let c = RGBA.parse(s)
		guard c.a > 0 else { return .clear }
		let a = CGFloat(c.a) / 255
		// RGBA は乗算済み＝元の色へ戻す
		return SKColor(red: CGFloat(c.r) / 255 / a, green: CGFloat(c.g) / 255 / a, blue: CGFloat(c.b) / 255 / a, alpha: a)
	}
}

/// 1画面の盤面。左上が (row 0, col 0)。ノードの原点は盤面の左下。
final class BoardNode: SKNode {
	let rows: Int
	let cols: Int
	let cell: CGFloat
	/// 動く絵（木・人）。コマはシーンの時計（GameScene.animFrame）が setAnimFrame で送る
	/// ＝勇者と同じ1つの時計で回す（Web 版 shared/sprites.js startAnimLoop は盤面も勇者も1つの animFrame）
	private var animated: [(node: SKSpriteNode, part: CellsFile.Part, frames: [Int])] = []
	private weak var atlas: SpriteAtlas?
	/// セル（"行,列"）ごとの物の絵（段6：切った茂みを消す）
	private var objNodes: [String: SKSpriteNode] = [:]
	/// 始めは描かなかった物の絵（段16：条件がそろうと現れる宝箱・入口）
	private var skipped: [String: (part: CellsFile.Part, frames: [Int]?, z: CGFloat)] = [:]

	/// 扉・水門のセル → 開いた絵
	private var openParts: [String: CellsFile.Part] = [:]
	/// 門と壊せる壁の平色（閉じている間・開いている間）と、開いた水門の枠
	private var gateBases: [String: (node: SKSpriteNode, closed: SKColor, open: SKColor)] = [:]
	private var gateFrames: [String: SKSpriteNode] = [:]

	/// opened＝開いた扉のセル。cleared＝切った茂み・拾った床の物・今は居ない人・まだ現れていない物のセル（物の絵を描かない＝Web 版 render-board.js の ss.cutBushes・ss.pickedKeys）
	init(stage: CellsFile.Stage, looks: [CellsFile.Look], atlas: SpriteAtlas, cell: CGFloat, cleared: Set<String> = [], opened: Set<String> = []) {
		rows = stage.rows
		cols = stage.cols
		self.cell = cell
		self.atlas = atlas
		super.init()
		for r in 0..<rows {
			for c in 0..<cols {
				draw(looks[stage.cells[r][c]], r: r, c: c, atlas: atlas, skipObj: cleared.contains("\(r),\(c)"))
			}
		}
		for key in opened { showOpenDoor(key) }
	}

	/// 動く絵のコマを揃える（0〜11 で回る時計の値＝絵のコマ数で割った余りを描く）
	func setAnimFrame(_ frame: Int) {
		guard let atlas else { return }
		for (node, p, frames) in animated {
			node.texture = atlas.texture(p.sprite, palette: p.palette, frame: frames[frame % frames.count], flipX: p.flipX)
		}
	}

	required init?(coder: NSCoder) { fatalError() }

	/// セル (r, c) の中心（盤面ノードの座標）
	func center(r: CGFloat, c: CGFloat) -> CGPoint {
		point(r: r + 0.5, c: c + 0.5)
	}

	/// セル単位の位置（行 r・列 c＝左上が 0,0・下向きに増える）を盤面ノードの座標へ
	func point(r: CGFloat, c: CGFloat) -> CGPoint {
		CGPoint(x: c * cell, y: (CGFloat(rows) - r) * cell)
	}

	func objNode(r: Int, c: Int) -> SKSpriteNode? { objNodes["\(r),\(c)"] }

	/// セル (r, c) の物の絵を消す（切った茂み・拾った床の物）
	func removeObj(r: Int, c: Int) {
		guard let n = objNodes.removeValue(forKey: "\(r),\(c)") else { return }
		n.removeFromParent()
		animated.removeAll { $0.node === n }
	}

	private func showOpenDoor(_ key: String) {
		guard let p = openParts[key] else { return }
		objNodes[key]?.texture = atlas?.texture(p.sprite, palette: p.palette, flipX: p.flipX)
	}

	/// 扉を開いた絵に替えて、黄色く光らせる（Web 版 showDoorOpenEffect＝0.5 秒）
	func openDoor(r: Int, c: Int) {
		showOpenDoor("\(r),\(c)")
		let n = SKSpriteNode(color: SKColor(red: 1, green: 220 / 255, blue: 80 / 255, alpha: 0.75), size: CGSize(width: cell, height: cell))
		n.position = center(r: CGFloat(r), c: CGFloat(c))
		n.zPosition = 110
		addChild(n)
		n.run(.sequence([.fadeOut(withDuration: 0.5), .removeFromParent()]))
	}

	/// スイッチの絵（2コマ＝切／入）
	func setSwitch(r: Int, c: Int, lit: Bool, part: (sprite: String, palette: String)) {
		objNodes["\(r),\(c)"]?.texture = atlas?.texture(part.sprite, palette: part.palette, frame: lit ? 1 : 0)
	}

	/// 門を開け閉めする＝開いている間は格子・水を描かない（枠の絵がある水門は枠だけ残す）
	func setGate(r: Int, c: Int, open: Bool) {
		let key = "\(r),\(c)"
		guard let n = objNodes[key] else { return }
		n.isHidden = open
		if let b = gateBases[key] { b.node.color = open ? b.open : b.closed }
		if open, gateFrames[key] == nil, let p = openParts[key], let atlas {
			gateFrames[key] = addSprite(p, frames: [0], at: n.position, z: n.zPosition, atlas: atlas)
		}
		gateFrames[key]?.isHidden = !open
	}

	/// 壊れた壁＝絵を消して床の色にする
	func breakWall(r: Int, c: Int) {
		removeObj(r: r, c: c)
		if let b = gateBases["\(r),\(c)"] { b.node.color = b.open }
	}

	enum StoneMark { case none, onButton, locked }

	/// 動かした石（origin＝元のセル）を (r, c) へ。seconds が 0 ならすぐ置く。氷の上を滑る石は終わりでゆるめる
	func moveStone(_ origin: String, r: Int, c: Int, seconds: TimeInterval = 0, slides: Bool = false) {
		guard let n = objNodes[origin] else { return }
		n.zPosition = 50   // 床の物の上・落とし物（80）と敵と勇者の下
		let to = center(r: CGFloat(r), c: CGFloat(c))
		n.removeAction(forKey: "push")
		guard seconds > 0 else { return n.position = to }
		let move = SKAction.move(to: to, duration: seconds)
		if slides { move.timingMode = .easeOut }
		n.run(move, withKey: "push")
	}

	/// 石（origin＝元のセル）を溶岩・底なし沼の (r, c) へ沈める。流れる絵の上に黒いかさぶた（泥の縁）を敷き、その上に石を残す
	/// ＝歩ける足場に見える（Web 版 render-board.js の lavaCooledAt の分岐）。seconds が 0 ならすぐ置く
	func sinkStone(_ origin: String, r: Int, c: Int, mire: Bool, seconds: TimeInterval = 0, landed: (() -> Void)? = nil) {
		guard let n = objNodes[origin], let atlas else { return }
		markStone(origin, .none)
		moveStone(origin, r: r, c: c, seconds: seconds)
		let at = center(r: CGFloat(r), c: CGFloat(c))
		let settle = { [weak self, weak n] in
			guard let self, let n else { return }
			n.zPosition = 49   // 後から上へ転がってくる石（50）の下
			let crust = self.addSprite(.init(sprite: "cooledCrust", palette: mire ? "mireCrust" : "cooledCrust"), at: at, z: 48, atlas: atlas)
			crust?.name = "crust"
			guard seconds > 0 else { return }
			landed?()
			if !mire { self.playCooling(crust, stone: n, at: at) }
		}
		guard seconds > 0 else { return settle() }
		n.run(.sequence([.wait(forDuration: seconds), .run(settle)]), withKey: "sink")
	}

	/// 溶岩が冷えて固まる様子＝かさぶたが内から広がり、石が沈み込み、湯気が上がる（Web 版 board.css .lava-cooling）
	private func playCooling(_ crust: SKSpriteNode?, stone: SKSpriteNode, at: CGPoint) {
		crust?.setScale(0.35)
		crust?.run(.sequence([.scale(to: 1.06, duration: 0.36), .scale(to: 1, duration: 0.24)]))
		stone.position = CGPoint(x: at.x, y: at.y + cell / 8)
		let drop = SKAction.move(to: at, duration: 0.35)
		drop.timingMode = .easeIn
		stone.run(drop, withKey: "push")
		for (i, x) in [-0.23, 0.05, 0.25].enumerated() {
			let puff = SKShapeNode(circleOfRadius: cell * (i == 1 ? 0.15 : 0.13))
			puff.fillColor = SKColor(red: 235 / 255, green: 235 / 255, blue: 230 / 255, alpha: 0.85)
			puff.strokeColor = .clear
			puff.position = CGPoint(x: at.x + cell * x, y: at.y)
			puff.zPosition = 110
			puff.alpha = 0
			puff.setScale(0.5)
			addChild(puff)
			puff.run(.sequence([
				.wait(forDuration: 0.05 + Double(i) * 0.1),
				.group([
					.moveBy(x: 0, y: cell * 0.7, duration: 0.9), .scale(to: 1.4, duration: 0.9),
					.sequence([.fadeAlpha(to: 0.85, duration: 0.22), .fadeOut(withDuration: 0.68)]),
				]),
				.removeFromParent(),
			]))
		}
	}

	/// 石の印＝ボタンの上は緑の光・固まったら金の枠（Web 版 render-chars.js addStoneGlow・addStoneLockedMark）
	func markStone(_ origin: String, _ mark: StoneMark) {
		guard let n = objNodes[origin] else { return }
		n.childNode(withName: "mark")?.removeFromParent()
		guard mark != .none else { return }
		let side = cell - 2
		let box = SKShapeNode(rectOf: CGSize(width: side, height: side), cornerRadius: 3)
		box.name = "mark"
		box.zPosition = 1
		box.lineWidth = 2
		if mark == .locked {
			box.fillColor = .clear
			box.strokeColor = SKColor(red: 1, green: 230 / 255, blue: 140 / 255, alpha: 0.8)
		} else {
			box.fillColor = SKColor(red: 80 / 255, green: 1, blue: 100 / 255, alpha: 0.38)
			box.strokeColor = SKColor(red: 60 / 255, green: 1, blue: 80 / 255, alpha: 0.6)
			box.run(.repeatForever(.sequence([.fadeAlpha(to: 0.6, duration: 0.6), .fadeAlpha(to: 1, duration: 0.6)])))
		}
		n.addChild(box)
	}

	/// 描かずにおいた物の絵を出す（条件がそろって現れた宝箱・入口）
	func revealObj(r: Int, c: Int) {
		guard let atlas, let s = skipped.removeValue(forKey: "\(r),\(c)") else { return }
		objNodes["\(r),\(c)"] = addSprite(s.part, frames: s.frames, at: center(r: CGFloat(r), c: CGFloat(c)), z: s.z, atlas: atlas)
	}

	private func addSprite(_ p: CellsFile.Part, frames: [Int]? = nil, at pos: CGPoint, z: CGFloat, atlas: SpriteAtlas) -> SKSpriteNode? {
		let frames = frames ?? Array(0..<(atlas.frameCount(p.sprite) ?? 1))
		guard let tex = atlas.texture(p.sprite, palette: p.palette, frame: frames.first ?? 0, flipX: p.flipX),
			  let size = atlas.size(p.sprite) else { return nil }
		let n = SKSpriteNode(texture: tex)
		// 32 ドット＝1 セル。大きい絵（64・96 ドット）は同じ倍率のままセルの中心に置く
		n.size = CGSize(width: size.width / 32 * cell, height: size.height / 32 * cell)
		n.position = pos
		n.zPosition = z
		addChild(n)
		if frames.count > 1 { animated.append((n, p, frames)) }
		return n
	}

	private func draw(_ look: CellsFile.Look, r: Int, c: Int, atlas: SpriteAtlas, skipObj: Bool) {
		let pos = center(r: CGFloat(r), c: CGFloat(c))
		var z: CGFloat = 0
		@discardableResult
		func rect(_ color: String?) -> SKSpriteNode {
			let n = SKSpriteNode(color: .css(color), size: CGSize(width: cell, height: cell))
			n.position = pos
			n.zPosition = z
			z += 1
			addChild(n)
			return n
		}
		@discardableResult
		func sprite(_ p: CellsFile.Part, frames: [Int]? = nil) -> SKSpriteNode? {
			defer { z += 1 }
			return addSprite(p, frames: frames, at: pos, z: z, atlas: atlas)
		}
		func connect(_ conn: CellsFile.Connect) {
			if let fill = conn.fill { rect(fill) }
			for p in conn.sprs { sprite(p) }
		}

		let base = rect(look.base)
		if let o = look.openBase { gateBases["\(r),\(c)"] = (base, .css(look.base), .css(o)) }
		if let gc = look.groundConnect { connect(gc) } else if let g = look.ground { sprite(g) }
		if let oc = look.objConnect { connect(oc) }
		if let o = look.obj {
			openParts["\(r),\(c)"] = look.openObj
			if skipObj { skipped["\(r),\(c)"] = (o, look.objFrames, z) } else { objNodes["\(r),\(c)"] = sprite(o, frames: look.objFrames) }
		}
	}
}
