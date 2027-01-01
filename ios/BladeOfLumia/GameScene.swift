// 段3〜4：開始の画面を描き、勇者をタッチで歩かせる。
// 横持ち＝盤面を画面の高さいっぱいに真ん中へ。左の空きに移動の操作（十字キーかスティック）。
// 右上のボタンで操作の案を切り替える（実機で2案を触って選ぶため・選んだ案は覚えておく）。

import SpriteKit

final class GameScene: SKScene {
	private var atlas: SpriteAtlas?
	private var cells: CellsFile?
	private var map: MapFile?
	private var rules: WalkRules?
	private var board: BoardNode?
	private var hero: SKSpriteNode?
	private var walker: Walker?

	private var style: ControlStyle = ControlStyle(rawValue: UserDefaults.standard.string(forKey: "controlStyle") ?? "") ?? .stick
	private var control: MoveControl?
	private var styleButton: SKLabelNode?
	private var touchOwners: [ObjectIdentifier: MoveControl] = [:]

	/// 1歩（半マス）にかかる時間＝Web 版の TICK_MS 120ms
	private let stepSeconds: TimeInterval = 0.12
	private var lastStepAt: TimeInterval = 0
	private var stepCount = 0

	override func didMove(to view: SKView) {
		backgroundColor = SKColor(red: 0.08, green: 0.09, blue: 0.12, alpha: 1)
		view.isMultipleTouchEnabled = true
		do {
			atlas = try SpriteAtlas()
			cells = try CellsFile.load()
			map = try Self.decode(MapFile.self, "map")
			rules = try Self.decode(WalkRules.self, "rules")
		} catch {
			showError(error.localizedDescription)
			return
		}
		if let map, let rules, let stage = map.layers[map.startPos.layer]?.stages[map.startPos.stage] {
			walker = Walker(stage: stage, rules: rules, row: map.startPos.row, col: map.startPos.col)
		}
		layout()
	}

	override func didChangeSize(_ oldSize: CGSize) {
		if atlas != nil { layout() }
	}

	private static func decode<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
		guard let url = Bundle.main.url(forResource: name, withExtension: "json") else {
			throw NSError(domain: "GameScene", code: 1, userInfo: [NSLocalizedDescriptionKey: "\(name).json が無い（書き出しを回したか）"])
		}
		return try JSONDecoder().decode(type, from: Data(contentsOf: url))
	}

	// MARK: - 並べる

	private func layout() {
		guard let atlas, let cells, let map, size.height > 0,
			  let stage = cells.stages["\(map.startPos.layer)/\(map.startPos.stage)"] else { return }
		removeAllChildren()
		touchOwners.removeAll()
		// セルの大きさは整数の点にそろえる（端数で拡大するとセルの境目に下地がにじむ）
		let cell = floor(min(size.height / CGFloat(stage.rows), size.width / CGFloat(stage.cols)))
		let b = BoardNode(stage: stage, looks: cells.looks, atlas: atlas, cell: cell)
		let boardW = cell * CGFloat(stage.cols)
		b.position = CGPoint(x: floor((size.width - boardW) / 2), y: floor((size.height - cell * CGFloat(stage.rows)) / 2))
		addChild(b)
		board = b

		let h = SKSpriteNode()
		h.size = CGSize(width: cell, height: cell)
		h.zPosition = 100
		b.addChild(h)
		hero = h
		placeHero(animated: false)

		// 左の空き（盤面の左端まで）に移動の操作
		let leftW = b.position.x
		switch style {
		case .dpad:
			let d = DPadControl(button: min(64, floor((leftW - 16) / 3)))
			d.position = CGPoint(x: leftW / 2, y: size.height * 0.38)
			control = d
			addChild(d)
		case .stick:
			let s = StickControl()
			s.area = CGRect(x: 0, y: 0, width: size.width / 2, height: size.height * 0.85)
			s.position = .zero
			let hintPos = CGPoint(x: leftW / 2, y: size.height * 0.38)
			s.children.first?.position = hintPos
			control = s
			addChild(s)
		}
		control?.zPosition = 200

		let btn = SKLabelNode(text: "操作：\(style.label) ⇄")
		btn.fontName = "HiraginoSans-W6"
		btn.fontSize = 13
		btn.fontColor = SKColor(white: 1, alpha: 0.75)
		btn.horizontalAlignmentMode = .center
		btn.position = CGPoint(x: b.position.x + boardW + (size.width - b.position.x - boardW) / 2, y: size.height - 40)
		btn.zPosition = 200
		addChild(btn)
		styleButton = btn
	}

	private func placeHero(animated: Bool) {
		guard let hero, let board, let walker, let atlas else { return }
		// 左向きは右向きの絵を左右反転して描く（Web 版 shared/sprites-player.js：heroL は heroR と同じデータ＝描画時に flipX）
		let name = ["up": "heroU", "down": "heroD", "left": "heroR", "right": "heroR"][walker.dir.rawValue]!
		hero.texture = atlas.texture(name, palette: "hero", frame: stepCount % 2, flipX: walker.dir == .left)
		let p = board.center(r: CGFloat(walker.row), c: CGFloat(walker.col))
		hero.removeAction(forKey: "walk")
		if animated {
			hero.run(.move(to: p, duration: stepSeconds), withKey: "walk")
		} else {
			hero.position = p
		}
	}

	// MARK: - 歩く

	override func update(_ currentTime: TimeInterval) {
		guard var w = walker, let d = control?.current else { return }
		guard currentTime - lastStepAt >= stepSeconds else { return }
		lastStepAt = currentTime
		let moved = w.step(d)
		if moved { stepCount += 1 }
		walker = w
		placeHero(animated: moved)
	}

	// MARK: - タッチ

	override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
		for t in touches {
			let p = t.location(in: self)
			if let btn = styleButton, btn.frame.insetBy(dx: -20, dy: -16).contains(p) {
				style = style.other
				UserDefaults.standard.set(style.rawValue, forKey: "controlStyle")
				layout()
				return
			}
			if let c = control, c.begin(t, at: p) { touchOwners[ObjectIdentifier(t)] = c }
		}
	}

	override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
		for t in touches { touchOwners[ObjectIdentifier(t)]?.move(t, to: t.location(in: self)) }
	}

	override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
		for t in touches {
			touchOwners.removeValue(forKey: ObjectIdentifier(t))?.end(t)
		}
	}

	override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
		touchesEnded(touches, with: event)
	}

	private func showError(_ text: String) {
		let l = SKLabelNode(text: text)
		l.fontName = "Menlo-Bold"
		l.fontSize = 16
		l.fontColor = .white
		l.position = CGPoint(x: size.width / 2, y: size.height / 2)
		addChild(l)
	}
}
