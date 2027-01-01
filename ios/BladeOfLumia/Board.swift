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
	/// 2 コマの絵（木・人）を 400ms ごとに切り替える（shared/sprites.js の startAnimLoop と同じ間隔）
	private var animated: [(node: SKSpriteNode, part: CellsFile.Part)] = []
	private weak var atlas: SpriteAtlas?

	init(stage: CellsFile.Stage, looks: [CellsFile.Look], atlas: SpriteAtlas, cell: CGFloat) {
		rows = stage.rows
		cols = stage.cols
		self.cell = cell
		self.atlas = atlas
		super.init()
		for r in 0..<rows {
			for c in 0..<cols {
				draw(looks[stage.cells[r][c]], r: r, c: c, atlas: atlas)
			}
		}
		if !animated.isEmpty {
			var frame = 0
			run(.repeatForever(.sequence([.wait(forDuration: 0.4), .run { [weak self] in
				guard let self, let atlas = self.atlas else { return }
				frame = (frame + 1) % 12
				for (node, p) in self.animated {
					node.texture = atlas.texture(p.sprite, palette: p.palette, frame: frame, flipX: p.flipX)
				}
			}])))
		}
	}

	required init?(coder: NSCoder) { fatalError() }

	/// セル (r, c) の中心（盤面ノードの座標）
	func center(r: CGFloat, c: CGFloat) -> CGPoint {
		CGPoint(x: (c + 0.5) * cell, y: (CGFloat(rows) - r - 0.5) * cell)
	}

	private func draw(_ look: CellsFile.Look, r: Int, c: Int, atlas: SpriteAtlas) {
		let pos = center(r: CGFloat(r), c: CGFloat(c))
		var z: CGFloat = 0
		func rect(_ color: String?) {
			let n = SKSpriteNode(color: .css(color), size: CGSize(width: cell, height: cell))
			n.position = pos
			n.zPosition = z
			z += 1
			addChild(n)
		}
		func sprite(_ p: CellsFile.Part) {
			guard let tex = atlas.texture(p.sprite, palette: p.palette, flipX: p.flipX),
				  let size = atlas.size(p.sprite) else { return }
			let n = SKSpriteNode(texture: tex)
			// 32 ドット＝1 セル。大きい絵（64・96 ドット）は同じ倍率のままセルの中心に置く
			n.size = CGSize(width: size.width / 32 * cell, height: size.height / 32 * cell)
			n.position = pos
			n.zPosition = z
			z += 1
			addChild(n)
			if (atlas.frameCount(p.sprite) ?? 1) > 1 { animated.append((n, p)) }
		}
		func connect(_ conn: CellsFile.Connect) {
			if let fill = conn.fill { rect(fill) }
			conn.sprs.forEach(sprite)
		}

		rect(look.base)
		if let gc = look.groundConnect { connect(gc) } else if let g = look.ground { sprite(g) }
		if let oc = look.objConnect { connect(oc) }
		if let o = look.obj { sprite(o) }
	}
}
