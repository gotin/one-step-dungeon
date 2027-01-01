// 段3〜6：画面を描き、勇者をタッチで歩かせ、画面の端から隣の画面へ移り、剣を振って茂みを切る。
// 横持ち＝盤面を画面の高さいっぱいに真ん中へ。左の空きに移動の操作（十字キーかスティック）・右の空きに剣のボタン。
// 段6の勇者は始めから木の剣を持っている（剣を拾う・ティアが上がるのは道具を移す段）。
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
	/// 動く絵の時計（Web 版 startAnimLoop＝400ms ごとに 0〜11 を回す）。勇者も盤面もこの1つで回す
	///   ＝止まっていても勇者は2コマで動く（段4では1歩ごとにコマを替えていた＝移植もれ・2027-01-01 ユーザー指摘）
	private static let animSeconds: TimeInterval = 0.4
	private var animFrame = 0

	// MARK: 段6 剣
	private var swordClock = SwordClock()
	/// 切った茂み（画面 "層/列,行" → セル "行,列" の集合）。Web 版 ss.cutBushes と同じく画面ごとに持つ
	private var cutBushes: [String: Set<String>] = [:]
	private var swordSprite: SKSpriteNode?
	/// 下向きの構えで剣の上に重ねる拳（Web 版 combat.js DOWN_FIST）
	private var fistSprite: SKSpriteNode?
	private var swordButton: SKShapeNode?
	private var swordTouches: Set<ObjectIdentifier> = []
	/// 最後の update の時刻（タッチで振るときの「今」）
	private var now: TimeInterval = 0
	/// 剣を振ったときの振動（段6の振動はこれ1つ）
	private let swingHaptic = UIImpactFeedbackGenerator(style: .medium)
	/// 木の剣のパレット（Web 版 SWORD_TIERS[0].pal）
	private let swordPalette = "swordWood"

	private var stageId: String { "\(layerName)/\(stageKey)" }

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
		swingHaptic.prepare()
		#if DEBUG
		applyDebugLaunchArguments()
		#endif
		layout()
	}

	#if DEBUG
	/// 自分の確かめ用（シミュレータは外からタッチを押せない）。DEBUG ビルドだけ効く起動引数：
	///   -start 層/列,行/行/列   … 始める画面と位置（例 field/7,14/2/9）
	///   -autoWalk 向き          … その向きを押しっぱなしにする（up/down/left/right）
	///   -autoSwing 秒           … その間隔で剣を振り続ける（例 0.6）
	/// 例：xcrun simctl launch <id> local.dev.bladeoflumia -start field/8,14/4/4 -autoWalk right -autoSwing 0.6
	private var autoWalk: Dir?
	private var autoSwing: TimeInterval = 0
	private var lastAutoSwing: TimeInterval = 0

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
		autoSwing = d.double(forKey: "autoSwing")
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

		// 右の空き（盤面の右端から画面の右端まで）に剣のボタン＝右の親指（⑥ 横持ち）
		let rightX = b.position.x + boardW
		let radius = min(40, floor((size.width - rightX - 16) / 2))
		let sb = SKShapeNode(circleOfRadius: radius)
		sb.fillColor = SKColor(white: 1, alpha: 0.12)
		sb.strokeColor = SKColor(white: 1, alpha: 0.4)
		sb.lineWidth = 2
		sb.position = CGPoint(x: rightX + (size.width - rightX) / 2, y: size.height * 0.32)
		sb.zPosition = 200
		let label = SKLabelNode(text: "剣")
		label.fontName = "HiraginoSans-W6"
		label.fontSize = radius * 0.6
		label.fontColor = SKColor(white: 1, alpha: 0.8)
		label.verticalAlignmentMode = .center
		sb.addChild(label)
		addChild(sb)
		swordButton = sb
		swordTouches.removeAll()
	}

	/// 今の画面の盤面と勇者だけを作り直す（画面を移ったとき＝操作のノードと押している指はそのまま）
	@discardableResult
	private func buildBoard() -> BoardNode? {
		guard let atlas, let cells, let stage = cells.stages["\(layerName)/\(stageKey)"] else { return nil }
		board?.removeFromParent()
		// セルの大きさは整数の点にそろえる（端数で拡大するとセルの境目に下地がにじむ）
		let cell = floor(min(size.height / CGFloat(stage.rows), size.width / CGFloat(stage.cols)))
		let b = BoardNode(stage: stage, looks: cells.looks, atlas: atlas, cell: cell, cleared: cutBushes[stageId] ?? [])
		let boardW = cell * CGFloat(stage.cols)
		b.position = CGPoint(x: floor((size.width - boardW) / 2), y: floor((size.height - cell * CGFloat(stage.rows)) / 2))
		addChild(b)
		board = b

		let h = SKSpriteNode()
		h.size = CGSize(width: cell, height: cell)
		h.zPosition = 100
		b.addChild(h)
		hero = h
		swordSprite = nil
		fistSprite = nil
		b.setAnimFrame(animFrame)
		placeHero(animated: false)
		return b
	}

	/// 勇者の絵だけを今の向き・構え・時計のコマで描き直す（位置は触らない＝歩きの途中でも呼べる）
	private func updateHeroTexture() {
		guard let hero, let walker, let atlas else { return }
		// 左向きは右向きの絵を左右反転して描く（Web 版 shared/sprites-player.js：heroL は heroR と同じデータ＝描画時に flipX）
		let name = ["up": "heroU", "down": "heroD", "left": "heroR", "right": "heroR"][walker.dir.rawValue]!
		// 構えている間は攻撃ポーズの絵（Web 版 game.js getHeroSpriteName の heroDAtk・heroUAtk・heroRAtk＝1コマ）
		let posing = swordClock.posing(at: now)
		hero.texture = atlas.texture(posing ? name + "Atk" : name, palette: "hero", frame: animFrame, flipX: walker.dir == .left)
	}

	private func placeHero(animated: Bool) {
		guard let hero, let board, let walker else { return }
		updateHeroTexture()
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
		now = currentTime
		let f = Int(currentTime / Self.animSeconds) % 12
		if f != animFrame {
			animFrame = f
			board?.setAnimFrame(f)
			updateHeroTexture()
		}
		#if DEBUG
		let held = control?.current ?? autoWalk
		if autoSwing > 0, currentTime - lastAutoSwing >= autoSwing {
			lastAutoSwing = currentTime
			swing()
		}
		#else
		let held = control?.current
		#endif
		// 構えが終わったら剣をしまい、ふつうの絵へ戻す
		if swordSprite != nil, !swordClock.posing(at: currentTime) {
			swordSprite?.removeFromParent()
			swordSprite = nil
			fistSprite?.removeFromParent()
			fistSprite = nil
			placeHero(animated: false)
		}
		// 構えている間は歩かない・向きも変えない（Web 版 movePlayer の _atkUntil）
		guard !isTransitioning, !swordClock.posing(at: currentTime), var w = walker, let d = held else { return }
		guard currentTime - lastStepAt >= stepSeconds else { return }
		lastStepAt = currentTime
		let moved = w.step(d)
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
				// 切った茂みが戻る部屋（Web 版 regrowBushes）は、出たら戻す
				if layer.stages[self.stageKey]?.regrowBushes == true { self.cutBushes[self.stageId] = nil }
				self.stageKey = next
				self.walker = Walker(stage: dest, rules: rules, x2: x2, y2: y2, dir: w.dir)
				self.walker?.cleared = self.cutBushes[self.stageId] ?? []
				self.buildBoard()
				self.isTransitioning = false
			}
		}
	}

	// MARK: - 剣

	/// 剣を振る（Web 版 combat.js swordAttack の段6の範囲＝構え・剣の絵・振動・目の前の茂みを切る）
	private func swing() {
		guard !isTransitioning, let w = walker, let rules, let board, let atlas,
			  swordClock.trySwing(at: now) else { return }
		swingHaptic.impactOccurred()
		swingHaptic.prepare()
		placeHero(animated: false)   // 攻撃ポーズの絵・歩きの途中なら今のセルへ置き直す
		showSword(w, board: board, atlas: atlas)

		let f = Sword.frontCell(w)
		if Sword.cut(stage: w.stage, rules: rules, cleared: w.cleared, r: f.r, c: f.c) == .cut {
			let key = "\(f.r),\(f.c)"
			cutBushes[stageId, default: []].insert(key)
			walker?.cleared.insert(key)
			board.removeObj(r: f.r, c: f.c)
		}
		// 水に立つ葦（.reedInWater）は Web 版だと一言出る＝吹き出しを作る段で足す
	}

	/// 構えた剣の位置（Web 版 combat.js SWORD_HELD_GEO）。勇者のセルの左上からのずれ ox・oy と大きさ w・h（セル単位）。
	/// 勇者は左利き＝下向きでは剣が画面の右、上向きでは左。上向きだけ体の後ろ（頭の陰）に置く。
	private static let swordGeo: [Dir: (spr: String, ox: CGFloat, oy: CGFloat, w: CGFloat, h: CGFloat, flipX: Bool, behind: Bool)] = {
		let t: CGFloat = 0.24, l: CGFloat = 0.24 * 28 / 8
		return [
			// 下向きは柄を構えの拳の高さに置き、拳だけを剣の上に重ね直す（Web 版 DOWN_FIST・2027-01-01 ユーザー指摘で直した）
			.down: ("swordHeldDown", 0.47, 0.72, t, l, false, false),
			.up: ("swordHeldUp", 0.36, -0.34, t, l, false, true),
			.right: ("swordHeldRight", 0.78, 0.61, l, t, false, false),
			.left: ("swordHeldRight", -0.62, 0.61, l, t, true, false),
		]
	}()

	private func showSword(_ w: Walker, board: BoardNode, atlas: SpriteAtlas) {
		swordSprite?.removeFromParent()
		guard let g = Self.swordGeo[w.dir],
			  let tex = atlas.texture(g.spr, palette: swordPalette, flipX: g.flipX) else { return }
		let n = SKSpriteNode(texture: tex)
		n.size = CGSize(width: g.w * board.cell, height: g.h * board.cell)
		n.position = board.point(r: CGFloat(w.row) + g.oy + g.h / 2, c: CGFloat(w.col) + g.ox + g.w / 2)
		n.zPosition = g.behind ? 99 : 101
		board.addChild(n)
		swordSprite = n

		// 下向きは前腕と拳（勇者の絵の列17〜21・行22〜26＝Web 版 DOWN_FIST）を勇者の絵から切り出して剣の上に置く
		fistSprite?.removeFromParent()
		fistSprite = nil
		if w.dir == .down, let heroTex = hero?.texture {
			let fx: CGFloat = 17 / 32, fy: CGFloat = 22 / 32, fs: CGFloat = 5 / 32
			// テクスチャの座標は左下が原点
			let f = SKSpriteNode(texture: SKTexture(rect: CGRect(x: fx, y: 1 - fy - fs, width: fs, height: fs), in: heroTex))
			f.size = CGSize(width: fs * board.cell, height: fs * board.cell)
			f.position = board.point(r: CGFloat(w.row) + fy + fs / 2, c: CGFloat(w.col) + fx + fs / 2)
			f.zPosition = 102
			board.addChild(f)
			fistSprite = f
		}
	}

	private func swordButtonHit(_ p: CGPoint) -> Bool {
		guard let sb = swordButton else { return false }
		let r = sb.frame.width / 2
		// 指の当たりは見た目より少し広く取る（親指は的の縁を押しがち）
		return hypot(p.x - sb.position.x, p.y - sb.position.y) <= r * 1.35
	}

	private func highlightSwordButton() {
		swordButton?.fillColor = SKColor(white: 1, alpha: swordTouches.isEmpty ? 0.12 : 0.4)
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
			if swordButtonHit(p) {
				swordTouches.insert(ObjectIdentifier(t))
				highlightSwordButton()
				swing()
				continue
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
			if swordTouches.remove(ObjectIdentifier(t)) != nil { highlightSwordButton() }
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
