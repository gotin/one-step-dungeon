// 段7の番人：敵の動きと戦いの決まり（EnemyField・DefeatLog・HeroHealth）。Web 版 game/enemy-ai.js・combat.js と同じか。
// 数値は書き出した combat.json をそのまま使う（Web 版の調整で値が変わったら、決まりの方だけを確かめ続ける）。

// 歯の確認（2027-01-01・20通り）：予告・空振り・間隔・十字の間合い・さまよい・見失い・盤の外・敵どうし／勇者との重なり・
//   持ち場・剣の向き／距離／横ずれ・殴られて気づく・無敵・半分のハート・復活の回数・すり抜け・重なりからの脱出を
//   1つずつ外すと、それぞれ該当の番人が赤。

import XCTest
@testable import BladeOfLumia

final class EnemyTests: XCTestCase {
	private let walk = WalkRules(footSolid: ["M", "t"], closedAtStart: ["u"], door: "D", water: "~", arrivalWall: ["Y"], bush: "u")
	private var rules: CombatRules!
	private var map: MapFile!
	private var now = 0

	override func setUpWithError() throws {
		let bundle = Bundle(for: GameScene.self)
		func load<T: Decodable>(_ t: T.Type, _ name: String) throws -> T {
			try JSONDecoder().decode(t, from: Data(contentsOf: XCTUnwrap(bundle.url(forResource: name, withExtension: "json"))))
		}
		rules = try load(CombatRules.self, "combat")
		map = try load(MapFile.self, "map")
		now = 10_000   // 起動直後の「間隔」が効かない時刻から始める
	}

	private func stage(_ rows: [String], chase: Bool = false, hold: [String: Bool]? = nil) -> MapFile.Stage {
		var s = MapFile.Stage(rows: rows.count, cols: rows[0].count, tiles: rows.map { $0.map(String.init) }, bgTiles: nil)
		s.enemiesAlert = chase
		s.enemyHold = hold
		return s
	}

	private func hero(_ s: MapFile.Stage, _ r: Int, _ c: Int, _ dir: Dir = .down) -> Walker {
		Walker(stage: s, rules: walk, x2: c * 2, y2: r * 2, dir: dir)
	}

	private func field(_ s: MapFile.Stage, seed: UInt64 = 1, defeated: Set<String> = []) -> EnemyField {
		var x = seed
		return EnemyField(stage: s, rules: rules, defeated: defeated) {
			x = x &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
			return Double(x >> 33) / Double(1 << 31)
		}
	}

	private func tick(_ f: inout EnemyField, _ h: Walker) -> [EnemyField.Event] {
		now += rules.tickMs
		return f.tick(now: now, hero: h)
	}

	func test_追う敵は速さの分だけ歩き_勇者の隣で止まって重ならない() {
		let s = stage(["E......."], chase: true)
		let h = hero(s, 0, 7)
		var f = field(s)
		for _ in 0..<4 { _ = tick(&f, h) }
		XCTAssertEqual(f.enemies[0].pos, HalfPos(x2: 1, y2: 0), "速さ 0.25＝4刻みで半マス")
		for _ in 0..<200 {
			_ = tick(&f, h)
			XCTAssertEqual(f.enemies[0].pos.overlap(h.pos), 0)
		}
		XCTAssertEqual(f.enemies[0].pos, HalfPos(x2: 12, y2: 0), "最接近は1マス")
		XCTAssertEqual(f.enemies[0].dir, .right)
	}

	func test_体当たりは予告のあとに当たり_予告中に離れれば避けられる() {
		let s = stage(["E......."], chase: true)
		var f = field(s)
		let near = hero(s, 0, 1), away = hero(s, 0, 4)
		XCTAssertEqual(tick(&f, near), [.windupStarted("0,0")], "触れただけでは痛くない")
		for _ in 0..<(rules.enemies["E"]!.slam!.windupMs / rules.tickMs - 1) { XCTAssertEqual(tick(&f, near), []) }
		XCTAssertEqual(tick(&f, near), [.windupEnded("0,0"), .hitHero(atk: rules.enemies["E"]!.atk)])
		// 次の予告は、解決から cooldownMs 経つまで出ない
		let resolved = now
		while !tick(&f, near).contains(.windupStarted("0,0")) { XCTAssertLessThan(now - resolved, 2000) }
		XCTAssertGreaterThanOrEqual(now - resolved, rules.enemies["E"]!.slam!.cooldownMs)
		// 予告のあいだに離れる＝空振り
		var events: [EnemyField.Event] = []
		for _ in 0..<4 { events += tick(&f, away) }
		XCTAssertEqual(events, [.windupEnded("0,0")])
	}

	func test_体当たりの間合いは十字() {
		let s = stage(["E..", "...", "..."], chase: true)
		let e = field(s).enemies[0]
		XCTAssertTrue(e.slamReaches(HalfPos(x2: 3, y2: 1)), "1.5 マス・ずれ 0.5")
		XCTAssertFalse(e.slamReaches(HalfPos(x2: 4, y2: 0)), "2 マス")
		XCTAssertFalse(e.slamReaches(HalfPos(x2: 2, y2: 2)), "斜めの隣")
	}

	func test_気づくまでは家の周りを歩き_近づくと追い_離れると見失う() {
		let s = stage(Array(repeating: String(repeating: ".", count: 24), count: 5).enumerated().map { $0 == 2 ? "....E..................." : $1 })
		let far = hero(s, 2, 23)
		let roam = rules.enemies["E"]!.roam!
		for seed in 1...5 {
			var f = field(s, seed: UInt64(seed))
			var cells = Set<Int>()
			for _ in 0..<600 {
				_ = tick(&f, far)
				let p = f.enemies[0].pos
				cells.insert(p.x2 * 100 + p.y2)
				XCTAssertLessThanOrEqual(abs(Double(p.x2) / 2 - 4), roam.radius)
				XCTAssertFalse(f.enemies[0].noticed)
			}
			XCTAssertGreaterThan(cells.count, 5, "歩き回っている")
			let p = f.enemies[0].pos
			let near = Walker(stage: s, rules: walk, x2: p.x2 + Int(roam.notice * 2), y2: p.y2, dir: .down)
			_ = tick(&f, near)
			XCTAssertTrue(f.enemies[0].noticed)
			let mid = Walker(stage: s, rules: walk, x2: p.x2 + Int(roam.lose * 2), y2: p.y2, dir: .down)
			_ = tick(&f, mid)
			XCTAssertTrue(f.enemies[0].noticed, "見失う距離までは追い続ける")
			_ = tick(&f, far)
			XCTAssertFalse(f.enemies[0].noticed)
		}
	}

	func test_壁と盤の外と別の敵へは入らない_持ち場の敵は歩かない() {
		let walled = stage([".t.", "tE.", ".t."], chase: true)
		var f = field(walled)
		for _ in 0..<40 { _ = tick(&f, hero(walled, 0, 0)) }
		XCTAssertEqual(f.enemies[0].pos, HalfPos(x2: 2, y2: 2), "上も左も木")
		let two = stage(["E.E....."], chase: true)
		f = field(two)
		for _ in 0..<200 {
			_ = tick(&f, hero(two, 0, 7))
			XCTAssertEqual(f.enemies[0].pos.overlap(f.enemies[1].pos), 0)
		}
		XCTAssertEqual(f.positions, [HalfPos(x2: 10, y2: 0), HalfPos(x2: 12, y2: 0)])
		// 勇者が画面の外へ出かかっていても（移る間際）、敵は盤の外へ追わない
		let edge = stage(["E......."], chase: true)
		f = field(edge)
		for _ in 0..<40 { _ = tick(&f, Walker(stage: edge, rules: walk, x2: 0, y2: -6, dir: .up)) }
		XCTAssertEqual(f.enemies[0].pos, HalfPos(x2: 0, y2: 0))
		let post = stage(["E......."], chase: true, hold: ["0,0": true])
		f = field(post)
		for _ in 0..<40 { _ = tick(&f, hero(post, 0, 7)) }
		XCTAssertEqual(f.enemies[0].pos, HalfPos(x2: 0, y2: 0))
	}

	func test_剣は向いた先の近い敵に当たり_体力が尽きると倒れる() {
		let s = stage([".....", ".E.E.", "....."])
		var f = field(s)
		XCTAssertNil(f.strike(by: hero(s, 1, 2, .up), atk: 2, reach: rules.swordReach, now: now), "向いていない")
		XCTAssertNil(f.strike(by: hero(s, 0, 0, .right), atk: 2, reach: rules.swordReach, now: now), "斜めの隣")
		let right = hero(s, 1, 2, .right)
		// 攻撃力 1＝何度も当てて「殴られたら気づく」を見る（木の剣 4 だと1振りで倒れる＝FloorItemsTests ⑤）
		let hp = rules.enemies["E"]!.hp, atk = 1
		var hits = 0
		while let hit = f.strike(by: right, atk: atk, reach: rules.swordReach, now: now) {
			hits += 1
			XCTAssertEqual(hit.id, "1,3")
			XCTAssertEqual(hit.killed, hits * atk >= hp)
			if hits == 1 { XCTAssertTrue(f.enemies[1].noticed, "殴られたら気づく") }
		}
		XCTAssertEqual(hits, (hp + atk - 1) / atk)
		XCTAssertEqual(f.enemies.map(\.id), ["1,1"])
		// 1.5 マス離れると届かない
		XCTAssertNil(f.strike(by: Walker(stage: s, rules: walk, x2: 5, y2: 2, dir: .left), atk: 2, reach: rules.swordReach, now: now))
	}

	func test_勇者は敵をすり抜けられない_重なっていれば離れる向きへは出られる() {
		let s = stage(["....."])
		var w = hero(s, 0, 0)
		let e = HalfPos(x2: 4, y2: 0)
		for _ in 0..<6 { _ = w.step(.right, enemies: [e]) }
		XCTAssertEqual(w.pos, HalfPos(x2: 2, y2: 0))
		w = Walker(stage: s, rules: walk, x2: 3, y2: 0, dir: .down)
		XCTAssertFalse(w.step(.right, enemies: [e]))
		XCTAssertTrue(w.step(.left, enemies: [e]))
		// ぴったり重なっていても抜けられる（1歩目はまだ半分重なる）
		w = hero(s, 0, 2)
		XCTAssertTrue(w.step(.left, enemies: [e]))
		XCTAssertTrue(w.step(.left, enemies: [e]))
		XCTAssertEqual(w.pos.overlap(e), 0)
	}

	func test_倒した敵は出ない_画面を移った回数で戻る() {
		let s = stage(["E.E"])
		var log = DefeatLog()
		log.moved(to: "field/a", isField: true, respawnMoves: 8)
		log.record("0,0", in: "field/a")
		XCTAssertEqual(field(s, defeated: log.defeated(in: "field/a")).enemies.map(\.id), ["0,2"])
		for i in 1..<8 {
			log.moved(to: i % 2 == 0 ? "field/a" : "field/b", isField: true, respawnMoves: 8)
			XCTAssertEqual(log.defeated(in: "field/a"), ["0,0"])
		}
		log.moved(to: "field/a", isField: true, respawnMoves: 8)
		XCTAssertEqual(log.defeated(in: "field/a"), [])
	}

	func test_体力_無敵の間は減らず_半分のハートが出て_尽きると倒れる() {
		var h = HeroHealth(maxHp: 6)
		XCTAssertTrue(h.takeDamage(1, now: 1000, invincibleMs: 1500))
		XCTAssertFalse(h.takeDamage(1, now: 2499, invincibleMs: 1500))
		XCTAssertEqual(h.hearts(hpPerHeart: 2), [.full, .full, .half])
		XCTAssertTrue(h.takeDamage(3, now: 2500, invincibleMs: 1500))
		XCTAssertEqual(h.hearts(hpPerHeart: 2), [.full, .empty, .empty])
		XCTAssertTrue(h.takeDamage(9, now: 9000, invincibleMs: 1500))
		XCTAssertTrue(h.isDead)
		XCTAssertEqual(h.hp, 0)
		XCTAssertFalse(h.takeDamage(1, now: 99000, invincibleMs: 1500))
	}

	// 段11：追跡者（C）
	func test_追跡者は離れていても最初から追い_巡回兵より速い() {
		let wide = String(repeating: ".", count: 22)
		let s = stage(["C" + wide, "." + wide, "." + wide, "E" + wide])
		var f = field(s)
		let h = hero(s, 0, 22)
		for _ in 0..<8 { _ = tick(&f, h) }
		let c = f.enemies[0], e = f.enemies[1]
		XCTAssertTrue(c.noticed, "22 マス先でも気づいている")
		XCTAssertFalse(e.noticed, "同じ距離の巡回兵は気づかない")
		XCTAssertEqual(c.pos, HalfPos(x2: Int(8 * rules.enemies["C"]!.speed), y2: 0), "まっすぐ寄ってくる")
		XCTAssertGreaterThan(rules.enemies["C"]!.speed, rules.enemies["E"]!.speed)
	}

	func test_追跡者は木の剣3振りで倒れ_体当たりはハート1個ぶん痛い() {
		let s = stage(["C."])
		var f = field(s)
		let h = hero(s, 0, 1, .left)
		let kills = (0..<3).map { _ in f.strike(by: h, atk: rules.swords[0].atk, reach: rules.swordReach, now: now)?.killed }
		XCTAssertEqual(kills, [false, false, true])
		f = field(s)
		var hits: [EnemyField.Event] = []
		for _ in 0..<6 { hits += tick(&f, h).filter { if case .hitHero = $0 { true } else { false } } }
		XCTAssertEqual(hits, [.hitHero(atk: rules.hpPerHeart)])
	}

	func test_実データ_7_13は巡回兵2体と追跡者1体() throws {
		let s = try XCTUnwrap(map.layers["field"]?.stages["7,13"])
		XCTAssertEqual(field(s).enemies.map(\.id), ["3,5", "4,7", "5,4"])
	}

	func test_実データ_8_15の敵は1体で_行6の列3にいる() throws {
		let s = try XCTUnwrap(map.layers["field"]?.stages["8,15"])
		XCTAssertEqual(field(s).enemies.map(\.id), ["6,3"])
	}
}
