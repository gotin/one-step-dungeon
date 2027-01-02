// 段3〜7：画面を描き、勇者をタッチで歩かせ、画面の端から隣の画面へ移り、剣を振って茂みを切り、敵と戦う。
// 横持ち＝盤面を画面の高さいっぱいに。左の空きに移動の操作（十字キーかスティック）・右の空きに剣のボタン（疾風の靴を持つと、走るボタンも）。
// 置き場所は ScreenLayout.swift が決める（島のある側を避ける・向きが変わったら並べ直す）。
// 剣は始めは持っていない＝開始の画面に落ちている木の剣を拾うと振れる（段9・FloorItems.swift）。
// 目の前に人・看板があるときは、同じボタンが「話す」「読む」になる（段13・Talk.swift）。
// 入口（'>'）に乗ると洞窟・ダンジョンへ入り、中の入口から出る（段14・MapEnters.swift）。
// 宝箱に乗ると開く。敵を全滅させると現れる宝箱・入口もある（段16・Chests.swift）。
// 鍵を拾い、鍵扉へ押して進むと開く（段19・KeyRing.swift）。
// レバーと色スイッチは剣で叩き、床ボタンは踏む。つながった門が開く（段21・Switches.swift）。
// 石へ向かって歩くと押せる。床ボタンは石でも押される（段22・Stones.swift）。
// 進み具合は端末の中へ自動で書く。記録があれば「続きから／はじめから」を出す（段20・SaveData.swift）。
// 爆弾を置くと、2秒で壊せる壁といがぐりを吹き飛ばす（段23・Bombs.swift）。
// ブーメランは行って戻り、敵を気絶させ、床の物を持ち帰る（段24・Boomerang.swift）。
// 右上の「Ⅱ」でポーズ画面（持ち物と地図）を開く（段18・PauseScreen.swift）。操作の案もその中で切り替える（選んだ案は覚えておく）。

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

	private var style: ControlStyle = ControlStyle(rawValue: UserDefaults.standard.string(forKey: "controlStyle") ?? "") ?? .dpad
	private var control: MoveControl?
	/// 外付けキーボード（シミュレータでは Mac のキーボード）
	private var keyboard: KeyboardControl?
	private var touchOwners: [ObjectIdentifier: MoveControl] = [:]
	/// 今の並べ方と、それを決めた島の側・幅（向きが変わったかを見る）
	private var place: ScreenLayout?
	private var island: (side: ScreenLayout.Island, inset: CGFloat) = (.none, 0)
	private var shownButtons: Set<ScreenLayout.Button> { gear.buttons.union(tools.buttons).union([.pause]) }

	// MARK: 走るボタン
	// 押している間だけ走る。疾風の靴を持つまで出さない（Web 版と同じ）
	private var dashButton: SKShapeNode?
	private var dashTouches: Set<ObjectIdentifier> = []
	private var isDashing: Bool {
		#if DEBUG
		if UserDefaults.standard.bool(forKey: "autoDash") { return true }
		#endif
		return gear.dashes(pressed: !dashTouches.isEmpty || keyboard?.dashing == true)
	}
	/// 1歩（半マス）にかかる時間
	private var stepSeconds: TimeInterval { Pace.step(dashing: isDashing) }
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

	// MARK: 段9 床の物
	private var heldSword = HeldSword()
	/// 拾った床の物（画面 "層/列,行" → セル "行,列" の集合）。Web 版 ss.pickedKeys と同じく画面ごとに持つ
	private var pickedItems: [String: Set<String>] = [:]
	private var messageBar: MessageBar?
	private let pickHaptic = UINotificationFeedbackGenerator()

	// MARK: 段13 会話
	private var talkFile: TalkFile?
	private var story = Story()
	/// 開いている会話（あいだは世界が止まる）
	private var conversation: Conversation?
	private var dialogNode: DialogNode?
	private var unreadNodes: [SKNode] = []
	private var swordLabel: SKLabelNode?
	private let talkHaptic = UISelectionFeedbackGenerator()

	// MARK: 段14 入口
	private var enters: EntersFile?
	/// この時刻（gameMs）までは入口に入らない（入口から着いた直後）
	private var entersClosedUntil = 0

	// MARK: 段16 宝箱・防具・盾
	private var chests: ChestsFile?
	/// 開けた宝箱・条件がそろって現れた物（画面 "層/列,行" → セル "行,列" の集合）
	private var openedChests: [String: Set<String>] = [:]
	private var appeared: [String: Set<String>] = [:]
	private var gear = HeldGear()
	private var heartPieces = HeartPieces()

	// MARK: 段20 記録
	/// nil＝読みも書きもしない（持ち物や場所を変える起動引数を付けたとき）
	private var store: SaveStore? = .standard
	/// 最後に書いた（読んだ・始めた）ときの姿
	private var savedState = SaveData()
	private var lastSaveCheck: TimeInterval = 0
	private var titleMenu: TitleMenu?
	private var titleNode: TitleNode?

	// MARK: 段19 鍵
	private var keyRing = KeyRing()

	// MARK: 段21 スイッチと門
	private var switches = SwitchLog()
	/// 最後に描いたときに踏んでいた床ボタン
	private var shownPressed: Set<String> = []

	// MARK: 段22 押す石
	private var stones = StoneLog()
	private var lastPushAt: TimeInterval = -.infinity
	/// 石を押して歩く絵が終わる時刻
	private var pushWalkUntil: TimeInterval = -.infinity
	/// 石が沈むのを見せ終わる時刻（それまで歩かない・向きも変えない）
	private var sinkShownUntil: TimeInterval = -.infinity

	// MARK: 段23 爆弾と壊せる壁
	private var bombs = Bombs()
	private var bombNodes: [Int: SKNode] = [:]
	/// 壊した壁（画面 "層/列,行" → セル "行,列" の集合）
	private var brokenWalls: [String: Set<String>] = [:]
	private var lastPrickAt: TimeInterval = -.infinity

	// MARK: 段24 ブーメラン（飛んでいる間だけある）
	private var boomerang: Boomerang?
	private var boomerangNode: BoomerangNode?

	// MARK: 段17 道具
	private var tools = HeldTools()
	private var toolNodes: [ScreenLayout.Button: SKNode] = [:]
	/// 開いている道具の一覧と、そこで選んでいる道具（あいだは世界が止まる）
	private var picker: ToolPickerNode?
	private var pickerIndex = 0

	// MARK: 段18 ポーズ画面・地図
	private var chartsFile: ChartsFile?
	private var charts = HeldCharts()
	/// 行った画面（"層/列,行"）
	private var visited: Set<String> = []
	/// 開いているポーズ画面（あいだは世界が止まる）
	private var pauseNode: PauseNode?
	/// 最後に開いたタブ（覚えておく）
	private var pauseTab = PauseTab(rawValue: UserDefaults.standard.string(forKey: "pauseTab") ?? "") ?? .items

	// MARK: 段18-2 目的地の印（覚えた印は story.marks）
	private var markGuideNode: MarkGuideNode?
	private var markScroll = MarkScroll()
	/// 一覧をなぞっている指：押した所・そのときの先頭の行・動いたか
	private var markDrag: (touch: ObjectIdentifier, y: CGFloat, top: Int, moved: Bool)?
	private var shieldNode: ShieldNode?
	private let blockHaptic = UIImpactFeedbackGenerator(style: .rigid)

	// MARK: 段10 落とし物
	private var drops = FloorDrops()
	private var dropNodes: [Int: DropNode] = [:]
	private var rupees = 0
	private var walletNode: WalletNode?
	private let dropHaptic = UIImpactFeedbackGenerator(style: .light)

	// MARK: 段7 敵と体力
	private var combat: CombatRules?
	private var field: EnemyField?
	private var defeats = DefeatLog()
	private var health: HeroHealth?
	private var enemyNodes: [String: EnemyNode] = [:]
	/// 飛んでいる槍（段12）
	private var shots = EnemyShots()
	private var shotNodes: [Int: ShotNode] = [:]
	private var heartsNode: HeartsNode?
	private var gameOverNode: GameOverNode?
	/// 槍の絵（投げた敵が倒れても飛び続けるので、槍ごとに覚える）
	private var shotLooks: [Int: CombatRules.Spear] = [:]
	private var shotWalls: Set<String> = []
	/// 論理時刻（ミリ秒）＝Web 版の gameNow。敵が動く1刻みごとに tickMs 進む（画面を移る間・倒れた後は止まる）
	private var gameMs = 0
	private var lastTickAt: TimeInterval = 0
	/// 被弾の点滅を始めた時刻（1.5 秒・150ms ごとに薄くなる＝Web 版 showPlayerBlink）
	private var blinkFrom: TimeInterval = -.infinity
	private let hurtHaptic = UIImpactFeedbackGenerator(style: .heavy)

	private var stageId: String { "\(layerName)/\(stageKey)" }

	override func didMove(to view: SKView) {
		backgroundColor = SKColor(red: 0.08, green: 0.09, blue: 0.12, alpha: 1)
		view.isMultipleTouchEnabled = true
		do {
			atlas = try SpriteAtlas()
			cells = try CellsFile.load()
			map = try Self.decode(MapFile.self, "map")
			rules = try Self.decode(WalkRules.self, "rules")
			combat = try Self.decode(CombatRules.self, "combat")
			talkFile = try Self.decode(TalkFile.self, "talks")
			enters = try Self.decode(EntersFile.self, "enters")
			chests = try Self.decode(ChestsFile.self, "chests")
			chartsFile = try Self.decode(ChartsFile.self, "maps")
		} catch {
			showError(error.localizedDescription)
			return
		}
		#if DEBUG
		if Self.changesState { store = nil }
		#endif
		let save = store?.load()
		restore(save ?? SaveData())
		shotWalls = Set(rules?.shotWalls ?? [])
		swingHaptic.prepare()
		#if DEBUG
		applyDebugLaunchArguments()
		#endif
		updateWalkable()
		enterField()
		savedState = snapshot
		if save != nil { titleMenu = TitleMenu() }
		layout()
		if save == nil { openIntro() }
		NotificationCenter.default.addObserver(self, selector: #selector(leaveApp), name: UIApplication.willResignActiveNotification, object: nil)
		#if DEBUG
		if UserDefaults.standard.bool(forKey: "openTools") { openPicker() }
		if let t = UserDefaults.standard.string(forKey: "openPause").flatMap(PauseTab.init(rawValue:)) {
			conversation = nil
			dialogNode?.removeFromParent()
			pauseTab = t
			openPause()
		}
		if UserDefaults.standard.bool(forKey: "continue"), titleMenu != nil { pressTitle(0) }
		if let r = UserDefaults.standard.string(forKey: "restart"), titleMenu != nil {
			pressTitle(1)
			if r != "ask" { pressTitle(1) }
		}
		#endif
		keyboard = KeyboardControl { [weak self] in self?.keyPressed($0) }
	}

	// MARK: - 記録

	/// いまの遊びの姿（書く物ぜんぶ）
	private var snapshot: SaveData {
		var s = SaveData()
		if let w = walker { s.place = .init(layer: layerName, stage: stageKey, x2: w.x2, y2: w.y2, dir: w.dir) }
		s.health = health
		s.sword = heldSword
		s.gear = gear
		s.heartPieces = heartPieces
		s.tools = tools
		s.keys = keyRing
		s.charts = charts
		s.story = story
		s.rupees = rupees
		s.visited = visited
		s.cutBushes = cutBushes
		s.pickedItems = pickedItems
		s.openedChests = openedChests
		s.appeared = appeared
		s.defeats = defeats
		s.switches = switches
		s.stones = stones
		s.brokenWalls = brokenWalls
		return s
	}

	/// 記録の姿にする（SaveData() なら始めから）。この後に enterField と layout を呼ぶ
	private func restore(_ s: SaveData) {
		guard let map, let rules, let combat, let at = s.walker(in: map, rules: rules) else { return }
		layerName = at.layer
		stageKey = at.stage
		walker = at.walker
		health = s.health ?? HeroHealth(maxHp: combat.heroMaxHp)
		heldSword = s.sword
		gear = s.gear
		heartPieces = s.heartPieces
		tools = s.tools
		keyRing = s.keys
		charts = s.charts
		story = s.story
		rupees = s.rupees
		visited = s.visited
		cutBushes = s.cutBushes
		pickedItems = s.pickedItems
		openedChests = s.openedChests
		appeared = s.appeared
		defeats = s.defeats
		switches = s.switches
		stones = s.stones
		brokenWalls = s.brokenWalls
		// 入口の上で書いた記録から始めて、最初の1歩で入り直さない
		entersClosedUntil = gameMs + (enters?.cooldownMs ?? 0)
	}

	/// 書いてよいとき＝画面を移る途中（盤の外に居る）と倒れている間は書かない
	private var canSave: Bool { titleMenu == nil && !isTransitioning && gameOverNode == nil && health?.isDead == false }

	/// 進み具合が変わっていれば書く（0.5 秒ごとに見る＝書き忘れる場所ができない）
	private func saveIfChanged() {
		guard let store, now - lastSaveCheck >= 0.5, canSave else { return }
		lastSaveCheck = now
		let s = snapshot
		if !s.sameProgress(as: savedState), store.write(s) { savedState = s }
	}

	/// アプリから離れる＝今の位置と体力も書く
	@objc private func leaveApp() {
		guard let store, canSave else { return }
		let s = snapshot
		if s != savedState, store.write(s) { savedState = s }
	}

	private func showTitle() {
		titleNode?.removeFromParent()
		titleNode = nil
		guard let titleMenu else { return }
		let n = TitleNode(titleMenu, size: size)
		addChild(n)
		titleNode = n
	}

	private func pressTitle(_ i: Int) {
		talkHaptic.selectionChanged()
		switch titleMenu?.press(i) {
		case nil:
			showTitle()
		case .resume:
			titleMenu = nil
			showTitle()
		case .restart:
			titleMenu = nil
			store?.delete()
			restore(SaveData())
			updateWalkable()
			enterField()
			savedState = snapshot
			layout()
			openIntro()
		}
	}

	private func keyPressed(_ press: KeyState.Press) {
		if let menu = titleMenu {
			switch press {
			case .dir:
				titleMenu?.move()
				showTitle()
			case .action, .confirm:
				pressTitle(menu.selected)
			case .cancel where menu.confirming:
				pressTitle(0)
			default:
				break
			}
			return
		}
		if picker != nil { return keyInPicker(press) }
		if pauseNode != nil { return keyInPause(press) }
		switch press {
		case .useTool:
			useTool()
		case .switchTool:
			openPicker()
		case .cancel:
			openPause()
		case .switchRelease, .nextTab, .dir:
			break
		case .action, .confirm:
			if gameOverNode != nil {
				retry()
			} else if conversation != nil {
				advanceDialog()
			} else if press == .action {
				pressAction()
			}
		}
	}

	#if DEBUG
	/// 自分の確かめ用（シミュレータは外からタッチを押せない）。DEBUG ビルドだけ効く起動引数：
	///   -start 層/列,行/行/列   … 始める画面と位置（例 field/7,14/2/9）
	///   -autoWalk 向き          … その向きを押しっぱなしにする（up/down/left/right）
	///                             （書くと、遊び始めの老賢者の話は出ない）
	///   -autoSwing 秒           … その間隔で剣のボタンを押し続ける（例 0.6。前に人・看板があれば話し、会話は次へ送る）
	///   -autoRetry 秒           … 倒れてからその秒数で「もう一度」を押す
	///   -dropAlways YES         … 敵と茂みから必ず落ちる（ルピーとハートを交互に。heart / rupee と書けばその1種類だけ）
	///   -hp 体力                … その体力で始める（ハート半分＝1）
	///   -sword 段階             … その段階の剣を持って始める（0＝木の剣。書かなければ剣なし）
	///   -keys 数                … その数の鍵を持って始める
	///   -boots YES              … 疾風の靴を持って始める（走るボタンが出る）
	///   -autoDash YES           … 走るボタンを押し続ける（靴が無くても走る）
	///   -shield 段階            … その段階の盾を持って始める（0＝木の盾）
	///   -tools id,id            … その道具を持って始める（例 healPotion,bigHealPotion,bomb。爆弾は持てる数いっぱい。boomerang は木）
	///   -boomerang 段階         … ブーメランを持って始める（0＝木・1＝銀・2＝星）
	///   -openTools YES          … 道具の一覧を開いて始める
	///   -openPause items/map    … ポーズ画面を開いて始める（遊び始めの話は出ない）
	///   -charts YES             … 全部の層の地図とコンパスを持って始める
	///   -visited 数             … 今の層の画面を、左上から数えてその数だけ行ったことにする
	///   -autoPause 秒           … その間隔でポーズ画面を開け閉めする
	///   -marks YES              … 人と看板が教える目的地をぜんぶ覚えて始める
	///   -markSelect 層:列,行    … 覚えた目的地のうち、それを選んで始める
	///   -autoTool 秒            … その間隔で道具を使う
	///   -orientation left/right … 島が画面のその側に来る向きにする
	///   -continue YES           … 記録があれば「続きから」を押す
	///   -restart ask/yes        … 記録があれば「はじめから」を押す（ask＝確かめる画面まで）
	/// 場所や持ち物を変える引数（stateArguments）を付けると、記録を読まず、書きもしない
	/// 例：xcrun simctl launch <id> local.dev.bladeoflumia -start field/8,14/4/4 -sword 0 -autoWalk right -autoSwing 0.6
	private static let stateArguments = ["start", "hp", "sword", "boots", "shield", "tools", "boomerang", "keys", "charts", "visited", "marks", "markSelect", "openPause", "openTools"]
	private static var changesState: Bool { stateArguments.contains { UserDefaults.standard.object(forKey: $0) != nil } }
	private var autoWalk: Dir?
	private var autoSwing: TimeInterval = 0
	private var lastAutoSwing: TimeInterval = 0
	private var autoRetry: TimeInterval = 0
	private var autoTool: TimeInterval = 0
	private var autoPause: TimeInterval = 0
	private var lastAutoPause: TimeInterval = 0
	private var lastAutoTool: TimeInterval = 0
	private var dropAlways: String?
	private var lastForced: DropKind = .heart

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
		autoRetry = d.double(forKey: "autoRetry")
		autoTool = d.double(forKey: "autoTool")
		autoPause = d.double(forKey: "autoPause")
		dropAlways = d.string(forKey: "dropAlways")
		let hp = d.integer(forKey: "hp")
		if let combat, hp > 0, hp < combat.heroMaxHp { _ = health?.takeDamage(combat.heroMaxHp - hp, now: 0, invincibleMs: 0) }
		if let s = d.string(forKey: "sword").flatMap(Int.init), combat?.swords.indices.contains(s) == true { _ = heldSword.equip(s) }
		gear.hasBoots = d.bool(forKey: "boots")
		keyRing.add(d.integer(forKey: "keys"))
		if let combat { for id in d.string(forKey: "tools")?.split(separator: ",") ?? [] { _ = id == "boomerang" ? tools.equipBoomerang(0) : tools.add(String(id), combat.tools, count: 99) } }
		if let t = d.string(forKey: "boomerang").flatMap(Int.init), combat?.boomerang.tiers.indices.contains(t) == true { _ = tools.equipBoomerang(t) }
		if d.bool(forKey: "charts") { for id in chartsFile?.layers.keys.map({ $0 }) ?? [] { charts.add(.map, layer: id); charts.add(.compass, layer: id) } }
		let seen = map?.layers[layerName]?.stages.keys.sorted { $0.split(separator: ",").reversed().compactMap { Int($0) }.lexicographicallyPrecedes($1.split(separator: ",").reversed().compactMap { Int($0) }) } ?? []
		visited.formUnion(seen.prefix(d.integer(forKey: "visited")).map { "\(layerName)/\($0)" })
		if let side = d.string(forKey: "orientation") {
			let mask: UIInterfaceOrientationMask = side == "left" ? .landscapeRight : .landscapeLeft
			view?.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: mask))
		}
		if let s = d.string(forKey: "shield").flatMap(Int.init), combat?.shields.indices.contains(s) == true { _ = gear.equipShield(s) }
		if d.bool(forKey: "marks") {
			if let m = talkFile?.fieldMapMark { story.marks.grant(m) }
			let taught = talkFile?.stages.sorted { $0.key < $1.key }.flatMap { $0.value.sorted { $0.key < $1.key }.flatMap { $0.value.marks } } ?? []
			story.marks.commit(taught)
		}
		if let id = d.string(forKey: "markSelect") { story.marks.select(id) }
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

	/// 島が画面のどちら側か。安全領域は左右とも同じ幅で返るので、画面の向きで決める
	///   landscapeRight＝端末の上（島）が左・landscapeLeft＝右
	private func currentIsland() -> (side: ScreenLayout.Island, inset: CGFloat) {
		guard let window = view?.window, let scene = window.windowScene else { return island }
		let inset = max(window.safeAreaInsets.left, window.safeAreaInsets.right)
		guard inset > 0 else { return (.none, 0) }
		return (scene.effectiveGeometry.interfaceOrientation == .landscapeLeft ? .right : .left, inset)
	}

	/// 横向きのまま上下を返しても画面の大きさは変わらない（didChangeSize が来ない）＝毎コマ見て、変わったら並べ直す
	private func relayoutIfTurned() {
		let i = currentIsland()
		if i != island { layout() }
	}

	/// 全部を並べ直す（起動・画面の大きさや向きが変わった・操作の案を切り替えた）
	private func layout() {
		guard let atlas, size.height > 0 else { return }
		island = currentIsland()
		removeAllChildren()
		touchOwners.removeAll()
		guard let b = buildBoard(), let place else { return }

		// 左の空きに移動の操作
		switch style {
		case .dpad:
			let d = DPadControl(button: place.dpadButton)
			d.position = place.dpadCenter
			control = d
			addChild(d)
		case .stick:
			let s = StickControl()
			s.area = CGRect(x: 0, y: 0, width: place.board.midX, height: size.height * 0.85)
			s.position = .zero
			s.children.first?.position = place.dpadCenter
			control = s
			addChild(s)
		}
		control?.zPosition = 200

		// 右の空きのボタン＝右の親指（⑥ 横持ち）
		swordTouches.removeAll()
		dashTouches.removeAll()
		let sword = addButton(.sword, "剣", place)
		swordButton = sword.node
		swordLabel = sword.label
		updateSwordButton()
		dashButton = nil
		showDashButton()
		updateToolButtons()
		let pause = addButton(.pause, "", place).node
		for x in [-5, 5] as [CGFloat] {
			let bar = SKSpriteNode(color: SKColor(white: 1, alpha: 0.8), size: CGSize(width: 5, height: 17))
			bar.position.x = x
			pause.addChild(bar)
		}

		// 知らせ（Web 版 #msg-bar）は盤面の下の端に重ねる
		let bar = MessageBar(atlas: atlas)
		bar.position = CGPoint(x: place.board.midX, y: b.position.y + 28)
		bar.zPosition = 300
		addChild(bar)
		messageBar = bar

		// 左の空きの上に体力（スティックは画面の上 15% を受け持たない＝指とぶつからない）
		let hearts = HeartsNode(atlas: atlas, layout: place)
		hearts.position = CGPoint(x: place.left.midX, y: size.height - 34)
		hearts.zPosition = 200
		addChild(hearts)
		heartsNode = hearts
		let wallet = WalletNode(atlas: atlas)
		wallet.position.x = place.left.midX
		wallet.zPosition = 200
		addChild(wallet)
		walletNode = wallet
		updateWallet()
		markGuideNode = nil
		updateMarkGuide()
		updateHearts()

		if conversation != nil { showDialog() }
		if picker != nil { showPicker() }
		if pauseNode != nil { showPause() }
		// 倒れた画面が出ているあいだに並べ直したら、出し直す
		if gameOverNode != nil { showGameOver() }
		showTitle()
	}

	/// 靴を持っていて、まだ出ていなければ走るボタンを出す
	private func showDashButton() {
		guard dashButton == nil, let place, shownButtons.contains(.dash) else { return }
		dashButton = addButton(.dash, "走る", place).node
	}

	private func addButton(_ button: ScreenLayout.Button, _ text: String, _ place: ScreenLayout) -> (node: SKShapeNode, label: SKLabelNode) {
		let c = place.buttons[button]!
		let n = SKShapeNode(circleOfRadius: c.radius)
		n.fillColor = SKColor(white: 1, alpha: 0.12)
		n.strokeColor = SKColor(white: 1, alpha: 0.4)
		n.lineWidth = 2
		n.position = c.center
		n.zPosition = 200
		let label = SKLabelNode(text: text)
		label.fontName = "HiraginoSans-W6"
		label.fontSize = c.radius * (text.count == 1 ? 0.6 : text.count == 2 ? 0.5 : 0.42)
		label.fontColor = SKColor(white: 1, alpha: 0.8)
		label.verticalAlignmentMode = .center
		n.addChild(label)
		addChild(n)
		return (n, label)
	}

	/// 今の画面の盤面と勇者だけを作り直す（画面を移ったとき＝操作のノードと押している指はそのまま）
	@discardableResult
	private func buildBoard() -> BoardNode? {
		guard let atlas, let cells, let stage = cells.stages["\(layerName)/\(stageKey)"] else { return nil }
		board?.removeFromParent()
		let place = ScreenLayout(size: size, island: island.side, inset: island.inset, rows: stage.rows, cols: stage.cols)
		self.place = place
		let cell = place.cell
		let gone = openCells.union(pickedCells).union(openedChests[stageId] ?? []).union(hiddenCells)
		let b = BoardNode(stage: stage, looks: cells.looks, atlas: atlas, cell: cell, cleared: gone, opened: keyRing.opened(in: stageId))
		b.position = place.board.origin
		addChild(b)
		board = b

		let h = SKSpriteNode()
		h.size = CGSize(width: cell, height: cell)
		h.zPosition = 100
		b.addChild(h)
		hero = h
		shieldNode = nil
		swordSprite = nil
		fistSprite = nil
		b.setAnimFrame(animFrame)
		for (origin, at) in stones.positions(in: stageId) {
			let p = at.split(separator: ",").compactMap { Int($0) }
			b.moveStone(origin, r: p[0], c: p[1])
		}
		for (origin, at) in stones.sunk(in: stageId) {
			let p = at.split(separator: ",").compactMap { Int($0) }
			b.sinkStone(origin, r: p[0], c: p[1], mire: isMire(at))
		}
		for key in brokenWalls[stageId] ?? [] {
			let p = key.split(separator: ",").compactMap { Int($0) }
			b.breakWall(r: p[0], c: p[1])
		}
		showSwitches()
		placeHero(animated: false)
		bombNodes = [:]
		for bomb in bombs.items { showBomb(bomb, on: b, atlas: atlas) }
		enemyNodes = [:]
		for e in field?.enemies ?? [] {
			let n = EnemyNode(meta: e.meta, atlas: atlas, cell: cell)
			n.setAnimFrame(animFrame)
			if let walker { n.flipX = e.facesLeft(toward: walker.pos) }
			n.place(e.pos, on: b, animated: false)
			b.addChild(n)
			enemyNodes[e.id] = n
		}
		dropNodes = [:]
		for d in drops.items { showDrop(d, on: b, atlas: atlas) }
		// 飛んでいる槍は次の刻みに updateShot が作り直す
		shotNodes = [:]
		boomerangNode = nil
		updateUnreadMarks()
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
		guard let combat, let board, combat.shields.indices.contains(gear.shieldTier) else { return }
		if shieldNode == nil {
			let n = ShieldNode()
			hero.addChild(n)
			shieldNode = n
		}
		shieldNode?.show(walker.dir, posing: posing, palette: combat.shields[gear.shieldTier].pal, atlas: atlas, cell: board.cell)
	}

	private func placeHero(animated: Bool, seconds: TimeInterval? = nil) {
		guard let hero, let board, let walker else { return }
		updateHeroTexture()
		let p = board.center(r: CGFloat(walker.row), c: CGFloat(walker.col))
		hero.removeAction(forKey: "walk")
		if animated {
			hero.run(.move(to: p, duration: seconds ?? stepSeconds), withKey: "walk")
		} else {
			hero.position = p
		}
	}

	// MARK: - 歩く

	override func update(_ currentTime: TimeInterval) {
		now = currentTime
		if atlas != nil { relayoutIfTurned() }
		let f = Int(currentTime / Self.animSeconds) % 12
		if f != animFrame {
			animFrame = f
			board?.setAnimFrame(f)
			updateHeroTexture()
			for n in enemyNodes.values { n.setAnimFrame(f) }
		}
		updateBlink()
		guard gameOverNode == nil, titleMenu == nil else { return }
		saveIfChanged()
		#if DEBUG
		if autoPause > 0, currentTime - lastAutoPause >= autoPause {
			if lastAutoPause > 0 { if pauseNode == nil { openPause() } else { closePause() } }
			lastAutoPause = currentTime
		}
		if autoTool > 0, currentTime - lastAutoTool >= autoTool {
			if lastAutoTool > 0 { useTool() }
			lastAutoTool = currentTime
		}
		if autoSwing > 0, currentTime - lastAutoSwing >= autoSwing {
			lastAutoSwing = currentTime
			if conversation != nil { advanceDialog() } else { pressAction() }
		}
		#endif
		guard conversation == nil, picker == nil, pauseNode == nil else {
			keyboard?.useTap()
			return
		}
		tickWorld()
		guard gameOverNode == nil else { return }
		#if DEBUG
		let held = control?.current ?? keyboard?.current ?? autoWalk
		#else
		let held = control?.current ?? keyboard?.current
		#endif
		updateSwordButton()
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
		guard currentTime - lastStepAt >= stepSeconds, currentTime >= sinkShownUntil else { return }
		lastStepAt = currentTime
		keyboard?.useTap()
		switch pushStone(&w, d) {
		case .pushed:
			return afterStep()
		case .stuck:
			walker = w
			return updateHeroTexture()
		case .prickly:
			walker = w
			// 押し続けても、知らせは消えるころに1度だけ
			if currentTime - lastPrickAt > 1.6 {
				lastPrickAt = currentTime
				messageBar?.show("とげが 痛くて 押せない…（爆風なら 転がりそうだ）", icons: [("burr", "burr")], seconds: 1.6)
			}
			return updateHeroTexture()
		case .noStone:
			break
		}
		openDoorAhead(&w, d)
		let moved = w.step(d, enemies: field?.positions ?? [])
		walker = w
		// 石を押して歩く絵の途中で壁に当たっても、絵を飛ばさない
		if moved || currentTime >= pushWalkUntil { placeHero(animated: moved) } else { updateHeroTexture() }
		if moved { afterStep() }
	}

	/// 1歩進んだ後＝着いたセルの物と、画面の端・入口を見る
	private func afterStep() {
		if let walker, stones.stepped(walker, in: stageId) { showStoneMarks() }
		if pressedButtons != shownPressed { refreshSwitches() }
		if !pickUpFloorItem(), !openChest() { pickUpDrop() }
		checkStageTransition()
	}

	// MARK: - 押す石

	/// 行く手の石を押す。押せたら、石と勇者が一緒に1マス動く
	private func pushStone(_ w: inout Walker, _ d: Dir) -> StoneLog.Outcome {
		guard let rules else { return .noStone }
		let wait = Double(rules.stones.pushMs) / 1000
		let out = stones.push(&w, d, in: stageId, rules, ready: now - lastPushAt >= wait)
		guard case let .pushed(p) = out else { return out }
		walker = w
		lastPushAt = now
		// 勇者は次に押せるより少し早く着く。滑る石は2マス目から1マス 0.09 秒（Web 版と同じ）
		let walk = wait - 0.06
		pushWalkUntil = now + walk
		placeHero(animated: true, seconds: walk)
		if p.sinks {
			sinkShownUntil = now + walk + 0.6
			sinkStone(p, seconds: walk)
		} else {
			slideStone(p, seconds: walk + Double(p.cells - 1) * 0.09)
		}
		blockHaptic.impactOccurred()
		return out
	}

	private func slideStone(_ p: StoneLog.Push, seconds: TimeInterval) {
		let to = p.to.split(separator: ",").compactMap { Int($0) }
		board?.moveStone(p.stone, r: to[0], c: to[1], seconds: seconds, slides: p.cells > 1)
		updateWalkable()
		showStoneMarks()
	}

	/// 底なし沼＝下地が泥の溶岩
	private func isMire(_ key: String) -> Bool { rules.map { walker?.stage.bgTiles?[key] == $0.stones.mud } ?? false }

	/// 石を溶岩・底なし沼へ落とす。届くまでは元の絵のまま、届いたら足場の絵に替えて知らせる
	private func sinkStone(_ p: StoneLog.Push, seconds: TimeInterval) {
		let to = p.to.split(separator: ",").compactMap { Int($0) }, mire = isMire(p.to)
		updateWalkable()
		showStoneMarks()
		board?.sinkStone(p.stone, r: to[0], c: to[1], mire: mire, seconds: seconds) { [weak self] in
			self?.hurtHaptic.impactOccurred()
			self?.messageBar?.show(mire ? "石が泥に沈み、足場になった" : "石が溶岩に沈み、冷えて固まった", seconds: 1.4)
		}
	}

	private func showStoneMarks() {
		guard let walker, let rules else { return }
		let held = stones.holding(in: stageId, walker.stage, rules.switches), locked = stones.isLocked(stageId)
		for (origin, at) in stones.positions(in: stageId) { board?.markStone(origin, locked ? .locked : held.contains(at) ? .onButton : .none) }
	}

	// MARK: - 鍵扉

	/// 行く手が閉じた扉なら、鍵を1個使って開ける（開いたら同じ1歩で進む＝Web 版 movePlayer の順）
	private func openDoorAhead(_ w: inout Walker, _ d: Dir) {
		guard let rules else { return }
		switch keyRing.tryOpen(w, d, in: stageId, door: rules.door) {
		case .noDoor:
			break
		case .noKey:
			messageBar?.show("鍵がない！", icons: [("key", "key")], seconds: 1.5)
		case let .opened(cells):
			w.cleared = walkableCells
			for key in cells {
				let p = key.split(separator: ",").compactMap { Int($0) }
				board?.openDoor(r: p[0], c: p[1])
			}
			updateWallet()
			blockHaptic.impactOccurred()
			messageBar?.show("扉を開けた！", icons: [("key", "key")], seconds: 1.5)
		}
	}

	// MARK: - スイッチと門

	/// いま入の床ボタン（勇者が踏んでいる・石が載っている）
	private var pressedButtons: Set<String> {
		guard let walker, let rules else { return [] }
		return SwitchLog.pressed(by: walker, rules.switches).union(stones.holding(in: stageId, walker.stage, rules.switches))
	}

	private var openGates: Set<String> {
		guard let walker, let rules else { return [] }
		return switches.openGates(in: stageId, walker.stage, rules.switches, pressed: pressedButtons)
	}

	/// スイッチと門を今の状態の絵にする
	private func showSwitches() {
		guard let walker, let rules, let board else { return }
		let t = rules.switches, open = openGates
		shownPressed = pressedButtons
		showStoneMarks()
		let lit = switches.lit(in: stageId, walker.stage, t, pressed: shownPressed)
		let looks = [t.button: ("button", "button"), t.lever: ("lever", "lever"), t.red: ("switchRed", "switchRed"), t.blue: ("switchBlu", "switchBlu")]
		let gates: Set<String> = [t.gate, t.tide, t.gateRed, t.gateBlue]
		for (r, row) in walker.stage.tiles.enumerated() {
			for (c, tile) in row.enumerated() {
				if let part = looks[tile] { board.setSwitch(r: r, c: c, lit: lit.contains("\(r),\(c)"), part: part) }
				if gates.contains(tile) { board.setGate(r: r, c: c, open: open.contains("\(r),\(c)")) }
			}
		}
	}

	/// スイッチが替わった＝門を開け閉めし、条件がそろった物を出す
	private func refreshSwitches() {
		updateWalkable()
		showSwitches()
		dropHaptic.impactOccurred()
		guard let chests, let walker, let rules else { return }
		let pressed = pressedButtons, t = rules.switches, seen = appeared[stageId] ?? []
		reveal(chests.appearing(in: stageId, on: switches.on(in: stageId, pressed: pressed), appeared: seen)
			+ chests.appearing(in: stageId, buttons: SwitchLog.cells(of: t.button, in: walker.stage), pressed: pressed,
							   held: stones.holding(in: stageId, walker.stage, t), appeared: seen))
	}

	/// 目の前のスイッチを剣で叩く。叩く物が無ければ false
	private func hitSwitch(_ w: Walker, _ rules: WalkRules) -> Bool {
		switch switches.hit(by: w, in: stageId, rules.switches, stones: stones.occupied(in: stageId)) {
		case .nothing:
			return false
		case .denied:
			pickHaptic.notificationOccurred(.warning)
		case .switched:
			refreshSwitches()
		}
		return true
	}

	private func updateWallet() { walletNode?.show(rupees, keys: keyRing.count) }

	// MARK: - 床の物を拾う

	/// 拾ったら true（Web 版と同じく、床の物を拾った1歩では落とし物は拾わない）
	private func pickUpFloorItem() -> Bool {
		guard let walker, let rules, let combat else { return false }
		let picked = pickedCells
		if let key = FloorItems.key(under: walker, rules: rules, picked: picked, hidden: hiddenCells) {
			pickedItems[stageId, default: []].insert(key)
			let p = key.split(separator: ",").compactMap { Int($0) }
			board?.removeObj(r: p[0], c: p[1])
			keyRing.add()
			updateWallet()
			pickHaptic.notificationOccurred(.success)
			messageBar?.show("鍵を手に入れた！", icons: [("key", "key")])
			return true
		}
		if let item = FloorItems.rupee(under: walker, rules: rules, picked: picked) {
			pickedItems[stageId, default: []].insert("\(item.r),\(item.c)")
			board?.removeObj(r: item.r, c: item.c)
			gainRupees(item.value, palette: item.value >= 5 ? "rupeeBlue" : "rupee")
			return true
		}
		if let item = FloorItems.potion(under: walker, rules: rules, picked: picked), let tool = combat.tools[item.id] {
			// 持てなければ拾わずに床へ残す
			guard tools.add(item.id, combat.tools) else {
				messageBar?.show("\(tool.name)は もう持てない！", icons: [(tool.sprite, tool.pal)])
				return true
			}
			pickedItems[stageId, default: []].insert("\(item.r),\(item.c)")
			board?.removeObj(r: item.r, c: item.c)
			pickHaptic.notificationOccurred(.success)
			messageBar?.show("\(tool.name)を手に入れた！", icons: [(tool.sprite, tool.pal)])
			updateToolButtons()
			return true
		}
		if let item = FloorItems.bomb(under: walker, rules: rules, picked: picked), let tool = combat.tools["bomb"] {
			let n = item.count ?? tool.first ?? 1
			guard gainBombs(n) else {
				messageBar?.show("もう持てない！", icons: [(tool.sprite, tool.pal)])
				return true
			}
			pickedItems[stageId, default: []].insert("\(item.r),\(item.c)")
			board?.removeObj(r: item.r, c: item.c)
			pickHaptic.notificationOccurred(.success)
			messageBar?.show("\(tool.name) ×\(n) を手に入れた！", icons: [(tool.sprite, tool.pal)])
			return true
		}
		if let item = FloorItems.chart(under: walker, rules: rules, picked: picked) {
			pickedItems[stageId, default: []].insert("\(item.r),\(item.c)")
			board?.removeObj(r: item.r, c: item.c)
			charts.add(item.kind, layer: layerName)
			// field の地図を拾うと、村の印が立つ（Web 版 pickDungeonItem）
			if item.kind == .map, layerName == "field", let m = talkFile?.fieldMapMark { story.marks.grant(m) }
			updateMarkGuide()
			pickHaptic.notificationOccurred(.success)
			switch item.kind {
			case .map: messageBar?.show(layerName == "field" ? "ルミア地方の地図を手に入れた！" : "ダンジョンの地図を手に入れた！", icons: [("dmap", "dmap")])
			case .compass: messageBar?.show("コンパスを手に入れた！", icons: [("compass", "compass")])
			}
			return true
		}
		guard let item = FloorItems.sword(under: walker, rules: rules, picked: picked),
			  combat.swords.indices.contains(item.tier) else { return false }
		pickedItems[stageId, default: []].insert("\(item.r),\(item.c)")
		board?.removeObj(r: item.r, c: item.c)
		let s = combat.swords[item.tier]
		let equipped = heldSword.equip(item.tier)
		pickHaptic.notificationOccurred(.success)
		messageBar?.show(equipped ? "\(s.name)を手に入れた！（ATK+\(s.bonus)）" : "\(s.name)を拾った（今の剣の方が強い）",
						 icons: [(s.sprite, s.pal)])
		updateSwordButton()
		return true
	}

	// MARK: - 宝箱

	/// 条件がそろうまで見えない物のうち、まだ現れていないセル
	private var hiddenCells: Set<String> { (enters?.hiddenCells(in: stageId) ?? []).subtracting(appeared[stageId] ?? []) }

	/// 今いるセルに宝箱があれば開ける（開かない宝箱の知らせを出したときも true）
	private func openChest() -> Bool {
		guard let walker, let (key, chest) = chests?.chest(under: walker, in: stageId, opened: openedChests[stageId] ?? []) else { return false }
		if hiddenCells.contains(key) {
			messageBar?.show("？ 何かが封印されているようだ…", seconds: 1.5)
			return true
		}
		guard chest.ready else {
			messageBar?.show("\(chest.name)が入っている…（まだ準備中）", icons: [("chest", "chest")])
			return true
		}
		if let id = chest.item, let combat, tools.isFull(id, combat.tools) {
			messageBar?.show("\(chest.name)が入っている……もう持てない！", icons: [("chest", "chest")], seconds: 2.4)
			return true
		}
		openedChests[stageId, default: []].insert(key)
		let p = key.split(separator: ",").compactMap { Int($0) }
		board?.removeObj(r: p[0], c: p[1])
		grant(chest)
		return true
	}

	/// 宝箱の中身を受け取る（Web 版 grantReward。知らせの長さは1文字 0.1 秒・最短 2 秒）
	private func grant(_ chest: ChestsFile.Chest) {
		guard let combat else { return }
		let text: String
		switch chest.kind {
		case .rupee:
			rupees += chest.value
			updateWallet()
			text = "ルピー ×\(chest.value)"
		case .heart:
			health?.addHeart(hpPerHeart: combat.hpPerHeart)
			text = "ハートの器を手に入れた！"
		case .heartPiece:
			if heartPieces.add(perHeart: combat.heartPiecesPerHeart) {
				health?.addHeart(hpPerHeart: combat.hpPerHeart)
				text = "ハートのかけらが \(combat.heartPiecesPerHeart)つ そろった！ ハートの器になった！"
			} else {
				text = "ハートのかけらを手に入れた！（あと \(combat.heartPiecesPerHeart - heartPieces.count)つで ハートの器）"
			}
		case .armor:
			let a = combat.armors[chest.value]
			text = gear.equipArmor(chest.value) ? "\(a.name)を手に入れた！（DEF+\(a.def)）" : "\(a.name)を拾った（今の防具の方が強い）"
		case .shield:
			let s = combat.shields[chest.value]
			text = gear.equipShield(chest.value) ? "\(s.name)を手に入れた！" : "\(s.name)を拾った（今の盾の方が強い）"
			story.keys.insert("item:shield")
			updateUnreadMarks()
			updateHeroTexture()
		case .tool:
			guard let id = chest.item, tools.addFromChest(id, combat.tools, count: chest.value) else { return }
			noteTool(id)
			text = "\(chest.name)を手に入れた！"
		case .bombBag:
			tools.widen("bomb", by: chest.value)
			text = "\(chest.name)を手に入れた！（爆弾を \(tools.limit("bomb", combat.tools)) 個まで 持てる）"
		case .boomerang:
			let t = combat.boomerang.tiers[chest.value]
			if tools.equipBoomerang(chest.value) {
				noteTool("boomerang")
				text = "\(t.name)を手に入れた！" + (chest.value > 0 ? "（ATK\(t.atk)・射程\(Int(t.range))）" : "")
			} else {
				text = "\(t.name)を拾った（今のブーメランの方が強い）"
			}
		case .boots:
			gear.hasBoots = true
			showDashButton()
			text = "疾風の靴を手に入れた！（「走る」を 押している間 速く 走れる）"
		case .other:
			return
		}
		updateHearts()
		pickHaptic.notificationOccurred(.success)
		messageBar?.show(text, icons: [(chest.sprite, chest.palette)], seconds: max(2, Double(text.count) * 0.1))
	}

	/// 敵を倒した後に見る＝全滅で現れる宝箱・入口を出す
	private func revealAfterKill() {
		guard let field else { return }
		reveal(chests?.appearing(in: stageId, enemiesLeft: field.enemies.count, appeared: appeared[stageId] ?? []) ?? [])
	}

	private func reveal(_ cells: [String]) {
		guard !cells.isEmpty else { return }
		appeared[stageId, default: []].formUnion(cells)
		for key in cells {
			let p = key.split(separator: ",").compactMap { Int($0) }
			board?.revealObj(r: p[0], c: p[1])
		}
		dropHaptic.impactOccurred()
	}

	// MARK: - 道具

	/// 道具のボタンを今の持ち物に合わせて出し直す（使う＝選んでいる道具の絵）
	private func updateToolButtons() {
		toolNodes.values.forEach { $0.removeFromParent() }
		toolNodes = [:]
		guard let place, let atlas, let combat else { return }
		if shownButtons.contains(.useTool), let tool = tools.active.flatMap({ tools.look($0, combat) }) {
			let b = addButton(.useTool, "", place)
			// 絵は 32 ドットの箱の中で半分ほどの大きさ
			let side = place.buttons[.useTool]!.radius * 2
			b.node.addChild(SKSpriteNode(texture: atlas.texture(tool.sprite, palette: tool.pal), size: CGSize(width: side, height: side)))
			if let n = shownCount(tools.active) {
				b.label.text = "×\(n)"
				b.label.fontSize = side * 0.2
				b.label.position = CGPoint(x: side * 0.24, y: -side * 0.26)
				b.label.zPosition = 1
				b.node.alpha = n == 0 ? 0.5 : 1
			}
			toolNodes[.useTool] = b.node
		}
		if shownButtons.contains(.switchTool) { toolNodes[.switchTool] = addButton(.switchTool, "替える", place).node }
	}

	/// 画面に出す数＝数で持つ道具（爆弾）だけ。薬は1本まで∴出さない
	private func shownCount(_ id: String?) -> Int? {
		guard let id, combat?.tools[id]?.placed == true else { return nil }
		return tools.counts[id]
	}

	/// 道具が増えた＝ボタンを出し直し、その道具の話をする人の台詞と印を替える
	private func noteTool(_ id: String) {
		updateToolButtons()
		if story.keys.insert("item:\(id)").inserted { updateUnreadMarks() }
	}

	private func gainBombs(_ n: Int) -> Bool {
		guard let combat, tools.add("bomb", combat.tools, count: n) else { return false }
		noteTool("bomb")
		return true
	}

	private var canUseTools: Bool { !isTransitioning && gameOverNode == nil && conversation == nil && picker == nil && pauseNode == nil }

	private func useTool() {
		guard canUseTools, let combat, var h = health else { return }
		let tool = tools.active.flatMap { tools.look($0, combat) }
		switch tools.use(combat.tools, on: &h) {
		case .none:
			messageBar?.show("道具がない！")
		case .empty:
			messageBar?.show("\(tool?.name ?? "道具")がない！", icons: tool.map { [($0.sprite, $0.pal)] } ?? [])
		case .placed:
			placeBomb(combat.bomb)
			updateToolButtons()
		case .thrown:
			throwBoomerang(combat)
		case .full:
			messageBar?.show("HP は満タン！")
		case .healed:
			health = h
			updateHearts()
			updateToolButtons()
			dropHaptic.impactOccurred()
			messageBar?.show("HP を回復した！（\(h.hp)/\(h.maxHp)）", icons: tool.map { [($0.sprite, $0.pal)] } ?? [])
		}
	}

	// MARK: - ブーメラン

	/// 拾ったセル＋ブーメランが運んでいる途中のセル＝床に無い物
	private var pickedCells: Set<String> { (pickedItems[stageId] ?? []).union(boomerang?.cargoCells ?? []) }

	/// 飛んでいる間は黙って断る（Web 版と同じ。飛んでいるのが見えている）
	private func throwBoomerang(_ combat: CombatRules) {
		guard boomerang == nil, let walker, combat.boomerang.tiers.indices.contains(tools.boomerang) else { return }
		boomerang = Boomerang(from: walker, tier: combat.boomerang.tiers[tools.boomerang])
		showBoomerang(seconds: 0)
		dropHaptic.impactOccurred()
	}

	private func showBoomerang(seconds: TimeInterval) {
		guard let b = boomerang, let board, let atlas, let combat else { return }
		if boomerangNode == nil {
			let n = BoomerangNode(b, atlas: atlas, board: board, tickMs: combat.tickMs)
			board.addChild(n)
			boomerangNode = n
		}
		boomerangNode?.fly(to: b, cargo: b.cargo.last.flatMap { cargoTexture($0, atlas, combat) }, on: board, seconds: seconds)
	}

	private func cargoTexture(_ c: Boomerang.Cargo, _ atlas: SpriteAtlas, _ combat: CombatRules) -> SKTexture? {
		switch c {
		case .key: return atlas.texture("key", palette: "key")
		case let .rupee(_, value): return atlas.texture("rupee", palette: value >= 5 ? "rupeeBlue" : "rupee")
		case let .potion(_, id): return combat.tools[id].flatMap { atlas.texture($0.sprite, palette: $0.pal) }
		case let .drop(kind): return atlas.texture(kind.rawValue, palette: kind.rawValue)
		}
	}

	private func tickBoomerang(_ combat: CombatRules, seconds: TimeInterval) {
		guard var b = boomerang, let walker, let rules, let board else { return }
		let caught = b.tick(hero: walker, blockedBy: shotWalls) { [self] b, first in
			let before = field?.enemies ?? []
			let hits = field?.touch(b, first: first, now: gameMs, stunMs: combat.boomerang.stunMs) ?? []
			for hit in hits {
				guard let target = before.first(where: { $0.id == hit.id }) else { continue }
				showHit(hit, on: target, board: board)
				if !hit.killed { board.showStun(at: target.pos, seconds: Double(combat.boomerang.stunMs) / 1000) }
			}
			return hits.map(\.id)
		} collect: { [self] b in
			let at = b.cell
			// 床の物と落とし物が同じセルにあれば、両方取る
			var dropped: [Boomerang.Cargo] = []
			if let d = drops.pick(r: at.r, c: at.c) {
				dropNodes.removeValue(forKey: d.id)?.removeFromParent()
				dropped = [.drop(d.kind)]
			}
			guard let c = FloorItems.cargo(r: at.r, c: at.c, in: walker.stage, rules: rules, picked: (pickedItems[stageId] ?? []).union(b.cargoCells), hidden: hiddenCells) else { return dropped }
			if case let .potion(_, id) = c, tools.isFull(id, combat.tools) {
				if let t = combat.tools[id] { messageBar?.show("\(t.name)は もう持てない！", icons: [(t.sprite, t.pal)]) }
				return dropped
			}
			board.removeObj(r: at.r, c: at.c)
			return [c] + dropped
		}
		guard caught else {
			boomerang = b
			return showBoomerang(seconds: seconds)
		}
		boomerang = nil
		if let hero { boomerangNode?.caught(at: hero.position, seconds: seconds) }
		boomerangNode = nil
		dropHaptic.impactOccurred()
		for c in b.cargo { receive(c, combat) }
	}

	/// 持ち帰った物を受け取る
	private func receive(_ c: Boomerang.Cargo, _ combat: CombatRules) {
		let blade = (sprite: "boomerang", palette: combat.boomerang.tiers[tools.boomerang].pal)
		switch c {
		case let .drop(kind):
			return gain(kind)
		case .key:
			keyRing.add()
			updateWallet()
			messageBar?.show("ブーメランが鍵を持ち帰った！", icons: [blade, ("key", "key")])
		case let .rupee(_, value):
			rupees += value
			updateWallet()
			messageBar?.show("ブーメランがルピー\(value > 1 ? "×\(value)" : "")を持ち帰った！", icons: [blade, ("rupee", value >= 5 ? "rupeeBlue" : "rupee")])
		case let .potion(_, id):
			guard let t = combat.tools[id] else { return }
			guard tools.add(id, combat.tools) else {
				// 運んでいる間に満杯になった＝床へ戻す（飛び終わった後∴描き直せば元の所に出る）
				messageBar?.show("\(t.name)は もう持てない！", icons: [(t.sprite, t.pal)])
				buildBoard()
				return
			}
			updateToolButtons()
			messageBar?.show("ブーメランが\(t.name)を持ち帰った！", icons: [blade, (t.sprite, t.pal)])
		}
		if let cell = c.cell { pickedItems[stageId, default: []].insert(cell) }
		pickHaptic.notificationOccurred(.success)
	}

	// MARK: - 爆弾

	private func placeBomb(_ rules: BombRules) {
		guard let walker, let board, let atlas else { return }
		showBomb(bombs.place(under: walker, now: gameMs, rules: rules), on: board, atlas: atlas)
		dropHaptic.impactOccurred()
	}

	private func showBomb(_ b: Bombs.Bomb, on board: BoardNode, atlas: SpriteAtlas) {
		guard let stage = walker?.stage, let radius = combat?.bomb.radius else { return }
		let n = BombNode(b, range: Blast.cells(r: b.r, c: b.c, radius: radius, in: stage), atlas: atlas, board: board)
		board.addChild(n)
		bombNodes[b.id] = n
	}

	/// 爆発＝壁を壊す → 敵に当てる → いがぐりを転がす（Web 版 explodeAt の順）
	private func explode(_ b: Bombs.Bomb) {
		bombNodes.removeValue(forKey: b.id)?.removeFromParent()
		guard let stage = walker?.stage, let rules, let combat, let board else { return }
		let cells = Blast.cells(r: b.r, c: b.c, radius: combat.bomb.radius, in: stage)
		hurtHaptic.impactOccurred()
		board.playBlast(r: b.r, c: b.c, cells: cells)

		let walls = Blast.breaks(cells, in: stage, broken: brokenWalls[stageId] ?? [], rules: rules)
		if !walls.isEmpty {
			brokenWalls[stageId, default: []].formUnion(walls)
			for key in walls {
				let p = key.split(separator: ",").compactMap { Int($0) }
				board.breakWall(r: p[0], c: p[1])
			}
			updateWalkable()
			reveal(chests?.appearing(in: stageId, broken: brokenWalls[stageId] ?? [], appeared: appeared[stageId] ?? []) ?? [])
		}

		let before = field?.enemies ?? []
		for hit in field?.blast(Set(cells.map { "\($0.r),\($0.c)" }), atk: combat.bomb.damage, now: gameMs) ?? [] {
			if let target = before.first(where: { $0.id == hit.id }) { showHit(hit, on: target, board: board) }
		}

		guard var w = walker else { return }
		let rolled = stones.roll(r: b.r, c: b.c, radius: combat.bomb.radius, enemies: field?.positions ?? [], hero: &w, in: stageId, rules)
		guard !rolled.isEmpty else { return }
		walker = w
		for p in rolled { slideStone(p, seconds: 0.12 + Double(p.cells) * 0.07) }
		if pressedButtons != shownPressed { refreshSwitches() }
	}

	/// 道具の一覧を開く（あいだは世界が止まる）
	private func openPicker() {
		guard canUseTools, tools.buttons.contains(.switchTool), let active = tools.active else { return }
		pickerIndex = tools.ids.firstIndex(of: active) ?? 0
		talkHaptic.selectionChanged()
		showPicker()
	}

	private func showPicker() {
		picker?.removeFromParent()
		guard let atlas, let combat, let place else { return }
		let n = ToolPickerNode(tools.ids.compactMap { tools.look($0, combat) }, counts: tools.ids.map(shownCount), selected: pickerIndex, atlas: atlas, size: size,
							   center: CGPoint(x: place.board.midX, y: place.board.midY))
		addChild(n)
		picker = n
	}

	/// 一覧を閉じる。equip＝選んでいる道具へ持ち替える
	private func closePicker(equip: Bool) {
		guard picker != nil else { return }
		picker?.removeFromParent()
		picker = nil
		if equip, tools.select(pickerIndex) {
			talkHaptic.selectionChanged()
			updateToolButtons()
		}
	}

	private func touchPicker(_ n: ToolPickerNode, at p: CGPoint) {
		switch n.layout.hit(p) {
		case let .slot(i):
			pickerIndex = i
			closePicker(equip: true)
		case .outside:
			closePicker(equip: false)
		case .inside:
			break
		}
	}

	/// 一覧を開いている間のキー
	private func keyInPicker(_ press: KeyState.Press) {
		switch press {
		case let .dir(d):
			let n = tools.ids.count
			pickerIndex = (pickerIndex + (d == .right || d == .down ? 1 : n - 1)) % n
			picker?.select(pickerIndex)
		case .switchRelease, .switchTool, .action, .confirm:
			closePicker(equip: true)
		case .cancel:
			closePicker(equip: false)
		case .useTool, .nextTab:
			break
		}
	}

	// MARK: - ポーズ画面

	private func openPause() {
		guard canUseTools else { return }
		talkHaptic.selectionChanged()
		showPause(followMark: true)
	}

	/// followMark＝一覧を、選んでいる目的地の行が見える所へ送る
	private func showPause(followMark: Bool = false) {
		pauseNode?.removeFromParent()
		guard let atlas, let combat else { return }
		var m = PauseModel()
		m.tools = tools.ids.compactMap { id in tools.look(id, combat).map { ($0, tools.counts[id] ?? 0) } }
		m.activeTool = tools.active.flatMap { tools.ids.firstIndex(of: $0) }
		m.hearts = health?.hearts(hpPerHeart: combat.hpPerHeart) ?? []
		m.pieces = heartPieces.count
		m.piecesPerHeart = combat.heartPiecesPerHeart
		m.rupees = rupees
		m.keys = keyRing.count
		m.sword = heldSword.isHeld ? combat.swords[heldSword.tier] : nil
		m.armor = gear.armorTier >= 0 ? combat.armors[gear.armorTier] : nil
		m.shield = gear.shieldTier >= 0 ? combat.shields[gear.shieldTier] : nil
		if let s = combat.swords.first, let a = combat.armors.first, let d = combat.shields.first { m.lowest = (s, a, d) }
		m.hasBoots = gear.hasBoots
		m.controlStyle = style.label
		if charts.maps.contains(layerName), let chartsFile, let stage = walker?.stage {
			let here = visited.filter { $0.hasPrefix(layerName + "/") }.map { String($0.dropFirst(layerName.count + 1)) }
			m.chart = ChartImage(chartsFile, layer: layerName, stage: stageKey, rows: stage.rows, cols: stage.cols,
								 visited: Set(here), compass: charts.compasses.contains(layerName),
								 dots: story.marks.list(layer: layerName).map { ($0.stage, talkFile?.markColors[$0.kind] ?? "#ffffff") })
		}
		let layout = PauseLayout(size: size, inset: island.inset, toolCount: m.tools.count)
		if let chart = m.chart, let here = chart.here {
			let list = story.marks.list(layer: layerName)
			if !list.isEmpty {
				m.marks = [.init(id: "", label: "（選択なし）")] + list.map {
					.init(id: $0.id, label: $0.label, color: talkFile?.markColors[$0.kind],
						  guide: MarkGuide(from: stageKey, to: $0.stage, bands: talkFile?.markBands ?? []))
				}
				m.selectedMark = m.marks.contains { $0.id == story.marks.selected } ? story.marks.selected : ""
				if followMark, let i = m.marks.firstIndex(where: { $0.id == m.selectedMark }) {
					markScroll.show(i, count: m.marks.count, visible: layout.markRows)
				}
				markScroll.move(0, count: m.marks.count, visible: layout.markRows)
				m.markTop = markScroll.top
				// 選んだ画面の枠＝今いる画面の枠を、画面の差だけずらす
				if let s = list.first(where: { $0.id == m.selectedMark }) {
					let a = s.stage.split(separator: ",").compactMap { Int($0) }, b = stageKey.split(separator: ",").compactMap { Int($0) }
					m.markFrame = .init(x: here.x + (a[0] - b[0]) * here.w, y: here.y + (a[1] - b[1]) * here.h, w: here.w, h: here.h)
				}
			}
		}
		let n = PauseNode(m, tab: pauseTab, layout: layout,
						  atlas: atlas, size: size, screenScale: view?.traitCollection.displayScale ?? 3)
		addChild(n)
		pauseNode = n
	}

	private func closePause() {
		pauseNode?.removeFromParent()
		pauseNode = nil
		markDrag = nil
		talkHaptic.selectionChanged()
	}

	private func selectPauseTab(_ tab: PauseTab) {
		guard let n = pauseNode, n.tab != tab, tab == .items || charts.maps.contains(layerName) else { return }
		pauseTab = tab
		UserDefaults.standard.set(tab.rawValue, forKey: "pauseTab")
		talkHaptic.selectionChanged()
		showPause(followMark: true)
	}

	private func selectMark(_ id: String) {
		story.marks.select(id)
		talkHaptic.selectionChanged()
		updateMarkGuide()
		showPause(followMark: true)
	}

	/// 遊ぶ画面の矢印を作り直す（選んだ印が今の層にあり、その層の地図を持っているときだけ）
	private func updateMarkGuide() {
		markGuideNode?.removeFromParent()
		markGuideNode = nil
		guard let place, let talkFile, let mark = story.marks.selectedMark, mark.layer == layerName,
			  charts.maps.contains(layerName), let g = MarkGuide(from: stageKey, to: mark.stage, bands: talkFile.markBands) else { return }
		let n = MarkGuideNode(mark, guide: g, color: talkFile.markColors[mark.kind] ?? "#ffffff", size: place.markGuide.size)
		n.position = CGPoint(x: place.markGuide.midX, y: place.markGuide.midY)
		n.zPosition = 200
		addChild(n)
		markGuideNode = n
	}

	private func touchPause(_ n: PauseNode, at p: CGPoint) {
		switch n.layout.hit(p, tab: n.tab) {
		case let .tab(t):
			selectPauseTab(t)
		case .close:
			closePause()
		case let .tool(i):
			if tools.select(i) { updateToolButtons() }
			closePause()
		case .controlStyle:
			style = style.other
			UserDefaults.standard.set(style.rawValue, forKey: "controlStyle")
			layout()
		case .nothing:
			break
		}
	}

	/// ポーズ画面を開いている間のキー（←→＝道具・↑↓＝目的地。Web 版と同じ）
	private func keyInPause(_ press: KeyState.Press) {
		switch press {
		case .cancel, .confirm:
			closePause()
		case .nextTab:
			selectPauseTab(pauseNode?.tab == .items ? .map : .items)
		case let .dir(d) where d == .left || d == .right:
			guard pauseNode?.tab == .items, let active = tools.active, let i = tools.ids.firstIndex(of: active) else { return }
			let n = tools.ids.count
			guard tools.select((i + (d == .right ? 1 : n - 1)) % n) else { return }
			talkHaptic.selectionChanged()
			updateToolButtons()
			showPause()
		case let .dir(d) where d == .up || d == .down:
			// 一覧が出ていないとき（持ち物のタブ・ダンジョンの地図）は動かさない
			guard pauseNode?.markArea != nil, story.marks.step(d == .down ? 1 : -1, layer: layerName) else { return }
			talkHaptic.selectionChanged()
			updateMarkGuide()
			showPause(followMark: true)
		default:
			break
		}
	}

	// MARK: - 落とし物

	private func rollDrop(_ roll: (() -> Double) -> DropKind?) -> DropKind? {
		#if DEBUG
		if let dropAlways {
			if let only = DropKind(rawValue: dropAlways) { return only }
			lastForced = lastForced == .heart ? .rupee : .heart
			return lastForced
		}
		#endif
		return roll { Double.random(in: 0..<1) }
	}

	private func showDrop(_ d: FloorDrops.Drop, on board: BoardNode, atlas: SpriteAtlas) {
		let n = DropNode(d, atlas: atlas, board: board)
		board.addChild(n)
		dropNodes[d.id] = n
	}

	/// 今いるセルの落とし物を拾う（Web 版 applyFloorDropEffect）
	private func pickUpDrop() {
		guard let walker, let d = drops.pick(under: walker) else { return }
		dropNodes.removeValue(forKey: d.id)?.removeFromParent()
		gain(d.kind)
	}

	private func gain(_ kind: DropKind) {
		switch kind {
		case .rupee:
			gainRupees(1)
		case .bomb:
			// 満タンなら消えるだけ（Web 版と同じ）。手に入れる前は落ちない
			dropHaptic.impactOccurred()
			if let combat, tools.owns("bomb"), gainBombs(combat.drops.bomb.count) {
				messageBar?.show("×\(combat.drops.bomb.count)", icons: [("bombItem", "bombItem")])
			}
		case .heart:
			dropHaptic.impactOccurred()
			// 満タンなら消えるだけで、知らせは出さない（Web 版と同じ）
			if health?.heal(1) == true {
				messageBar?.show("HP+1", icons: [("heart", "heart")])
				updateHearts()
			}
		}
	}

	private func gainRupees(_ n: Int, palette: String = "rupee", fromBush: Bool = false) {
		rupees += n
		updateWallet()
		dropHaptic.impactOccurred()
		messageBar?.show("ルピー ×\(n)", icons: fromBush ? [("bush", "bush")] : [("rupee", palette)])
	}

	/// 茂みから出た物はその場で手に入る（Web 版 cutBush）
	private func rewardFromBush(r: Int, c: Int, board: BoardNode, atlas: SpriteAtlas) {
		guard let combat, let kind = rollDrop(combat.drops.fromBush) else { return }
		board.popDrop(kind, r: r, c: c, atlas: atlas)
		switch kind {
		case .rupee:
			gainRupees(1, fromBush: true)
		case .bomb:
			break   // 茂みからは出ない
		case .heart:
			_ = health?.heal(1)
			updateHearts()
			dropHaptic.impactOccurred()
			messageBar?.show("HP+1", icons: [("bush", "bush"), ("heart", "heart")])
		}
	}

	// MARK: - 画面を移る

	private func checkStageTransition() {
		guard let map, let rules, let w = walker, let layer = map.layers[layerName] else { return }
		let travel = StageTravel(layer: layer, rules: rules, stones: { [layerName, stones] key in
			let id = "\(layerName)/\(key)"
			return stones.isLocked(id) ? stones.occupied(in: id) : []
		}, open: { [layerName, cutBushes, brokenWalls, keyRing, switches, stones] key in
			let id = "\(layerName)/\(key)"
			let gates = layer.stages[key].map { switches.openGates(in: id, $0, rules.switches, pressed: stones.holding(in: id, $0, rules.switches)) } ?? []
			return (cutBushes[id] ?? []).union(brokenWalls[id] ?? []).union(keyRing.opened(in: id)).union(gates).union(stones.opened(in: id))
		})
		switch travel.resolve(stageKey: stageKey, walker: w) {
		case nil:
			enterIfOnEntrance(w)
		case let .pushBack(x2, y2):
			walker?.x2 = x2
			walker?.y2 = y2
			placeHero(animated: false)
		case let .move(next, x2, y2):
			move(toLayer: layerName, stage: next, x2: x2, y2: y2)
		}
	}

	/// 入口の上に居れば、対になる入口へ移る
	private func enterIfOnEntrance(_ w: Walker) {
		guard let enters, let d = enters.destination(under: w, in: stageId, now: gameMs, closedUntil: entersClosedUntil, appeared: appeared[stageId] ?? []) else { return }
		move(toLayer: d.layer, stage: d.stage, x2: d.col * 2, y2: d.row * 2) { [weak self] in
			guard let self else { return }
			self.entersClosedUntil = self.gameMs + enters.cooldownMs
		}
	}

	/// 別の画面へ切り替える（画面の端・入口の共通。Web 版 enterStage の移した範囲）
	private func move(toLayer nextLayer: String, stage next: String, x2: Int, y2: Int, arrived: (() -> Void)? = nil) {
		guard let map, let rules, let dir = walker?.dir, let dest = map.layers[nextLayer]?.stages[next] else { return }
		isTransitioning = true
		// 画面の外へ半マス出る・入口に乗る歩きを見せてから切り替える（Web 版の 100ms と同じ）
		run(.wait(forDuration: 0.1)) { [weak self] in
			guard let self else { return }
			// 切った茂みが戻る部屋（Web 版 regrowBushes）は、出たら戻す
			if self.walker?.stage.regrowBushes == true { self.cutBushes[self.stageId] = nil }
			if let stage = self.walker?.stage {
				self.stones.left(self.stageId, stage)
				if let picked = self.pickedItems[self.stageId] { self.pickedItems[self.stageId] = FloorItems.kept(picked, leaving: stage, rules: rules) }
			}
			self.layerName = nextLayer
			self.stageKey = next
			self.stones.arrived(x2: x2, y2: y2, in: self.stageId)
			self.walker = Walker(stage: dest, rules: rules, x2: x2, y2: y2, dir: dir)
			self.updateWalkable()
			if let combat = self.combat {
				self.defeats.moved(to: self.stageId, isField: self.layerName == "field", respawnMoves: combat.respawnMoves)
			}
			self.enterField()
			self.buildBoard()
			self.updateMarkGuide()
			self.isTransitioning = false
			arrived?()
		}
	}

	// MARK: - 敵と体力

	/// 今の画面の敵を置く（入り直すたびに元の場所・元の体力から＝Web 版 enterStage）
	private func enterField() {
		drops.clear()
		shots.clear()
		bombs.clear()
		boomerang = nil
		shotLooks = [:]
		visited.insert(stageId)
		guard let walker, let combat else { return }
		field = EnemyField(stage: walker.stage, rules: combat, defeated: defeats.defeated(in: stageId))
	}

	/// 120ms ごとに世界を1刻み進める
	private func tickWorld() {
		guard !isTransitioning, let combat, walker != nil, now - lastTickAt >= Double(combat.tickMs) / 1000 else { return }
		// 遅れが1刻みより大きい（起動・裏から戻った）ときは、まとめて進めずに今から数え直す
		let tick = Double(combat.tickMs) / 1000
		lastTickAt = now - lastTickAt < tick * 2 ? lastTickAt + tick : now
		gameMs += combat.tickMs
		for d in drops.expire(now: gameMs) { dropNodes.removeValue(forKey: d.id)?.removeFromParent() }
		for b in bombs.due(now: gameMs) { explode(b) }
		// 爆発で壁が壊れ、いがぐりが動いた後の姿で敵を動かす
		guard let walker else { return }
		let shield = gear.guarding(walker.dir, posing: swordClock.posing(at: now))
		/// 体当たりを当てた敵＝当たりの知らせ（hitHero）は、予告が明けた知らせのすぐ後に来る
		var slammer: String?
		var pushes: [StoneLog.Push] = []
		let events = field?.tick(now: gameMs, hero: walker) { [self] from, d, others in
			guard let rules, var w = self.walker, let p = stones.enemyPush(from: from, d, others: others, hero: &w, in: stageId, rules) else { return nil }
			pushes.append(p)
			self.walker = w
			updateWalkable()
			return self.walker
		} ?? []
		for p in pushes { slideStone(p, seconds: tick * 2) }
		if !pushes.isEmpty, pressedButtons != shownPressed { refreshSwitches() }
		for event in events {
			switch event {
			case let .moved(id):
				if let board, let e = field?.enemies.first(where: { $0.id == id }) {
					enemyNodes[id]?.place(e.pos, on: board, animated: true)
				}
			case let .windupStarted(id):
				if let slam = field?.enemies.first(where: { $0.id == id })?.meta.slam {
					enemyNodes[id]?.startWindup(seconds: Double(slam.windupMs) / 1000)
				}
			case let .windupEnded(id):
				enemyNodes[id]?.endWindup()
				slammer = id
			case let .hitHero(atk):
				// 盾を向けていても体当たりは防げない＝通ったことを印で見せる（Web 版 noteShieldPierced）
				if let e = field?.enemies.first(where: { $0.id == slammer }),
				   HeldGear.faces(shield, dx: Double(walker.x2 - e.pos.x2), dy: Double(walker.y2 - e.pos.y2)) {
					board?.popShieldMark(blocked: false, hero: walker)
				}
				hurtHero(atk, combat)
			case let .threwSpear(id, from, dx, dy):
				guard let meta = field?.enemies.first(where: { $0.id == id })?.meta, let spear = meta.spear else { break }
				let shot = shots.fire(from: from, dx: dx, dy: dy, speed: spear.speed, atk: meta.atk)
				shotLooks[shot.id] = spear
				updateShot(shot, seconds: tick)
			}
		}
		for e in field?.enemies ?? [] { enemyNodes[e.id]?.flipX = e.facesLeft(toward: walker.pos) }
		// 槍は敵が動いた後に飛ぶ（Web 版 gameTick の順＝投げた刻みから進む）
		for event in shots.tick(hero: walker, blockedBy: shotWalls, shield: shield) {
			switch event {
			case let .moved(shot):
				updateShot(shot, seconds: tick)
			case let .removed(shot):
				// 隣で投げると、投げた刻みのうちに当たる＝すぐ消すと槍が1度も映らない∴当たった所まで飛ばしてから消す
				if let board { shotNodes.removeValue(forKey: shot.id)?.vanish(at: shot, on: board, seconds: tick) }
				shotLooks[shot.id] = nil
			case .blocked:
				blockHaptic.impactOccurred()
				board?.popShieldMark(blocked: true, hero: walker)
			case let .hitHero(atk):
				hurtHero(atk, combat)
			}
		}
		tickBoomerang(combat, seconds: tick)
	}

	private func updateShot(_ shot: EnemyShot, seconds: TimeInterval) {
		guard let board, let atlas, let spear = shotLooks[shot.id] else { return }
		if let n = shotNodes[shot.id] { return n.fly(to: shot, on: board, seconds: seconds) }
		let n = ShotNode(shot, spear: spear, atlas: atlas, board: board)
		board.addChild(n)
		shotNodes[shot.id] = n
	}

	private func hurtHero(_ atk: Int, _ combat: CombatRules) {
		guard health?.takeDamage(atk, def: gear.defense(combat), now: gameMs, invincibleMs: combat.invincibleMs) == true else { return }
		hurtHaptic.impactOccurred()
		blinkFrom = now
		updateHearts()
		if health?.isDead == true { showGameOver() }
	}

	private func updateBlink() {
		let t = now - blinkFrom
		let alpha: CGFloat = t < 1.5 && Int(t / 0.15) % 2 == 0 ? 0.2 : 1
		if hero?.alpha != alpha { hero?.alpha = alpha }
	}

	private func updateHearts() {
		guard let health, let combat else { return }
		heartsNode?.show(health.hearts(hpPerHeart: combat.hpPerHeart))
		walletNode?.position.y = size.height - 66 - (heartsNode?.extraHeight ?? 0)
	}

	private func showGameOver() {
		gameOverNode?.removeFromParent()
		let n = GameOverNode(size: size)
		addChild(n)
		gameOverNode = n
		#if DEBUG
		if autoRetry > 0 { n.run(.wait(forDuration: autoRetry)) { [weak self] in self?.retry() } }
		#endif
	}

	/// もう一度＝体力を満タンにして、倒れた画面・倒れた場所からやり直す（Web 版 retryGame）
	private func retry() {
		guard let combat else { return }
		gameOverNode?.removeFromParent()
		gameOverNode = nil
		health = HeroHealth(maxHp: health?.maxHp ?? combat.heroMaxHp)
		blinkFrom = -.infinity
		updateHearts()
		enterField()
		buildBoard()
	}

	/// 剣を敵に当てる。届く敵がいなければ false（＝茂みを切る番）
	private func strikeEnemy(_ w: Walker, board: BoardNode) -> Bool {
		guard let combat, let at = field?.enemies,
			  let hit = field?.strike(by: w, atk: combat.swords[heldSword.tier].atk, reach: combat.swordReach, now: gameMs) else { return false }
		if let target = at.first(where: { $0.id == hit.id }) { showHit(hit, on: target, board: board) }
		return true
	}

	/// 当たった敵の数字を出し、倒れたなら落とし物・記録・全滅で現れる物まで済ませる（剣と爆弾で共通）
	private func showHit(_ hit: EnemyField.Strike, on target: Enemy, board: BoardNode) {
		board.popDamage(hit.damage, at: target.pos)
		guard hit.killed, let combat, let atlas else { return }
		let weight = combat.drops.bombWeight(held: tools.counts["bomb"], limit: tools.limit("bomb", combat.tools))
		if let kind = rollDrop({ combat.drops.fromEnemy(bombWeight: weight, $0) }) {
			let d = drops.spawn(kind, r: Sword.tileIndex(target.pos.y2), c: Sword.tileIndex(target.pos.x2), now: gameMs, rules: combat.drops)
			showDrop(d, on: board, atlas: atlas)
		}
		defeats.record(hit.id, in: stageId)
		enemyNodes.removeValue(forKey: hit.id)?.removeFromParent()
		revealAfterKill()
	}

	// MARK: - 話す・読む

	private var talks: [String: Talk] { talkFile?.stages[stageId] ?? [:] }

	/// 物が無くなって歩けるセル＝切った茂みと、今は居ない人（Web 版 passable.js の absentNpc）
	private var openCells: Set<String> {
		(cutBushes[stageId] ?? []).union(talks.filter { !story.isPresent($0.value) }.keys)
	}

	/// 歩けるようになったセル＝上の openCells と、開いた扉・門（また閉じる・絵が残る＝描かない物には入れない）
	private var walkableCells: Set<String> { openCells.union(brokenWalls[stageId] ?? []).union(keyRing.opened(in: stageId)).union(openGates).union(stones.opened(in: stageId)) }

	/// 歩けるセルを勇者に渡し直す。先に作ってから渡す＝walkableCells も walker を読む∴1つの文で書くと排他違反で落ちる
	private func updateWalkable() {
		let cells = walkableCells, blocked = stones.occupied(in: stageId)
		walker?.cleared = cells
		walker?.stones = blocked
	}

	private var talkTarget: Talk? {
		guard let walker else { return nil }
		return TalkRules.target(of: walker, talks: talks, story: story, swordHeld: heldSword.isHeld, enemies: field?.positions ?? [])
	}

	/// 右のボタン＝目の前に人・看板があれば話す・読む、無ければ剣を振る（Web 版 swordAttack の順）
	private func pressAction() {
		guard !isTransitioning, gameOverNode == nil, conversation == nil else { return }
		guard let t = talkTarget else { return swing() }
		// 店の品と買い物はまだ移していない
		if t.kind == .shop { messageBar?.show("\(t.name)の店は まだ準備中"); return }
		open(Conversation(t, story: story))
	}

	/// 遊び始めに老賢者が向こうから話しかけてくる（Web 版 openIntroDialog＝introLines を持つ人）
	private func openIntro() {
		#if DEBUG
		if UserDefaults.standard.string(forKey: "start") != nil { return }
		#endif
		guard let t = talks.values.first(where: { !$0.intro.isEmpty && story.isPresent($0) }) else { return }
		open(Conversation(t, story: story, withIntro: true))
	}

	private func open(_ c: Conversation) {
		conversation = c
		placeHero(animated: false)
		talkHaptic.selectionChanged()
		showDialog()
	}

	private func showDialog() {
		dialogNode?.removeFromParent()
		dialogNode = nil
		guard let conversation, let atlas, let board, let walker else { return }
		let n = DialogNode(conversation, atlas: atlas, icons: talkFile?.icons ?? [:], size: size, atTop: walker.row >= Double(board.rows) / 2)
		addChild(n)
		dialogNode = n
	}

	private func advanceDialog() {
		guard var c = conversation else { return }
		talkHaptic.selectionChanged()
		if c.advance() {
			conversation = c
			dialogNode?.show(c)
			return
		}
		conversation = nil
		dialogNode?.removeFromParent()
		dialogNode = nil
		let added = story.marks.commit(c.marks)
		updateUnreadMarks()
		updateMarkGuide()
		// 地図が無いときは黙る（記録は残る＝後で地図を拾えば出る）
		if let last = added.last, charts.maps.contains(layerName) {
			messageBar?.show(added.count == 1 ? "地図に「\(last.label)」を記した！ 目的地に した" : "地図に \(added.count) か所を記した！ 目的地は「\(last.label)」",
							 icons: [("dmap", "dmap")], seconds: 2.6)
		}
	}

	private func updateUnreadMarks() {
		unreadNodes.forEach { $0.removeFromParent() }
		unreadNodes = []
		guard let board, let atlas else { return }
		for (key, t) in talks where story.hasUnread(t) {
			let p = key.split(separator: ",").compactMap { Int($0) }
			if p.count == 2, let n = board.addUnreadMark(t.kind, r: p[0], c: p[1], atlas: atlas) { unreadNodes.append(n) }
		}
	}

	// MARK: - 剣

	/// 剣を振る（Web 版 combat.js swordAttack の移した範囲＝構え・剣の絵・振動・敵に当てる・目の前の茂みを切る）
	private func swing() {
		guard !isTransitioning, gameOverNode == nil, let w = walker, let rules, let board, let atlas else { return }
		guard heldSword.isHeld else {
			messageBar?.show("剣を持っていない！")
			return
		}
		guard swordClock.trySwing(at: now) else { return }
		swingHaptic.impactOccurred()
		swingHaptic.prepare()
		placeHero(animated: false)   // 攻撃ポーズの絵・歩きの途中なら今のセルへ置き直す
		showSword(w, board: board, atlas: atlas)

		if hitSwitch(w, rules) { return }   // スイッチ → 敵 → 茂みの順（Web 版と同じ）
		if strikeEnemy(w, board: board) { return }   // 敵に届いたら茂みは切らない（Web 版と同じ順）
		let f = Sword.frontCell(w)
		if Sword.cut(stage: w.stage, rules: rules, cleared: w.cleared, r: f.r, c: f.c) == .cut {
			let key = "\(f.r),\(f.c)"
			cutBushes[stageId, default: []].insert(key)
			walker?.cleared.insert(key)
			board.removeObj(r: f.r, c: f.c)
			rewardFromBush(r: f.r, c: f.c, board: board, atlas: atlas)
		}
		// 水に立つ葦（.reedInWater）は Web 版だと一言出る（まだ移していない）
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
		guard let g = Self.swordGeo[w.dir], let pal = combat?.swords[heldSword.tier].pal,
			  let tex = atlas.texture(g.spr, palette: pal, flipX: g.flipX) else { return }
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

	/// ボタンの字＝目の前に人がいれば「話す」・看板なら「読む」。
	/// 話す相手も剣も無いあいだは薄くする（押せば「剣を持っていない！」と出る）
	private func updateSwordButton() {
		let t = talkTarget
		let text = t == nil ? "剣" : t?.kind == .sign ? "読む" : "話す"
		if let label = swordLabel, label.text != text {
			label.text = text
			label.fontSize = (swordButton?.path?.boundingBox.width ?? 80) * (text.count > 1 ? 0.23 : 0.3)
		}
		let alpha: CGFloat = t != nil || heldSword.isHeld ? 1 : 0.4
		if swordButton?.alpha != alpha { swordButton?.alpha = alpha }
	}

	private func highlightDashButton() {
		dashButton?.fillColor = SKColor(white: 1, alpha: dashTouches.isEmpty ? 0.12 : 0.4)
	}

	private func highlightSwordButton() {
		swordButton?.fillColor = SKColor(white: 1, alpha: swordTouches.isEmpty ? 0.12 : 0.4)
	}

	// MARK: - タッチ

	override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
		for t in touches {
			let p = t.location(in: self)
			if titleMenu != nil {
				if let i = titleNode?.hit(p) { pressTitle(i) }
				return
			}
			if let over = gameOverNode {
				if over.retryHit(p) { retry(); return }
				continue
			}
			// 会話中は画面のどこを押しても次へ（1度に複数の指が来ても1ページだけ）
			if conversation != nil { advanceDialog(); return }
			if let picker { touchPicker(picker, at: p); return }
			if let pauseNode {
				// 目的地の一覧は、なぞると送る・離すと選ぶ
				if pauseNode.markArea?.contains(p) == true { markDrag = (ObjectIdentifier(t), p.y, markScroll.top, false) }
				else { touchPause(pauseNode, at: p) }
				return
			}
			if let button = place?.button(at: p, among: shownButtons) {
				switch button {
				case .sword:
					swordTouches.insert(ObjectIdentifier(t))
					highlightSwordButton()
					pressAction()
				case .dash:
					dashTouches.insert(ObjectIdentifier(t))
					highlightDashButton()
				case .useTool:
					useTool()
				case .switchTool:
					openPicker()
					if picker != nil { return }
				case .pause:
					openPause()
					if pauseNode != nil { return }
				}
				continue
			}
			if let c = control, c.begin(t, at: p) { touchOwners[ObjectIdentifier(t)] = c }
		}
	}

	override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
		for t in touches {
			let p = t.location(in: self)
			if markDrag?.touch == ObjectIdentifier(t) { dragMarks(to: p) }
			touchOwners[ObjectIdentifier(t)]?.move(t, to: p)
		}
	}

	/// 指を上へ動かすと下の行が出る（中身が指について動く）
	private func dragMarks(to p: CGPoint) {
		guard var d = markDrag, let n = pauseNode else { return markDrag = nil }
		let dy = p.y - d.y
		if abs(dy) > 10 { d.moved = true }
		markDrag = d
		guard d.moved else { return }
		var s = markScroll
		let count = story.marks.list(layer: layerName).count + 1
		s.move(d.top + Int((dy / PauseLayout.markRow).rounded()) - s.top, count: count, visible: n.layout.markRows)
		guard s != markScroll else { return }
		markScroll = s
		showPause()
	}

	override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
		for t in touches {
			if let d = markDrag, d.touch == ObjectIdentifier(t) {
				markDrag = nil
				let p = t.location(in: self)
				if !d.moved, let hit = pauseNode?.markHits.first(where: { $0.rect.contains(p) }) { selectMark(hit.id) }
			}
			touchOwners.removeValue(forKey: ObjectIdentifier(t))?.end(t)
			if swordTouches.remove(ObjectIdentifier(t)) != nil { highlightSwordButton() }
			if dashTouches.remove(ObjectIdentifier(t)) != nil { highlightDashButton() }
		}
	}

	override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
		markDrag = nil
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
