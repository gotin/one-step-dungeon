// 段23：爆弾の見た目（置いた爆弾・届く範囲の予告・爆発）。決まりは Bombs.swift が持つ＝ここは描くだけ。
// 見た目の数値は Web 版の game/css/effects.css（bomb-placed・bomb-range-cell・blast-cell・explosion-anim）に合わせた。

import SpriteKit

/// 置いた爆弾と、爆風が届く範囲の外形。どちらも 0.4 秒の同じ拍で明滅する＝「この爆弾の範囲」と読める
final class BombNode: SKNode {
	init(_ b: Bombs.Bomb, range: [(r: Int, c: Int, distance: Double)], atlas: SpriteAtlas, board: BoardNode) {
		super.init()
		let cell = board.cell, inside = Set(range.map { "\($0.r),\($0.c)" })
		let fill = CGMutablePath(), edge = CGMutablePath()
		for q in range {
			let a = board.point(r: CGFloat(q.r), c: CGFloat(q.c)), d = board.point(r: CGFloat(q.r + 1), c: CGFloat(q.c + 1))
			fill.addRect(CGRect(x: a.x, y: d.y, width: cell, height: cell))
			// 隣が範囲の外の辺だけ＝格子ではなく形が1本の線で読める
			for (dr, dc, from, to) in [(-1, 0, a, CGPoint(x: d.x, y: a.y)), (1, 0, CGPoint(x: a.x, y: d.y), d),
									   (0, -1, a, CGPoint(x: a.x, y: d.y)), (0, 1, CGPoint(x: d.x, y: a.y), d)] where !inside.contains("\(q.r + dr),\(q.c + dc)") {
				edge.move(to: from)
				edge.addLine(to: to)
			}
		}
		let orange = SKColor(red: 1, green: 0.52, blue: 0.2, alpha: 1)
		let area = SKShapeNode(path: fill), line = SKShapeNode(path: edge)
		area.fillColor = orange.withAlphaComponent(0.14)
		area.strokeColor = .clear
		line.strokeColor = orange.withAlphaComponent(0.95)
		line.lineWidth = 3
		line.lineCap = .square
		for n in [area, line] {
			n.zPosition = 81   // 落とし物（80）の上・敵（90）と勇者（100）の下
			n.alpha = 0.55
			n.run(.repeatForever(.sequence([.fadeAlpha(to: 1, duration: 0.2), .fadeAlpha(to: 0.55, duration: 0.2)])))
			addChild(n)
		}
		let bomb = SKSpriteNode(texture: atlas.texture("bombItem", palette: "bombItem"), color: .white, size: CGSize(width: cell, height: cell))
		bomb.position = board.center(r: CGFloat(b.r), c: CGFloat(b.c))
		bomb.zPosition = 82
		bomb.run(.repeatForever(.sequence([.scale(to: 1.15, duration: 0.2), .scale(to: 1, duration: 0.2)])))
		addChild(bomb)
	}

	required init?(coder: NSCoder) { fatalError() }
}

extension BoardNode {
	/// 真ん中の閃光と、効いたセルの塗り（内側から順に灯る）
	func playBlast(r: Int, c: Int, cells: [(r: Int, c: Int, distance: Double)]) {
		for q in cells {
			let n = SKSpriteNode(texture: Self.blastCell, size: CGSize(width: cell, height: cell))
			n.position = center(r: CGFloat(q.r), c: CGFloat(q.c))
			n.zPosition = 111
			n.alpha = 0
			n.setScale(0.55)
			addChild(n)
			n.run(.sequence([
				.wait(forDuration: q.distance * 0.06),
				.group([.fadeAlpha(to: 0.95, duration: 0.126), .scale(to: 1, duration: 0.126)]),
				.fadeOut(withDuration: 0.294),
				.removeFromParent(),
			]))
		}
		let flash = SKSpriteNode(texture: Self.blastFlash, size: CGSize(width: cell * 3, height: cell * 3))
		flash.position = center(r: CGFloat(r), c: CGFloat(c))
		flash.zPosition = 112
		flash.setScale(0.3)
		addChild(flash)
		flash.run(.sequence([
			.group([.scale(to: 1.1, duration: 0.225), .fadeAlpha(to: 0.9, duration: 0.225)]),
			.group([.scale(to: 1.5, duration: 0.225), .fadeOut(withDuration: 0.225)]),
			.removeFromParent(),
		]))
	}

	private static let blastCell = radial([(255, 232, 130, 0.85, 0), (255, 130, 30, 0.72, 0.55), (215, 50, 10, 0.5, 1)])
	private static let blastFlash = radial([(255, 220, 60, 0.92, 0), (255, 100, 20, 0.7, 0.4), (255, 40, 0, 0.3, 0.7), (255, 40, 0, 0, 1)], circle: true)

	/// 真ん中から外へ色が変わる四角（CSS の radial-gradient）。circle＝円の外は透明
	private static func radial(_ stops: [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)], circle: Bool = false) -> SKTexture {
		let side: CGFloat = 96
		let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { ctx in
			let colors = stops.map { UIColor(red: $0.0 / 255, green: $0.1 / 255, blue: $0.2 / 255, alpha: $0.3).cgColor }
			guard let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: stops.map(\.4)) else { return }
			let mid = CGPoint(x: side / 2, y: side / 2)
			ctx.cgContext.drawRadialGradient(g, startCenter: mid, startRadius: 0, endCenter: mid, endRadius: circle ? side / 2 : side / 2 * 2.squareRoot(), options: [])
		}
		return SKTexture(image: image)
	}
}
