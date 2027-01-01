// 段3〜5：画面を描き、勇者をタッチで歩かせ、画面の端から隣の画面へ移る。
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
	/// 今いる画面（層と "列,行"）
	private var layerName = ""
	private var stageKey = ""
	/// 画面を移る間（Web 版と同じく出てから 100ms 後に切り替える）は歩かない
	private var isTransitioning = false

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
			layerName = map.startPos.layer
			stageKey = map.startPos.stage
			walker = Walker(stage: stage, rules: rules, row: map.startPos.row, col: map.startPos.col)
		}
		#if DEBUG
		applyDebugLaunchArguments()
		#endif
		layout()
	}

	#if DEBUG
	/// 自分の確かめ用（シミュレータは外からタッチを押せない）。DEBUG ビルドだけ効く起動引数：
	///   -start 層/列,行/行/列   … 始める画面と位置（例 field/7,14/2/9）
	///   -autoWalk 向き          … その向きを押しっぱなしにする（up/down/left/right）
	/// 例：xcrun simctl launch <id> local.dev.bladeoflumia -start field/7,14/2/9 -autoWalk right
	private var autoWalk: Dir?

	private func applyDebugLaunchArguments() {
		let d = UserDefaults.standard
		if let s = d.string(forKey: "start")?.split(separator: "/").map(String.init), s.count == 4,
		   let row = Int(s[2]), let col = Int(s[3]), let map, let rules,
		   let stage = map.layers[s[0]]?.stages[s[1]] {
			layerName = s[0]
			stageKey = s[1]
			walker = Walker(stage: stage, rules: rules, row: row, col: col)
		}
		autoWalk = d.string(forKey: "autoWalk").flatMap(Dir.init(rawValue:))
	}
	#endif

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

	/// 全部を並べ直す（起動・画面の大きさが変わった・操作の案を切り替えた）
	private func layout() {
		guard atlas != nil, size.height > 0 else { return }
		removeAllChildren()
		touchOwners.removeAll()
		guard let b = buildBoard() else { return }
		let boardW = b.cell * CGFloat(b.cols)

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

	/// 今の画面の盤面と勇者だけを作り直す（画面を移ったとき＝操作のノードと押している指はそのまま）
	@discardableResult
	private func buildBoard() -> BoardNode? {
		guard let atlas, let cells, let stage = cells.stages["\(layerName)/\(stageKey)"] else { return nil }
		board?.removeFromParent()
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
		return b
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
		#if DEBUG
		let held = control?.current ?? autoWalk
		#else
		let held = control?.current
		#endif
		guard !isTransitioning, var w = walker, let d = held else { return }
		guard currentTime - lastStepAt >= stepSeconds else { return }
		lastStepAt = currentTime
		let moved = w.step(d)
		if moved { stepCount += 1 }
		walker = w
		placeHero(animated: moved)
		if moved { checkStageTransition() }
	}

	// MARK: - 画面を移る

	private func checkStageTransition() {
		guard let map, let rules, let w = walker, let layer = map.layers[layerName] else { return }
		switch StageTravel(layer: layer, rules: rules).resolve(stageKey: stageKey, walker: w) {
		case nil:
			return
		case let .pushBack(x2, y2):
			walker?.x2 = x2
			walker?.y2 = y2
			placeHero(animated: false)
		case let .move(next, x2, y2):
			guard let dest = layer.stages[next] else { return }
			isTransitioning = true
			// 画面の外へ半マス出る歩きを見せてから切り替える（Web 版の 100ms と同じ）
			run(.wait(forDuration: 0.1)) { [weak self] in
				guard let self else { return }
				self.stageKey = next
				self.walker = Walker(stage: dest, rules: rules, x2: x2, y2: y2, dir: w.dir)
				self.buildBoard()
				self.isTransitioning = false
			}
		}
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
