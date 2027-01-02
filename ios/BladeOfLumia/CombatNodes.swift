// 段7：戦いの見た目（敵の絵・体当たりの予告・ダメージの数字・ハート・倒れた画面）。
// 決まりは Enemy.swift が持つ＝ここは描くだけ。見た目の数値は Web 版の CSS（board.css・effects.css・overlays.css）に合わせた。

import SpriteKit

/// 敵1体の絵。足元を原点にする（予告の伸び縮みが足元を軸にするため＝Web 版 transform-origin 50% 100%）
final class EnemyNode: SKSpriteNode {
	private let meta: CombatRules.Enemy
	private unowned let atlas: SpriteAtlas
	private let cell: CGFloat

	init(meta: CombatRules.Enemy, atlas: SpriteAtlas, cell: CGFloat) {
		self.meta = meta
		self.atlas = atlas
		self.cell = cell
		super.init(texture: nil, color: .red, size: CGSize(width: cell, height: cell))
		anchorPoint = CGPoint(x: 0.5, y: 0)
		zPosition = 90
	}

	required init?(coder: NSCoder) { fatalError() }

	private var animFrame = 0
	/// 横向きの絵の左右反転（勇者が左に居る）
	var flipX = false {
		didSet { if flipX != oldValue { setAnimFrame(animFrame) } }
	}

	func setAnimFrame(_ f: Int) {
		animFrame = f
		texture = atlas.texture(meta.sprite, palette: meta.pal, frame: f, flipX: flipX)
	}

	func place(_ p: HalfPos, on board: BoardNode, animated: Bool) {
		let to = board.point(r: CGFloat(p.y2) / 2 + 1, c: CGFloat(p.x2) / 2 + 0.5)
		removeAction(forKey: "walk")
		if animated { run(.move(to: to, duration: 0.08), withKey: "walk") } else { position = to }
	}

	/// 体当たりの予告＝伸び縮み2往復（enemy-slam）と、赤い点滅（enemy-unblockable-flash 160ms）
	func startWindup(seconds: TimeInterval) {
		let quarter = seconds / 4
		let squash = SKAction.scaleX(to: 1.22, y: 0.86, duration: quarter)
		let back = SKAction.scaleX(to: 1, y: 1, duration: quarter)
		squash.timingMode = .easeInEaseOut
		back.timingMode = .easeInEaseOut
		run(.repeat(.sequence([squash, back]), count: 2), withKey: "windup")
		run(.repeatForever(.sequence([
			.run { [weak self] in self?.colorBlendFactor = 0.65 }, .wait(forDuration: 0.08),
			.run { [weak self] in self?.colorBlendFactor = 0.2 }, .wait(forDuration: 0.08),
		])), withKey: "flash")
	}

	func endWindup() {
		removeAction(forKey: "windup")
		removeAction(forKey: "flash")
		xScale = 1
		yScale = 1
		colorBlendFactor = 0
	}
}

/// 飛んでいる槍（段12）。絵は右向き＝飛ぶ向きへ回す。
/// 大きさは Web 版（0.35 マス四方に縮めた絵）と同じ面積で、縦横比は元の絵（8×4）のまま
final class ShotNode: SKSpriteNode {
	init(_ s: EnemyShot, spear: CombatRules.Spear, atlas: SpriteAtlas, board: BoardNode) {
		super.init(texture: atlas.texture(spear.sprite, palette: spear.pal), color: .clear,
				   size: CGSize(width: board.cell * 0.5, height: board.cell * 0.25))
		zRotation = atan2(CGFloat(-s.dy), CGFloat(s.dx))
		position = board.center(r: s.y, c: s.x)
		zPosition = 110   // 勇者（100）と構えた剣の上＝当たる瞬間が隠れない
	}

	required init?(coder: NSCoder) { fatalError() }

	/// 1刻みぶん進める（刻みの長さいっぱいに動かす＝止まって見えない）
	func fly(to s: EnemyShot, on board: BoardNode, seconds: TimeInterval) {
		run(.move(to: board.center(r: s.y, c: s.x), duration: seconds), withKey: "fly")
	}

	/// 当たった所まで飛んでから消える
	func vanish(at s: EnemyShot, on board: BoardNode, seconds: TimeInterval) {
		run(.sequence([.move(to: board.center(r: s.y, c: s.x), duration: seconds), .removeFromParent()]), withKey: "fly")
	}
}

extension BoardNode {
	/// 敵に入ったダメージの数字（Web 版 .enemy-dmg＝黄色・0.7 秒で上へ消える）
	func popDamage(_ damage: Int, at p: HalfPos) {
		let l = SKLabelNode(text: "-\(damage)")
		l.fontName = "Menlo-Bold"
		l.fontSize = max(14, cell * 0.36)
		l.fontColor = SKColor(red: 1, green: 0.93, blue: 0.27, alpha: 1)
		l.position = point(r: CGFloat(p.y2) / 2, c: CGFloat(p.x2) / 2 + 0.5)
		l.zPosition = 130
		addChild(l)
		l.run(.sequence([
			.group([.moveBy(x: 0, y: cell * 0.6, duration: 0.7), .fadeOut(withDuration: 0.7)]),
			.removeFromParent(),
		]))
	}
}

extension BoardNode {
	/// 盾のある側に出る印（Web 版 showShieldBlockEffect の ✦＝防いだ／showShieldPierceEffect の ×＝盾では防げない攻撃が通った）
	func popShieldMark(blocked: Bool, hero w: Walker) {
		let l = SKLabelNode(text: blocked ? "✦" : "×")
		l.fontName = "HiraginoSans-W6"
		l.fontSize = cell * 0.7
		l.fontColor = blocked ? SKColor(red: 1, green: 0.87, blue: 0.27, alpha: 1) : SKColor(red: 1, green: 0.24, blue: 0.19, alpha: 1)
		l.verticalAlignmentMode = .center
		let d = w.dir.delta
		l.position = center(r: CGFloat(w.row) + CGFloat(d.dy) * 0.6, c: CGFloat(w.col) + CGFloat(d.dx) * 0.6)
		l.zPosition = 125
		l.setScale(0.5)
		addChild(l)
		l.run(.sequence([.scale(to: 1.3, duration: 0.14), .group([.scale(to: 1, duration: 0.21), .fadeOut(withDuration: 0.21)]), .removeFromParent()]))
	}
}

/// 勇者が持つ盾の絵（勇者のノードの子＝歩くと一緒に動き、被弾の点滅も一緒に薄くなる）
final class ShieldNode: SKSpriteNode {
	private typealias Geo = (spr: String, flipX: Bool, ox: CGFloat, oy: CGFloat, w: CGFloat, h: CGFloat, behind: Bool)
	/// 勇者のセルの左上からのずれと大きさ（セル単位）＝Web 版 render-chars.js addShieldOverlay をセル 48px で計算した値。
	/// 勇者は左利き＝盾は右手。上向きは体の後ろに裏面が見える
	private static let idle: [Dir: Geo] = [
		.down: ("shield", false, -0.055, 0.345, 0.712, 0.712, false),
		.right: ("shieldSide", false, 0.555, 0.333, 0.299, 0.774, false),
		.left: ("shieldSide", true, 0.146, 0.333, 0.299, 0.774, false),
		.up: ("shieldBack", false, 0.474, 0.458, 0.568, 0.568, true),
	]
	/// 剣を構えている間は右手の側へ回る（同 SHIELD_ATK_GEO）
	private static let attack: [Dir: Geo] = [
		.down: ("shieldSide", true, 0.095, 0.293, 0.299, 0.774, false),
		.up: ("shieldSide", false, 0.615, 0.333, 0.299, 0.774, false),
		.right: ("shield", false, 0.063, 0.503, 0.534, 0.534, false),
		.left: ("shieldBack", false, 0.386, 0.590, 0.568, 0.351, true),
	]

	func show(_ dir: Dir, posing: Bool, palette: String, atlas: SpriteAtlas, cell: CGFloat) {
		let g = (posing ? Self.attack : Self.idle)[dir]!
		texture = atlas.texture(g.spr, palette: palette, flipX: g.flipX)
		size = CGSize(width: g.w * cell, height: g.h * cell)
		position = CGPoint(x: (g.ox + g.w / 2 - 0.5) * cell, y: (0.5 - g.oy - g.h / 2) * cell)
		zPosition = g.behind ? -2 : 1
	}
}

/// 床の落とし物の絵（段10）。マップに置いた物と同じくセルいっぱいの箱に描く（余白は絵の側にある）
final class DropNode: SKSpriteNode {
	init(_ d: FloorDrops.Drop, atlas: SpriteAtlas, board: BoardNode) {
		super.init(texture: atlas.texture(d.kind.rawValue, palette: d.kind.rawValue), color: .clear,
				   size: CGSize(width: board.cell, height: board.cell))
		position = board.center(r: CGFloat(d.r), c: CGFloat(d.c))
		zPosition = 80   // 敵（90）と勇者（100）の下
	}

	required init?(coder: NSCoder) { fatalError() }
}

extension BoardNode {
	/// 茂みから出た物が浮かんで消える（Web 版 player.js spawnDropEffect と drop-popup＝0.6 秒）
	func popDrop(_ kind: DropKind, r: Int, c: Int, atlas: SpriteAtlas) {
		guard let tex = atlas.texture(kind.rawValue, palette: kind.rawValue) else { return }
		let n = SKSpriteNode(texture: tex, size: CGSize(width: cell, height: cell))
		n.position = center(r: CGFloat(r), c: CGFloat(c))
		n.zPosition = 120
		addChild(n)
		n.run(.sequence([
			.group([.moveBy(x: 0, y: cell * 0.38, duration: 0.36), .scale(to: 1.2, duration: 0.36)]),
			.group([.moveBy(x: 0, y: cell * 0.25, duration: 0.24), .scale(to: 0.8, duration: 0.24), .fadeOut(withDuration: 0.24)]),
			.removeFromParent(),
		]))
	}
}

/// 財布（ルピーの絵と数・Web 版 #hud-wallet）と、持っているときだけ右に並ぶ鍵の数（段19）。原点は中心
final class WalletNode: SKNode {
	private let icon: SKSpriteNode
	private let label = SKLabelNode(fontNamed: "Menlo-Bold")
	private let keyIcon: SKSpriteNode
	private let keyLabel = SKLabelNode(fontNamed: "Menlo-Bold")
	/// 見えている幅（絵の箱の余白は除く）
	private(set) var width: CGFloat = 0

	init(atlas: SpriteAtlas) {
		keyIcon = SKSpriteNode(texture: atlas.texture("key", palette: "key"), size: CGSize(width: 32, height: 32))
		icon = SKSpriteNode(texture: atlas.texture("rupee", palette: "rupee"), size: CGSize(width: 40, height: 40))
		super.init()
		for l in [label, keyLabel] {
			l.fontSize = 18
			l.fontColor = .white
			l.verticalAlignmentMode = .center
			l.horizontalAlignmentMode = .left
			addChild(l)
		}
		addChild(icon)
		addChild(keyIcon)
	}

	required init?(coder: NSCoder) { fatalError() }

	func show(_ rupees: Int, keys: Int) {
		label.text = "\(rupees)"
		// 絵は箱の中で半分ほどの幅＝見えている幅（20）で真ん中に寄せる
		let purse = 20 + 6 + label.frame.width
		keyLabel.text = "\(keys)"
		keyIcon.isHidden = keys == 0
		keyLabel.isHidden = keys == 0
		width = purse + (keys == 0 ? 0 : 10 + 20 + 4 + keyLabel.frame.width)
		icon.position.x = -width / 2 + 10
		label.position.x = -width / 2 + 26
		keyIcon.position.x = -width / 2 + purse + 20
		keyLabel.position.x = -width / 2 + purse + 34
	}
}

/// 体力のハート（5つごとに折り返す・原点は1段目の中心）
final class HeartsNode: SKNode {
	private unowned let atlas: SpriteAtlas
	private var icons: [SKSpriteNode] = []
	private let layout: ScreenLayout
	/// 1段目より下へ伸びる高さ（財布をその下に置く）
	private(set) var extraHeight: CGFloat = 0

	init(atlas: SpriteAtlas, layout: ScreenLayout) {
		self.atlas = atlas
		self.layout = layout
		super.init()
	}

	required init?(coder: NSCoder) { fatalError() }

	func show(_ hearts: [HeroHealth.Heart]) {
		let l = layout.hearts(hearts.count)
		if icons.count != hearts.count {
			removeAllChildren()
			// 絵は 32 ドットの箱の中で半分ほどの大きさ＝箱どうしは重ねて並べる
			icons = hearts.indices.map { i in
				let n = SKSpriteNode(color: .clear, size: CGSize(width: l.box, height: l.box))
				let row = i / l.perRow
				// 2段になったら左をそろえる
				let inRow = min(hearts.count, l.perRow)
				n.position = CGPoint(x: (CGFloat(i % l.perRow) - CGFloat(inRow - 1) / 2) * l.step, y: -CGFloat(row) * l.rowStep)
				addChild(n)
				return n
			}
		}
		extraHeight = CGFloat(max(0, hearts.count - 1) / l.perRow) * l.rowStep
		for (n, h) in zip(icons, hearts) { n.texture = atlas.texture(h.rawValue, palette: h.rawValue) }
	}
}

/// 倒れた画面（Web 版 #gameover-overlay＝暗い幕・GAME OVER・もう一度）
final class GameOverNode: SKNode {
	private let button: SKShapeNode

	init(size: CGSize) {
		button = SKShapeNode(rectOf: CGSize(width: 168, height: 52), cornerRadius: 10)
		super.init()
		zPosition = 1000
		let veil = SKSpriteNode(color: SKColor(white: 0, alpha: 0.85), size: size)
		veil.position = CGPoint(x: size.width / 2, y: size.height / 2)
		addChild(veil)
		let title = SKLabelNode(text: "GAME OVER")
		title.fontName = "Menlo-Bold"
		title.fontSize = 40
		title.fontColor = SKColor(red: 1, green: 0.24, blue: 0.19, alpha: 1)
		title.position = CGPoint(x: size.width / 2, y: size.height / 2 + 28)
		title.zPosition = 1
		addChild(title)
		button.fillColor = SKColor(red: 0.10, green: 0.13, blue: 0.16, alpha: 1)
		button.strokeColor = SKColor(red: 0.23, green: 0.29, blue: 0.35, alpha: 1)
		button.lineWidth = 2
		button.position = CGPoint(x: size.width / 2, y: size.height / 2 - 40)
		button.zPosition = 1
		let label = SKLabelNode(text: "もう一度")
		label.fontName = "HiraginoSans-W6"
		label.fontSize = 18
		label.fontColor = .white
		label.verticalAlignmentMode = .center
		label.zPosition = 1
		button.addChild(label)
		addChild(button)
	}

	required init?(coder: NSCoder) { fatalError() }

	func retryHit(_ p: CGPoint) -> Bool { button.frame.insetBy(dx: -12, dy: -12).contains(p) }
}
