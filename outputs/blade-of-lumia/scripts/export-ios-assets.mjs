// キュー120 段1：iPhone の移植版（ios/BladeOfLumia）へ渡す素材を書き出す。
//
// 何を書き出すか：
//   ① map.json     … マップ（work/blade-of-lumia.json）に、ゲームが読み込み時にかける
//                    liftGroundTiles（tiles 層の地面を下地へ）をかけた後の姿。iPhone 版の
//                    動き（通れるか・画面の移り先）はこれを読む。
//   ② cells.json   … 画面ごと・セルごとの「何を描くか」。shared/cell-appearance.js の
//                    describeCell（1セルの見た目の単一の真実）の答えをそのまま写す＝
//                    地面のつなぎ目・肌・変種の選び方を Swift へ移さない（二重に持たない）。
//   ④ rules.json   … 歩けるかの決まり（game/passable.js の tilePassable の「状態の無い」部分）。
//                    徒歩で立てないタイル（shared/tiles.js FOOT_SOLID_TILES）・始めは閉じている
//                    開閉タイル（statefulTileClosed に空の状態を渡した答え）・鍵扉・水。
//                    Swift 側に集合を手で写さない（写すと片方だけ直して食い違う）。
//   ⑤ combat.json … 戦いの数値（段7）。iPhone 版へ移し終えた敵（IOS_ENEMIES）の ENEMY_META・体当たりの
//                    間合いと時間・無敵時間・勇者の始めの体力・剣のティアの攻撃力。Swift に数値を写さない。
//   ⑥ talks.json … 人・看板・石碑・店の会話（段13）。「版」の並び（優先順）は配列で渡す
//                    ＝Swift の辞書は JSON のキーの順を持たないため。どの版が成り立つかは iPhone 版が見る。
//   ⑦ enters.json … 入口（'>'）の行き先と、条件がそろうまで見えない物のセル（段14）。行き先は
//                    shared/exits.js が解決した答え＝id の対応づけを Swift へ移さない。
//   ⑧ chests.json … 宝箱の中身と、敵の全滅で現れる物のセル（段16）。iPhone 版にまだ無い道具の宝箱は
//                    ready = false（開けずに残す）＝道具を移した段で CHEST_KIND を足すと開くようになる。
//   ⑨ maps.json … ポーズ画面の地図（段18）。field＝1マス1点の見取り図の色（shared/cell-appearance.js の
//                    cellGlanceColor の答え）・ダンジョン＝部屋ごとの通路の口と入口の印・ボスの部屋。
//   ③ sprites.json … 絵（SPRITES）とパレット（PAL）。フレームはパレット番号の格子を
//                    1文字ずつ（0-9a-z＝36 色まで）並べた文字列にする。iPhone 版は起動時に
//                    これから SKTexture を作る（画像にしない＝パレット違いを同じ格子に当てられる）。
//
// 出力先は ios/BladeOfLumia/Generated/（生成物＝git に入れない）。
// 使い方：node outputs/blade-of-lumia/scripts/export-ios-assets.mjs [出力先]

import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describeCell, cellGlanceColor, cellBaseColor } from '../shared/cell-appearance.js';
import { liftGroundTiles } from '../shared/ground-layer.js';
import { SPRITES, PAL } from '../shared/sprites.js';
import { TILE, FOOT_SOLID_TILES } from '../shared/tiles.js';
import { STATEFUL_TILES, statefulTileClosed } from '../game/passable.js';
import { SWORD_TIERS, BASE_ATK, RUPEE_VALUE, ARMOR_TIERS, BASE_DEF, SHIELD_TIERS, HEART_PIECES_PER_HEART, ITEM_META, ITEM_STACK_MAX, BOOMERANG_TIERS } from '../shared/items.js';
import { ENEMY_META, PROJECTILE_SPRITE } from '../shared/enemies.js';
import { NPC_SPRITE_MAP, NPC_DEFAULT_DIALOG } from '../shared/npcs.js';
import { READABLE_SIGN_TILES } from '../shared/tiles.js';
import { variantOptions, readEntryVariants } from '../shared/dialog-variants.js';
import { normalizeDialogMarks, MARK_KINDS, MARK_DIST_BANDS, FIELD_MAP_MARK } from '../shared/marks.js';
import { buildExitRegistry, resolveExit, layerEntranceStages } from '../shared/exits.js';
import { UI_ICON, iconInk, rewardIconKey, tierIconSpec } from '../shared/ui-icons.js';
import {
	TICK_MS, INVINCIBLE_MS, HP_PER_HEART, SWORD_REACH, MELEE_FREEZE_MS,
	SLAM_RANGE, SLAM_WINDUP_MS, SLAM_COOLDOWN_MS, RESPAWN_MOVES, BOOMERANG_STUN_MS,
	ENEMY_DROP_RATE, ENEMY_DROP_WEIGHTS, BUSH_DROP_RATES, FLOOR_DROP_LIFE_MS, DROP_OFFSETS, STONE_PUSH_COOLDOWN_MS,
} from '../game/constants.js';

const HERE = dirname(fileURLToPath(import.meta.url));
const GAME_DIR = resolve(HERE, '..');
const REPO_DIR = resolve(GAME_DIR, '../..');
const OUT_DIR = resolve(process.argv[2] ?? join(REPO_DIR, 'ios/BladeOfLumia/Generated'));

// 検証専用の層（テストの試し場）は遊ぶ人に見せない＝iPhone 版へ持っていかない
const SKIP_LAYERS = new Set(['test_mechanics']);

// iPhone 版へ動きを移し終えた敵。ここに無い敵は iPhone 版では出ない（絵だけ置くと動かない的になる）
const IOS_ENEMIES = [TILE.PATROL, TILE.CHASER, TILE.SENTRY, TILE.BAT_SWARM];

const map = JSON.parse(readFileSync(join(GAME_DIR, 'work/blade-of-lumia.json'), 'utf8'));
for (const k of SKIP_LAYERS) delete map.layers[k];
liftGroundTiles(map);

// ── ② セルの描き方 ────────────────────────────────────────────
// 1枚の絵＝[スプライト名, パレット名, 左右反転]。同じ見た目のセルは1つにまとめ、
// 画面はその番号の格子で持つ（7万セルのうち見た目の種類はずっと少ない）。
const looks = [];
const lookIndex = new Map();
const usedSprites = new Set();
const usedPals = new Set();

function part(spr, pal, flipX = false) {
	usedSprites.add(spr);
	usedPals.add(pal);
	return flipX ? [spr, pal, 1] : [spr, pal];
}

function connectParts(conn) {
	if (!conn) return null;
	usedPals.add(conn.pal);
	return {
		sprs: conn.sprs.map((s) => part(s, conn.pal)),
		// 不透明な部品（橋・空・穴・壁）はセルをパレットの 2 番の色で塗ってから重ねる
		// （game/render-board.js の drawConnectTile と同じ）
		fill: conn.opaque ? (PAL[conn.pal]?.[2] ?? null) : null,
	};
}

// 状態で絵が決まる物（game/render-board.js が始めの状態のコマを1枚だけ描く）。色スイッチの
// 始めの色は無し（どの画面も initActiveColor を持たない）・ボスの口は開いた姿＝どれもコマ 0。
const STILL_TILES = new Set([TILE.BUTTON, TILE.SWITCH, TILE.SWITCH_RED, TILE.SWITCH_BLUE, TILE.DOORWAY_BOSS]);
// 回すコマの並び（undefined＝全コマ）。燭台は消灯がコマ 0 で静止・点灯はコマ 1,2 を回す
function objFramesOf(st, r, c) {
	const tile = st.tiles[r][c];
	if (tile === TILE.TORCH) return st.initLitTorches?.includes(`${r},${c}`) ? [1, 2] : [0];
	return STILL_TILES.has(tile) ? [0] : undefined;
}

// 開いた鍵扉の絵（game/render-board.js の DOOR の分岐：横に連なった扉は doorLopen・単独は doorOpen。反転は閉じた絵と同じ）
// 干上がった水門（凍った肌の潮ゲート）は枠だけ残る（同 TIDE_GATE の分岐）
function openObjOf(d, tile) {
	if (tile === TILE.TIDE_GATE && d.obj?.skin === 'frozen') return part('sluiceFrame', 'frozenTide');
	if (tile !== TILE.DOOR) return undefined;
	return part(d.obj.spr === 'doorL' ? 'doorLopen' : 'doorOpen', d.obj.pal, d.obj.flipX);
}

// 開いた門の平色＝床（同 setCellClass：閉じている間だけ門・水の色が付く）。同じ色なら渡さない
// 壊れた壁の跡も床（段23）
const GATE_TILES = new Set([TILE.GATE, TILE.TIDE_GATE, TILE.GATE_RED, TILE.GATE_BLUE, TILE.BREAKABLE_WALL]);
function openBaseOf(d, tile) {
	const open = cellBaseColor(TILE.FLOOR, d.bgTile);
	return GATE_TILES.has(tile) && open !== d.baseColor ? open : undefined;
}

function lookOf(d, objFrames, openObj, openBase) {
	const look = {
		base: d.baseColor,
		ground: d.ground ? part(d.ground.spr, d.ground.pal) : null,
		groundConnect: connectParts(d.groundConnect),
		objConnect: connectParts(d.objConnect),
		// 敵・プレイヤー（role='entity'）は盤面に描かない＝iPhone 版も実体として別に描く
		obj: d.obj && d.obj.role !== 'entity' ? part(d.obj.spr, d.obj.pal, d.obj.flipX) : null,
		// 状態で絵が変わる物（宝箱・扉など）は基本形を描き、状態は iPhone 版の分岐が持つ
		stateful: d.obj?.role === 'stateful' ? 1 : 0,
		objFrames,
		openObj,
		openBase,
	};
	const key = JSON.stringify(look);
	let i = lookIndex.get(key);
	if (i === undefined) {
		i = looks.length;
		looks.push(look);
		lookIndex.set(key, i);
	}
	return i;
}

const stages = {};
for (const [layerKey, layer] of Object.entries(map.layers)) {
	for (const [stageKey, st] of Object.entries(layer.stages ?? {})) {
		const grid = [];
		for (let r = 0; r < st.rows; r++) {
			const row = [];
			for (let c = 0; c < st.cols; c++) {
				const d = describeCell(st, r, c, undefined, layerKey);
				row.push(lookOf(d, objFramesOf(st, r, c), openObjOf(d, st.tiles[r][c]), openBaseOf(d, st.tiles[r][c])));
			}
			grid.push(row);
		}
		stages[`${layerKey}/${stageKey}`] = { rows: st.rows, cols: st.cols, cells: grid };
	}
}

// プレイヤーと剣は盤面の記述に出てこない（entity）∴名前で足す（段4〜6 で使う）
for (const name of Object.keys(SPRITES)) {
	if (/^hero/.test(name) || /^sword/i.test(name)) usedSprites.add(name);
}
usedPals.add('hero');
// 構えた剣の色＝剣のティアのパレット（game/combat.js drawSwordHeld の `tier.pal ?? 'sword'`）
usedPals.add('sword');
for (const t of SWORD_TIERS) usedPals.add(t.pal);
// 敵と HUD のハート（段7）
for (const t of IOS_ENEMIES) part(ENEMY_META[t].sprite, ENEMY_META[t].pal);
// 騎士が投げる槍（段12）。パレットは絵と同じ名前（game/projectile.js createProjEl）
part(PROJECTILE_SPRITE.spear, PROJECTILE_SPRITE.spear);
for (const h of ['heart', 'heartHalf', 'heartEmpty']) part(h, h);
// 落とし物・財布・知らせの絵（段10）
part('rupee', 'rupee');
part('rupee', 'rupeeBlue');
part('bush', 'bush');
// 鍵の数と知らせの絵（段19）
part('key', 'key');

// 溶岩・底なし沼に沈んだ石の下に敷く絵（段22-2・game/render-board.js の lavaCooledAt の分岐）
part('cooledCrust', 'cooledCrust');
part('cooledCrust', 'mireCrust');

// いがぐりを押そうとしたときの知らせの絵（段23）
part('burr', 'burr');

// 未読の目的地の吹き出し（段13）
part('markBubble', 'markBubble');

// ポーズ画面（段18）：地図・コンパス・かけらの集まり具合・疾風の靴
for (const key of ['map', 'compass', 'heartQ1', 'heartQ2', 'heartQ3', 'swiftBoots']) part(UI_ICON[key].spr, UI_ICON[key].pal);
const gearIcon = (kind, tier) => {
	const { spr, pal } = tierIconSpec(kind, tier);
	part(spr, pal);
	return { sprite: spr, pal };
};
const armorTiers = ARMOR_TIERS.map((t, i) => ({ name: t.name, def: BASE_DEF + t.def, ...gearIcon('armor', i) }));

// ── ⑧ 宝箱 ────────────────────────────────────────────────────
// 盾を持った勇者の絵（段16）。形は段階で共通・色だけ替わる
for (const s of ['shield', 'shieldSide', 'shieldBack']) for (const t of SHIELD_TIERS) part(s, t.pal);
part('chest', 'chest');
// 中身 → iPhone 版の種類と値。null＝iPhone 版にまだ無い物
// iPhone 版で使える道具（段17＝回復薬・段23＝爆弾・段24＝ブーメラン）。ほかの道具は、使い方を移した段でここに足す
const IOS_TOOLS = ['healPotion', 'bigHealPotion', 'bomb', 'boomerang'];
// 爆弾を持てる数の始めと、爆弾袋1つで増える数（game/game.js の maxBombs・game/player.js giveSubItem の bombBag。
// export されていない∴ spec で突き合わせる）
const BOMB_MAX = 8, BOMB_BAG_ADDS = 8;
function chestReward(content) {
	const { type } = content, item = type === 'item' ? content.item : null;
	if (type === 'rupee') return ['rupee', content.value];
	if (type === 'heartContainer' || item === 'heartContainer') return ['heart', 0];
	if (item === 'heartPiece') return ['heartPiece', 0];
	// 木・銀・星の段階（shared/items.js BOOMERANG_TIERS）。段階の書いていない物は木
	if (item === 'boomerang' || type === 'boomerang') return ['boomerang', content.boomerangTier ?? 0];
	if (IOS_TOOLS.includes(item)) return ['tool', content.count ?? 1];
	if (item === 'bombBag') return ['bombBag', BOMB_BAG_ADDS];
	if (item === 'swiftBoots') return ['boots', 0];
	if (type === 'armor') return ['armor', content.armorTier ?? 0];
	// 打ち返す盾（鉄・ミラー）は、打ち返しを移すまで渡さない
	if (type === 'shield' && !SHIELD_TIERS[content.shieldTier ?? 0].reflect) return ['shield', content.shieldTier ?? 0];
	return null;
}
const chestStages = {};
for (const [layerKey, layer] of Object.entries(map.layers)) {
	for (const [stageKey, st] of Object.entries(layer.stages ?? {})) {
		for (const [key, content] of Object.entries(st.chestContents ?? {})) {
			const [r, c] = key.split(',').map(Number);
			if (st.tiles[r]?.[c] !== TILE.CHEST) continue;
			const got = chestReward(content);
			const icon = UI_ICON[rewardIconKey(content)];
			const [sprite, palette] = part(icon.spr, PAL[icon.pal] ? icon.pal : icon.spr);
			const tierName = { weapon: SWORD_TIERS[content.swordTier ?? 0], shield: SHIELD_TIERS[content.shieldTier ?? 0] }[content.type]?.name;
			(chestStages[`${layerKey}/${stageKey}`] ??= {})[key] = {
				kind: got?.[0] ?? 'other', value: got?.[1] ?? 0, ready: !!got,
				name: content.name ?? ITEM_META[content.item]?.name ?? tierName ?? '', sprite, palette,
				...(got?.[0] === 'tool' && { item: content.item }),
			};
		}
	}
}

// ── ⑥ 会話 ────────────────────────────────────────────────────
// 盤面に人・読める立て物が居るセルだけを渡す（居ないセルの会話データは Web 版でも使わない）。
const asKeys = (v) => [].concat(v ?? []).filter((k) => typeof k === 'string' && k);
const talkOptions = variantOptions(map);
const talkIcons = {};
// 本文の `{{key}}` の絵。箱でなく不透明な所だけを切り出す（shared/ui-icons.js iconCanvas の既定と同じ）
function collectIcons(lines) {
	for (const [, key] of lines.join('').matchAll(/\{\{([a-zA-Z]+)\}\}/g)) {
		const it = UI_ICON[key];
		if (!it) throw new Error(`会話の絵が無い: ${key}`);
		const [sprite, palette] = part(it.spr, PAL[it.pal] ? it.pal : it.spr);
		const ink = iconInk(it.spr);
		talkIcons[key] = { sprite, palette, r: ink.r0, c: ink.c0, w: ink.w, h: ink.h };
	}
	return lines;
}
// 教える目的地。行き先の画面が無い印は、読んでも記されない＝印が消えなくなる∴落とす（ui.js unreadMarkKindAt と同じ）
const marksOf = (mark, layerKey) => normalizeDialogMarks(mark, layerKey)
	.filter((m) => map.layers[m.layer]?.stages?.[m.stage]);
const talks = {};
for (const [layerKey, layer] of Object.entries(map.layers)) {
	for (const [stageKey, st] of Object.entries(layer.stages ?? {})) {
		const here = {};
		st.tiles.forEach((row, r) => row.forEach((tile, c) => {
			const key = `${r},${c}`;
			const isSign = READABLE_SIGN_TILES.has(tile);
			if (!isSign && !NPC_SPRITE_MAP[tile]) return;
			if (tile === TILE.NPC_SHOP && st.shopData?.[key]) {
				here[key] = { kind: 'shop', name: st.shopData[key].name ?? '', lines: [], marks: [], intro: [], variants: [], showWhen: [], hideWhen: [] };
				return;
			}
			const e = isSign
				? st.signData?.[key] ?? st.npcData?.[key] ?? { name: '看板', lines: ['（何も書かれていない）'] }
				: st.npcData?.[key] ?? NPC_DEFAULT_DIALOG[tile];
			here[key] = {
				kind: isSign ? 'sign' : 'npc',
				name: e.name ?? '',
				lines: collectIcons(e.lines ?? ['…']),
				marks: marksOf(e.mark, layerKey),
				intro: isSign ? [] : collectIcons(e.introLines ?? []),
				variants: readEntryVariants(e, talkOptions)
					.map((v) => ({ key: v.key, lines: collectIcons(v.lines), marks: v.mark ? marksOf(v.mark, layerKey) : null })),
				showWhen: isSign ? [] : asKeys(e.showWhen),
				hideWhen: isSign ? [] : asKeys(e.hideWhen),
			};
		}));
		if (Object.keys(here).length) talks[`${layerKey}/${stageKey}`] = here;
	}
}

// ── ③ 絵とパレット ────────────────────────────────────────────
const DIGITS = '0123456789abcdefghijklmnopqrstuvwxyz';
function encodeFrame(frame) {
	let s = '';
	for (const row of frame) {
		for (const v of row) {
			if (!(v >= 0 && v < DIGITS.length)) throw new Error(`パレット番号が 0〜35 の外: ${v}`);
			s += DIGITS[v];
		}
	}
	return s;
}

const sprites = {};
for (const name of [...usedSprites].sort()) {
	const frames = SPRITES[name];
	if (!frames) throw new Error(`絵が無い: ${name}`);
	sprites[name] = { w: frames[0][0].length, h: frames[0].length, frames: frames.map(encodeFrame) };
}
const palettes = {};
for (const name of [...usedPals].sort()) {
	if (!PAL[name]) throw new Error(`パレットが無い: ${name}`);
	palettes[name] = PAL[name];
}

mkdirSync(OUT_DIR, { recursive: true });
const write = (file, obj) => {
	const text = JSON.stringify(obj);
	writeFileSync(join(OUT_DIR, file), text);
	return `${file} ${(text.length / 1024).toFixed(0)}KB`;
};
console.log(`出力先: ${OUT_DIR}`);
console.log(write('map.json', map));
console.log(write('cells.json', { version: 1, looks, stages }));
console.log(write('talks.json', {
	version: 1, icons: talkIcons, stages: talks,
	// 目的地の印（段18-2）：種類の色・距離の段（上限 null＝無限）・地図を拾ったら立つ村の印
	markColors: Object.fromEntries(Object.entries(MARK_KINDS).map(([k, v]) => [k, v.color])),
	markBands: MARK_DIST_BANDS.map((b) => ({ band: b.band, max: Number.isFinite(b.max) ? b.max : null })),
	fieldMapMark: FIELD_MAP_MARK,
}));
// ── ④ 歩けるかの決まり ────────────────────────────────────────
const rules = {
	version: 1,
	footSolid: [...FOOT_SOLID_TILES].sort(),
	// 状態が空（始めて入った画面）のとき閉じている開閉タイル＝門・壊せる壁・茂み・石など
	closedAtStart: [...STATEFUL_TILES].filter((t) => statefulTileClosed(t, '0,0', {})).sort(),
	door: TILE.DOOR,
	water: TILE.WATER,
	// 画面を移ったときの着地だけで壁になるタイル（game/game.js ARRIVAL_WALL_TILES のうち
	// FOOT_SOLID_TILES に無い物＝スイッチ類。部屋の中では踏めるが、境界に着地させない）
	arrivalWall: [TILE.SWITCH, TILE.SWITCH_RED, TILE.SWITCH_BLUE].sort(),
	// 剣で切れる茂み（game/combat.js cutBush。怨念のもやは剣がすり抜ける＝入れない）
	bush: TILE.BUSH,
	// 床に落ちている剣（game/player.js handleTileEvent の ITEM_SWORD）
	swordItem: TILE.ITEM_SWORD,
	// 床のルピー → 額面（同 ITEM_RUPEE / ITEM_RUPEE_LARGE・段10）
	rupeeItems: { [TILE.ITEM_RUPEE]: RUPEE_VALUE.rupee, [TILE.ITEM_RUPEE_LARGE]: RUPEE_VALUE.rupeeBlue },
	// 床の回復薬 → 道具の id（同 ITEM_HEAL_POTION / ITEM_BIG_HEAL_POTION・段17）
	potionItems: { [TILE.ITEM_HEAL_POTION]: 'healPotion', [TILE.ITEM_BIG_HEAL_POTION]: 'bigHealPotion' },
	// 床の爆弾（同 FLOOR_STACK_TILES）と、爆弾で壊れる壁（段23）
	bombItem: TILE.ITEM_BOMB,
	breakable: TILE.BREAKABLE_WALL,
	// 床の地図・コンパス（game/player.js pickDungeonItem・段18）
	mapItem: TILE.ITEM_DUNGEON_MAP,
	compassItem: TILE.ITEM_COMPASS,
	// 床の鍵（game/player.js handleTileEvent の KEY・段19）
	keyItem: TILE.KEY,
	// スイッチ類と門（段21・決まりは iPhone 版の Switches.swift）
	switches: {
		button: TILE.BUTTON, lever: TILE.SWITCH, gate: TILE.GATE, tide: TILE.TIDE_GATE,
		red: TILE.SWITCH_RED, blue: TILE.SWITCH_BLUE, gateRed: TILE.GATE_RED, gateBlue: TILE.GATE_BLUE,
	},
	// 押す石（段22・決まりは iPhone 版の Stones.swift）。stops＝歩けるけれど石は入れない（game/player.js stoneCanEnter）
	// burr＝いがぐり（手では押せず、爆風で転がる・段23）
	stones: { tile: TILE.STONE, burr: TILE.BURR, stops: [TILE.SWITCH_RED, TILE.SWITCH_BLUE, TILE.CHEST], ice: TILE.ICE, lava: TILE.LAVA, mud: TILE.MUD, pushMs: STONE_PUSH_COOLDOWN_MS },
	// 飛ぶ物を止めるタイル（game/projectile.js isTilePassableForProj・壊れた壁の跡は通す）
	shotWalls: [TILE.WALL, TILE.BREAKABLE_WALL],
	// 飛ぶ敵が越えるタイル（game/passable.js enemyTilePassable の 'air'・段15）。壁・木・穴・閉じた門は越えない
	airOver: [TILE.WATER, TILE.LAVA, TILE.SKY],
};
console.log(write('rules.json', rules));
// ── ⑦ 入口 ────────────────────────────────────────────────────
// 条件（showConditions）がそろうまで描かれない物（game/render-board.js）。iPhone 版にある条件は全滅（段16・下の killAll）・スイッチ（段21・switchOn）・床ボタンと石（段22・allSwitchesOn と stonesPlaced）・壊れた壁（段23・wallBroken）＝ほかはずっと隠れる。
// 穴・床に付いた条件は「橋が架かる」などで、始めの見た目は変わらない＝ここに入れない
const APPEARING_TILES = new Set([TILE.MAP_ENTER, TILE.CHEST, TILE.KEY]);
const registry = buildExitRegistry(map);
const enterStages = {};
const hidden = {};
// 敵の全滅で現れる物。iPhone 版に移していない敵が居る部屋は渡さない＝居ないことになっていて、戦わずに現れてしまう
const killAll = {};
// スイッチが入ると現れる物 → そのスイッチ（段21）
const switchOn = {};
// 壁が壊れると現れる物 → その壁（段23）
const wallBroken = {};
// 全部の床ボタンが入る・全部の床ボタンに石が載ると現れる物（段22）
const byButtons = { allSwitchesOn: {}, stonesPlaced: {} };
for (const [layerKey, layer] of Object.entries(map.layers)) {
	for (const [stageKey, st] of Object.entries(layer.stages ?? {})) {
		const id = `${layerKey}/${stageKey}`;
		const tileAt = (key) => { const [r, c] = key.split(',').map(Number); return st.tiles[r]?.[c]; };
		// データだけ残っていて '>' が無いセルと、行き先の無い入口（着くだけ）は、Web 版でも動かない
		for (const key of Object.keys(st.mapEnters ?? {})) {
			const to = resolveExit(map, layerKey, stageKey, key, registry)?.resolved;
			if (tileAt(key) !== TILE.MAP_ENTER || !to) continue;
			(enterStages[id] ??= {})[key] = { layer: to.layer, stage: to.stage, row: to.row, col: to.col };
		}
		const cells = Object.keys(st.showConditions ?? {}).filter((key) => APPEARING_TILES.has(tileAt(key)));
		if (cells.length) hidden[id] = cells;
		const byKill = cells.filter((key) => st.showConditions[key].trigger === 'killAll');
		if (byKill.length && st.tiles.flat().every((t) => !ENEMY_META[t] || IOS_ENEMIES.includes(t))) killAll[id] = byKill;
		for (const key of cells) {
			const c = st.showConditions[key];
			if (c.trigger === 'switchOn') (switchOn[id] ??= {})[key] = c.switchId;
			if (c.trigger === 'wallBroken') (wallBroken[id] ??= {})[key] = c.wallId;
			if (byButtons[c.trigger]) (byButtons[c.trigger][id] ??= []).push(key);
		}
	}
}
// cooldownMs＝着いた直後に入り直さない時間（game/game.js mapEnterCooldownUntil の 1500。export されていない∴ spec で突き合わせる）
console.log(write('enters.json', { version: 1, cooldownMs: 1500, stages: enterStages, hidden }));
console.log(write('chests.json', { version: 1, stages: chestStages, killAll, switchOn, wallBroken, ...byButtons }));
// ── ⑨ ポーズ画面の地図 ────────────────────────────────────────
// 地図が床に落ちている層だけ＝ほかの層では地図が手に入らない。
const glanceColors = [];
const glanceIndex = new Map();
function glanceColor(css) {
	if (!glanceIndex.has(css)) { glanceIndex.set(css, glanceColors.length); glanceColors.push(css); }
	return glanceIndex.get(css);
}
const layerMaps = {};
for (const [layerKey, layer] of Object.entries(map.layers)) {
	const all = Object.entries(layer.stages ?? {});
	if (!all.some(([, st]) => st.tiles.flat().includes(TILE.ITEM_DUNGEON_MAP))) continue;
	// 見取り図は field だけ（game/ui.js GLANCE_MAP_LAYERS）
	if (layerKey === 'field') {
		layerMaps[layerKey] = { title: 'ルミア地方の地図', glance: Object.fromEntries(all.map(([sk, st]) => [sk, st.tiles.flatMap((row, r) => row.map((t, c) => {
			const { base, fg } = cellGlanceColor(st, r, c, t, layerKey);
			return glanceColor(fg ?? base);
		}))])) };
		continue;
	}
	const entrances = layerEntranceStages(map, layerKey, registry);
	layerMaps[layerKey] = {
		title: 'ダンジョンマップ',
		boss: layer.bossStage ?? null,
		rooms: Object.fromEntries(all.map(([sk, { tiles: t }]) => {
			const [x, y] = sk.split(',').map(Number);
			// 隣に部屋があり、その辺の真ん中の2マスのどちらかが壁でなければ通路の口を描く（game/ui.js renderPauseRoomMap と同じ）
			const open = (dx, dy, ...cells) => !!layer.stages[`${x + dx},${y + dy}`] && cells.some(([r, c]) => t[r][c] !== TILE.WALL);
			return [sk, {
				right: open(1, 0, [4, 11], [5, 11]), down: open(0, 1, [9, 5], [9, 6]),
				left: open(-1, 0, [4, 0], [5, 0]), up: open(0, -1, [0, 5], [0, 6]),
				entrance: entrances.has(sk),
			}];
		})),
	};
}
console.log(write('maps.json', { version: 1, colors: glanceColors, layers: layerMaps }));
// ── ⑤ 戦いの数値 ──────────────────────────────────────────────
const enemies = {};
for (const t of IOS_ENEMIES) {
	const m = ENEMY_META[t];
	// iPhone 版が知っている攻撃は体当たり（charge）と槍（spear）だけ＝他の攻撃の敵を足したら気づけるように止める
	const type = m.attack?.type;
	if (!['charge', 'spear'].includes(type) || m.attacks) throw new Error(`iPhone 版が知らない攻撃: ${t}`);
	// 歩き方は陸（指定なし）と飛行（air）だけを知っている
	if (![undefined, 'air'].includes(m.move)) throw new Error(`iPhone 版が知らない歩き方: ${t}`);
	enemies[t] = {
		name: m.name, hp: m.hp, atk: m.atk, def: m.def, speed: m.speed, sprite: m.sprite, pal: m.pal,
		roam: m.roam ?? null,
		flies: m.move === 'air', zigzag: m.zigzag ?? null, sideView: !!m.sideView,
		slam: type !== 'charge' ? null : {
			range: m.attack.range ?? SLAM_RANGE,
			windupMs: m.attack.windupMs ?? SLAM_WINDUP_MS,
			cooldownMs: m.attack.cooldown ?? SLAM_COOLDOWN_MS,
			freezeMs: m.attack.freezeMs ?? m.attackFreezeMs ?? MELEE_FREEZE_MS,
		},
		spear: type !== 'spear' ? null : {
			range: m.attack.range, cooldownMs: m.attack.cooldown, speed: m.attack.projectileSpeed,
			sprite: PROJECTILE_SPRITE.spear, pal: PROJECTILE_SPRITE.spear,
		},
	};
}
console.log(write('combat.json', {
	version: 1,
	tickMs: TICK_MS,
	invincibleMs: INVINCIBLE_MS,
	hpPerHeart: HP_PER_HEART,
	// 始めの体力＝ハート3つ（game/game.js の player の初期値 hp: 6。export されていない∴ spec で突き合わせる）
	heroMaxHp: 3 * HP_PER_HEART,
	swordReach: SWORD_REACH,
	// 剣の段階。atk＝持ったときの勇者の攻撃力（game/player.js equipSwordTier の BASE_ATK + tier.atk）・bonus＝剣の分だけ
	swords: SWORD_TIERS.map((t) => ({ name: t.name, atk: BASE_ATK + t.atk, bonus: t.atk, sprite: t.sprite, pal: t.pal })),
	// 防具の守りは「受けるダメージから引く数」・盾は正面で防ぐだけ（段16）
	armors: armorTiers,
	shields: SHIELD_TIERS.map((t) => ({ name: t.name, pal: t.pal })),
	heartPiecesPerHeart: HEART_PIECES_PER_HEART,
	// 道具（段17）：名前・回復の量・持てる数・始めて手に入れたときの数・床に置く道具か（使い切っても持ったまま）・絵
	tools: Object.fromEntries(IOS_TOOLS.map((id) => {
		const { name, type, healAmount, defaultStack, sprite, pal } = ITEM_META[id];
		const [s, p] = part(sprite, pal);
		return [id, { name, heal: healAmount ?? 0, max: id === 'bomb' ? BOMB_MAX : ITEM_STACK_MAX[id] ?? 1, first: defaultStack ?? 1, placed: type === 'placeable', sprite: s, pal: p }];
	})),
	// ブーメランの段階と、当たった敵の気絶の長さ（段24）
	boomerang: {
		stunMs: BOOMERANG_STUN_MS,
		tiers: BOOMERANG_TIERS.map(({ name, atk, speed, maxRange, pal }) => ({ name, atk, speed, range: maxRange, pal: part('boomerang', pal)[1] })),
	},
	// 爆弾（段23）。fuseMs＝置いてから爆発するまで（game/projectile.js placeBomb。export されていない∴ spec で突き合わせる）
	bomb: { fuseMs: 2000, radius: ITEM_META.bomb.aoeRadius, damage: ITEM_META.bomb.damage },
	respawnMoves: RESPAWN_MOVES,
	// 落とし物（段10）。矢は、弓を手に入れるまで Web 版でも出ない＝まだ書き出さない
	// bomb＝爆弾を持っているときだけ混ざる重み（持てる数の半分より少ない・それ以上）と、1つで増える数（段23・game/combat.js と game/game.js）
	drops: {
		enemyRate: ENEMY_DROP_RATE, enemyWeights: ENEMY_DROP_WEIGHTS, bushRates: BUSH_DROP_RATES,
		lifeMs: FLOOR_DROP_LIFE_MS, offsets: DROP_OFFSETS, bomb: { few: 4, some: 2, count: 3 },
	},
	enemies,
}));
console.log(write('sprites.json', { version: 1, palettes, sprites }));
console.log(`画面 ${Object.keys(stages).length}・見た目 ${looks.length} 種・絵 ${Object.keys(sprites).length} 枚・パレット ${Object.keys(palettes).length} 種`);
