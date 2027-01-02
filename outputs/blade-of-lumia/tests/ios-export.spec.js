// tests/ios-export.spec.js – iPhone の移植版へ渡す素材の書き出し（キュー120 段1・2027-01-01）
//
// 何のためのテストか：`scripts/export-ios-assets.mjs` が書いた JSON を、iPhone 版と同じ読み方で
// 読み戻し、Web 版の単一の真実（SPRITES・PAL・describeCell）と突き合わせる。
// 書き出しが黙って絵を崩す・セルの見た目を取り違えると、iPhone 版だけ見た目がずれて
// Web 版のテストでは誰も気づけない∴ここで弾く。
//
// 検証内容：
//   ①: 絵の格子を読み戻すと SPRITES と1ドットも違わない（全フレーム）
//   ②: 開始の画面（field 7,14）の全セルが describeCell と同じ絵・パレット・左右反転を指す
//   ③: 検証専用の層（test_mechanics）を持っていかない・ゲームと同じ liftGroundTiles 後の姿
//       （2027-01-01 時点のマップは lift しても変わらない＝地面は移し済み。lift の有無はこの
//        テストでは見分けられない＝tiles 層に地面を書いたデータが入ったときの保険として残す）
//   歯の確認（2027-01-01）：格子の番号を1つずらす → ① 赤／敵・プレイヤーを盤面に混ぜる → ② 赤
//   ⑤: 戦いの数値（combat.json）が ENEMY_META・constants.js・game.js の初期体力と同じ・その絵も入っている（段7）
//   ⑥: 会話（talks.json）が盤面の人・看板すべてにあり、台詞・版の並び・本文の絵が元のデータと同じ（段13）
//   ⑦: 入口（enters.json）の行き先と、条件がそろうまで見えない物のセルが元のデータと同じ（段14）
//   ⑧: 宝箱（chests.json）が盤面の宝箱すべてにあり、額・段階・開くかどうか・全滅で現れる物が元のデータと同じ（段16）
//   ⑨: ポーズ画面の地図（maps.json）の色・通路の口・入口・ボスが Web 版の描き方と同じ（段18）
//   ⑫: スイッチと門のタイル・つながり・スイッチで現れる物・開いた門の床の色と水門の枠が Web 版と同じ（段21）
//   ⑭: 爆弾・壊せる壁・いがぐりの数値とタイル・壁が壊れると現れる物が Web 版と同じ（段23）
//   ⑮: ブーメランの段階・気絶の長さ・宝箱が Web 版と同じ（段24）
//   ④: 盤面が指す絵とパレットがすべて書き出されている（iPhone 版で絵が欠けない）

import { test, expect } from '@playwright/test';
import { execFileSync } from 'child_process';
import { readFileSync, mkdtempSync } from 'fs';
import { tmpdir } from 'os';
import { join, dirname } from 'path';
import { fileURLToPath } from 'url';
import { SPRITES, PAL } from '../shared/sprites.js';
import { describeCell, cellGlanceColor, cellBaseColor } from '../shared/cell-appearance.js';
import { liftGroundTiles } from '../shared/ground-layer.js';
import { ENEMY_META } from '../shared/enemies.js';
import { TILE } from '../shared/tiles.js';
import { SWORD_TIERS, BASE_ATK, ARMOR_TIERS, BASE_DEF, SHIELD_TIERS, HEART_PIECES_PER_HEART, ITEM_META, ITEM_STACK_MAX, BOOMERANG_TIERS } from '../shared/items.js';
import { layerEntranceStages } from '../shared/exits.js';
import { READABLE_SIGN_TILES } from '../shared/tiles.js';
import { NPC_SPRITE_MAP } from '../shared/npcs.js';
import * as C from '../game/constants.js';

const GAME_DIR = join(dirname(fileURLToPath(import.meta.url)), '..');
const DIGITS = '0123456789abcdefghijklmnopqrstuvwxyz';

let out;
test.beforeAll(() => {
	const dir = mkdtempSync(join(tmpdir(), 'ios-export-'));
	execFileSync('node', [join(GAME_DIR, 'scripts/export-ios-assets.mjs'), dir]);
	const read = (f) => JSON.parse(readFileSync(join(dir, f), 'utf8'));
	out = { map: read('map.json'), cells: read('cells.json'), sprites: read('sprites.json'), combat: read('combat.json'), rules: read('rules.json'), talks: read('talks.json'), enters: read('enters.json'), chests: read('chests.json'), maps: read('maps.json') };
	// 地面の変種・継ぎ目の絵（grass@1 など）は describeCell が呼ばれたときに作られて SPRITES に
	// 載る＝書き出しと同じく全画面で一度回してから突き合わせる
	for (const [layerKey, layer] of Object.entries(out.map.layers)) {
		for (const st of Object.values(layer.stages ?? {})) {
			for (let r = 0; r < st.rows; r++) for (let c = 0; c < st.cols; c++) describeCell(st, r, c, undefined, layerKey);
		}
	}
});

test('① 絵の格子を読み戻すと SPRITES と同じ', () => {
	let frames = 0;
	for (const [name, s] of Object.entries(out.sprites.sprites)) {
		const src = SPRITES[name];
		expect(src, name).toBeTruthy();
		expect(s.frames.length, name).toBe(src.length);
		s.frames.forEach((str, fi) => {
			const decoded = [];
			for (let y = 0; y < s.h; y++) {
				const row = [];
				for (let x = 0; x < s.w; x++) row.push(DIGITS.indexOf(str[y * s.w + x]));
				decoded.push(row);
			}
			expect(decoded, `${name}#${fi}`).toEqual(src[fi].map((r) => [...r]));
			frames++;
		});
	}
	expect(frames).toBeGreaterThan(1000);
	// パレットには穴がある（islandCorner＝9〜16 番が未定義）＝JSON では null。iPhone 版は null を使わない色として読む
	for (const [name, colors] of Object.entries(out.sprites.palettes)) expect(colors, name).toEqual(Array.from(PAL[name], (v) => v ?? null));
});

test('② 開始の画面の全セルが describeCell と同じ絵を指す', () => {
	const { layer, stage } = out.map.startPos;
	const map = JSON.parse(readFileSync(join(GAME_DIR, 'work/blade-of-lumia.json'), 'utf8'));
	liftGroundTiles(map);
	const st = map.layers[layer].stages[stage];
	const exported = out.cells.stages[`${layer}/${stage}`];
	expect(exported.rows).toBe(st.rows);
	expect(exported.cols).toBe(st.cols);
	let objs = 0;
	for (let r = 0; r < st.rows; r++) {
		for (let c = 0; c < st.cols; c++) {
			const d = describeCell(st, r, c, undefined, layer);
			const look = out.cells.looks[exported.cells[r][c]];
			const at = `${stage} (${r},${c})`;
			expect(look.base, at).toBe(d.baseColor);
			expect(look.ground, at).toEqual(d.ground ? [d.ground.spr, d.ground.pal] : null);
			if (d.obj && d.obj.role !== 'entity') {
				expect(look.obj, at).toEqual(d.obj.flipX ? [d.obj.spr, d.obj.pal, 1] : [d.obj.spr, d.obj.pal]);
				objs++;
			} else {
				expect(look.obj, at).toBeNull();
			}
			expect(look.objConnect?.sprs.map((p) => p[0]) ?? null, at).toEqual(d.objConnect?.sprs ?? null);
		}
	}
	// 開始の画面には山・木が並ぶ＝物の絵が1つも無ければ取り違え
	expect(objs).toBeGreaterThan(20);
});

test('③ 検証専用の層を持っていかない・地面は下地へ移した後の姿', () => {
	expect(out.map.layers.test_mechanics).toBeUndefined();
	expect(Object.keys(out.cells.stages).some((k) => k.startsWith('test_mechanics/'))).toBe(false);
	const map = JSON.parse(readFileSync(join(GAME_DIR, 'work/blade-of-lumia.json'), 'utf8'));
	delete map.layers.test_mechanics;
	liftGroundTiles(map);
	expect(out.map).toEqual(map);
});

test('④ 盤面が指す絵とパレットがすべて書き出されている', () => {
	const missing = new Set();
	const check = (p) => {
		if (!out.sprites.sprites[p[0]]) missing.add(`spr:${p[0]}`);
		if (!out.sprites.palettes[p[1]]) missing.add(`pal:${p[1]}`);
	};
	for (const look of out.cells.looks) {
		if (look.ground) check(look.ground);
		if (look.obj) check(look.obj);
		for (const conn of [look.groundConnect, look.objConnect]) conn?.sprs.forEach(check);
	}
	expect([...missing]).toEqual([]);
	expect(Object.keys(out.cells.stages).length).toBeGreaterThan(400);
});

test('⑤ 戦いの数値が Web 版と同じ', () => {
	const c = out.combat;
	expect(Object.keys(c.enemies)).toEqual(['E', 'C', 'F', 'ξ']);
	for (const [tile, e] of Object.entries(c.enemies)) {
		const m = ENEMY_META[tile];
		for (const k of ['name', 'hp', 'atk', 'def', 'speed', 'sprite', 'pal']) expect(e[k], `${tile}.${k}`).toBe(m[k]);
		expect(e.roam, `${tile}.roam`).toEqual(m.roam ?? null);
		expect([e.flies, e.zigzag, e.sideView], `${tile} の動き`).toEqual([m.move === 'air', m.zigzag ?? null, !!m.sideView]);
		if (tile === 'F') {
			expect(e.slam).toBeNull();
			expect(e.spear).toEqual({ range: m.attack.range, cooldownMs: m.attack.cooldown, speed: m.attack.projectileSpeed, sprite: 'spear', pal: 'spear' });
		} else expect(e.slam).toEqual({ range: C.SLAM_RANGE, windupMs: C.SLAM_WINDUP_MS, cooldownMs: C.SLAM_COOLDOWN_MS, freezeMs: C.MELEE_FREEZE_MS });
		expect(out.sprites.sprites[e.sprite], e.sprite).toBeTruthy();
		expect(out.sprites.palettes[e.pal], e.pal).toBeTruthy();
	}
	// 槍（段12）：絵が入っている・飛ぶ物を止めるタイルが projectile.js の判定と同じ
	expect(out.sprites.sprites.spear).toBeTruthy();
	expect(out.sprites.palettes.spear).toBeTruthy();
	const passable = readFileSync(join(GAME_DIR, 'game/projectile.js'), 'utf8').match(/function isTilePassableForProj[\s\S]*?\n\t}/)[0];
	expect(out.rules.shotWalls).toEqual([...passable.matchAll(/tile === TILE\.(\w+)/g)].map((m) => TILE[m[1]]));
	// 飛ぶ敵（段15）が越えるタイル＝passable.js の 'air' の枝（水は isWaterAt・ほかは名指し）
	const air = readFileSync(join(GAME_DIR, 'game/passable.js'), 'utf8').match(/if \(move === 'air'\) \{[\s\S]*?\n\t\t\}/)[0];
	expect(air).toContain('isWaterAt(r, c)');
	expect(out.rules.airOver).toEqual([TILE.WATER, ...[...air.matchAll(/t === TILE\.(\w+)/g)].map((m) => TILE[m[1]])]);
	for (const h of ['heart', 'heartHalf', 'heartEmpty']) expect(out.sprites.sprites[h], h).toBeTruthy();
	expect(c).toMatchObject({ tickMs: C.TICK_MS, invincibleMs: C.INVINCIBLE_MS, hpPerHeart: C.HP_PER_HEART, swordReach: C.SWORD_REACH, respawnMoves: C.RESPAWN_MOVES });
	// 勇者の攻撃力は素手の分（BASE_ATK）を足した値＝剣の分だけを渡すと、巡回兵が木の剣1振りで倒れない（段8 の移植もれ）
	expect(c.swords).toEqual(SWORD_TIERS.map((t) => ({ name: t.name, atk: BASE_ATK + t.atk, bonus: t.atk, sprite: t.sprite, pal: t.pal })));
	expect(c.swords[0].atk, '木の剣1振りで巡回兵が倒れる').toBeGreaterThanOrEqual(c.enemies.E.hp);
	for (const s of c.swords) {
		expect(out.sprites.sprites[s.sprite], s.sprite).toBeTruthy();
		expect(out.sprites.palettes[s.pal], s.pal).toBeTruthy();
	}
	// 落とし物（段10）：数値は constants.js と同じ。combat.js / game.js がその定数を使っていることも見る（直に数を書くと食い違う）
	expect(c.drops).toEqual({
		enemyRate: C.ENEMY_DROP_RATE, enemyWeights: C.ENEMY_DROP_WEIGHTS, bushRates: C.BUSH_DROP_RATES,
		lifeMs: C.FLOOR_DROP_LIFE_MS, offsets: C.DROP_OFFSETS, bomb: { few: 4, some: 2, count: 3 },
	});
	const combatSrc = readFileSync(join(GAME_DIR, 'game/combat.js'), 'utf8');
	for (const use of ['Math.random() < ENEMY_DROP_RATE', 'ENEMY_DROP_WEIGHTS.heart', 'ENEMY_DROP_WEIGHTS.rupee', 'rand < BUSH_DROP_RATES.heart)', 'rand < BUSH_DROP_RATES.heart + BUSH_DROP_RATES.rupee)']) {
		expect(combatSrc, use).toContain(use);
	}
	expect(out.rules.rupeeItems).toEqual({ r: 1, R: 5 });
	expect(out.rules.potionItems).toEqual({ 7: 'healPotion', 8: 'bigHealPotion' });
	for (const p of ['rupee', 'rupeeBlue', 'bush']) expect(out.sprites.palettes[p], p).toBeTruthy();
	for (const s of ['rupee', 'bush']) expect(out.sprites.sprites[s], s).toBeTruthy();
	const initial = readFileSync(join(GAME_DIR, 'game/game.js'), 'utf8').match(/hp: (\d+), maxHp: (\d+), maxHearts: \d+,/);
	expect(c.heroMaxHp).toBe(Number(initial[2]));
});

test('⑥ 会話が盤面の人・看板すべてにあり、元のデータと同じ', () => {
	let people = 0, signs = 0, shops = 0;
	for (const [layerKey, layer] of Object.entries(out.map.layers)) {
		for (const [stageKey, st] of Object.entries(layer.stages)) {
			const got = out.talks.stages[`${layerKey}/${stageKey}`] ?? {};
			const want = [];
			st.tiles.forEach((row, r) => row.forEach((t, c) => { if (READABLE_SIGN_TILES.has(t) || NPC_SPRITE_MAP[t]) want.push(`${r},${c}`); }));
			expect(Object.keys(got), `${layerKey} ${stageKey}`).toEqual(want);
			for (const [key, t] of Object.entries(got)) {
				const at = `${layerKey} ${stageKey} (${key})`;
				if (t.kind === 'shop') { expect(t.name, at).toBe(st.shopData[key].name); shops++; continue; }
				const src = t.kind === 'sign' ? st.signData?.[key] ?? st.npcData?.[key] : st.npcData?.[key];
				if (t.kind === 'sign') signs++; else people++;
				expect(t.name, at).toBe(src.name);
				expect(t.lines, at).toEqual(src.lines);
				expect(t.intro, at).toEqual(src.introLines ?? []);
				// 版の並び＝優先順。台詞を持つ版だけを抜くと、元のキーの順のまま
				expect(t.variants.filter((v) => v.lines.length).map((v) => [v.key, v.lines]), at).toEqual(Object.entries(src.linesAfterBoss ?? {}));
				expect(t.showWhen, at).toEqual(src.showWhen ?? []);
				expect(t.hideWhen, at).toEqual(src.hideWhen ?? []);
				for (const [, k] of JSON.stringify(t).matchAll(/\{\{([a-zA-Z]+)\}\}/g)) expect(out.talks.icons[k], `${at} ${k}`).toBeTruthy();
			}
		}
	}
	expect([people > 10, signs > 100, shops]).toEqual([true, true, 3]);
	expect(out.talks.stages['field/7,14']['3,3'].marks.map((m) => [m.layer, m.stage])).toEqual([['field', '6,13']]);
	// 教える目的地は名前と種類も渡す（段18-2）。種類の色・距離の段・村の印も Web 版の値
	const taught = Object.values(out.talks.stages).flatMap((s) => Object.values(s)).flatMap((t) => [...t.marks, ...t.variants.flatMap((v) => v.marks ?? [])]);
	expect(taught.length).toBeGreaterThan(5);
	for (const m of taught) expect([!!m.label, !!out.talks.markColors[m.kind], !!out.map.layers[m.layer].stages[m.stage]], JSON.stringify(m)).toEqual([true, true, true]);
	expect(out.talks.markColors.town).toBe('#60d0ff');
	expect(out.talks.markBands.map((b) => [b.band, b.max])).toEqual([['here', 0], ['near', 2], ['mid', 6], ['far', 13], ['distant', null]]);
	expect(out.talks.fieldMapMark).toEqual({ layer: 'field', stage: '7,14', label: 'はじまりの村', kind: 'town' });
	for (const [k, i] of Object.entries(out.talks.icons)) {
		expect(out.sprites.sprites[i.sprite], k).toBeTruthy();
		expect(out.sprites.palettes[i.palette], k).toBeTruthy();
	}
	expect(out.sprites.sprites.markBubble).toBeTruthy();
});

test('⑦ 入口の行き先と隠れている物が元のデータと同じ', () => {
	// id → 場所。同じ id が2つあると行き先が決まらない
	const where = {};
	for (const [layer, l] of Object.entries(out.map.layers)) {
		for (const [stage, st] of Object.entries(l.stages)) {
			for (const [key, e] of Object.entries(st.mapEnters ?? {})) {
				if (!e.id) continue;
				expect(where[e.id], `id の重なり ${e.id}`).toBeUndefined();
				const [row, col] = key.split(',').map(Number);
				where[e.id] = { layer, stage, row, col };
			}
		}
	}
	let enters = 0, hidden = 0;
	for (const [layer, l] of Object.entries(out.map.layers)) {
		for (const [stage, st] of Object.entries(l.stages)) {
			const id = `${layer}/${stage}`;
			const wantEnters = {}, wantHidden = [];
			st.tiles.forEach((row, r) => row.forEach((t, c) => {
				const key = `${r},${c}`;
				const dest = where[st.mapEnters?.[key]?.destId];
				if (t === '>' && dest) { wantEnters[key] = dest; enters++; }
				if (['>', 'B', 'K'].includes(t) && st.showConditions?.[key]) { wantHidden.push(key); hidden++; }
			}));
			expect(out.enters.stages[id] ?? {}, id).toEqual(wantEnters);
			expect([...(out.enters.hidden[id] ?? [])].sort(), id).toEqual(wantHidden.sort());
		}
	}
	expect([enters > 40, hidden > 100]).toEqual([true, true]);
	const src = readFileSync(join(GAME_DIR, 'game/game.js'), 'utf8');
	expect(src).toContain(`mapEnterCooldownUntil = gameNow() + ${out.enters.cooldownMs};`);
});

test('⑧ 宝箱の中身と全滅で現れる物が元のデータと同じ', () => {
	const count = {};
	let rooms = 0;
	for (const [layer, l] of Object.entries(out.map.layers)) {
		for (const [stage, st] of Object.entries(l.stages)) {
			const id = `${layer}/${stage}`;
			const got = out.chests.stages[id] ?? {};
			const want = [];
			st.tiles.forEach((row, r) => row.forEach((t, c) => { if (t === 'B') want.push(`${r},${c}`); }));
			expect(Object.keys(got).sort(), id).toEqual(want.sort());
			for (const [key, c] of Object.entries(got)) {
				const src = st.chestContents[key], at = `${id} (${key})`;
				count[c.kind] = (count[c.kind] ?? 0) + 1;
				expect(c.ready, at).toBe(c.kind !== 'other');
				if (src.type === 'rupee') expect([c.kind, c.value], at).toEqual(['rupee', src.value]);
				if (src.type === 'armor') expect([c.kind, c.value], at).toEqual(['armor', src.armorTier]);
				if (src.type === 'shield') expect(c.kind, at).toBe(SHIELD_TIERS[src.shieldTier].reflect ? 'other' : 'shield');
				if ([src.type, src.item].includes('heartContainer')) expect(c.kind, at).toBe('heart');
				if (src.item === 'heartPiece') expect(c.kind, at).toBe('heartPiece');
				if (/[hH]ealPotion$/.test(src.item ?? '')) expect([c.kind, c.item], at).toEqual(['tool', src.item]);
				if (src.item === 'swiftBoots') expect(c.kind, at).toBe('boots');
				expect(out.sprites.sprites[c.sprite], at).toBeTruthy();
				expect(out.sprites.palettes[c.palette], at).toBeTruthy();
			}
			const byKill = Object.keys(st.showConditions ?? {}).filter((k) => {
				const [r, c] = k.split(',');
				return st.showConditions[k].trigger === 'killAll' && ['>', 'B', 'K'].includes(st.tiles[r]?.[c]);
			});
			const enemies = st.tiles.flat().filter((t) => ENEMY_META[t]);
			// 敵の居ない部屋に全滅の条件があると、iPhone 版では永久に現れない（倒した瞬間にだけ見るため）
			if (byKill.length) expect(enemies.length, id).toBeGreaterThan(0);
			const all = enemies.every((t) => out.combat.enemies[t]);
			expect(out.chests.killAll[id] ?? [], id).toEqual(all ? byKill : []);
			if (all && byKill.length) rooms++;
		}
	}
	expect([count.bombBag, count.rupee > 150, count.heart > 15, count.heartPiece, count.armor > 2, count.shield, count.boots, count.tool > 40, count.other > 20, rooms > 40]).toEqual([3, true, true, 8, true, 1, 1, true, true, true]);
	expect(out.combat.armors).toMatchObject(ARMOR_TIERS.map((t) => ({ name: t.name, def: BASE_DEF + t.def, pal: t.pal })));
	for (const a of out.combat.armors) expect(out.sprites.sprites[a.sprite] && out.sprites.palettes[a.pal], a.name).toBeTruthy();
	expect(out.combat.shields).toEqual(SHIELD_TIERS.map((t) => ({ name: t.name, pal: t.pal })));
	for (const id of ['healPotion', 'bigHealPotion']) {
		const t = out.combat.tools[id];
		expect([t.name, t.heal, t.max], id).toEqual([ITEM_META[id].name, ITEM_META[id].healAmount, ITEM_STACK_MAX[id]]);
		expect(out.sprites.sprites[t.sprite] && out.sprites.palettes[t.pal], id).toBeTruthy();
	}
	expect(out.combat.heartPiecesPerHeart).toBe(HEART_PIECES_PER_HEART);
	for (const s of ['shield', 'shieldSide', 'shieldBack', 'chest']) expect(out.sprites.sprites[s], s).toBeTruthy();
});

test('⑨ ポーズ画面の地図が Web 版の描き方と同じ', () => {
	const withMap = Object.keys(out.map.layers).filter((k) => Object.values(out.map.layers[k].stages).some((st) => st.tiles.flat().includes(TILE.ITEM_DUNGEON_MAP)));
	expect(Object.keys(out.maps.layers).sort()).toEqual(withMap.sort());
	expect(withMap.length).toBe(10);
	expect([out.rules.mapItem, out.rules.compassItem]).toEqual([TILE.ITEM_DUNGEON_MAP, TILE.ITEM_COMPASS]);
	const passages = { open: 0, shut: 0 };
	for (const id of withMap) {
		const { stages, bossStage } = out.map.layers[id], got = out.maps.layers[id];
		expect(Object.keys(got.glance ?? got.rooms).sort(), id).toEqual(Object.keys(stages).sort());
		if (id === 'field') {
			for (const [sk, st] of Object.entries(stages)) {
				const want = st.tiles.flatMap((row, r) => row.map((t, c) => { const g = cellGlanceColor(st, r, c, t, id); return g.fg ?? g.base; }));
				expect(got.glance[sk].map((i) => out.maps.colors[i]), sk).toEqual(want);
			}
			continue;
		}
		expect(stages[got.boss], id).toBeTruthy();
		expect(got.boss).toBe(bossStage);
		const entrances = Object.keys(got.rooms).filter((k) => got.rooms[k].entrance);
		expect(entrances.sort(), id).toEqual([...layerEntranceStages(out.map, id)].sort());
		expect(entrances.length, id).toBeGreaterThan(0);
		// 辺の真ん中の2マス（縦の辺は行 4・5、横の辺は列 5・6）
		for (const [sk, room] of Object.entries(got.rooms)) {
			const [x, y] = sk.split(',').map(Number), t = stages[sk].tiles;
			const want = {
				right: !!stages[`${x + 1},${y}`] && !(t[4][11] === '#' && t[5][11] === '#'),
				down: !!stages[`${x},${y + 1}`] && !(t[9][5] === '#' && t[9][6] === '#'),
				left: !!stages[`${x - 1},${y}`] && !(t[4][0] === '#' && t[5][0] === '#'),
				up: !!stages[`${x},${y - 1}`] && !(t[0][5] === '#' && t[0][6] === '#'),
			};
			expect(room, `${id} ${sk}`).toMatchObject(want);
			for (const v of Object.values(want)) passages[v ? 'open' : 'shut']++;
		}
	}
	expect(passages.open > 100 && passages.shut > 50, JSON.stringify(passages)).toBe(true);
	for (const s of ['dmap', 'compass', 'heartQ1', 'heartQ2', 'heartQ3', 'swiftBoots']) expect(out.sprites.sprites[s], s).toBeTruthy();
});

// ⑩ 状態で絵が変わる物はコマ送りしない（Web 版 game/render-board.js はコマを状態で選ぶ）
test('⑩ レバー・ボタン・色スイッチ・燭台・ボスの口は始めの状態のコマで止まる', () => {
	const stillTiles = new Set([TILE.BUTTON, TILE.SWITCH, TILE.SWITCH_RED, TILE.SWITCH_BLUE, TILE.DOORWAY_BOSS]);
	// Web 版でコマを送っている絵（これ以外の複数コマの絵が盤面に増えたら、どちらかを決める）
	const moving = /^(tree|bush|water|frozenWater|frozenSluice|curseMist|mapEnter|doorway|key|princess|npc[A-Za-z]*|heroD)(@.*)?$/;
	const seen = new Set();
	let lit = 0;
	for (const [id, st] of Object.entries(out.cells.stages)) {
		const [layerKey, stageKey] = id.split('/');
		const src = out.map.layers[layerKey].stages[stageKey];
		const litKeys = new Set(src.initLitTorches ?? []);
		for (let r = 0; r < st.rows; r++) {
			for (let c = 0; c < st.cols; c++) {
				const look = out.cells.looks[st.cells[r][c]];
				if (!look.obj) continue;
				const tile = src.tiles[r][c];
				const at = `${id} ${r},${c}`;
				if (tile === TILE.TORCH) {
					const want = litKeys.has(`${r},${c}`) ? [1, 2] : [0];
					if (want.length === 2) lit++;
					expect(look.objFrames, at).toEqual(want);
					seen.add(tile);
				} else if (stillTiles.has(tile)) {
					expect(look.objFrames, at).toEqual([0]);
					seen.add(tile);
				} else {
					expect(look.objFrames, at).toBeUndefined();
					if (out.sprites.sprites[look.obj[0]].frames.length > 1) expect(look.obj[0], at).toMatch(moving);
				}
			}
		}
	}
	// 調べた物が実際に盤面にあること（0 件で素通りしない）
	expect([...seen].sort()).toEqual([TILE.TORCH, ...stillTiles].sort());
	expect(lit).toBeGreaterThan(5);
});

// ⑪ 鍵扉には開いた絵が付く（Web 版 game/render-board.js の DOOR の分岐と同じ選び方・段19）
test('⑪ 鍵扉には開いた絵が付き、ほかの物には付かない', () => {
	expect(out.rules.keyItem).toBe(TILE.KEY);
	const seen = new Set();
	for (const [id, st] of Object.entries(out.cells.stages)) {
		const [layerKey, stageKey] = id.split('/');
		const src = out.map.layers[layerKey].stages[stageKey];
		for (let r = 0; r < st.rows; r++) for (let c = 0; c < st.cols; c++) {
			const look = out.cells.looks[st.cells[r][c]];
			const at = `${id} ${r},${c}`;
			if (src.tiles[r][c] === TILE.TIDE_GATE) continue;   // 水門の枠は ⑫
			if (src.tiles[r][c] !== TILE.DOOR) { expect(look.openObj, at).toBeUndefined(); continue; }
			const [spr, pal, flip] = look.obj;
			expect(look.openObj, at).toEqual([{ door: 'doorOpen', doorL: 'doorLopen' }[spr], pal, ...(flip ? [1] : [])]);
			expect(out.sprites.sprites[look.openObj[0]], at).toBeTruthy();
			seen.add(`${spr}${flip ? '!' : ''}`);
		}
	}
	expect([...seen].sort()).toEqual(['door', 'doorL', 'doorL!']);
});

// ⑫ スイッチ類と門（段21）
test('⑫ 門の開いた姿とスイッチのつながり・スイッチで現れる物が元のデータと同じ', () => {
	expect(out.rules.switches).toEqual({
		button: TILE.BUTTON, lever: TILE.SWITCH, gate: TILE.GATE, tide: TILE.TIDE_GATE,
		red: TILE.SWITCH_RED, blue: TILE.SWITCH_BLUE, gateRed: TILE.GATE_RED, gateBlue: TILE.GATE_BLUE,
	});
	const gates = [TILE.GATE, TILE.TIDE_GATE, TILE.GATE_RED, TILE.GATE_BLUE], on = [TILE.BUTTON, TILE.SWITCH];
	const count = { links: 0, appear: 0, openBase: 0, sluice: 0 };
	for (const [id, st] of Object.entries(out.cells.stages)) {
		const [layerKey, stageKey] = id.split('/');
		const src = out.map.layers[layerKey].stages[stageKey];
		const tileAt = (key) => { const [r, c] = key.split(','); return src.tiles[r]?.[c]; };
		// 始めの色を持つ画面ができたら、iPhone 版の SwitchLog にも始めの色が要る
		expect(src.initActiveColor, id).toBeUndefined();
		// iPhone 版は links を配列としてしか読めない
		expect(Array.isArray(src.links ?? []), id).toBe(true);
		for (const l of src.links ?? []) {
			expect(on, id).toContain(tileAt(l.switchId));
			expect(gates.slice(0, 2), id).toContain(tileAt(l.gateId));
			count.links++;
		}
		const want = {};
		for (const [key, cond] of Object.entries(src.showConditions ?? {})) {
			if (cond.trigger !== 'switchOn') continue;
			expect(on, id).toContain(tileAt(cond.switchId));
			want[key] = cond.switchId;
			count.appear++;
		}
		expect(out.chests.switchOn[id] ?? {}, id).toEqual(want);
		for (let r = 0; r < st.rows; r++) for (let c = 0; c < st.cols; c++) {
			const look = out.cells.looks[st.cells[r][c]], tile = src.tiles[r][c], at = `${id} ${r},${c}`;
			const floor = cellBaseColor(TILE.FLOOR, src.bgTiles?.[`${r},${c}`]);
			expect(look.openBase, at).toBe([...gates, TILE.BREAKABLE_WALL].includes(tile) && look.base !== floor ? floor : undefined);
			if (look.openBase) count.openBase++;
			if (tile !== TILE.TIDE_GATE) continue;
			const frozen = look.obj[1] === 'frozenTide';
			expect(look.openObj, at).toEqual(frozen ? ['sluiceFrame', 'frozenTide'] : undefined);
			if (frozen) count.sluice++;
		}
	}
	expect([count.links > 50, count.appear, count.openBase > 20, count.sluice > 10]).toEqual([true, 12, true, true]);
	for (const s of ['lever', 'button', 'switchRed', 'switchBlu']) expect(out.sprites.sprites[s].frames.length, s).toBe(2);
});

// ⑬ 押す石（段22）
test('⑬ 石の決まりと、床ボタン・石で現れる物が元のデータと同じ', () => {
	expect(out.rules.stones).toEqual({ tile: TILE.STONE, burr: TILE.BURR, stops: [TILE.SWITCH_RED, TILE.SWITCH_BLUE, TILE.CHEST], ice: TILE.ICE, lava: TILE.LAVA, mud: TILE.MUD, pushMs: C.STONE_PUSH_COOLDOWN_MS });
	const count = { allSwitchesOn: 0, stonesPlaced: 0, stones: 0 };
	for (const [id, st] of Object.entries(out.cells.stages)) {
		const [layerKey, stageKey] = id.split('/');
		const src = out.map.layers[layerKey].stages[stageKey];
		for (const trigger of ['allSwitchesOn', 'stonesPlaced']) {
			const want = Object.entries(src.showConditions ?? {}).filter(([, c]) => c.trigger === trigger).map(([key]) => key);
			expect(out.chests[trigger][id] ?? [], `${id} ${trigger}`).toEqual(want);
			// iPhone 版が隠して出せるのは宝箱・鍵・入口だけ
			for (const key of want) expect(out.enters.hidden[id], id).toContain(key);
			count[trigger] += want.length;
		}
		for (let r = 0; r < st.rows; r++) for (let c = 0; c < st.cols; c++) {
			if (src.tiles[r][c] !== TILE.STONE) continue;
			const look = out.cells.looks[st.cells[r][c]], at = `${id} ${r},${c}`;
			// 石は絵ごと動かす＝元のセルの平色が床の色でないと、動いた後に石の色が残る
			expect(look.obj, at).toEqual(['block', 'block']);
			expect(look.base, at).toBe(cellBaseColor(TILE.FLOOR, src.bgTiles?.[`${r},${c}`]));
			count.stones++;
		}
	}
	expect([count.allSwitchesOn, count.stonesPlaced, count.stones > 90]).toEqual([3, 10, true]);
	// 段22-2：沈んだ石の下に敷く絵・乗ると石が固まるセル
	expect(out.sprites.sprites.cooledCrust).toBeTruthy();
	for (const pal of ['cooledCrust', 'mireCrust']) expect(out.sprites.palettes[pal], pal).toEqual(PAL[pal]);
	expect(out.map.layers.dungeon_8.stages['2,4'].lockStonesAt).toEqual(['7,6', '8,6']);
});

// ⑭ 爆弾と壊せる壁・いがぐり（段23）
test('⑭ 爆弾の数値・壁が壊れると現れる物・いがぐりが Web 版と同じ', () => {
	const src = (f) => readFileSync(join(GAME_DIR, f), 'utf8');
	const bomb = ITEM_META.bomb;
	expect(out.combat.bomb).toEqual({ fuseMs: 2000, radius: bomb.aoeRadius, damage: bomb.damage });
	expect(src('game/projectile.js')).toContain(`fuseEnd: gameNow() + ${out.combat.bomb.fuseMs}`);
	expect(out.combat.tools.bomb).toEqual({ name: bomb.name, heal: 0, max: 8, first: bomb.defaultStack, placed: true, sprite: bomb.sprite, pal: bomb.pal });
	expect(out.combat.tools.healPotion).toMatchObject({ first: 1, placed: false });
	expect(src('game/game.js')).toContain(`maxBombs: ${out.combat.tools.bomb.max}`);
	expect(src('game/combat.js')).toContain(': bombCount  >= maxB ? 0 : bombCount  < maxB / 2 ? 4 : 2;');
	expect(src('game/game.js')).toContain('player.subItems.bomb.count = addStack(prev, 3, maxB);');
	expect([out.rules.bombItem, out.rules.breakable]).toEqual([TILE.ITEM_BOMB, TILE.BREAKABLE_WALL]);
	for (const s of ['bombItem', 'bombBag', 'burr']) expect(out.sprites.sprites[s] && out.sprites.palettes[s], s).toBeTruthy();

	const count = { walls: 0, burrs: 0, appear: 0, chests: 0, bags: 0, floor: 0 };
	for (const [id, st] of Object.entries(out.cells.stages)) {
		const [layerKey, stageKey] = id.split('/');
		const stage = out.map.layers[layerKey].stages[stageKey];
		// iPhone 版は壁の硬さを読まない＝爆弾で壊れない壁ができたら、ここで気づく
		for (const w of Object.values(stage.breakableWalls ?? {})) expect(w.breakDef ?? 1, id).toBeLessThanOrEqual(bomb.breakPower);
		const want = {};
		for (const [key, cond] of Object.entries(stage.showConditions ?? {})) {
			if (cond.trigger !== 'wallBroken') continue;
			const [r, c] = cond.wallId.split(',');
			expect(stage.tiles[r][c], id).toBe(TILE.BREAKABLE_WALL);
			expect(out.enters.hidden[id], id).toContain(key);
			want[key] = cond.wallId;
			count.appear++;
		}
		expect(out.chests.wallBroken[id] ?? {}, id).toEqual(want);
		for (const [key, c] of Object.entries(out.chests.stages[id] ?? {})) {
			const { item, count: n } = stage.chestContents[key];
			if (item === 'bomb') { expect([c.kind, c.item, c.value], id).toEqual(['tool', 'bomb', n ?? 1]); count.chests++; }
			if (item === 'bombBag') {
				expect([c.kind, c.value], id).toEqual(['bombBag', 8]);
				expect(src('game/player.js')).toContain(`player.maxBombs   = (player.maxBombs   ?? 8) + ${c.value}`);
				count.bags++;
			}
		}
		for (let r = 0; r < st.rows; r++) for (let c = 0; c < st.cols; c++) {
			const look = out.cells.looks[st.cells[r][c]], tile = stage.tiles[r][c], at = `${id} ${r},${c}`;
			if (tile === TILE.ITEM_BOMB) count.floor++;
			if (tile === TILE.BREAKABLE_WALL) { expect(look.obj, at).toEqual(['breakableWall', 'breakableWall']); count.walls++; }
			if (tile !== TILE.BURR) continue;
			expect(look.obj, at).toEqual(['burr', 'burr']);
			expect(look.base, at).toBe(cellBaseColor(TILE.FLOOR, stage.bgTiles?.[`${r},${c}`]));
			count.burrs++;
		}
	}
	expect(count).toEqual({ walls: 49, burrs: 8, appear: 2, chests: 4, bags: 3, floor: 7 });
});

// ⑮ ブーメラン（段24）
test('⑮ ブーメランの段階・気絶の長さ・宝箱が Web 版と同じ', () => {
	expect(out.combat.boomerang).toEqual({
		stunMs: C.BOOMERANG_STUN_MS,
		tiers: BOOMERANG_TIERS.map((t) => ({ name: t.name, atk: t.atk, speed: t.speed, range: t.maxRange, pal: t.pal })),
	});
	for (const t of out.combat.boomerang.tiers) expect(out.sprites.palettes[t.pal], t.name).toBeTruthy();
	expect(out.combat.tools.boomerang).toMatchObject({ name: BOOMERANG_TIERS[0].name, max: 1, placed: false, sprite: 'boomerang', pal: 'boomerang' });
	// iPhone 版は弱点・打ち返し・気絶しない敵をまだ読まない＝そういう敵を移したら、ここで気づく
	for (const tile of Object.keys(out.combat.enemies)) {
		const m = ENEMY_META[tile];
		expect(['boomerang', 'bomb'], tile).not.toContain(m.weakness?.type);
		expect([m.reflectsProjectiles ?? false, m.meleeOnly ?? false, m.stunnable ?? !m.isBoss], tile).toEqual([false, false, true]);
	}
	const got = [];
	for (const [id, chests] of Object.entries(out.chests.stages)) {
		const [layerKey, stageKey] = id.split('/');
		const stage = out.map.layers[layerKey].stages[stageKey];
		// 床に置いたブーメランは拾う決まりを移していない＝置いたら、ここで気づく
		expect(stage.tiles.flat(), id).not.toContain(TILE.ITEM_BOOMERANG);
		for (const [key, c] of Object.entries(chests)) {
			const src = stage.chestContents[key];
			if (src.type === 'boomerang' || src.item === 'boomerang') expect(c.kind, id).toBe('boomerang');
			if (c.kind === 'boomerang') got.push([id, c.value]);
		}
	}
	expect(got.sort()).toEqual([['dark_tower/2,5', 2], ['dungeon_2/1,1', 0], ['field/12,19', 1]]);
});
