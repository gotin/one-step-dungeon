// 外付けキーボードでの操作（シミュレータでは Mac のキーボードがこれになる）。画面のキーボードは出ない。
// キーは Web 版 game/input.js と同じ：
//   歩く＝矢印・WASD／走る＝Shift を押している間／剣・話す・読む＝スペース・Z／会話の次へ・倒れた後の「もう一度」＝スペース・Z・Enter
//   道具を使う＝B／道具を替える＝X を押したまま矢印で選び、離す（Escape＝やめる）
//   ポーズ画面＝Escape で開く・閉じる（Enter でも閉じる）／←→＝道具を選ぶ／Tab＝持ち物と地図の切り替え／↑↓＝目的地を選ぶ（地図のタブ）
// 文字でなくキーの位置で読む（GCKeyboard）＝日本語入力がオンのままでも効く。
// 短く叩いて1コマのうちに離しても、1歩（半マス）は必ず進む。
// 2つの向きを同時に押したら、後から押した方へ歩く（離すと、まだ押している方へ戻る）。

import GameController

/// 押しているキーの状態。入力の受け取りから切り離す（XCTest で確かめられるように）
struct KeyState {
	enum Press: Equatable { case action, confirm, useTool, switchTool, switchRelease, cancel, nextTab, dir(Dir) }

	static let dirs: [GCKeyCode: Dir] = [
		.upArrow: .up, .downArrow: .down, .leftArrow: .left, .rightArrow: .right,
		.keyW: .up, .keyS: .down, .keyA: .left, .keyD: .right,
	]
	static let presses: [GCKeyCode: Press] = [
		.keyB: .useTool, .keyX: .switchTool, .escape: .cancel, .tab: .nextTab,
		.spacebar: .action, .keyZ: .action, .returnOrEnter: .confirm, .keypadEnter: .confirm,
	]

	static let dashKeys: Set<GCKeyCode> = [.leftShift, .rightShift]
	private var heldDash: Set<GCKeyCode> = []
	/// 走るキーを押しているか
	var dashing: Bool { !heldDash.isEmpty }

	/// 押している向きのキー（押した順）
	private var held: [GCKeyCode] = []
	/// 押されて、まだ1歩も使っていない向き（1コマのうちに離しても残る）
	private var tapped: Dir?

	var current: Dir? { held.last.flatMap { Self.dirs[$0] } ?? tapped }

	/// 歩いた・歩けない場面だった＝叩いた分を使い切る
	mutating func useTap() { tapped = nil }

	/// キーが押された・離された。1回だけ効くキー（剣・決定など）を押したときに、その種類を返す。
	/// 向きも返す（道具の一覧で選ぶときに使う）。離して効くのは X だけ
	mutating func change(_ key: GCKeyCode, pressed: Bool) -> Press? {
		held.removeAll { $0 == key }
		if Self.dashKeys.contains(key) {
			if pressed { heldDash.insert(key) } else { heldDash.remove(key) }
		}
		if pressed, let d = Self.dirs[key] {
			held.append(key)
			tapped = d
			return .dir(d)
		}
		if !pressed { return key == .keyX ? .switchRelease : nil }
		return Self.presses[key]
	}

	mutating func releaseAll() {
		held = []
		heldDash = []
		tapped = nil
	}
}

/// つながっているキーボードの入力を受け取る
final class KeyboardControl {
	private var state = KeyState()
	private var observers: [NSObjectProtocol] = []
	private let onPress: (KeyState.Press) -> Void

	var current: Dir? { state.current }
	var dashing: Bool { state.dashing }
	func useTap() { state.useTap() }

	init(onPress: @escaping (KeyState.Press) -> Void) {
		self.onPress = onPress
		attach()
		let center = NotificationCenter.default
		observers.append(center.addObserver(forName: .GCKeyboardDidConnect, object: nil, queue: .main) { [weak self] _ in self?.attach() })
		// 抜けた・アプリが裏へ回ったときは「離した」が届かない＝押しっぱなしで歩き続けないように全部離す
		for name in [Notification.Name.GCKeyboardDidDisconnect, UIApplication.willResignActiveNotification] {
			observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.state.releaseAll() })
		}
	}

	deinit { observers.forEach(NotificationCenter.default.removeObserver) }

	private func attach() {
		GCKeyboard.coalesced?.keyboardInput?.keyChangedHandler = { [weak self] _, _, key, pressed in
			guard let self, let press = self.state.change(key, pressed: pressed) else { return }
			self.onPress(press)
		}
	}
}
