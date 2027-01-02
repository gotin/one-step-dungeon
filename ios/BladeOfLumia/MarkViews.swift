// 段18-2：目的地の印の見た目。遊ぶ画面の矢印（Web 版 #hud-mark-guide）と、矢印の段ごとの見た目（game/css/boss.css の .mark-dist-*）

import SpriteKit

/// 距離の段ごとの矢印。近いほど大きく明るい（Web 版の値を、指で持つ画面に合わせて少し大きくし、遠い段は読めるように明るくした）
enum MarkArrow {
	static func label(_ g: MarkGuide) -> SKLabelNode {
		let (size, color, alpha): (CGFloat, String, CGFloat)
		switch g.band {
		case "near": (size, color, alpha) = (28, "#fff6c0", 1)
		case "mid": (size, color, alpha) = (23, "#ffe060", 0.85)
		case "far": (size, color, alpha) = (18, "#c8a848", 0.85)
		case "distant": (size, color, alpha) = (14, "#a89460", 0.8)
		default: (size, color, alpha) = (23, "#fff6c0", 1)
		}
		let l = SKLabelNode(text: g.arrow + "\u{FE0E}")   // 付けないと斜めの矢印が絵文字の四角になる
		l.fontName = g.band == "near" ? "HiraginoSans-W8" : "HiraginoSans-W6"
		l.fontSize = size
		l.fontColor = .css(color)
		l.alpha = alpha
		l.verticalAlignmentMode = .center
		l.horizontalAlignmentMode = .center
		return l
	}
}

/// 選んでいる目的地の名前・種類の色・向き。原点は箱の真ん中
final class MarkGuideNode: SKNode {
	init(_ mark: Mark, guide: MarkGuide, color: String, size: CGSize) {
		super.init()
		let box = SKShapeNode(rect: CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height), cornerRadius: 8)
		box.fillColor = SKColor(red: 0.04, green: 0.08, blue: 0.09, alpha: 0.7)
		box.strokeColor = SKColor(white: 1, alpha: 0.2)
		addChild(box)

		let name = SKLabelNode(text: mark.label)
		name.fontName = "HiraginoSans-W6"
		name.fontSize = 12
		name.fontColor = .css("#e0e8f0")
		name.verticalAlignmentMode = .center
		// 長い名前（「果ての火口跡（かけら）」）は枠に収まるまで縮める
		name.fontSize *= min(1, (size.width - 10) / max(1, name.frame.width))
		name.position.y = size.height / 2 - 12
		addChild(name)

		let y = -size.height / 2 + 18
		let dot = SKSpriteNode(color: .css(color), size: CGSize(width: 9, height: 9))
		dot.position = CGPoint(x: -26, y: y)
		addChild(dot)
		let arrow = MarkArrow.label(guide)
		arrow.position = CGPoint(x: 0, y: y)
		addChild(arrow)
		if guide.here {
			let here = SKLabelNode(text: "この画面")
			here.fontName = "HiraginoSans-W3"
			here.fontSize = 11
			here.fontColor = .css("#fff6c0")
			here.verticalAlignmentMode = .center
			here.horizontalAlignmentMode = .left
			here.position = CGPoint(x: 16, y: y)
			addChild(here)
		}
	}

	required init?(coder: NSCoder) { fatalError() }
}
