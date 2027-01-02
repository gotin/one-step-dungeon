// 段20：記録があるときに、起動して最初に出す画面（続きから／はじめから）。開始画面の絵は段43で作る。

import SpriteKit

final class TitleNode: SKNode {
	private var buttons: [SKShapeNode] = []

	init(_ menu: TitleMenu, size: CGSize) {
		super.init()
		zPosition = 1100
		let veil = SKSpriteNode(color: SKColor(red: 0.03, green: 0.05, blue: 0.07, alpha: 0.9), size: size)
		veil.position = CGPoint(x: size.width / 2, y: size.height / 2)
		addChild(veil)
		if menu.confirming {
			addText("保存した記録は消える。", 17, "#ffffff", y: size.height / 2 + 84, size)
			addText("本当に はじめから にする？", 17, "#ffffff", y: size.height / 2 + 56, size)
		} else {
			addText("Blade of Lumia", 34, "#ffd24a", y: size.height / 2 + 74, size)
		}
		for (i, text) in menu.labels.enumerated() {
			let b = SKShapeNode(rectOf: CGSize(width: 220, height: 52), cornerRadius: 10)
			let on = i == menu.selected
			b.fillColor = SKColor(white: 1, alpha: on ? 0.18 : 0.06)
			b.strokeColor = on ? .css("#ffd24a") : SKColor(white: 1, alpha: 0.35)
			b.lineWidth = 2
			b.position = CGPoint(x: size.width / 2, y: size.height / 2 - 8 - CGFloat(i) * 68)
			b.zPosition = 1
			addChild(b)
			buttons.append(b)
			addText(text, 18, "#ffffff", y: b.position.y, size)
		}
	}

	required init?(coder: NSCoder) { fatalError() }

	func hit(_ p: CGPoint) -> Int? { buttons.firstIndex { $0.frame.insetBy(dx: -8, dy: -6).contains(p) } }

	private func addText(_ text: String, _ fontSize: CGFloat, _ color: String, y: CGFloat, _ size: CGSize) {
		let l = SKLabelNode(text: text)
		l.fontName = "HiraginoSans-W6"
		l.fontSize = fontSize
		l.fontColor = .css(color)
		l.verticalAlignmentMode = .center
		l.position = CGPoint(x: size.width / 2, y: y)
		l.zPosition = 2
		addChild(l)
	}
}
