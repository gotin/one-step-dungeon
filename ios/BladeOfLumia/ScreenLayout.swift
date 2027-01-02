// 段16-3：画面の並べ方の計算だけ（描画なし＝XCTest で全機種・両方の向きを確かめられる）。
//   ・横持ちでは、島（ダイナミックアイランドやノッチ）が左右のどちらかに来る。iOS の安全領域は
//     島の無い側にも同じ幅を返すので、どちら側かは画面の向きから決める
//   ・盤面は真ん中に固定せず、島を除いた左右の空きが同じ幅になる所へ寄せる
//   ・空きが狭い機種（島の無い小さい iPhone）では、ボタンが押せる大きさになるまで盤面を縮める
//   ・右の空きは2列：外側＝剣とその上に走る、内側＝道具を使うとその上に道具を替える
//     （持っていない物のボタンは画面に出さない）
//   ・右の空きの上の真ん中＝ポーズ（端に寄せると画面の角の丸みに掛かる）
//   ・ポーズと走る・替えるのあいだ＝目的地の矢印（段18-2・押す物ではない）
// 座標は SpriteKit のシーンと同じ（左下が原点・1＝1pt）。

import CoreGraphics

struct ScreenLayout: Equatable {
	enum Island { case none, left, right }
	enum Button: CaseIterable { case sword, dash, useTool, switchTool, pause }
	struct Circle: Equatable {
		let center: CGPoint
		let radius: CGFloat
		var rect: CGRect { CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2) }
	}
	struct Hearts: Equatable {
		let perRow: Int
		/// となりのハートとの間隔・段の間隔・絵の箱の大きさ（絵は箱の半分ほど）
		let step: CGFloat, rowStep: CGFloat, box: CGFloat
	}

	/// 画面の端（島の無い側）からあける幅
	static let edge: CGFloat = 16
	/// 左右の空きの最低の幅＝十字キーの1ボタンが 44pt（Apple の勧める最小）を切らない
	static let minSide: CGFloat = 136
	static let gap: CGFloat = 4

	let size: CGSize
	let cell: CGFloat
	let board: CGRect
	/// 操作と体力を置く範囲（島・画面の端・盤面を除いた所）
	let left: CGRect
	let right: CGRect
	let dpadButton: CGFloat
	let dpadCenter: CGPoint
	let buttons: [Button: Circle]
	let markGuide: CGRect

	init(size: CGSize, island: Island, inset: CGFloat, rows: Int, cols: Int) {
		self.size = size
		let l = island == .left ? max(inset, Self.edge) : Self.edge
		let r = island == .right ? max(inset, Self.edge) : Self.edge
		// セルの大きさは整数の点にそろえる（端数で拡大するとセルの境目に下地がにじむ）
		let free = size.width - l - r - (Self.minSide + Self.gap) * 2
		cell = max(1, floor(min(size.height / CGFloat(rows), free / CGFloat(cols))))
		let bw = cell * CGFloat(cols), bh = cell * CGFloat(rows)
		let side = (size.width - l - r - bw) / 2
		board = CGRect(x: floor(l + side), y: floor((size.height - bh) / 2), width: bw, height: bh)
		left = CGRect(x: l, y: 0, width: board.minX - Self.gap - l, height: size.height)
		right = CGRect(x: board.maxX + Self.gap, y: 0, width: size.width - r - board.maxX - Self.gap, height: size.height)

		dpadButton = min(64, floor(left.width / 3))
		dpadCenter = CGPoint(x: left.midX, y: size.height * 0.38)

		let big = min(40, right.width * 0.24), small = min(30, right.width * 0.18)
		let outer = right.maxX - big, inner = right.minX + small
		let low = size.height * 0.32, high = low + big + small + 14
		buttons = [
			.sword: Circle(center: CGPoint(x: outer, y: low), radius: big),
			.dash: Circle(center: CGPoint(x: outer, y: high), radius: small),
			.useTool: Circle(center: CGPoint(x: inner, y: low), radius: small),
			.switchTool: Circle(center: CGPoint(x: inner, y: high), radius: small),
			.pause: Circle(center: CGPoint(x: right.midX, y: size.height - 34), radius: 22),
		]
		let w = min(140, right.width), h: CGFloat = 56
		markGuide = CGRect(x: right.midX - w / 2, y: floor((high + small + size.height - 56 - h) / 2), width: w, height: h)
	}

	/// 指の下のボタン。当たりは見た目より広く取り（親指は的の縁を押しがち）、重なる所は近い方にする
	func button(at p: CGPoint, among shown: Set<Button>) -> Button? {
		shown.compactMap { b -> (Button, CGFloat)? in
			guard let c = buttons[b] else { return nil }
			let d = hypot(p.x - c.center.x, p.y - c.center.y) / c.radius
			return d <= 1.35 ? (b, d) : nil
		}.min { $0.1 < $1.1 }?.0
	}

	/// ハートの並べ方。15 個までは5つずつ、それより増えたら小さくして8つずつ（十字キーに届かないように）
	func hearts(_ count: Int) -> Hearts {
		let perRow = count <= 15 ? 5 : 8
		let step = min(30, left.width / (CGFloat(perRow) - 0.2))
		return Hearts(perRow: perRow, step: step, rowStep: step * 26 / 30, box: step * 1.6)
	}
}
