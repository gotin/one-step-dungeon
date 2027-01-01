// Blade of Lumia の iPhone の移植版（キュー120）。
// 素材（マップ・セルの見た目・絵）は Web 版から書き出した Generated/ の JSON を読む
// ＝先に `node outputs/blade-of-lumia/scripts/export-ios-assets.mjs` を回しておく。

import SwiftUI
import SpriteKit

@main
struct BladeOfLumiaApp: App {
	var body: some Scene {
		WindowGroup {
			GameView()
		}
	}
}

struct GameView: View {
	@State private var scene: GameScene = {
		let s = GameScene(size: CGSize(width: 844, height: 390))
		s.scaleMode = .resizeFill
		return s
	}()

	var body: some View {
		SpriteView(scene: scene)
			.ignoresSafeArea()
			.statusBarHidden(true)
	}
}
