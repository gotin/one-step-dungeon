// 段18：ポーズ画面（持ち物と地図）。右上の「Ⅱ」か Escape で開く。開いている間は世界が止まる。
// Web 版のスマホの形（「持ち物｜地図」のタブ）を横持ちに合わせて並べ直した：
//   ・高さが足りないので、タブと「戻る」は左の端に縦に並べ、中身に高さをぜんぶ使う
//   ・持ち物＝道具（タップで持ち替えて閉じる＝Web 版と同じ）・体力・ルピー・装備・疾風の靴・操作の案の切り替え
//   ・地図＝その層の地図を拾うまでは押せない。見取り図の右に目的地の一覧（段18-2・タップか ↑↓ で選ぶ・長ければなぞって送る）
// 並べ方と当たりの計算（PauseLayout）は描画から切り離す（XCTest で確かめられるように）。

import SpriteKit

enum PauseTab: String { case items, map }

struct PauseLayout: Equatable {
	enum Hit: Equatable { case tab(PauseTab), close, tool(Int), controlStyle, nothing }
	/// 目的地の一覧の1行の高さ（指で押せる大きさ）
	static let markRow: CGFloat = 44

	static let slot = CGSize(width: 76, height: 72)
	static let gap: CGFloat = 6, pad: CGFloat = 12, side: CGFloat = 96, buttonHeight: CGFloat = 48

	let box: CGRect
	let tabs: [PauseTab: CGRect]
	let close: CGRect
	/// 左の列を除いた、中身を置く範囲
	let content: CGRect
	/// 持ち物の左半分（道具）と右半分（装備など）
	let tools: CGRect
	let gear: CGRect
	let slots: [CGRect]
	let controlStyle: CGRect

	/// inset＝島の側の安全領域の幅（向きを替えても同じ並びになるよう、左右とも同じだけあける）
	init(size: CGSize, inset: CGFloat, toolCount: Int) {
		let m = max(inset, 16)
		let b = CGRect(x: m, y: 10, width: size.width - m * 2, height: size.height - 20)
		box = b
		let x = b.minX + Self.pad, top = b.maxY - Self.pad
		tabs = [
			.items: CGRect(x: x, y: top - Self.buttonHeight, width: Self.side, height: Self.buttonHeight),
			.map: CGRect(x: x, y: top - Self.buttonHeight * 2 - 8, width: Self.side, height: Self.buttonHeight),
		]
		// 下の端はホームへ戻るスワイプと重なりやすい＝少し上げる
		close = CGRect(x: x, y: b.minY + Self.pad + 8, width: Self.side, height: Self.buttonHeight)
		let left = x + Self.side + 16
		let c = CGRect(x: left, y: b.minY + Self.pad, width: b.maxX - Self.pad - left, height: b.height - Self.pad * 2)
		content = c
		let w = floor(c.width * 0.54)
		tools = CGRect(x: c.minX, y: c.minY, width: w, height: c.height)
		gear = CGRect(x: c.minX + w + 12, y: c.minY, width: c.width - w - 12, height: c.height)
		let perRow = max(1, Int((w + Self.gap) / (Self.slot.width + Self.gap)))
		slots = (0..<toolCount).map { i in
			CGRect(x: c.minX + CGFloat(i % perRow) * (Self.slot.width + Self.gap),
				   y: c.maxY - 26 - Self.slot.height - CGFloat(i / perRow) * (Self.slot.height + Self.gap),
				   width: Self.slot.width, height: Self.slot.height)
		}
		controlStyle = CGRect(x: gear.minX, y: close.minY, width: gear.width, height: 44)
	}

	func hit(_ p: CGPoint, tab: PauseTab) -> Hit {
		if let t = tabs.first(where: { $0.value.contains(p) }) { return .tab(t.key) }
		if close.contains(p) { return .close }
		guard tab == .items else { return .nothing }
		if let i = slots.firstIndex(where: { $0.contains(p) }) { return .tool(i) }
		return controlStyle.contains(p) ? .controlStyle : .nothing
	}

	/// 目的地の一覧を置く枠（地図の右の、題と説明の下）。chartRight＝地図の右の端
	func markList(chartRight: CGFloat) -> CGRect {
		let x = chartRight + 16
		return CGRect(x: x, y: content.minY, width: content.maxX - x, height: content.height - 54)
	}

	var markRows: Int { Int((content.height - 54) / Self.markRow) }

	/// 地図の1点の大きさ。高さと、右に説明を置く幅に収まるいちばん大きい所（画面の画素にそろえる＝点の幅がばらつかない）
	func chartScale(_ width: Int, _ height: Int, screenScale: CGFloat) -> CGFloat {
		let fit = min((content.width - 150) / CGFloat(width), (content.height - 4) / CGFloat(height), 3)
		return max(1, floor(fit * screenScale)) / screenScale
	}
}

/// 画面に出す中身
struct PauseModel {
	var tools: [(rules: ToolRules, count: Int)] = []
	var activeTool: Int?
	var hearts: [HeroHealth.Heart] = []
	var pieces = 0
	var piecesPerHeart = 4
	var rupees = 0
	var keys = 0
	var sword: CombatRules.SwordTier?
	var armor: CombatRules.ArmorTier?
	var shield: CombatRules.ShieldTier?
	/// 持っていない行に薄く出す絵（いちばん下の段階）
	var lowest: (sword: CombatRules.SwordTier, armor: CombatRules.ArmorTier, shield: CombatRules.ShieldTier)?
	var hasBoots = false
	var controlStyle = ""
	/// 今の層の地図（持っていなければ nil＝タブを押せない）
	var chart: ChartImage?
	/// 目的地の一覧（見取り図だけ）。先頭は「（選択なし）」＝id が空
	var marks: [Row] = []
	var selectedMark = ""
	/// 一覧の先頭に出す行
	var markTop = 0
	/// 選んでいる目的地の画面を囲む枠（地図の点の座標）
	var markFrame: ChartImage.Frame?

	struct Row {
		let id: String, label: String
		var color: String?
		var guide: MarkGuide?
	}
}

final class PauseNode: SKNode {
	let layout: PauseLayout
	let tab: PauseTab
	private unowned let atlas: SpriteAtlas
	/// 目的地の一覧の枠と、いま出ている行（指の当たりを見る）
	private(set) var markArea: CGRect?
	private(set) var markHits: [(id: String, rect: CGRect)] = []

	init(_ m: PauseModel, tab: PauseTab, layout: PauseLayout, atlas: SpriteAtlas, size: CGSize, screenScale: CGFloat) {
		self.layout = layout
		self.atlas = atlas
		self.tab = m.chart == nil ? .items : tab
		super.init()
		zPosition = 900
		let veil = SKSpriteNode(color: SKColor(white: 0, alpha: 0.6), size: size)
		veil.position = CGPoint(x: size.width / 2, y: size.height / 2)
		addChild(veil)
		addBox(layout.box, fill: .css("#0a1418"), stroke: .css("#4a8a4a"), width: 2, z: 1)
		addButton(layout.tabs[.items]!, "持ち物", on: self.tab == .items)
		addButton(layout.tabs[.map]!, "地図", on: self.tab == .map, enabled: m.chart != nil)
		addButton(layout.close, "✕ 戻る", on: false)
		if self.tab == .map, let chart = m.chart { showChart(chart, m, screenScale) } else { showItems(m) }
	}

	required init?(coder: NSCoder) { fatalError() }

	// MARK: 持ち物

	private func showItems(_ m: PauseModel) {
		let t = layout.tools
		addText("道具", 13, "#8ab08a", CGPoint(x: t.minX, y: t.maxY - 9))
		if m.tools.isEmpty { addText("道具なし", 13, "#4a6a8a", CGPoint(x: t.minX, y: t.maxY - 44)) }
		for (i, (tool, r)) in zip(m.tools, layout.slots).enumerated() {
			let on = i == m.activeTool
			addBox(r, fill: SKColor(white: 1, alpha: on ? 0.16 : 0.05), stroke: on ? .css("#ffd24a") : SKColor(white: 1, alpha: 0.25), width: on ? 3 : 1, z: 2, corner: 6)
			addIcon(tool.rules.sprite, tool.rules.pal, 56, CGPoint(x: r.midX, y: r.midY + 9))
			addText(tool.rules.name, 11, "#d0e8d0", CGPoint(x: r.midX, y: r.minY + 11), align: .center)
			if tool.count > 1 || tool.rules.placed == true { addText("×\(tool.count)", 11, "#ffffff", CGPoint(x: r.maxX - 5, y: r.maxY - 11), align: .right) }
		}

		let g = layout.gear
		var y = g.maxY - 10
		// 絵は 32 ドットの箱の中で半分ほどの大きさ＝箱どうしは重ねて並べる
		let perRow = 13, step = min(18, g.width / CGFloat(perRow))
		for (i, h) in m.hearts.enumerated() {
			addIcon(h.rawValue, h.rawValue, step * 1.6, CGPoint(x: g.minX + step * (CGFloat(i % perRow) + 0.5), y: y - CGFloat(i / perRow) * step))
		}
		y -= CGFloat(max(0, m.hearts.count - 1) / perRow) * step + 26
		func row(_ sprite: String, _ pal: String, _ text: String, have: Bool = true) {
			addIcon(sprite, pal, 32, CGPoint(x: g.minX + 11, y: y), alpha: have ? 1 : 0.3)
			addText(text, 13, have ? "#ffffff" : "#6a7a8a", CGPoint(x: g.minX + 28, y: y))
			y -= 27
		}
		if m.pieces > 0 { row("heartQ\(min(3, m.pieces))", "heartHalf", "ハートのかけら \(m.pieces)/\(m.piecesPerHeart)") }
		if m.keys > 0 {
			addIcon("key", "key", 32, CGPoint(x: g.midX + 11, y: y))
			addText("鍵 ×\(m.keys)", 13, "#ffffff", CGPoint(x: g.midX + 28, y: y))
		}
		row("rupee", "rupee", "\(m.rupees)")
		row((m.sword ?? m.lowest?.sword)?.sprite ?? "", (m.sword ?? m.lowest?.sword)?.pal ?? "", m.sword.map { "\($0.name)（ATK\($0.atk)）" } ?? "剣なし", have: m.sword != nil)
		row((m.armor ?? m.lowest?.armor)?.sprite ?? "", (m.armor ?? m.lowest?.armor)?.pal ?? "", m.armor.map { "\($0.name)（DEF\($0.def)）" } ?? "防具なし", have: m.armor != nil)
		row("shield", (m.shield ?? m.lowest?.shield)?.pal ?? "", m.shield?.name ?? "盾なし", have: m.shield != nil)
		if m.hasBoots { row("swiftBoots", "swiftBoots", "疾風の靴（「走る」で走る）") }
		addButton(layout.controlStyle, "操作：\(m.controlStyle) ⇄", on: false)
	}

	// MARK: 地図

	private func showChart(_ chart: ChartImage, _ m: PauseModel, _ screenScale: CGFloat) {
		let c = layout.content, p = chart.pixels
		let scale = layout.chartScale(p.width, p.height, screenScale: screenScale)
		let w = CGFloat(p.width) * scale, h = CGFloat(p.height) * scale
		let r = CGRect(x: c.minX + 2, y: floor(c.midY - h / 2), width: w, height: h)
		let n = SKSpriteNode(texture: SKTexture.pixels(p.bytes, width: p.width, height: p.height), size: r.size)
		n.anchorPoint = .zero
		n.position = r.origin
		n.zPosition = 2
		addChild(n)
		addBox(r.insetBy(dx: -1, dy: -1), fill: .clear, stroke: .css("#3a5a6a"), width: 1, z: 3, corner: 0)
		let x = r.maxX + 16
		addText(chart.title, 15, "#d0e8d0", CGPoint(x: x, y: c.maxY - 14))
		if let f = chart.here {
			let frame = CGRect(x: r.minX + CGFloat(f.x) * scale, y: r.maxY - CGFloat(f.y + f.h) * scale, width: CGFloat(f.w) * scale, height: CGFloat(f.h) * scale)
			let box = addBox(frame, fill: .clear, stroke: .white, width: 2, z: 4, corner: 0)
			// Web 版 pause-map-here-blink（0.9 秒・半分ずつ）
			box.run(.repeatForever(.sequence([.wait(forDuration: 0.45), .fadeAlpha(to: 0, duration: 0), .wait(forDuration: 0.45), .fadeAlpha(to: 1, duration: 0)])))
			addText("白い枠＝今いる所", 12, "#8ab08a", CGPoint(x: x, y: c.maxY - 40))
		} else {
			addText("水色＝今いる部屋", 12, "#8ab08a", CGPoint(x: x, y: c.maxY - 40))
		}
		if chart.showsBoss {
			addIcon("compass", "compass", 32, CGPoint(x: x + 8, y: c.maxY - 66))
			addText("！＝ボスの部屋", 12, "#e0a0a0", CGPoint(x: x + 24, y: c.maxY - 66))
		}
		guard chart.here != nil else { return }
		if let f = m.markFrame {
			let frame = CGRect(x: r.minX + CGFloat(f.x) * scale, y: r.maxY - CGFloat(f.y + f.h) * scale, width: CGFloat(f.w) * scale, height: CGFloat(f.h) * scale)
			let box = addBox(frame, fill: .clear, stroke: .css("#ffe060"), width: 2, z: 5, corner: 0)
			box.run(.repeatForever(.sequence([.wait(forDuration: 0.3), .fadeAlpha(to: 0, duration: 0), .wait(forDuration: 0.3), .fadeAlpha(to: 1, duration: 0)])))
		}
		showMarks(m, in: layout.markList(chartRight: r.maxX))
	}

	// MARK: 目的地の一覧

	private func showMarks(_ m: PauseModel, in area: CGRect) {
		guard !m.marks.isEmpty else {
			for (i, line) in ["目的地はまだ無い。", "人や看板の話を聞くと", "ここに記される。"].enumerated() {
				addText(line, 12, "#4a6a8a", CGPoint(x: area.minX, y: area.maxY - 12 - CGFloat(i) * 18))
			}
			return
		}
		markArea = area
		let h = PauseLayout.markRow
		for (i, row) in m.marks.dropFirst(m.markTop).prefix(layout.markRows).enumerated() {
			let r = CGRect(x: area.minX, y: area.maxY - CGFloat(i + 1) * h, width: area.width, height: h)
			markHits.append((row.id, r))
			let on = row.id == m.selectedMark
			addBox(r.insetBy(dx: 0, dy: 2), fill: SKColor(white: 1, alpha: on ? 0.18 : 0.05), stroke: on ? .css("#ffd24a") : SKColor(white: 1, alpha: 0.15), width: on ? 2 : 1, z: 2, corner: 6)
			if let color = row.color {
				addBox(CGRect(x: r.minX + 8, y: r.midY - 4, width: 8, height: 8), fill: .css(color), stroke: .css("#0a1418"), width: 1, z: 3, corner: 0)
			}
			addText(row.label, 13, "#d0e8d0", CGPoint(x: r.minX + 22, y: r.midY))
			if let g = row.guide {
				let a = MarkArrow.label(g)
				a.position = CGPoint(x: r.maxX - 16, y: r.midY)
				a.zPosition = 4
				addChild(a)
			}
		}
		// 上や下にまだあるときの目じるし（指でなぞると送れる）
		if m.markTop > 0 { addText("▲", 10, "#8ab08a", CGPoint(x: area.midX, y: area.maxY + 7), align: .center) }
		if m.markTop + layout.markRows < m.marks.count {
			addText("▼", 10, "#8ab08a", CGPoint(x: area.midX, y: area.maxY - CGFloat(layout.markRows) * h - 7), align: .center)
		}
	}

	// MARK: 部品

	@discardableResult
	private func addBox(_ r: CGRect, fill: SKColor, stroke: SKColor, width: CGFloat, z: CGFloat, corner: CGFloat = 8) -> SKShapeNode {
		let n = corner > 0 ? SKShapeNode(rect: r, cornerRadius: corner) : SKShapeNode(rect: r)
		n.fillColor = fill
		n.strokeColor = stroke
		n.lineWidth = width
		n.zPosition = z
		addChild(n)
		return n
	}

	private func addButton(_ r: CGRect, _ text: String, on: Bool, enabled: Bool = true) {
		let n = addBox(r, fill: SKColor(white: 1, alpha: on ? 0.18 : 0.06), stroke: on ? .css("#ffd24a") : SKColor(white: 1, alpha: 0.3), width: on ? 2 : 1, z: 2)
		n.alpha = enabled ? 1 : 0.35
		addText(text, 15, enabled ? "#ffffff" : "#5a6a72", CGPoint(x: r.midX, y: r.midY), align: .center)
	}

	private func addIcon(_ sprite: String, _ pal: String, _ side: CGFloat, _ p: CGPoint, alpha: CGFloat = 1) {
		let n = SKSpriteNode(texture: atlas.texture(sprite, palette: pal), size: CGSize(width: side, height: side))
		n.position = p
		n.zPosition = 3
		n.alpha = alpha
		addChild(n)
	}

	private func addText(_ text: String, _ size: CGFloat, _ color: String, _ p: CGPoint, align: SKLabelHorizontalAlignmentMode = .left) {
		let l = SKLabelNode(text: text)
		l.fontName = "HiraginoSans-W6"
		l.fontSize = size
		l.fontColor = .css(color)
		l.horizontalAlignmentMode = align
		l.verticalAlignmentMode = .center
		l.position = p
		l.zPosition = 4
		addChild(l)
	}
}
