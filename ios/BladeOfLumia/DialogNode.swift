// 段13：会話の枠（Web 版 #dialog-overlay・色は game/css/overlays.css）と、未読の目的地の印。
// 本文は UIKit で組んで1枚の絵にする＝日本語の折り返し・行頭の禁則・文中の絵（{{key}}）を任せられる。

import SpriteKit
import UIKit

final class DialogNode: SKNode {
	private let atlas: SpriteAtlas
	private let icons: [String: TalkFile.Icon]
	private let textNode = SKSpriteNode()
	private let nextLabel = SKLabelNode()
	private let textWidth: CGFloat
	private var textTop: CGFloat = 0
	private static let font = UIFont(name: "HiraginoSans-W3", size: 17) ?? .systemFont(ofSize: 17)

	/// atTop＝枠を画面の上に出す（勇者が下のほうに立っているとき＝話している2人を隠さない）
	init(_ talk: Conversation, atlas: SpriteAtlas, icons: [String: TalkFile.Icon], size: CGSize, atTop: Bool) {
		self.atlas = atlas
		self.icons = icons
		let width = min(560, size.width * 0.7), pad: CGFloat = 20
		textWidth = width - pad * 2
		super.init()
		zPosition = 900

		let veil = SKSpriteNode(color: SKColor(white: 0, alpha: 0.5), size: size)
		veil.position = CGPoint(x: size.width / 2, y: size.height / 2)
		addChild(veil)

		// 枠の高さは一番長いページに合わせる＝送るたびに枠が伸び縮みしない
		let textH = max(52, talk.pages.map { measure(attributed($0)).height }.max() ?? 0)
		let height = 14 + 18 + 8 + textH + 8 + 16 + 12
		// 下はホームバーの分をあける
		let center = CGPoint(x: size.width / 2, y: atTop ? size.height - 16 - height / 2 : 26 + height / 2)
		let box = SKShapeNode(rectOf: CGSize(width: width, height: height), cornerRadius: 8)
		box.fillColor = .css("#0a1418")
		box.strokeColor = .css("#4a8a4a")
		box.lineWidth = 2
		box.position = center
		box.zPosition = 1
		addChild(box)

		let left = -width / 2 + pad, top = height / 2
		let name = SKLabelNode(text: talk.name)
		name.fontName = "HiraginoSans-W6"
		name.fontSize = 14
		name.fontColor = .css("#4cd964")
		name.horizontalAlignmentMode = .left
		name.verticalAlignmentMode = .top
		name.position = CGPoint(x: left, y: top - 14)
		name.zPosition = 1
		box.addChild(name)

		textTop = top - 14 - 18 - 8
		textNode.anchorPoint = CGPoint(x: 0, y: 1)
		textNode.position = CGPoint(x: left, y: textTop)
		textNode.zPosition = 1
		box.addChild(textNode)

		nextLabel.fontName = "HiraginoSans-W3"
		nextLabel.fontSize = 12
		nextLabel.fontColor = .css("#8ab08a")
		nextLabel.horizontalAlignmentMode = .right
		nextLabel.verticalAlignmentMode = .bottom
		nextLabel.position = CGPoint(x: width / 2 - pad, y: -height / 2 + 12)
		nextLabel.zPosition = 1
		nextLabel.run(.repeatForever(.sequence([.fadeAlpha(to: 0.3, duration: 0.5), .fadeAlpha(to: 1, duration: 0.5)])))
		box.addChild(nextLabel)
		show(talk)
	}

	required init?(coder: NSCoder) { fatalError() }

	/// 今のページを出す
	func show(_ talk: Conversation) {
		guard talk.pages.indices.contains(talk.index) else { return }
		let text = attributed(talk.pages[talk.index])
		let size = measure(text)
		let image = UIGraphicsImageRenderer(size: size).image { _ in
			text.draw(with: CGRect(origin: .zero, size: size), options: .usesLineFragmentOrigin, context: nil)
		}
		textNode.texture = SKTexture(image: image)
		textNode.size = size
		nextLabel.text = talk.isLast ? "▼ タップで閉じる" : "▼ タップで次へ"
	}

	private func measure(_ text: NSAttributedString) -> CGSize {
		let h = text.boundingRect(with: CGSize(width: textWidth, height: .greatestFiniteMagnitude),
								  options: .usesLineFragmentOrigin, context: nil).height
		return CGSize(width: textWidth, height: max(1, ceil(h)))
	}

	/// 本文の `{{key}}` を絵に替える。絵の無いキーはそのまま残す（書き間違いが黙って消えない＝Web 版 iconText と同じ）
	private func attributed(_ page: String) -> NSAttributedString {
		let style = NSMutableParagraphStyle()
		style.lineSpacing = 6
		let attrs: [NSAttributedString.Key: Any] = [
			.font: Self.font, .foregroundColor: SKColor.css("#d0e8d0"), .paragraphStyle: style,
		]
		let out = NSMutableAttributedString()
		var rest = Substring(page)
		while let m = rest.firstMatch(of: /\{\{([a-zA-Z]+)\}\}/) {
			out.append(NSAttributedString(string: String(rest[..<m.range.lowerBound]), attributes: attrs))
			if let icon = iconImage(String(m.1)) {
				let a = NSTextAttachment(image: icon)
				a.bounds = CGRect(x: 0, y: (Self.font.capHeight - icon.size.height) / 2, width: icon.size.width, height: icon.size.height)
				out.append(NSAttributedString(attachment: a))
			} else {
				out.append(NSAttributedString(string: String(m.0), attributes: attrs))
			}
			rest = rest[m.range.upperBound...]
		}
		out.append(NSAttributedString(string: String(rest), attributes: attrs))
		out.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: out.length))
		return out
	}

	/// 長い辺が 20pt の絵（ドットをぼかさずに拡大する）
	private func iconImage(_ key: String) -> UIImage? {
		guard let i = icons[key],
			  let cg = atlas.texture(i.sprite, palette: i.palette)?.cgImage()
				.cropping(to: CGRect(x: i.c, y: i.r, width: i.w, height: i.h)) else { return nil }
		let scale = 20 / CGFloat(max(i.w, i.h))
		let size = CGSize(width: CGFloat(i.w) * scale, height: CGFloat(i.h) * scale)
		return UIGraphicsImageRenderer(size: size).image { ctx in
			ctx.cgContext.interpolationQuality = .none
			UIImage(cgImage: cg).draw(in: CGRect(origin: .zero, size: size))
		}
	}
}

extension BoardNode {
	/// まだ聞いていない目的地の印（Web 版 .mark-bubble・.mark-unread-sign）：人は頭の上に吹き出し・看板は金色の光
	func addUnreadMark(_ kind: Talk.Kind, r: Int, c: Int, atlas: SpriteAtlas) -> SKNode? {
		let row = CGFloat(r), col = CGFloat(c)
		if kind == .npc {
			guard let tex = atlas.texture("markBubble", palette: "markBubble") else { return nil }
			let n = SKSpriteNode(texture: tex, size: CGSize(width: cell * 12 / 32, height: cell * 14 / 32))
			n.position = point(r: row - 0.36 + 7 / 32, c: col + 0.52 + 6 / 32)
			n.zPosition = 90
			let hop = SKAction.moveBy(x: 0, y: cell / 32, duration: 0)
			n.run(.repeatForever(.sequence([.wait(forDuration: 0.45), hop, .wait(forDuration: 0.45), hop.reversed()])))
			addChild(n)
			return n
		}
		// 看板の絵の影を金一色で作り、四方へ 2pt ずらして後ろに敷く＝縁が光る。0.6 秒ごとに点いて消える
		guard let obj = objNode(r: r, c: c), let tex = obj.texture else { return nil }
		let glow = SKNode()
		glow.zPosition = obj.zPosition - 0.5
		for (dx, dy) in [(2, 0), (-2, 0), (0, 2), (0, -2)] as [(CGFloat, CGFloat)] {
			let n = SKSpriteNode(texture: tex, size: obj.size)
			n.position = CGPoint(x: obj.position.x + dx, y: obj.position.y + dy)
			n.shader = SKShader(source: "void main() { gl_FragColor = vec4(1.0, 0.78, 0.19, 1.0) * texture2D(u_texture, v_tex_coord).a; }")
			glow.addChild(n)
		}
		glow.run(.repeatForever(.sequence([.wait(forDuration: 0.6), .hide(), .wait(forDuration: 0.6), .unhide()])))
		addChild(glow)
		return glow
	}
}
