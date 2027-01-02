// 画面の並べ方の番人（ScreenLayout）。どの機種でも・島が左右どちらにあっても：
//   ① 盤面・十字キー・4つのボタン・ハート・財布が、島の帯と角の丸みに掛からず、互いに重ならない
//   ② 押す物は 44pt 以上
//   ③ 向きを替えると盤面が島の反対側へ寄り、左右の空きは同じ幅のまま
//   ④ ボタンの当たりは近い方が勝つ・出していないボタンは押せない
//   ⑤ 17 Pro では盤面を縮めない（画面の高さいっぱい）

import XCTest
@testable import BladeOfLumia

final class ScreenLayoutTests: XCTestCase {
	/// 横持ちの大きさと、島（ノッチ）の側の安全領域の幅・画面の角の丸み（およそ）
	private let phones: [(name: String, size: CGSize, inset: CGFloat, corner: CGFloat)] = [
		("SE", CGSize(width: 667, height: 375), 0, 0),
		("13 mini", CGSize(width: 812, height: 375), 50, 44),
		("16e", CGSize(width: 844, height: 390), 47, 47),
		("17 Pro", CGSize(width: 874, height: 402), 62, 62),
		("Air", CGSize(width: 912, height: 420), 68, 62),
		("17 Pro Max", CGSize(width: 956, height: 440), 62, 62),
	]
	/// 始めの3つ＋宝箱の器 21＋かけら 8 個ぶんの2つ＝集めきったときの数
	private let allHearts = 26

	private func each(_ body: (String, ScreenLayout, ScreenLayout.Island, CGFloat, CGFloat) -> Void) {
		for p in phones {
			for island in p.inset > 0 ? [ScreenLayout.Island.left, .right] : [.none] {
				body("\(p.name) 島=\(island)", ScreenLayout(size: p.size, island: island, inset: p.inset, rows: 10, cols: 12), island, p.inset, p.corner)
			}
		}
	}

	private func dpad(_ l: ScreenLayout) -> [CGRect] {
		[(0, 1), (0, -1), (1, 0), (-1, 0)].map { (dx: CGFloat, dy: CGFloat) in
			let b = l.dpadButton
			return CGRect(x: l.dpadCenter.x + dx * b - b / 2, y: l.dpadCenter.y + dy * b - b / 2, width: b, height: b)
		}
	}

	/// ハートの絵（箱の半分）と財布（高さ 24）が占める範囲＝GameScene・HeartsNode と同じ置き方
	private func status(_ l: ScreenLayout, hearts n: Int) -> CGRect {
		let h = l.hearts(n), rows = (n - 1) / h.perRow
		let w = CGFloat(h.perRow - 1) * h.step + h.box / 2
		let top = l.size.height - 34 + h.box / 4
		let bottom = l.size.height - 66 - CGFloat(rows) * h.rowStep - 12
		return CGRect(x: l.left.midX - w / 2, y: bottom, width: w, height: top - bottom)
	}

	/// 四隅の丸みの外（見えない所）に角が出ていないか
	private func insideCorners(_ r: CGRect, _ size: CGSize, _ c: CGFloat) -> Bool {
		[r.minX, r.maxX].allSatisfy { x in [r.minY, r.maxY].allSatisfy { y in
			let dx = max(c - x, x - (size.width - c), 0), dy = max(c - y, y - (size.height - c), 0)
			return hypot(dx, dy) <= c || (dx == 0 || dy == 0)
		} }
	}

	func test_島と角に掛からず重ならない() {
		each { name, l, island, inset, corner in
			var items = dpad(l).enumerated().map { ("十字キー\($0.offset)", $0.element) }
			items += ScreenLayout.Button.allCases.map { ("\($0)", l.buttons[$0]!.rect) }
			items += [("盤面", l.board), ("目的地の矢印", l.markGuide)]
			for n in [3, 15, 16, allHearts] {
				let all = items + [("体力\(n)", status(l, hearts: n))]
				let safe = CGRect(x: island == .left ? inset : 0, y: 0, width: l.size.width - (island == .none ? 0 : inset), height: l.size.height)
				for (i, a) in all.enumerated() {
					XCTAssertTrue(safe.insetBy(dx: -0.01, dy: -0.01).contains(a.1), "\(name) \(a.0) が島か画面の外に掛かる \(a.1)")
					XCTAssertTrue(a.0 == "盤面" || insideCorners(a.1, l.size, corner), "\(name) \(a.0) が角の丸みに掛かる \(a.1)")
					for b in all[(i + 1)...] {
						XCTAssertFalse(a.1.insetBy(dx: 0.01, dy: 0.01).intersects(b.1.insetBy(dx: 0.01, dy: 0.01)), "\(name) \(a.0) と \(b.0) が重なる")
					}
				}
			}
		}
	}

	func test_押す物は44pt以上() {
		each { name, l, _, _, _ in
			XCTAssertGreaterThanOrEqual(l.dpadButton, 44, name)
			for (b, c) in l.buttons { XCTAssertGreaterThanOrEqual(c.radius * 2, 44, "\(name) \(b)") }
		}
	}

	func test_向きを替えると盤面が島の反対側へ寄る() {
		each { name, l, island, inset, _ in
			XCTAssertEqual(l.left.width, l.right.width, accuracy: 1, name)
			let shift = l.board.midX - l.size.width / 2
			let want = (inset - ScreenLayout.edge) / 2 * (island == .left ? 1 : -1)
			XCTAssertEqual(shift, island == .none ? 0 : want, accuracy: 1, name)
		}
	}

	func test_当たりは近い方_出していないボタンは押せない() {
		each { name, l, _, _, _ in
			let all = Set(ScreenLayout.Button.allCases)
			for b in all {
				XCTAssertEqual(l.button(at: l.buttons[b]!.center, among: all), b, name)
				XCTAssertNil(l.button(at: l.buttons[b]!.center, among: all.subtracting([b])), name)
			}
			// 剣の上の縁と走るの下の縁は、広げた当たりが重なる＝見えている方が勝つ
			let s = l.buttons[.sword]!, d = l.buttons[.dash]!
			XCTAssertEqual(l.button(at: CGPoint(x: s.center.x, y: s.rect.maxY), among: all), .sword, name)
			XCTAssertEqual(l.button(at: CGPoint(x: d.center.x, y: d.rect.minY), among: all), .dash, name)
		}
	}

	func test_17Proでは盤面を縮めない() {
		let l = ScreenLayout(size: CGSize(width: 874, height: 402), island: .left, inset: 62, rows: 10, cols: 12)
		XCTAssertEqual(l.cell, 40)
	}
}
