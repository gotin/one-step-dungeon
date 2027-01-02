// キーボード操作の番人（KeyState）。キーは Web 版 game/input.js と同じ。
//   ① 矢印と WASD が同じ向き・離すと止まる
//   ② 2つ押したら後の方・離すと残っている方へ戻る・全部離せる
//   ④ 1コマのうちに離しても1歩ぶんは残る・使うと止まる
//   ③ 剣と決定は押したときに1回だけ（離したときは出ない）・歩くキーを押したままでも効く

import XCTest
import GameController
@testable import BladeOfLumia

final class KeyboardTests: XCTestCase {
	func test_矢印とWASDで歩き_離すと止まる() {
		let pairs: [(GCKeyCode, GCKeyCode, Dir)] = [(.upArrow, .keyW, .up), (.downArrow, .keyS, .down), (.leftArrow, .keyA, .left), (.rightArrow, .keyD, .right)]
		for (arrow, letter, dir) in pairs {
			for key in [arrow, letter] {
				var k = KeyState()
				XCTAssertEqual(k.change(key, pressed: true), .dir(dir))
				XCTAssertEqual(k.current, dir)
				k.useTap()
				XCTAssertEqual(k.current, dir, "押しているあいだは歩き続ける")
				_ = k.change(key, pressed: false)
				XCTAssertNil(k.current)
			}
		}
	}

	func test_2つ押したら後の方_離すと残りへ戻る() {
		var k = KeyState()
		_ = k.change(.rightArrow, pressed: true)
		_ = k.change(.upArrow, pressed: true)
		XCTAssertEqual(k.current, .up)
		k.useTap()
		_ = k.change(.upArrow, pressed: false)
		XCTAssertEqual(k.current, .right)
		k.releaseAll()
		XCTAssertNil(k.current)
	}

	func test_短く叩いても1歩ぶん残る() {
		var k = KeyState()
		_ = k.change(.leftArrow, pressed: true)
		_ = k.change(.leftArrow, pressed: false)
		XCTAssertEqual(k.current, .left)
		k.useTap()
		XCTAssertNil(k.current)
	}

	func test_剣と決定は押したときに1回だけ() {
		var k = KeyState()
		_ = k.change(.leftArrow, pressed: true)
		for key in [GCKeyCode.spacebar, .keyZ] {
			XCTAssertEqual(k.change(key, pressed: true), .action)
			XCTAssertNil(k.change(key, pressed: false))
		}
		XCTAssertEqual(k.change(.returnOrEnter, pressed: true), .confirm)
		XCTAssertEqual(k.change(.keyB, pressed: true), .useTool)
		XCTAssertEqual(k.change(.keyX, pressed: true), .switchTool)
		XCTAssertEqual(k.change(.keyX, pressed: false), .switchRelease)
		XCTAssertEqual(k.change(.escape, pressed: true), .cancel)
		XCTAssertEqual(k.change(.tab, pressed: true), .nextTab)
		XCTAssertNil(k.change(.keyQ, pressed: true))
		XCTAssertEqual(k.current, .left)
	}

	func test_シフトを押している間だけ走る() {
		var k = KeyState()
		XCTAssertFalse(k.dashing)
		XCTAssertNil(k.change(.leftShift, pressed: true))
		_ = k.change(.rightShift, pressed: true)
		_ = k.change(.leftShift, pressed: false)
		XCTAssertTrue(k.dashing, "片方がまだ押されている")
		XCTAssertNil(k.current, "走るキーだけでは歩かない")
		_ = k.change(.rightShift, pressed: false)
		XCTAssertFalse(k.dashing)
		_ = k.change(.leftShift, pressed: true)
		k.releaseAll()
		XCTAssertFalse(k.dashing)
		XCTAssertEqual(Pace.step(dashing: true) * 2, Pace.step(dashing: false), "走ると2倍の速さ")
	}
}
