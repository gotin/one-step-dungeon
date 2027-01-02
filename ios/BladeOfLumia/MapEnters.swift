// 段14：入口（タイル '>'＝洞窟・ダンジョン・家）から別の層へ出入りする決まり。描画から切り離す（XCTest で確かめられるように）。
// Web 版 game/game.js checkStageTransition の「MAP_ENTER」の部分と同じ規則：
//   ・歩いた後に居るセルが入口なら、対になる入口のセルへ移る（着いた先も入口の上＝向きは持ち越す）
//   ・着いてから cooldownMs（1.5 秒）は、どの入口にも入らない（着いた入口の上で動いて、すぐ戻されないため）
//   ・出現の条件（showConditions）が付いた入口は、条件がそろうまで見えず、入れない
// 行き先は書き出しが Web 版の shared/exits.js で解決した答え（enters.json）を読む＝id の対応づけを Swift に二重に持たない。
//     （全滅で現れるのは段16・Chests.swift。現れた物は appeared で受け取る）
// スイッチで現れるのは段21。まだ移していない物：残りの条件で出現させる仕組み（石・笛・燃やす・灯す）、暗黒の塔の入口の「翼の羽衣が要る」
// （空島にあり、羽衣が無い今は歩いて着けない）。

import Foundation

struct EntersFile: Decodable {
	struct Dest: Decodable, Equatable {
		let layer: String
		let stage: String
		let row: Int
		let col: Int
	}
	let cooldownMs: Int
	/// 画面 "層/列,行" → 入口のセル "行,列" → 行き先
	let stages: [String: [String: Dest]]
	/// 条件がそろうまで見えない物（入口・宝箱・鍵）のセル
	let hidden: [String: [String]]

	func hiddenCells(in stageId: String) -> Set<String> { Set(hidden[stageId] ?? []) }

	/// 勇者が今いるセルの入口の行き先。closedUntil＝この時刻までは入らない・appeared＝条件がそろって現れたセル
	func destination(under w: Walker, in stageId: String, now: Int, closedUntil: Int, appeared: Set<String> = []) -> Dest? {
		guard now >= closedUntil else { return nil }
		let key = "\(Sword.tileIndex(w.y2)),\(Sword.tileIndex(w.x2))"
		guard appeared.contains(key) || !hiddenCells(in: stageId).contains(key) else { return nil }
		return stages[stageId]?[key]
	}
}
