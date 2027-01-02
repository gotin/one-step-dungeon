// 段9：画面の下に短く出る知らせ（Web 版 game/ui.js pulse と #msg-bar）。2 秒で消える。次が来たら入れ替わる。
// 見た目の数値は game/css/overlays.css #msg-bar に合わせた。

import SpriteKit

final class MessageBar: SKNode {
	private unowned let atlas: SpriteAtlas

	init(atlas: SpriteAtlas) {
		self.atlas = atlas
		super.init()
	}

	required init?(coder: NSCoder) { fatalError() }

	/// icons＝文の頭に並べる絵（絵の名前とパレット）
	func show(_ text: String, icons: [(sprite: String, palette: String)] = [], seconds: TimeInterval = 2) {
		removeAllActions()
		removeAllChildren()
		let label = SKLabelNode(text: text)
		label.fontName = "HiraginoSans-W3"
		label.fontSize = 14
		label.fontColor = SKColor(red: 0.75, green: 0.94, blue: 0.75, alpha: 1)
		label.verticalAlignmentMode = .center
		label.horizontalAlignmentMode = .left
		label.zPosition = 1

		let textures = icons.compactMap { atlas.texture($0.sprite, palette: $0.palette) }
		let iconW: CGFloat = 24, iconsW = iconW * CGFloat(textures.count), gap: CGFloat = textures.isEmpty ? 0 : 6
		let content = iconsW + gap + label.frame.width
		label.position.x = -content / 2 + iconsW + gap
		for (i, texture) in textures.enumerated() {
			let n = SKSpriteNode(texture: texture, size: CGSize(width: iconW, height: iconW))
			n.position.x = -content / 2 + iconW * (CGFloat(i) + 0.5)
			n.zPosition = 1
			addChild(n)
		}

		let box = SKShapeNode(rectOf: CGSize(width: content + 36, height: 32), cornerRadius: 6)
		box.fillColor = SKColor(red: 0, green: 0.08, blue: 0, alpha: 0.88)
		box.strokeColor = SKColor(red: 0.29, green: 0.54, blue: 0.29, alpha: 1)
		box.lineWidth = 1
		addChild(box)
		addChild(label)
		run(.sequence([.wait(forDuration: seconds), .run { [weak self] in self?.removeAllChildren() }]))
	}
}
