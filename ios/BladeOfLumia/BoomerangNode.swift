// 段24：飛んでいるブーメランの見た目。決まりは Boomerang.swift が持つ＝ここは描くだけ。

import SpriteKit

final class BoomerangNode: SKNode {
	private let cargoNode = SKSpriteNode()

	init(_ b: Boomerang, atlas: SpriteAtlas, board: BoardNode, tickMs: Int) {
		super.init()
		// 絵は 32 ドットの箱の中で6割ほどの大きさ（Web 版と同じ 0.35 × 1.71 マス）
		let blade = SKSpriteNode(texture: atlas.texture("boomerang", palette: b.tier.pal), size: CGSize(width: board.cell * 0.6, height: board.cell * 0.6))
		blade.run(.repeatForever(.rotate(byAngle: -2 * .pi, duration: b.spinSeconds(tickMs: tickMs))))
		addChild(blade)
		cargoNode.size = CGSize(width: board.cell * 0.55, height: board.cell * 0.55)
		cargoNode.zPosition = 1
		addChild(cargoNode)
		position = board.center(r: b.y, c: b.x)
		zPosition = 110   // 敵の槍と同じ＝勇者（100）と構えた剣の上
	}

	required init?(coder: NSCoder) { fatalError() }

	/// 1刻みぶん進める。運んでいる物は最後に取った1つを重ねる
	func fly(to b: Boomerang, cargo: SKTexture?, on board: BoardNode, seconds: TimeInterval) {
		cargoNode.texture = cargo
		cargoNode.isHidden = cargo == nil
		run(.move(to: board.center(r: b.y, c: b.x), duration: seconds), withKey: "fly")
	}

	func caught(at p: CGPoint, seconds: TimeInterval) {
		run(.sequence([.move(to: p, duration: seconds), .removeFromParent()]), withKey: "fly")
	}
}

extension BoardNode {
	/// 気絶の印＝印が出ている間は動かない
	func showStun(at p: HalfPos, seconds: TimeInterval) {
		let l = SKLabelNode(text: "⭐")
		l.fontSize = max(14, cell * 0.36)
		l.position = point(r: CGFloat(p.y2) / 2, c: CGFloat(p.x2) / 2 + 0.5)
		l.zPosition = 129
		addChild(l)
		l.run(.sequence([
			.wait(forDuration: seconds * 0.6),
			.group([.fadeOut(withDuration: seconds * 0.4), .moveBy(x: 0, y: 12, duration: seconds * 0.4)]),
			.removeFromParent(),
		]))
	}
}
