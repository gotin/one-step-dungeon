// 段17：道具の一覧（「替える」で開く）。Web 版 game/quick-swap.js のスマホの形と同じ：
//   ・開いている間は世界が止まる・指を離しても開いたまま
//   ・道具をタップ＝持ち替えて閉じる／枠の外をタップ＝持ち替えずに閉じる／枠の中の道具以外＝何もしない
//   ・キーボードは、X を押したまま矢印で選び、離すと持ち替える。Escape＝やめる
// Web 版とわざと変えた所：専用のボタンなので長押しを待たずに開く・名前を道具ごとに出す（タップの前に分かるように）。
// 並べ方と当たりの計算（ToolPickerLayout）は描画から切り離す（XCTest で確かめられるように）。

import SpriteKit

struct ToolPickerLayout: Equatable {
	enum Hit: Equatable { case slot(Int), inside, outside }

	static let slot = CGSize(width: 84, height: 80)
	static let gap: CGFloat = 8, pad: CGFloat = 16, hintHeight: CGFloat = 26
	static let perRow = 5

	let box: CGRect
	let slots: [CGRect]

	/// center＝盤面の真ん中
	init(count: Int, center: CGPoint) {
		let cols = min(count, Self.perRow), rows = (count + Self.perRow - 1) / Self.perRow
		let w = CGFloat(cols) * (Self.slot.width + Self.gap) - Self.gap
		let h = CGFloat(rows) * (Self.slot.height + Self.gap) - Self.gap
		// 道具が少なくても、下の説明の文が枠に収まる幅にする
		let bw = max(w, 300) + Self.pad * 2, bh = h + Self.hintHeight + Self.pad * 2
		let b = CGRect(x: center.x - bw / 2, y: center.y - bh / 2, width: bw, height: bh)
		box = b
		slots = (0..<count).map { i in
			CGRect(x: center.x - w / 2 + CGFloat(i % Self.perRow) * (Self.slot.width + Self.gap),
				   y: b.maxY - Self.pad - Self.slot.height - CGFloat(i / Self.perRow) * (Self.slot.height + Self.gap),
				   width: Self.slot.width, height: Self.slot.height)
		}
	}

	func hit(_ p: CGPoint) -> Hit {
		if let i = slots.firstIndex(where: { $0.contains(p) }) { return .slot(i) }
		return box.contains(p) ? .inside : .outside
	}
}

final class ToolPickerNode: SKNode {
	let layout: ToolPickerLayout
	private var frames: [SKShapeNode] = []

	/// counts＝絵の右上に出す数（1 つだけの薬は出さない）
	init(_ tools: [ToolRules], counts: [Int?], selected: Int, atlas: SpriteAtlas, size: CGSize, center: CGPoint) {
		layout = ToolPickerLayout(count: tools.count, center: center)
		super.init()
		zPosition = 900
		let veil = SKSpriteNode(color: SKColor(white: 0, alpha: 0.5), size: size)
		veil.position = CGPoint(x: size.width / 2, y: size.height / 2)
		addChild(veil)
		let box = SKShapeNode(rect: layout.box, cornerRadius: 8)
		box.fillColor = .css("#0a1418")
		box.strokeColor = .css("#4a8a4a")
		box.lineWidth = 2
		box.zPosition = 1
		addChild(box)
		for (i, (tool, r)) in zip(tools, layout.slots).enumerated() {
			let f = SKShapeNode(rect: r, cornerRadius: 6)
			f.zPosition = 2
			addChild(f)
			frames.append(f)
			// 絵は 32 ドットの箱の中で半分ほどの大きさ
			let icon = SKSpriteNode(texture: atlas.texture(tool.sprite, palette: tool.pal), size: CGSize(width: 64, height: 64))
			icon.position = CGPoint(x: r.midX, y: r.midY + 10)
			icon.zPosition = 3
			addChild(icon)
			addText(tool.name, size: 12, color: "#d0e8d0", at: CGPoint(x: r.midX, y: r.minY + 12))
			if let n = counts[i] { addText("×\(n)", size: 12, color: "#ffffff", at: CGPoint(x: r.maxX - 16, y: r.maxY - 13)) }
		}
		addText("道具をタップで持ち替え　外をタップでやめる", size: 12, color: "#8ab08a",
				at: CGPoint(x: layout.box.midX, y: layout.box.minY + 18))
		select(selected)
	}

	required init?(coder: NSCoder) { fatalError() }

	private func addText(_ text: String, size: CGFloat, color: String, at p: CGPoint) {
		let l = SKLabelNode(text: text)
		l.fontName = "HiraginoSans-W3"
		l.fontSize = size
		l.fontColor = .css(color)
		l.verticalAlignmentMode = .center
		l.position = p
		l.zPosition = 3
		addChild(l)
	}

	func select(_ i: Int) {
		for (n, f) in frames.enumerated() {
			f.fillColor = SKColor(white: 1, alpha: n == i ? 0.16 : 0.05)
			f.strokeColor = n == i ? .css("#ffd24a") : SKColor(white: 1, alpha: 0.25)
			f.lineWidth = n == i ? 3 : 1
		}
	}
}
