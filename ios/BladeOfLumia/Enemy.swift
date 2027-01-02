// 段7：敵の動きと戦いの決まり。描画から切り離す（XCTest で確かめられるように）。
// 移した敵は巡回兵（タイル E）・追跡者（タイル C・段11）・騎士（タイル F・段12）・
// コウモリ群（タイル ξ・段15）＝Web 版 game/enemy-ai.js enemyTick のうち、この4種が通る道だけを移した：
//   ・追跡者は roam を持たない＝うろつかず、離れていても最初から追う。ほかは巡回兵と同じ体当たり（数値だけ違う）
//   ・気づくまでは家（置かれた場所）の周りを歩く（enemyRoam）。気づいたら追う（enemyChase）
//   ・体当たり＝予告（その場で止まって膨らむ）→ 予告が明けたときにまだ間合いの中なら当たる → 硬直 → 間隔
//     ∴予告を見て離れれば避けられる。触れただけでは痛くない
//   ・騎士は体当たりの代わりに槍を投げる＝縦か横に揃い（ずれ 1 マス未満）射程の中なら、間隔ごとに予告なしで投げる。
//     投げても足は止まらない。飛んだ後の決まりは EnemyShot.swift
//   ・コウモリ群は最初から追う。水・溶岩・空を飛び越え、勇者の脇を左右交互に狙ってジグザグに寄る（enemyZigzagFly）。攻撃は体当たり
//   ・勇者とも敵どうしとも重ならない
// 時刻は論理時間（ミリ秒・120ms 刻み）＝Web 版の gameNow と同じ∴長さの丸まり方も同じになる。
// 数値は combat.json（書き出し）から読む＝ここに写さない。
// まだ移していない物：音・石を押す・ほかの敵。

import Foundation

struct CombatRules: Decodable {
	struct Roam: Decodable {
		let notice: Double
		let lose: Double
		let radius: Double
		let pauseMs: [Double]
	}
	struct Slam: Decodable {
		let range: Double
		let windupMs: Int
		let cooldownMs: Int
		let freezeMs: Int
	}
	/// 槍を投げる（段12）。speed＝飛ぶ速さ（1刻みに speed × 0.5 マス）
	struct Spear: Decodable {
		let range: Double
		let cooldownMs: Int
		let speed: Double
		let sprite: String
		let pal: String
	}
	/// ジグザグ飛行（段15）。勇者の脇 amplitude マスを狙い、periodMs ごとに左右を入れ替える
	struct Zigzag: Decodable {
		let amplitude: Double
		let periodMs: Int
	}
	/// 剣の段階（Web 版 SWORD_TIERS）。atk＝持ったときの勇者の攻撃力・bonus＝剣の分だけ（拾った知らせに出す）
	struct SwordTier: Decodable {
		let name: String
		let atk: Int
		let bonus: Int
		let sprite: String
		let pal: String
	}
	/// 防具の段階（Web 版 ARMOR_TIERS）。def＝受けるダメージから引く守り
	struct ArmorTier: Decodable {
		let name: String
		let def: Int
		let sprite: String
		let pal: String
	}
	struct ShieldTier: Decodable {
		let name: String
		let pal: String
	}
	struct Enemy: Decodable {
		let name: String
		let hp: Int
		let atk: Int
		let def: Int
		let speed: Double
		let sprite: String
		let pal: String
		let roam: Roam?
		/// 水・溶岩・空を飛び越える
		let flies: Bool
		let zigzag: Zigzag?
		/// 横向きの絵（右向き）＝勇者が左に居れば左右反転する
		let sideView: Bool
		/// 攻撃はどちらか1つ（体当たり／槍）
		let slam: Slam?
		let spear: Spear?
	}
	let tickMs: Int
	let invincibleMs: Int
	let hpPerHeart: Int
	let heroMaxHp: Int
	let swordReach: Double
	let swords: [SwordTier]
	let armors: [ArmorTier]
	let shields: [ShieldTier]
	/// 器1つになるかけらの数
	let heartPiecesPerHeart: Int
	/// 道具（段17）
	let tools: [String: ToolRules]
	let respawnMoves: Int
	let drops: DropRules
	/// 爆弾（段23）
	let bomb: BombRules
	struct Boomerang: Decodable {
		/// 当たった敵が気絶している長さ
		let stunMs: Int
		let tiers: [BoomerangTier]
	}
	/// ブーメラン（段24）
	let boomerang: Boomerang
	let enemies: [String: Enemy]
}

struct Enemy {
	/// 置かれたセル（"行,列"）＝倒した記録の鍵にもなる
	let id: String
	let meta: CombatRules.Enemy
	/// 最初から追う／持ち場を動かない（マップの指定）
	let alwaysAlert: Bool
	let holdPost: Bool
	let home: (r: Int, c: Int)

	var pos: HalfPos
	var dir: Dir = .down
	var hp: Int
	var noticed = false
	/// 予告が明ける時刻（nil＝予告していない）
	var slamAt: Int?
	/// 気絶が明ける時刻（段24）
	fileprivate(set) var stunUntil = 0

	fileprivate var accum = 0.0
	fileprivate var lastAttack = 0
	fileprivate var freezeUntil = 0
	fileprivate var noticeHoldUntil = 0
	fileprivate var roamTarget: (r: Int, c: Int)?
	fileprivate var roamPauseUntil = 0.0
	fileprivate var zigzagMoves = 0

	/// 絵を左右反転するか（Web 版 applySideFacing＝歩く向きではなく勇者の居る側で決める）
	func facesLeft(toward hero: HalfPos) -> Bool { meta.sideView && hero.x2 < pos.x2 }

	/// 周期のずれ＝置かれたセルから決まる（乱数なし・同じ部屋の敵が一斉に振れない。Web 版 phaseOffsetMs）
	func phaseOffset(_ span: Int) -> Int {
		id.utf16.reduce(0) { ($0 * 31 + Int($1)) % 100_003 } % span
	}

	/// 体当たりが届くか＝十字の間合い（Web 版 slamReachHit：主軸 range 以内・直交のずれ 0.8 以内）
	func slamReaches(_ hero: HalfPos) -> Bool {
		let dx = Double(abs(hero.x2 - pos.x2)) / 2, dy = Double(abs(hero.y2 - pos.y2)) / 2
		guard let slam = meta.slam else { return false }
		return max(dx, dy) <= slam.range && min(dx, dy) <= 0.8
	}

	/// 槍を投げる向き（届かない・縦にも横にも揃っていないなら nil）。両方揃うときは縦＝Web 版と同じ
	func spearAim(_ hero: HalfPos) -> (dx: Int, dy: Int)? {
		guard let spear = meta.spear else { return nil }
		let dx = hero.x2 - pos.x2, dy = hero.y2 - pos.y2
		guard hypot(Double(dx), Double(dy)) / 2 <= spear.range else { return nil }
		// 体が重なっている（縦横とも 1 マス未満）ときは向きが決まらない＝投げない
		switch (abs(dx) < 2, abs(dy) < 2) {
		case (true, false): return (0, dy.signum())
		case (false, true): return (dx.signum(), 0)
		default: return nil
		}
	}
}

/// 1画面の敵たち
struct EnemyField {
	enum Event: Equatable {
		case moved(String)
		case windupStarted(String)
		case windupEnded(String)
		/// 体当たりが当たった（引く前の攻撃力）
		case hitHero(atk: Int)
		/// 槍を投げた（from＝投げた敵の位置）
		case threwSpear(String, from: HalfPos, dx: Int, dy: Int)
	}

	/// 攻撃を受けてから見失うまでの猶予（Web 版 ROAM_HIT_HOLD_MS）
	static let hitHoldMs = 3000

	private(set) var enemies: [Enemy] = []
	private let random: () -> Double

	/// 画面に入ったとき（Web 版 buildEnemies）。defeated＝倒した敵（"行,列"）は出ない
	init(stage: MapFile.Stage, rules: CombatRules, defeated: Set<String> = [],
		 random: @escaping () -> Double = { Double.random(in: 0..<1) }) {
		self.random = random
		for (r, row) in stage.tiles.enumerated() {
			for (c, tile) in row.enumerated() {
				let id = "\(r),\(c)"
				guard let m = rules.enemies[tile], !defeated.contains(id) else { continue }
				let alert = m.roam == nil || stage.enemiesAlert == true || stage.enemyChase?[id] == true
				let hold = m.roam != nil && stage.enemyHold?[id] == true
				enemies.append(Enemy(id: id, meta: m, alwaysAlert: alert, holdPost: hold, home: (r, c),
									 pos: HalfPos(x2: c * 2, y2: r * 2), hp: m.hp))
			}
		}
	}

	var positions: [HalfPos] { enemies.map(\.pos) }

	// MARK: 1 tick（120ms）

	/// 追う敵の行く手の石を押す（段22）。敵の位置・向き・ほかの敵を受け取り、押せたら新しい勇者（歩けるセルが変わった物）を返す
	typealias PushStone = (HalfPos, Dir, [HalfPos]) -> Walker?

	/// 世界を1刻み進める。now＝論理時刻（ミリ秒）・hero＝勇者（地形と切った茂みもここから読む）
	mutating func tick(now: Int, hero: Walker, push: PushStone = { _, _, _ in nil }) -> [Event] {
		var events: [Event] = []
		var hero = hero
		for i in enemies.indices {
			let from = enemies[i].pos
			step(i, now: now, hero: &hero, push: push, events: &events)
			if enemies[i].pos != from { events.append(.moved(enemies[i].id)) }
		}
		return events
	}

	private mutating func step(_ i: Int, now: Int, hero: inout Walker, push: PushStone, events: inout [Event]) {
		// 気絶している間は何もしない。構えていた体当たりも捨てる
		if now < enemies[i].stunUntil {
			if enemies[i].slamAt != nil {
				enemies[i].slamAt = nil
				events.append(.windupEnded(enemies[i].id))
			}
			return
		}
		// ① 立っている予告を先に解決する（この刻みは動かない）
		var busy = false
		if let at = enemies[i].slamAt {
			busy = true
			if now >= at {
				enemies[i].slamAt = nil
				events.append(.windupEnded(enemies[i].id))
				if enemies[i].slamReaches(hero.pos) { events.append(.hitHero(atk: enemies[i].meta.atk)) }
				// 間隔と硬直は解決した時刻から数える
				enemies[i].lastAttack = now
				enemies[i].freezeUntil = now + (enemies[i].meta.slam?.freezeMs ?? 0)
			}
		}
		// ② 気づいているか（止まっている間も見る）
		let roaming = updateAwareness(i, now: now, hero: hero.pos)
		guard !busy, now >= enemies[i].freezeUntil else { return }
		// ③ 歩く
		if !enemies[i].holdPost {
			if let z = enemies[i].meta.zigzag {
				zigzag(i, z, now: now, hero: hero)
			} else if roaming {
				roam(i, now: now, hero: hero)
			} else {
				chase(i, hero: &hero, push: push)
			}
		}
		// ④ 間合いに入っていれば攻撃する（体当たりは予告から・槍はその場で投げる）
		let e = enemies[i]
		if let slam = e.meta.slam, now - e.lastAttack >= slam.cooldownMs, e.slamReaches(hero.pos) {
			face(i, dx: hero.x2 - e.pos.x2, dy: hero.y2 - e.pos.y2)
			enemies[i].slamAt = now + slam.windupMs
			events.append(.windupStarted(e.id))
		}
		if let spear = e.meta.spear, now - e.lastAttack >= spear.cooldownMs, let aim = e.spearAim(hero.pos) {
			enemies[i].lastAttack = now
			events.append(.threwSpear(e.id, from: e.pos, dx: aim.dx, dy: aim.dy))
		}
	}

	/// 戻り値＝さまよい中か（Web 版 updateRoamAwareness）
	private mutating func updateAwareness(_ i: Int, now: Int, hero: HalfPos) -> Bool {
		guard let cfg = enemies[i].meta.roam, !enemies[i].alwaysAlert else {
			enemies[i].noticed = true
			return false
		}
		let e = enemies[i]
		let dist = hypot(Double(hero.x2 - e.pos.x2), Double(hero.y2 - e.pos.y2)) / 2
		let attacking = e.slamAt != nil
		if e.noticed {
			if dist > cfg.lose, !attacking, now >= e.noticeHoldUntil {
				enemies[i].noticed = false
				rest(i, cfg, now: now)
			}
		} else if dist <= cfg.notice || attacking {
			enemies[i].noticed = true
			enemies[i].roamTarget = nil
		}
		return !enemies[i].noticed
	}

	/// 着いた・詰まった＝休んでから次の目的地へ
	private mutating func rest(_ i: Int, _ cfg: CombatRules.Roam, now: Int) {
		enemies[i].roamTarget = nil
		enemies[i].roamPauseUntil = Double(now) + cfg.pauseMs[0] + random() * (cfg.pauseMs[1] - cfg.pauseMs[0])
	}

	/// 速さの分だけ溜めて、1 溜まったら半マス進める
	private mutating func takesStep(_ i: Int) -> Bool {
		enemies[i].accum += enemies[i].meta.speed
		guard enemies[i].accum >= 1 else { return false }
		enemies[i].accum -= 1
		return true
	}

	private mutating func chase(_ i: Int, hero: inout Walker, push: PushStone) {
		guard takesStep(i) else { return }
		let dx = hero.x2 - enemies[i].pos.x2, dy = hero.y2 - enemies[i].pos.y2
		guard dx != 0 || dy != 0 else { return }
		_ = advance(i, dx: dx, dy: dy, hero: &hero, push: push)
		face(i, dx: dx, dy: dy)
	}

	/// ずれの大きい軸を詰める手と、直交する軸で勇者の脇へ振る手を、1手おきに使う（Web 版 enemyZigzagFly）
	private mutating func zigzag(_ i: Int, _ cfg: CombatRules.Zigzag, now: Int, hero: Walker) {
		guard takesStep(i) else { return }
		let e = enemies[i]
		let side = (now + e.phaseOffset(cfg.periodMs * 2)) / cfg.periodMs % 2 == 0 ? 1.0 : -1.0
		let dx = hero.x2 - e.pos.x2, dy = hero.y2 - e.pos.y2
		let vertical = abs(dy) >= abs(dx)
		// 半マス単位。ずれが 1/4 マス（＝0.5）に満たない軸へは動かない
		func sign(_ v: Double) -> Int? { abs(v) < 0.5 ? nil : (v > 0 ? 1 : -1) }
		let main = sign(Double(vertical ? dy : dx))
			.map { HalfPos(x2: e.pos.x2 + (vertical ? 0 : $0), y2: e.pos.y2 + (vertical ? $0 : 0)) }
		let lateral = sign(Double(vertical ? dx : dy) + cfg.amplitude * 2 * side)
			.map { HalfPos(x2: e.pos.x2 + (vertical ? $0 : 0), y2: e.pos.y2 + (vertical ? 0 : $0)) }
		enemies[i].zigzagMoves += 1
		let order = enemies[i].zigzagMoves % 2 == 1 ? [lateral, main] : [main, lateral]
		if let p = order.compactMap({ $0 }).first(where: { canStand(i, $0, hero: hero) }) { enemies[i].pos = p }
		face(i, dx: dx, dy: dy)
	}

	private mutating func roam(_ i: Int, now: Int, hero: Walker) {
		guard let cfg = enemies[i].meta.roam, Double(now) >= enemies[i].roamPauseUntil else { return }
		if enemies[i].roamTarget == nil { enemies[i].roamTarget = pickTarget(i, cfg, hero: hero) }
		guard let t = enemies[i].roamTarget else { return rest(i, cfg, now: now) }
		guard takesStep(i) else { return }
		let dx = t.c * 2 - enemies[i].pos.x2, dy = t.r * 2 - enemies[i].pos.y2
		var ground = hero
		guard let moved = advance(i, dx: dx, dy: dy, hero: &ground, push: { _, _, _ in nil }) else { return rest(i, cfg, now: now) }
		enemies[i].dir = moved
		if enemies[i].pos == HalfPos(x2: t.c * 2, y2: t.r * 2) { rest(i, cfg, now: now) }
	}

	private func pickTarget(_ i: Int, _ cfg: CombatRules.Roam, hero: Walker) -> (r: Int, c: Int)? {
		func offset() -> Int { Int(((random() * 2 - 1) * cfg.radius + 0.5).rounded(.down)) }
		for _ in 0..<12 {
			let r = enemies[i].home.r + offset(), c = enemies[i].home.c + offset()
			let p = HalfPos(x2: c * 2, y2: r * 2)
			if p != enemies[i].pos, canStand(i, p, hero: hero) { return (r, c) }
		}
		return nil
	}

	/// (dx, dy) の方へ半マス。長い軸を先に試し、塞がれていれば石を押してみて、だめならもう片方。進んだ向きを返す
	private mutating func advance(_ i: Int, dx: Int, dy: Int, hero: inout Walker, push: PushStone) -> Dir? {
		let v: Dir? = dy == 0 ? nil : (dy > 0 ? .down : .up)
		let h: Dir? = dx == 0 ? nil : (dx > 0 ? .right : .left)
		for d in (abs(dy) >= abs(dx) ? [v, h] : [h, v]).compactMap({ $0 }) {
			let p = HalfPos(x2: enemies[i].pos.x2 + d.delta.dx, y2: enemies[i].pos.y2 + d.delta.dy)
			if canStand(i, p, hero: hero) {
				enemies[i].pos = p
				return d
			}
			if let pushed = push(enemies[i].pos, d, enemies.indices.filter { $0 != i }.map { enemies[$0].pos }) {
				hero = pushed
				enemies[i].pos = p
				return d
			}
		}
		return nil
	}

	private mutating func face(_ i: Int, dx: Int, dy: Int) {
		guard dx != 0 || dy != 0 else { return }
		enemies[i].dir = abs(dy) >= abs(dx) ? (dy > 0 ? .down : .up) : (dx > 0 ? .right : .left)
	}

	/// 敵 i が p に立てるか（Web 版 isPassableForEnemy＝盤の外へは出ない・勇者と敵に重ならない）
	private func canStand(_ i: Int, _ p: HalfPos, hero: Walker) -> Bool {
		guard p.x2 >= 0, p.y2 >= 0, p.x2 <= (hero.stage.cols - 1) * 2, p.y2 <= (hero.stage.rows - 1) * 2,
			  hero.canStand(x2: p.x2, y2: p.y2, flying: enemies[i].meta.flies) else { return false }
		for (j, o) in enemies.enumerated() where j != i && p.overlap(o.pos) > 0 { return false }
		return !p.deepens(from: enemies[i].pos, over: hero.pos)
	}

	// MARK: 剣が当たる

	struct Strike: Equatable {
		let id: String
		let damage: Int
		let killed: Bool
	}

	/// 勇者の剣が届く一番近い敵に当てる（Web 版 sword-reach.js ＋ dealDamageToEnemy）。届かなければ nil
	mutating func strike(by hero: Walker, atk: Int, reach: Double, now: Int) -> Strike? {
		let d = hero.dir.delta
		var best: (i: Int, along: Double)?
		for (i, e) in enemies.enumerated() {
			let rx = Double(e.pos.x2 - hero.x2) / 2, ry = Double(e.pos.y2 - hero.y2) / 2
			let along = rx * Double(d.dx) + ry * Double(d.dy)
			let side = abs(rx * Double(d.dy)) + abs(ry * Double(d.dx))
			guard along >= 0, along <= reach, side <= 0.8, along < best?.along ?? .infinity else { continue }
			best = (i, along)
		}
		guard let i = best?.i else { return nil }
		return hit(i, atk: atk, now: now)
	}

	/// 爆風が届いた敵すべてに当てる（Web 版 explodeAt。1体に1度だけ）
	mutating func blast(_ cells: Set<String>, atk: Int, now: Int) -> [Strike] {
		// 倒すと並びが詰まる∴後ろから
		enemies.indices.reversed().compactMap { i in
			let p = enemies[i].pos
			return cells.contains("\(Sword.tileIndex(p.y2)),\(Sword.tileIndex(p.x2))") ? hit(i, atk: atk, now: now) : nil
		}
	}

	/// ブーメランが触れている敵に当て、気絶させる（Web 版 checkProjHit）。hits＝もう当たった敵・first＝1体だけ
	mutating func touch(_ b: BladeOfLumia.Boomerang, first: Bool, now: Int, stunMs: Int) -> [Strike] {
		let near = enemies.filter { e in
			!b.hits.contains(e.id) && abs(b.x - Double(e.pos.x2) / 2) < BladeOfLumia.Boomerang.hitRadius && abs(b.y - Double(e.pos.y2) / 2) < BladeOfLumia.Boomerang.hitRadius
		}.map(\.id)
		return near.prefix(first ? 1 : near.count).compactMap { id in
			guard let i = enemies.firstIndex(where: { $0.id == id }) else { return nil }
			enemies[i].stunUntil = now + stunMs
			return hit(i, atk: b.tier.atk, now: now)
		}
	}

	private mutating func hit(_ i: Int, atk: Int, now: Int) -> Strike {
		let damage = max(1, atk - enemies[i].meta.def)
		enemies[i].hp -= damage
		// 攻撃を受けた敵は気づく
		enemies[i].noticed = true
		enemies[i].noticeHoldUntil = now + Self.hitHoldMs
		enemies[i].roamTarget = nil
		let result = Strike(id: enemies[i].id, damage: damage, killed: enemies[i].hp <= 0)
		if result.killed { enemies.remove(at: i) }
		return result
	}
}

/// 倒した敵の記録（画面ごと）。field の雑魚は、倒してから respawnMoves 回画面を移ると戻る（Web 版 Phase 9-5b）
struct DefeatLog: Codable, Equatable {
	private var defeated: [String: Set<String>] = [:]
	private var lastKillMove: [String: Int] = [:]
	private(set) var stageMoves = 0

	func defeated(in stageId: String) -> Set<String> { defeated[stageId] ?? [] }

	mutating func record(_ enemyId: String, in stageId: String) {
		defeated[stageId, default: []].insert(enemyId)
		lastKillMove[stageId] = stageMoves
	}

	/// 画面を移った（stageId＝着いた画面）
	mutating func moved(to stageId: String, isField: Bool, respawnMoves: Int) {
		stageMoves += 1
		if isField, stageMoves - (lastKillMove[stageId] ?? 0) >= respawnMoves { defeated[stageId] = nil }
	}
}

/// 勇者の体力と、被弾した後の無敵（Web 版 combat.js takeDamage）
struct HeroHealth: Codable, Equatable {
	/// 無敵の残りは記録しない（読み込むとゲームの中の時刻が 0 から始まる）
	private enum CodingKeys: String, CodingKey { case maxHp, hp }
	static func == (a: HeroHealth, b: HeroHealth) -> Bool { a.maxHp == b.maxHp && a.hp == b.hp }

	enum Heart: String { case full = "heart", half = "heartHalf", empty = "heartEmpty" }

	private(set) var maxHp: Int
	private(set) var hp: Int
	private var invincibleUntil = 0

	init(maxHp: Int) {
		self.maxHp = maxHp
		hp = maxHp
	}

	var isDead: Bool { hp <= 0 }

	/// 当たったら true（無敵の間・倒れた後は当たらない）
	mutating func takeDamage(_ atk: Int, def: Int = 0, now: Int, invincibleMs: Int) -> Bool {
		guard !isDead, now >= invincibleUntil else { return false }
		hp = max(0, hp - max(1, atk - def))
		invincibleUntil = now + invincibleMs
		return true
	}

	/// ハートの器＝最大が増えて満タンになる（Web 版 gainHeartContainer）
	mutating func addHeart(hpPerHeart: Int) {
		maxHp += hpPerHeart
		hp = maxHp
	}

	/// 体力を戻す（満タンまで）。増えたら true
	mutating func heal(_ amount: Int) -> Bool {
		let before = hp
		hp = min(maxHp, hp + amount)
		return hp > before
	}

	func hearts(hpPerHeart: Int) -> [Heart] {
		stride(from: 0, to: maxHp, by: hpPerHeart).map {
			hp - $0 >= hpPerHeart ? .full : (hp - $0 > 0 ? .half : .empty)
		}
	}
}
