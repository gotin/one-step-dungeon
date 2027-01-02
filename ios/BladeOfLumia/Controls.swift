// 段4：タッチの操作（移動）。実機で2案を触って選ぶ（PLAN キュー120 段4）。
//   A 十字キー   … 左の空きに 4 つのボタン（1 つ 64pt・Apple の勧める 44pt より大きく）。
//                  押したまま指を滑らせると向きが変わる（Web 版の十字キーと同じ）。
//   B 仮想スティック … 画面の左半分のどこに指を置いてもよい。置いた所が中心になり、
//                  そこから 14pt 以上動かした向き（縦横の大きい方）へ歩く。
// どちらも「今押している向き」だけを返す＝歩く速さ（120ms ごとに半マス）はシーンが持つ。

import SpriteKit

enum ControlStyle: String {
	case dpad, stick

	var label: String { self == .dpad ? "十字キー" : "スティック" }
	var other: ControlStyle { self == .dpad ? .stick : .dpad }
}

protocol MoveControl: SKNode {
	/// 今押している向き（離していれば nil）
	var current: Dir? { get }
	/// このタッチを受け持つか（受け持ったら以後の moved/ended もこの操作へ送る）
	func begin(_ touch: UITouch, at p: CGPoint) -> Bool
	func move(_ touch: UITouch, to p: CGPoint)
	func end(_ touch: UITouch)
}

/// A 十字キー
final class DPadControl: SKNode, MoveControl {
	private(set) var current: Dir?
	private var touch: UITouch?
	private let button: CGFloat
	private var buttons: [Dir: SKShapeNode] = [:]

	init(button: CGFloat = 64) {
		self.button = button
		super.init()
		for d in Dir.allCases {
			let n = SKShapeNode(rectOf: CGSize(width: button - 4, height: button - 4), cornerRadius: 12)
			n.fillColor = SKColor(white: 1, alpha: 0.12)
			n.strokeColor = SKColor(white: 1, alpha: 0.35)
			n.lineWidth = 2
			n.position = CGPoint(x: CGFloat(d.delta.dx) * button, y: CGFloat(-d.delta.dy) * button)
			// 矢印は図形で描く（文字の ◀▶ は絵文字の青い箱になり ▲▼ と揃わない）
			let s = button * 0.16
			let path = CGMutablePath()
			path.move(to: CGPoint(x: 0, y: s))
			path.addLine(to: CGPoint(x: -s, y: -s * 0.7))
			path.addLine(to: CGPoint(x: s, y: -s * 0.7))
			path.closeSubpath()
			let arrow = SKShapeNode(path: path)
			arrow.fillColor = SKColor(white: 1, alpha: 0.7)
			arrow.strokeColor = .clear
			arrow.zRotation = [Dir.up: 0, .left: .pi / 2, .down: .pi, .right: -.pi / 2][d]!
			n.addChild(arrow)
			addChild(n)
			buttons[d] = n
		}
	}

	required init?(coder: NSCoder) { fatalError() }

	/// 中心からの位置で向きを決める（斜めは縦横の大きい方）。中心の1マス分は「押していない」
	private func dir(at p: CGPoint) -> Dir? {
		let local = convert(p, from: parent!)
		let reach = button * 1.6
		guard abs(local.x) <= reach, abs(local.y) <= reach else { return nil }
		if abs(local.x) < button / 2, abs(local.y) < button / 2 { return nil }
		if abs(local.x) > abs(local.y) { return local.x > 0 ? .right : .left }
		return local.y > 0 ? .up : .down
	}

	private func highlight() {
		for (d, n) in buttons { n.fillColor = SKColor(white: 1, alpha: d == current ? 0.4 : 0.12) }
	}

	func begin(_ touch: UITouch, at p: CGPoint) -> Bool {
		guard self.touch == nil, let d = dir(at: p) else { return false }
		self.touch = touch
		current = d
		highlight()
		return true
	}

	func move(_ touch: UITouch, to p: CGPoint) {
		guard touch === self.touch else { return }
		// 指が十字キーの外へ出ても、最後の向きのまま歩き続ける（離すまで）
		if let d = dir(at: p) { current = d }
		highlight()
	}

	func end(_ touch: UITouch) {
		guard touch === self.touch else { return }
		self.touch = nil
		current = nil
		highlight()
	}
}

/// B 仮想スティック
final class StickControl: SKNode, MoveControl {
	private(set) var current: Dir?
	private var touch: UITouch?
	private var origin: CGPoint = .zero
	/// 受け持つ範囲（シーン座標）＝画面の左半分
	var area: CGRect = .zero
	private let deadZone: CGFloat = 14
	private let ring = SKShapeNode(circleOfRadius: 56)
	private let knob = SKShapeNode(circleOfRadius: 26)
	private let hint = SKLabelNode(text: "左半分を\n指でなぞる")

	override init() {
		super.init()
		ring.strokeColor = SKColor(white: 1, alpha: 0.35)
		ring.lineWidth = 2
		ring.fillColor = SKColor(white: 1, alpha: 0.06)
		knob.fillColor = SKColor(white: 1, alpha: 0.35)
		knob.strokeColor = .clear
		ring.isHidden = true
		knob.isHidden = true
		hint.numberOfLines = 2
		hint.fontSize = 14
		hint.fontColor = SKColor(white: 1, alpha: 0.45)
		hint.verticalAlignmentMode = .center
		addChild(hint)
		addChild(ring)
		addChild(knob)
	}

	required init?(coder: NSCoder) { fatalError() }

	func begin(_ touch: UITouch, at p: CGPoint) -> Bool {
		guard self.touch == nil, area.contains(p) else { return false }
		self.touch = touch
		origin = convert(p, from: parent!)
		ring.position = origin
		knob.position = origin
		ring.isHidden = false
		knob.isHidden = false
		hint.isHidden = true
		current = nil
		return true
	}

	func move(_ touch: UITouch, to p: CGPoint) {
		guard touch === self.touch else { return }
		let local = convert(p, from: parent!)
		let dx = local.x - origin.x, dy = local.y - origin.y
		let len = hypot(dx, dy)
		let maxLen: CGFloat = 56
		knob.position = len > maxLen ? CGPoint(x: origin.x + dx / len * maxLen, y: origin.y + dy / len * maxLen) : local
		guard len >= deadZone else { current = nil; return }
		current = abs(dx) > abs(dy) ? (dx > 0 ? .right : .left) : (dy > 0 ? .up : .down)
	}

	func end(_ touch: UITouch) {
		guard touch === self.touch else { return }
		self.touch = nil
		current = nil
		ring.isHidden = true
		knob.isHidden = true
		hint.isHidden = false
	}
}
