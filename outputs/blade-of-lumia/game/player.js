// game/player.js ── プレイヤー移動・タイルイベント（Phase 0-2 Step 5）
// createPlayer(deps) factory で生成する。
// movePlayer / handleTileEvent を提供。

import { TILE, TILE_META, FLOOR_STACK_TILES, STONE_TILES } from '../shared/tiles.js';
import { statefulTileClosed, lavaCooledAt, SUNK_ROW } from './passable.js';
import { makeStoneEl, stoneSpriteOf } from './render-chars.js';
import { ITEM_META, EQUIP_META, SWORD_TIERS, BASE_ATK, ARMOR_TIERS, BASE_DEF, SHIELD_TIERS, BOOMERANG_TIERS, HEART_PIECES_PER_HEART, EMBLEMS_FOR_AURA, SCROLLS_FOR_SPIN, SCROLLS_FOR_WIDE_SPIN, ITEM_STACK_MAX, ownsItem, addStack, stackCount, isStackFull } from '../shared/items.js';
import { NPC_SPRITE_MAP } from '../shared/npcs.js';
import { FIELD_MAP_MARK } from '../shared/marks.js';
import { lavaSkinAt } from '../shared/tile-skins.js';
import { carriedGain } from './carry-over.js';
import { ENEMY_META } from '../shared/enemies.js';
import { enemyOccupiesTile } from './hitbox.js';
import { makeSprite } from '../shared/sprites.js';
import { iconCanvas, rewardIconKey } from '../shared/ui-icons.js';
import { playSound, resumeAudio } from '../shared/sounds.js';
import {
	MOVE_STEP, DIR_DELTA, STONE_PUSH_COOLDOWN_MS, SWORD_COOLDOWN_MS, HP_PER_HEART,
} from './constants.js';

/**
 * createPlayer(deps) – factory
 *
 * deps:
 *   getStageData()               – stageData
 *   getPlayer()                  – player
 *   getEnemies()                 – enemies 配列
 *   getCurrentLayer()            – currentLayer
 *   getStageKey()                – stageKey
 *   getHeroDir()                 – heroDir
 *   setHeroDir(v)                – heroDir setter
 *   getCharLayerEl()             – charLayerEl
 *   getIsDialog()                – isDialog
 *   getIsPaused()                – isPaused
 *   getIsGameover()              – isGameover
 *   getIsTransitioning()         – isTransitioning
 *   getIsCharging()              – チャージ（剣ビームの溜め）中か（Phase 5.5g5）
 *   drawSwordHeld()              – 構えた剣を今の向きで描き直す（Phase 5.5g6）
 *   getLastStonePushTime()       – 最後に石を押した実時間
 *   setLastStonePushTime(v)      – setter
 *   getLastSwordTime()           – 最後に剣を使った論理時間
 *   setLastSwordTime(v)          – setter
 *   gameNow()                    – 論理時間
 *   getCellPx()                  – セルサイズ(px)
 *   toTileRow(y) / toTileCol(x) – float → タイル座標
 *   getSS(lk, sk)                – ステージ状態取得
 *   isPassable(nx, ny)           – 通行可否
 *   tilePassable(r, c)           – タイル単体の通行可否
 *   checkStoneOnSwitch()         – 石スイッチ判定
 *   evaluateConditions()         – 条件評価
 *   checkStageTransition()       – ステージ端遷移チェック
 *   updatePlayerCharEl()         – プレイヤースプライト更新
 *   moveCharEl(id, x, y)        – キャラ要素の位置更新
 *   renderBoard()                – ボード再描画
 *   renderChars()                – キャラ再描画
 *   updateHud()                  – HUD 更新
 *   pulse(text, dur)             – メッセージ表示
 *   saveGame()                   – セーブ
 *   swordAttack()                – 剣攻撃（swordAttack 内の NPC/Sign 対話で呼ぶため）
 *   openShop(shopData)           – ショップを開く
 *   startDialog(r, c, tile)      – ダイアログ開始
 *   stopGameLoop()               – ゲームループ停止
 *   startGameLoop()              – ゲームループ開始
 *   checkTriforceClear()         – 星の欠片・全収集チェック
 *   offerAtAltar()               – 古代の祭壇に欠片を捧げる（翼の羽衣を授かる）
 *   maybeShowSubItemHint()       – サブアイテムヒント
 *   getHeroSpriteName()          – スプライト名取得
 *   getHeroPalName()             – パレット名取得
 *   hasCleared()                 – クリア済み判定
 */
// 石が溶岩に沈んだ瞬間の演出（2026-11-14 ユーザー案③）＝かさぶたが内から外へ広がって固まり、
// 白い湯気が上がる。止まっている絵（render-board.js の cooledCrust）は「足場」を、この演出は
// 「いま溶岩が冷えて固まった」という変化を見せる。CSS は game/css/board.css の .lava-cooling。
// renderBoard() の直後に呼ぶ（作り直したセルに印を付ける）。途中でまた描き直されたら演出は消えるだけ。
const LAVA_COOL_FX_MS = 1100;
// キュー112（2026-11-21 ユーザー指摘「石を泥に入れた瞬間にプレイヤーが石の上に乗ってしまい、何が起きたかわからない」）：
// 石が溶岩／底なし沼に沈む押しをしたら、石が届いて足場の絵に替わり、それを見せ終わるまで移動を止める。
// 窓＝押しのアニメ（石が転がる時間）＋ SINK_HOLD_SHOW_MS。実時間（Date.now）＝石押しの冷却と同じ時計。
// 向きの変更も止める（向きだけ変わると絵がずれる）。止めるのは沈む押しのときだけ＝ふつうの石押しは今までどおり。
export const SINK_HOLD_SHOW_MS = 600;
let _sinkHoldUntil = 0;
export const sinkHoldActive = () => Date.now() < _sinkHoldUntil;
// キュー112b：笛で石が戻る演出の間も同じ窓で移動を止める（game.js playFlute）。延ばすだけ・縮めない。
export const holdMovesUntil = (t) => { _sinkHoldUntil = Math.max(_sinkHoldUntil, t); };
function playLavaCoolFx(r, c) {
	const cell = document.querySelector(`#board .cell[data-row="${r}"][data-col="${c}"]`);
	if (!cell) return;
	cell.classList.add('lava-cooling');
	const steam = document.createElement('div');
	steam.className = 'lava-steam';
	for (let i = 0; i < 3; i++) steam.appendChild(document.createElement('span'));
	cell.appendChild(steam);
	setTimeout(() => { cell.classList.remove('lava-cooling'); steam.remove(); }, LAVA_COOL_FX_MS);
}

export function createPlayer(deps) {
	const {
		getStageData, getPlayer, getEnemies,
		getCurrentLayer, getStageKey,
		getHeroDir, setHeroDir,
		getCharLayerEl,
		getIsDialog, getIsPaused, getIsGameover, getIsTransitioning,
		getIsCharging, drawSwordHeld,
		getLastStonePushTime, setLastStonePushTime,
		getLastSwordTime, setLastSwordTime,
		gameNow, getCellPx,
		toTileRow, toTileCol,
		getSS,
		isPassable, tilePassable,
		checkStoneOnSwitch, evaluateConditions, refreshGates,
		checkStageTransition,
		updatePlayerCharEl, moveCharEl,
		renderBoard, renderChars, updateHud,
		pulse, saveGame,
		stopGameLoop, startGameLoop,
		checkTriforceClear, offerAtAltar, maybeShowSubItemHint,
		getHeroSpriteName, getHeroPalName,
		hasCleared,
	} = deps;

	// 祭壇の連続発火を防ぐガード（乗りっぱなしで毎フレーム発火しないように）
	let _lastAltarPosKey = null;

	// 石押しアニメーションの世代カウンタ（Phase 4.55 バグ(A) 対策）。
	// 押すたびに ++ し、押しごとの後始末 setTimeout にこの世代を捕捉させる。
	// 次の押しが始まって世代が進んでいたら、古い後始末は renderChars を呼ばず
	// 早期 return する＝走行中の新しいアニメ要素を stale な後始末が消してしまい
	// 「押しっぱなしでアニメが飛ぶ」現象を防ぐ。
	let _stonePushGen = 0;
	// キュー95：大いが栗を押そうとしたときの一言の間引き（押しっぱなしで毎 tick 言わない）。
	let _lastBurrPulse = 0;

	// ── 剣ティア装備（Phase 7-1）────────────────────────────────
	// tierIndex: SWORD_TIERS のインデックス（0..3）
	// 現在のティアより高い場合のみ更新し、atk を再計算する（差分加算を廃止）。
	function equipSwordTier(tierIndex) {
		const player = getPlayer();
		const tier = SWORD_TIERS[tierIndex];
		if (!tier) return false;
		if (tierIndex <= (player.swordTier ?? -1)) return false;  // 下位は無視
		player.weapon = 'sword';
		player.swordTier = tierIndex;
		if (!player._equip) player._equip = {};
		player._equip.swordName  = tier.name;
		player._equip.swordBonus = tier.atk;
		player.atk = BASE_ATK + tier.atk;
		return true;
	}

	// ── 防具ティア装備（Phase 7-2）──────────────────────────────
	// tierIndex: ARMOR_TIERS のインデックス（0..2）
	// 現在のティアより高い場合のみ更新し、def を再計算する（差分加算を廃止）。
	function equipArmorTier(tierIndex) {
		const player = getPlayer();
		const tier = ARMOR_TIERS[tierIndex];
		if (!tier) return false;
		if (tierIndex <= (player.armorTier ?? -1)) return false;  // 下位は無視
		player.armor = 'armor';
		player.armorTier = tierIndex;
		if (!player._equip) player._equip = {};
		player._equip.armorName  = tier.name;
		player._equip.armorBonus = tier.def;
		player.def = BASE_DEF + tier.def;
		return true;
	}

	// ── 盾ティア装備（Phase 7-2）────────────────────────────────
	// tierIndex: SHIELD_TIERS のインデックス（0..2）
	// 現在のティアより高い場合のみ更新する（盾は def に寄与しない＝跳ね返し係数で差別化）。
	function equipShieldTier(tierIndex) {
		const player = getPlayer();
		const tier = SHIELD_TIERS[tierIndex];
		if (!tier) return false;
		if (tierIndex <= (player.shieldTier ?? -1)) return false;  // 下位は無視
		player.shield = 'shield';
		player.shieldTier = tierIndex;
		if (!player._equip) player._equip = {};
		player._equip.shieldName = tier.name;
		return true;
	}

	// ── ブーメランティア装備（Phase 9-6 深洋O）──────────────────
	// tierIndex: BOOMERANG_TIERS のインデックス（0=木 / 1=銀）
	// 剣/防具/盾と同型で上位のみ受け付ける。ブーメランはサブアイテムなので
	// ティアを上げると同時に subItems.boomerang を（未所持なら）所持状態にする
	// ＝「銀のブーメランを貰う」だけでブーメラン自体が使えるようになる。
	function equipBoomerangTier(tierIndex) {
		const player = getPlayer();
		const tier = BOOMERANG_TIERS[tierIndex];
		if (!tier) return false;
		if (tierIndex <= (player.boomerangTier ?? -1)) return false;  // 下位は無視
		player.boomerangTier = tierIndex;
		if (!player.subItems.boomerang) player.subItems.boomerang = { count: Infinity };
		if (!player.activeSubItem) player.activeSubItem = 'boomerang';
		if (!player._equip) player._equip = {};
		player._equip.boomerangName = tier.name;
		return true;
	}

	// ── 翼の羽衣による飛行（Phase 1-5）────────────────────────────
	// 飛行中は SKY/WATER の上を移動できる（passable.js が player.flying を見る）。
	// 着陸できるのは地上タイル（tilePassable=true）の上だけ。空・水の上では降りられない。
	// 離着陸は F キー / モバイル飛行ボタンから toggleFlight() で行う。
	function toggleFlight() {
		const player = getPlayer();
		if (getIsDialog() || getIsPaused() || getIsGameover() || getIsTransitioning()) return;
		if (!player.hasWingRobe) {
			pulse('{{wingRobe}} 翼の羽衣を まだ持っていない', 1800);
			return;
		}
		if (!player.flying) {
			// 離陸
			player.flying = true;
			playSound('item');
			pulse('{{wingRobe}} 翼の羽衣で 空へ舞い上がった！', 1800);
			renderChars(); updateHud(); saveGame();
			// ボタンの上で飛び立った＝足が離れた（飛んでいる間はボタンを押さない・キュー86）
			checkSwitchOff();
			return;
		}
		// 着陸：現在のタイルが地上（通行可）でなければ降りられない
		const r = toTileRow(player.y), c = toTileCol(player.x);
		if (!tilePassable(r, c)) {
			pulse('ここには 降りられない！', 1500);
			return;
		}
		player.flying = false;
		playSound('move');
		pulse('{{wingRobe}} 地上に 降り立った', 1500);
		renderChars(); updateHud(); saveGame();
		// 降りた＝そのセルを踏んだ。ボタン・入口は飛んでいる間は反応しない（キュー86）∴降りたここで反応させる
		// （直上に降りて何も起きず、一度降りて乗り直す、にしない）。ほかのタイルは飛んでいる間も拾う＝降りても二度は呼ばない。
		const landed = getStageData().tiles[r]?.[c];
		if (landed === TILE.BUTTON || landed === TILE.MAP_ENTER) handleTileEvent();
	}

	// ── ドア開扉アニメーション ────────────────────────────────
	function showDoorOpenEffect(r, c) {
		const charLayerEl = getCharLayerEl();
		if (!charLayerEl) return;
		const cellPx = getCellPx();
		const el = document.createElement('div');
		el.style.cssText = `
			position:absolute;
			left:${c * cellPx}px;
			top:${r * cellPx}px;
			width:${cellPx}px;
			height:${cellPx}px;
			background:rgba(255,220,80,0.75);
			z-index:20;
			pointer-events:none;
			border-radius:4px;
			animation:door-open-flash 0.5s ease-out forwards;
		`;
		charLayerEl.appendChild(el);
		setTimeout(() => el.remove(), 550);
	}

	// 隣接して連なった DOOR タイルを1枚の扉として集める（縦横の連結成分）。
	// 例：ボス入口の "DD"（横2セル）は1枚の扉＝鍵1個でまとめて開く。城門に縦
	// "DD" や 2×2 を置けば、そのまま2セル幅の門になる。単独の D は長さ1の扉。
	function collectDoorRun(stageData, sr, sc) {
		const run = [];
		const seen = new Set();
		const stack = [[sr, sc]];
		while (stack.length) {
			const [r, c] = stack.pop();
			const key = `${r},${c}`;
			if (seen.has(key)) continue;
			if (r < 0 || c < 0 || r >= stageData.rows || c >= stageData.cols) continue;
			if (stageData.tiles[r]?.[c] !== TILE.DOOR) continue;
			seen.add(key);
			run.push([r, c]);
			stack.push([r - 1, c], [r + 1, c], [r, c - 1], [r, c + 1]);
		}
		return run;
	}

	// ── ドアを鍵で開ける ────────────────────────────────────
	// 連なった DOOR は1枚の扉＝1個の鍵でまとめて開く（隣接2枚に鍵2個は不要）。
	function tryOpenDoor(nr, nc) {
		const stageData = getStageData();
		const player  = getPlayer();
		const tile    = stageData?.tiles[nr]?.[nc];
		if (tile !== TILE.DOOR) return false;
		const ss = getSS(getCurrentLayer(), getStageKey());
		if (ss.openedDoors?.has(`${nr},${nc}`)) return true;

		if (player.keys <= 0) {
			pulse('{{key}} 鍵がない！', 1500);
			return false;
		}
		player.keys--;
		if (!ss.openedDoors) ss.openedDoors = new Set();
		// この扉を構成する連結セルすべてを開く（鍵は1個だけ消費）。
		for (const [r, c] of collectDoorRun(stageData, nr, nc)) {
			ss.openedDoors.add(`${r},${c}`);
			showDoorOpenEffect(r, c);
		}

		playSound('gateOpen');
		pulse('{{key}} 扉を開けた！', 1500);
		renderBoard(); renderChars(); updateHud(); saveGame();
		return true;
	}

	// ── 武器で押すトグルスイッチ（Phase 4-5 ①・SWITCH）────────────
	// ボタン（BUTTON＝踏みっぱなしで ON のモーメンタリ式）とは別物。
	// 矢・剣・その他の武器の攻撃が当たるたびに ON↔OFF をトグルする。
	// 攻撃するまで状態を維持する（プレイヤーが乗っても何も起きない）。
	// 状態は ss.switchToggles（ON のものだけを保持する Set）で管理し、連動ゲートは
	// links（switchId→gateId）で openGates を開閉する＝ボタンの状態と混ざらない。
	//
	// 2026-10-06（D5 `4,0`）：OFF にすると閉じる門（潮ゲート = ／links の T）に石かプレイヤーが
	// 乗っていたら**不発**にする＝色スイッチ（setActiveColor）と同じ規則。これが無いと、干した水門の
	// 上に石を置いたまま鐘を射ると、石が水の上に浮いた絵になる（閉じた潮ゲートは水の絵）。
	// 開く側（ON）は何も埋めないので見ない。同じ門を他の link が ON で押さえていれば閉じない
	// （refreshGates ② の「どれか1つ ON で開く」と同じ）。
	function gatesClosedByToggleOff(pk, ss, stageData) {
		const links = Array.isArray(stageData.links) ? stageData.links : [];
		const hasButtons = stageData.tiles.some(row => row.includes(TILE.BUTTON));
		const out = [];
		for (const l of links) {
			if (l.switchId !== pk) continue;
			const [gr, gc] = l.gateId.split(',').map(Number);
			const t = stageData.tiles[gr]?.[gc];
			if (t !== TILE.TIDE_GATE && t !== TILE.GATE) continue;
			if (hasButtons && t === TILE.GATE) continue;   // ボタンのある盤面の T は refreshGates ① が担う
			const heldByOther = links.some(o => o.gateId === l.gateId && o.switchId !== pk
				&& (ss.switchToggles?.has(o.switchId) || ss.switchStates?.[o.switchId] === true));
			if (!heldByOther) out.push(`${gr},${gc}`);
		}
		return out;
	}

	function toggleSwitch(r, c) {
		const stageData = getStageData();
		if (stageData?.tiles[r]?.[c] !== TILE.SWITCH) return false;
		const ss = getSS(getCurrentLayer(), getStageKey());
		if (!ss.switchToggles) ss.switchToggles = new Set();
		const pk = `${r},${c}`;
		const nowOn = !ss.switchToggles.has(pk);
		if (!nowOn) {
			const closing = gatesClosedByToggleOff(pk, ss, stageData);
			if (closing.length) {
				const stones = Object.values(ss.stonePositions ?? {});
				const player = getPlayer();
				const rows = [...new Set([Math.floor(player.y), Math.ceil(player.y)])];
				const cols = [...new Set([Math.floor(player.x), Math.ceil(player.x)])];
				const occupied = closing.some(g => stones.some(st => `${st.r},${st.c}` === g)
					|| rows.some(pr => cols.some(pc => `${pr},${pc}` === g)));
				if (occupied) {
					playSound('switchDenied');
					return false;   // 閉じる門に石か自分が乗っている∴不発（どかしてから射り直す）
				}
			}
		}
		if (nowOn) ss.switchToggles.add(pk);
		else       ss.switchToggles.delete(pk);
		playSound('switch');
		refreshGates();   // Y スイッチ→ゲート/潮の連動は refreshGates が担う（gateOpen 音も内包）
		evaluateConditions();
		renderBoard(); renderChars(); saveGame();
		return true;
	}

	// ── Phase 5-1: 色スイッチをセット（activeColor をその色に変更） ──
	// SWITCH_RED/SWITCH_BLUE を武器で叩くと activeColor をセット。
	// トグルではなく常に「この色に切替」＝排他制御が自然に成立する。
	//
	// 2026-08-04（再設計・PLAN 4.7）：色ゲートは閉じている間、石にもプレイヤーと同じ
	// 「壁」を適用する（passable.js statefulTileClosed が両方に効く＝単一の通行規則）。
	// ∴開いたゲートに石が乗ったまま反対色へ切り替えようとすると、その石は閉じるゲートの
	// 中に埋まってしまう＝この切替を**不発**にする（石を先に動かさないと色を変えられない）。
	// これで「押し込みの直線を幾何で禁止する」旧規則（I1/I1'）が丸ごと不要になる
	// （旧規則は§3-2eの曲がり角強制が設計の自由度を奪っていたため撤回・ユーザー指摘）。
	//
	// 2026-09-28（ユーザー報告・D8 3,0）：石と同じ理屈で**プレイヤー自身**が閉じる側のゲートに
	// 重なっていても不発にする（開いた青門の上から赤の鐘を叩くと、閉じた門の中に埋まっていた）。
	// プレイヤーは半マス単位で動く＝2セルにまたがる∴floor/ceil の全セルを見る（半分でも重なれば不発）。
	function setActiveColor(r, c) {
		const stageData = getStageData();
		const tile = stageData?.tiles[r]?.[c];
		const color = tile === TILE.SWITCH_RED ? 'red' : tile === TILE.SWITCH_BLUE ? 'blue' : null;
		if (!color) return false;
		const ss = getSS(getCurrentLayer(), getStageKey());
		const closingGateTile = color === 'red' ? TILE.GATE_BLUE : TILE.GATE_RED;
		const stones = Object.values(ss.stonePositions ?? {});
		for (const st of stones) {
			if (stageData.tiles[st.r]?.[st.c] === closingGateTile) {
				playSound('switchDenied');
				return false;   // 閉じる側のゲートに石がある∴切替不発（石を退避させてから再挑戦）
			}
		}
		const player = getPlayer();
		const rows = [...new Set([Math.floor(player.y), Math.ceil(player.y)])];
		const cols = [...new Set([Math.floor(player.x), Math.ceil(player.x)])];
		if (rows.some(pr => cols.some(pc => stageData.tiles[pr]?.[pc] === closingGateTile))) {
			playSound('switchDenied');
			return false;   // 閉じる側のゲートにプレイヤーが重なっている∴切替不発（門から降りてから再挑戦）
		}
		ss.activeColor = color;
		playSound('switch');
		evaluateConditions();
		renderBoard(); renderChars(); saveGame();
		return true;
	}

	// ── プレイヤーがボタンから離れた時 OFF ─────────────────
	// ボタン（BUTTON）はモーメンタリ式：プレイヤー/石が乗っている間だけ ON。
	function checkSwitchOff() {
		const stageData = getStageData();
		const player    = getPlayer();
		const ss = getSS(getCurrentLayer(), getStageKey());
		// 重しになる敵（ENEMY_META.pressesButtons）がいる部屋のボタンは syncEnemyButtons が
		// 毎 tick まとめて持つ＝ここで「勇者も石も乗っていない」だけを見て離すと、ヒルが
		// 押さえているボタンが勇者の一歩ごとに外れる。
		if (roomHasButtonWeights(stageData)) return;
		let changed = false;
		for (let r = 0; r < stageData.rows; r++) {
			for (let c = 0; c < stageData.cols; c++) {
				if (stageData.tiles[r][c] !== TILE.BUTTON) continue;
				const pk = `${r},${c}`;
				if (!ss.switchStates[pk]) continue;
				const stoneHere = Object.values(ss.stonePositions ?? {}).some(st => st.r === r && st.c === c);
				if (stoneHere) continue;
				const playerHere = !player.flying && toTileRow(player.y) === r && toTileCol(player.x) === c;
				if (!playerHere) {
					ss.switchStates[pk] = false;
					changed = true;
				}
			}
		}
		if (changed) { refreshGates(); renderBoard(); renderChars(); evaluateConditions(); saveGame(); }
	}

	// ── キュー93 の5室目（D8 `3,1`「ヒルの重し」）：敵がボタンを押す ──────────────
	// ENEMY_META.pressesButtons を持つ敵（毒沼ヒル Γ だけ）は石と同じ「重し」。その敵がいる部屋では、
	// ボタンの ON/OFF を毎 tick ここで「石・勇者・重しの敵のどれかが乗っているか」から決め直す
	// （checkSwitchOff はこの部屋では何もしない＝持ち主を1つにする）。重しの敵がいない部屋は
	// 今までどおり＝ここは何もしない。
	//
	// ⚠️ 閉じ込めの防止：ボタンが離れると連動の門 T は全部閉じる（conditions.js refreshGates ①）。
	//    ヒルは勇者の動きで勝手に降りる・倒されもする＝石と違って**勇者が門の奥にいる間に離れうる**。
	//    ∴離すと勇者が部屋の口へ戻れなくなる（門の奥に閉じ込められる）ときは、勇者が出てくるまで
	//    押したままにする。セーブから門の奥で再開したとき（ヒルは家に戻っている）もこれが守る。
	const _weightRoomCache = new WeakMap();
	function roomHasButtonWeights(sd) {
		if (!sd?.tiles) return false;
		if (_weightRoomCache.has(sd)) return _weightRoomCache.get(sd);
		let button = false, weight = false;
		for (const row of sd.tiles) for (const t of row) {
			if (t === TILE.BUTTON) button = true;
			else if (ENEMY_META[t]?.pressesButtons) weight = true;
		}
		const yes = button && weight;
		_weightRoomCache.set(sd, yes);
		return yes;
	}

	// 連動の門 T を全部閉じたとき、勇者が部屋の口（外周の通れるセル・別マップへの入口）へ戻れなくなるか。
	// 歩き＋はしご（幅1の水/穴を1枚）で探す。門の開閉以外の状態（壊した壁・切った茂み）は今のまま。
	function closingGatesTrapsPlayer(stageData, ss) {
		const gates = [];
		for (let r = 0; r < stageData.rows; r++) for (let c = 0; c < stageData.cols; c++) {
			if (stageData.tiles[r][c] === TILE.GATE && ss.openGates?.has(`${r},${c}`)) gates.push(`${r},${c}`);
		}
		if (!gates.length) return false;
		const player = getPlayer();
		const saved = ss.openGates;
		ss.openGates = new Set([...saved].filter((g) => !gates.includes(g)));
		try {
			const { rows, cols } = stageData;
			const water = (r, c) => {
				const t = stageData.tiles[r]?.[c];
				return t === TILE.WATER || t === TILE.PIT || stageData.bgTiles?.[`${r},${c}`] === TILE.WATER;
			};
			const exit = (r, c) => r === 0 || c === 0 || r === rows - 1 || c === cols - 1
				|| stageData.tiles[r][c] === TILE.MAP_ENTER;
			// 勇者は半マス位置で2セルに跨る＝跨いでいるセルのどれかから出られれば閉じ込めではない
			const starts = [];
			for (const r of new Set([Math.floor(player.y), Math.ceil(player.y)])) {
				for (const c of new Set([Math.floor(player.x), Math.ceil(player.x)])) starts.push([r, c]);
			}
			// 門のセルに半分でも重なっている＝閉じると門の中に埋まる（どの向きへも動けない）
			if (starts.some(([r, c]) => gates.includes(`${r},${c}`))) return true;
			const seen = new Set(starts.map(([r, c]) => `${r},${c}`));
			const q = [...starts];
			while (q.length) {
				const [r, c] = q.shift();
				if (tilePassable(r, c) && exit(r, c)) return false;
				for (const [dr, dc] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) {
					let nr = r + dr, nc = c + dc;
					if (nr < 0 || nc < 0 || nr >= rows || nc >= cols) continue;
					if (!tilePassable(nr, nc)) {
						if (!(player.hasLadder && water(nr, nc))) continue;
						nr += dr; nc += dc;   // はしごで1枚だけ渡る
						if (nr < 0 || nc < 0 || nr >= rows || nc >= cols || !tilePassable(nr, nc)) continue;
					}
					const k = `${nr},${nc}`;
					if (seen.has(k)) continue;
					seen.add(k); q.push([nr, nc]);
				}
			}
			return true;
		} finally {
			ss.openGates = saved;
		}
	}

	function syncEnemyButtons() {
		const stageData = getStageData();
		if (!roomHasButtonWeights(stageData)) return;
		const player = getPlayer();
		const ss = getSS(getCurrentLayer(), getStageKey());
		if (!ss.switchStates) ss.switchStates = {};
		// 笛で泥に沈んで眠っている重しの敵（`_slumberUntil`＝e.hidden も立つ）は、沈んでも重いまま＝押し続ける
		// （キュー93 の8室目 D8 `1,4`「眠る重しの泥橋」＝眠らせて上を渡っても門は閉じない）。
		const weights = getEnemies().filter((e) => (!e.hidden || e._slumberUntil != null) && ENEMY_META[e.type]?.pressesButtons);
		let on = false, off = false;
		for (let r = 0; r < stageData.rows; r++) {
			for (let c = 0; c < stageData.cols; c++) {
				if (stageData.tiles[r][c] !== TILE.BUTTON) continue;
				const pk = `${r},${c}`;
				const held = Object.values(ss.stonePositions ?? {}).some((st) => st.r === r && st.c === c)
					|| (!player.flying && toTileRow(player.y) === r && toTileCol(player.x) === c)
					|| weights.some((e) => enemyOccupiesTile(e, r, c));
				if (held && !ss.switchStates[pk]) { ss.switchStates[pk] = true; on = true; }
				else if (!held && ss.switchStates[pk]) {
					if (!ss.stonesLocked && closingGatesTrapsPlayer(stageData, ss)) continue;   // 勇者が出てくるまで押したまま
					ss.switchStates[pk] = false; off = true;
				}
			}
		}
		if (!on && !off) return;
		if (on) playSound('switch');
		refreshGates();
		evaluateConditions();
		renderBoard(); renderChars();
		saveGame();
	}

	// ── プレイヤー移動 ────────────────────────────────────
	function movePlayer(dir) {
		if (getIsDialog() || getIsPaused() || getIsGameover() || getIsTransitioning()) return;
		if (sinkHoldActive()) return;   // 石が沈むのを見せ終わるまで待つ（キュー112）
		// Phase 5.5g5: チャージ（剣ビームの溜め）中は足を止める。ただし向き変更は通す
		// ＝離した瞬間に飛ぶビームの狙いを付けられないと溜めそのものが使えなくなる。
		// Phase 5.5g6 で溜め中も剣を構えたまま（出しっぱなし）にしたので、向きを変えたら
		// 構えている剣も描き直す（そうしないと古い向きの剣が置き去りになる）。
		// チャージの判定は charge.js の _chargeStart（isCharging）＝オーラ表示と同じ窓。
		// このブロックは下の攻撃ポーズ判定より先に置く：溜め中は _atkUntil を延長し続けて
		// いる（game.js tickAttackPose）ので、順番を逆にすると向き変更まで塞がれる。
		if (getIsCharging()) {
			setHeroDir(dir);
			updatePlayerCharEl();
			drawSwordHeld();
			return;
		}

		// Phase 5.5g4: 剣を構えている間は足を止める（初代ゼルダと同じ）。
		// 窓は _atkUntil ＝ 攻撃ポーズの絵・構えた剣・盾の防御無効と同じ 1 つの窓を見る
		// （窓を増やすと必ず食い違う）。setHeroDir より前に return する＝向きだけ
		// 変わると剣スプライトが古い向きのまま残って同じ「宙に浮く」破綻が出る。
		{
			const p = getPlayer();
			if (p?._atkUntil != null && gameNow() < p._atkUntil) return;
		}
		setHeroDir(dir);

		const player    = getPlayer();
		const stageData = getStageData();
		const enemies   = getEnemies();
		const [dy, dx]  = DIR_DELTA[dir];
		const nx = player.x + dx;
		const ny = player.y + dy;
		// Phase 4-1c: 進入軸（横移動='h' / 縦移動='v'）。はしごの水/穴進入判定に渡す。
		const moveAxis = (dir === 'left' || dir === 'right') ? 'h' : 'v';

		// ── 石の押し判定 ────────────────────────────────
		const pdr = Math.sign(dy);
		const pdc = Math.sign(dx);
		const ss = getSS(getCurrentLayer(), getStageKey());

		// Phase 4.55 バグ(B): 石に対して「押し方向と直交する軸だけ」0.5 セルずれた
		// 位置から石へ向かったとき、石に隣接する整数セルへプレイヤーをスナップして押す。
		// 旧実装は「x/y とも整数のときだけ押す」ガードだったため、例えば縦に 0.5
		// ずれた（y=2.5）状態で横の石へ向かうと押しも通常移動もできず、プレイヤーが
		// 石にめり込んだまま停止していた。
		//
		// ルール：
		//   ・押し「軸」の座標は整数でなければならない（＝石に本当に隣接している）。
		//     半セルずれ（例 x=4.5 で右押し）は石まで 1.5 セルあるので押さず通常移動で
		//     整数へ揃える。ここを緩めると 1.5 セル先の石へワープしてしまう。
		//   ・押し「直交軸」は 0.5 ずれていてよい。プレイヤーがまたぐ 2 レーンのうち
		//     石があるレーンへ直交座標をスナップして押す。
		// pr/pc = 押し元セル（＝スナップ先・アニメの始点）、nextR/nextC = 石のセル。
		let stoneKey = null;
		let pr = null, pc = null;
		// Phase 4.56: 全ボタンONで一度パズルを解いたステージは石をロックする。
		// ロック後は石検出そのものを行わない＝通常移動へ落ち、石は壁と同じ通行不可のまま
		// 自然にブロックされる（＝ボタンから石をどかせない＝ゲートは開いたまま）。
		if (!ss.stonesLocked) {
			const axisAligned = pdc !== 0 ? Number.isInteger(player.x) : Number.isInteger(player.y);
			if (axisAligned) {
				const candidates = [];
				if (pdc !== 0) {                         // 横押し：押し軸=x（整数）。直交=y をまたぐ各行。
					const oC = player.x;
					const rr0 = Math.floor(player.y), rr1 = Math.floor(player.y + 0.999);
					for (let r = rr0; r <= rr1; r++) candidates.push([r, oC]);
				} else {                                 // 縦押し：押し軸=y（整数）。直交=x をまたぐ各列。
					const oR = player.y;
					const cc0 = Math.floor(player.x), cc1 = Math.floor(player.x + 0.999);
					for (let c = cc0; c <= cc1; c++) candidates.push([oR, c]);
				}
				for (const [oR, oC] of candidates) {
					const tR = oR + pdr, tC = oC + pdc;   // 石がある想定セル
					if (STONE_TILES.has(stageData.tiles[tR]?.[tC]) && !ss.stonePositions?.[`${tR},${tC}`]) {
						stoneKey = `${tR},${tC}`;
					} else {
						for (const [k, st] of Object.entries(ss.stonePositions ?? {})) {
							if (st.r === tR && st.c === tC) { stoneKey = k; break; }
						}
					}
					if (stoneKey !== null) { pr = oR; pc = oC; break; }
				}
			}
		}
		const nextR = pr + pdr;
		const nextC = pc + pdc;

		// キュー95：大いが栗（元セルのタイルが '¤'）は全身とげ＝手では押せない（爆風でだけ転がる）。
		// 石として見つけた上で押さずに止まる＝通常移動へ落とさない（落とすと石のセルへ歩こうとして
		// 通行判定で止まるだけ＝何が起きたか分からない）。言うのは冷却時間おき＝押しっぱなしで連打しない。
		if (stoneKey !== null && stageData.tiles[Number(stoneKey.split(',')[0])]?.[Number(stoneKey.split(',')[1])] === TILE.BURR) {
			const nowB = Date.now();
			if (nowB - _lastBurrPulse > 1600) {
				_lastBurrPulse = nowB;
				pulse('{{burr}} とげが 痛くて 押せない…（爆風なら 転がりそうだ）', 1600);
			}
			updatePlayerCharEl();
			return;
		}

		if (stoneKey !== null) {
			// 石を押す：クールダウンチェック（実時間）
			const nowSt = Date.now();
			if (nowSt - getLastStonePushTime() < STONE_PUSH_COOLDOWN_MS) {
				updatePlayerCharEl();
				return;
			}
			// 2026-08-04（再設計・PLAN 4.7）：色スイッチは石を通さない（プレイヤーは踏めるが石は
			// 押し込めない＝恒久的な地形制約。ゲートの開閉状態とは無関係）。押し込み経路の一部に
			// せず「叩くための的」のまま保つ＝旧 I1'（幾何での押し込み禁止）が丸ごと不要になる。
			// 2026-10-12（キュー47）：宝箱にも石を通さない。宝箱は「踏んで開ける」マス＝tilePassable は
			// 床と同じく true を返すため、ここで外さないと石が宝箱の上へ乗って宝箱が隠れる
			// （D1 `0,3` の実機で発覚）。ソルバー（blade-solver.mjs の passableFor）は最初から
			// 「石は宝箱に入れない」で測っていた＝エンジン側をソルバーに揃えた。
			const stoneCanEnter = (r, c) => {
				const t = stageData.tiles[r]?.[c];
				return t != null
					&& t !== TILE.SWITCH_RED && t !== TILE.SWITCH_BLUE
					&& t !== TILE.CHEST
					&& tilePassable(r, c)
					&& !Object.values(ss.stonePositions ?? {}).some(st => st.r === r && st.c === c);
			};
			let stoneDestR = nextR + pdr;
			let stoneDestC = nextC + pdc;
			// キュー92 の8室目（D4 `2,0`）：押した先の1マス目が溶岩なら、石は沈んでそのセルを冷えた溶岩
			// （床）に変える（passable.js lavaCooledAt）。冷えた溶岩は tilePassable が床として通す＝
			// 2つ目の石は冷えた溶岩の上を転がって次の溶岩へ沈む。氷の上を滑ってきた石は溶岩の手前で
			// 止まる（下の while は stoneCanEnter＝溶岩へは入らない）。敵の石押し（enemy-ai.js
			// tryEnemyPushStone）は溶岩へ押さない＝沈めるのはプレイヤーだけ。ソルバー（lavaSinks）と同じ規則。
			const stoneSinks = stageData.tiles[stoneDestR]?.[stoneDestC] === TILE.LAVA
				&& !lavaCooledAt(ss, `${stoneDestR},${stoneDestC}`);
			const stoneDestOk = stoneSinks || stoneCanEnter(stoneDestR, stoneDestC);
			// キュー40（2026-10-06）：氷の床（bgTiles の TILE.ICE）の上にいる間、石は止まるまで滑る。
			// 止まるのは「次のセルへ入れない（壁・水・石・閉じた門…）」か「氷でないセルに乗った」とき
			// ＝ボタンを氷でない床に置けば、滑ってきた石はボタンの上で止まる。プレイヤーは滑らない
			// （押した後に石の元セルへ1歩入るだけ）。ソルバー（blade-solver.mjs）と同じ規則。
			if (stoneDestOk && !stoneSinks) {
				while (stageData.bgTiles?.[`${stoneDestR},${stoneDestC}`] === TILE.ICE
					&& stoneCanEnter(stoneDestR + pdr, stoneDestC + pdc)) {
					stoneDestR += pdr;
					stoneDestC += pdc;
				}
			}
			// プレイヤーは押した後「石が居たセル」へ入る（下の player.x/y 代入）∴そこの**下地**が
			// 閉じていたら押せない。石そのものは今から動くので無視して下のタイルだけを見る
			// （tiles が '*' の未移動石＝下は床／移動済みの石が乗っているセル＝下は本来のタイル）。
			// 石は「押した時点で通行可だったセル」にしか居られない∴後から通行不可になり得るのは
			// 状態で閉じるタイルだけ＝statefulTileClosed の判定で必要十分。
			const underPlayer = stageData.tiles[nextR]?.[nextC];
			const playerDestOk = STONE_TILES.has(underPlayer)
				|| !statefulTileClosed(underPlayer, `${nextR},${nextC}`, ss);
			if (stoneDestOk && playerDestOk) {
				if (!ss.stonePositions) ss.stonePositions = {};
				const stoneFromR = (ss.stonePositions[stoneKey] ?? { r: nextR, c: nextC }).r;
				const stoneFromC = (ss.stonePositions[stoneKey] ?? { r: nextR, c: nextC }).c;
				// sinking＝押しアニメ中（石が溶岩へ向かって転がっている間）は、盤面はまだ溶岩の絵のまま描く
				// （render-board.js）。アニメが終わって石が届いた瞬間に外して描き直す＝「落ちてから冷える」。
				// 通行の判定（lavaCooledAt）は押した瞬間から冷えた扱い（押しの冷却中は誰も歩かない）。
				ss.stonePositions[stoneKey] = stoneSinks
					? { r: SUNK_ROW, c: SUNK_ROW, sunk: `${stoneDestR},${stoneDestC}`, sinking: true }
					: { r: stoneDestR, c: stoneDestC };
				setLastStonePushTime(nowSt);
				const _pushGen = ++_stonePushGen;   // この押しの世代（後始末ガード用）
				const _pushLayer = getCurrentLayer(), _pushStage = getStageKey();   // 押した画面（後始末ガード用）
				checkStoneOnSwitch();
				evaluateConditions();

				player.x = nextC;
				player.y = nextR;
				playSound('move');

				renderBoard();

				const _animCellPx = getCellPx();
				const _animPlayerDiv = document.createElement('div');
				_animPlayerDiv.className = 'char-abs';
				_animPlayerDiv.id = 'char-player';
				_animPlayerDiv.style.left = `${pc * _animCellPx}px`;
				_animPlayerDiv.style.top  = `${pr * _animCellPx}px`;
				const _animHeroSpr = getHeroSpriteName();
				const _animHeroCv  = makeSprite(_animHeroSpr, getHeroPalName(), true, dir === 'left');
				if (_animHeroCv) _animPlayerDiv.appendChild(_animHeroCv);
				const charLayerEl = getCharLayerEl();
				charLayerEl.appendChild(_animPlayerDiv);

				// アニメーションしない他の移動済み石を先に描画（石は render-chars.js makeStoneEl＝盤面と同じ石・キュー85 #9）。
				// 押せるのはロック前だけ（上の `!ss.stonesLocked`）∴ロックの印はここでは付かない。
				for (const [otherKey, otherSt] of Object.entries(ss.stonePositions ?? {})) {
					if (otherKey === stoneKey || otherSt.sunk) continue;   // 沈んだ石は描かない（冷えた溶岩は盤面が描く）
					charLayerEl.appendChild(makeStoneEl(otherKey, otherSt.r, otherSt.c, _animCellPx, {
						onSwitch: stageData.tiles[otherSt.r]?.[otherSt.c] === TILE.BUTTON,
						sprite:   stoneSpriteOf(stageData, otherKey),   // 同じ部屋の大いが栗は栗のまま（キュー95）
					}));
				}

				// 石をアニメーション用要素として古い位置に配置
				const _animStDiv = makeStoneEl(stoneKey, stoneFromR, stoneFromC, _animCellPx);
				charLayerEl.appendChild(_animStDiv);

				const _animDuration = STONE_PUSH_COOLDOWN_MS - 60;
				// 氷の上を滑った分（2セル目以降）は1セルあたり 90ms 足す＝押しより速く滑って見える
				const _slideCells = Math.abs(stoneDestR - stoneFromR) + Math.abs(stoneDestC - stoneFromC);
				const _stoneDuration = _animDuration + Math.max(0, _slideCells - 1) * 90;
				if (stoneSinks) _sinkHoldUntil = nowSt + _stoneDuration + 10 + SINK_HOLD_SHOW_MS;   // キュー112
				requestAnimationFrame(() => {
					void _animStDiv.offsetLeft;
					void _animPlayerDiv.offsetLeft;
					requestAnimationFrame(() => {
						const _t = `left ${_animDuration}ms linear, top ${_animDuration}ms linear`;
						_animStDiv.style.transition = _slideCells > 1
							? `left ${_stoneDuration}ms ease-out, top ${_stoneDuration}ms ease-out` : _t;
						_animStDiv.style.left = `${stoneDestC * _animCellPx}px`;
						_animStDiv.style.top  = `${stoneDestR * _animCellPx}px`;
						_animPlayerDiv.style.transition = _t;
						_animPlayerDiv.style.left = `${nextC * _animCellPx}px`;
						_animPlayerDiv.style.top  = `${nextR * _animCellPx}px`;
					});
				});

				updateHud();
				setTimeout(() => {
					// 石が溶岩に届いた＝「沈みかけ」の印は下の早期 return より先に必ず外す（残ると、歩ける
					// のに溶岩の絵のまま＝見た目と通行が食い違う）。描き直しは画面が同じときだけ下でやる。
					const _sunkEntry = stoneSinks ? ss.stonePositions?.[stoneKey] : null;
					if (_sunkEntry?.sinking) delete _sunkEntry.sinking;
					// バグ(A): この後始末が走る前に次の押しが始まっていたら
					// （世代が進んでいたら）renderChars を呼ばない。走行中の新しい
					// アニメ要素を stale な後始末が消して「アニメが飛ぶ」のを防ぐ。
					// 次の押しの後始末が最新状態を描き直す。
					if (_pushGen !== _stonePushGen) return;
					// 押しの間に倒れた／別の画面へ移った＝古い画面の後始末を新しい状態に対して走らせない
					// （倒れた瞬間をセーブしない＝game.js recordDeath の方針・キュー82⑥・Fable 実装レビュー #23）
					if (getIsGameover() || getCurrentLayer() !== _pushLayer || getStageKey() !== _pushStage) return;
					if (stoneSinks) {   // 石が溶岩に届いた瞬間＝ここで初めて冷えた溶岩の絵に替える
						renderBoard();   // char-layer を作り直す＝下の renderChars とペア（[[blade-renderboard-pairs-renderchars]]）
						// キュー112：底なし沼（下地が泥の溶岩タイル＝shared/tile-skins.js lavaSkinAt）は泥の言葉と音
						if (lavaSkinAt(stageData, stoneDestR, stoneDestC) === 'mire') {
							playSound('sink');
							pulse('石が 泥に 沈み、足場に なった', 1400);
						} else {
							playLavaCoolFx(stoneDestR, stoneDestC);
							playSound('fire');
							pulse('石が 溶岩に 沈み、冷えて 固まった', 1400);
						}
					}
					renderChars();
					saveGame();
					handleTileEvent();
					checkSwitchOff();
					checkStageTransition();
				}, _stoneDuration + 10);
				return;
			}
			updatePlayerCharEl();
			return;
		}

		// 壁チェック（通常移動）
		if (!isPassable(nx, ny, moveAxis)) {
			const c0 = Math.floor(nx), c1 = Math.floor(nx + 0.999);
			const r0 = Math.floor(ny), r1 = Math.floor(ny + 0.999);
			let doorOpened = false;
			for (let r = r0; r <= r1 && !doorOpened; r++) {
				for (let c = c0; c <= c1 && !doorOpened; c++) {
					if (r < 0 || r >= stageData.rows || c < 0 || c >= stageData.cols) continue;
					if (stageData.tiles[r]?.[c] === TILE.DOOR) {
						doorOpened = tryOpenDoor(r, c);
					}
				}
			}
			if (!doorOpened) {
				updatePlayerCharEl();
				return;
			}
			if (!isPassable(nx, ny, moveAxis)) {
				updatePlayerCharEl();
				return;
			}
		}

		player.x = nx;
		player.y = ny;
		// Phase 4-1c: はしごの向きは「進入軸」で決める。実際に移動できたときだけ
		// 軸をラッチする（向きだけ変えた＝移動できなかったときは前回の軸を保持＝
		// はしごの上で向きを変えても向き／表示が変わらない）。
		player._ladderAxis = moveAxis;

		playSound('move');
		moveCharEl('player', player.x, player.y);
		updatePlayerCharEl();
		// HUD は描き直さない＝半歩の移動で変わる物が HUD に無い（目的地表示は画面ごと＝画面遷移の enterStage が描く）。
		// 拾う・被弾・飛ぶなど HUD が変わる処理はそれぞれ updateHud() を呼ぶ。直す前は半歩ごとにハート・装備・道具の
		// 絵を全部作り直し、会話の版の走査（refreshUnreadMarks）も走っていた（キュー82⑪・Fable 実装レビュー #7）。

		handleTileEvent();
		checkSwitchOff();
		checkStageTransition();
	}

	// ── 家のドア開閉アニメーション ──────────────────────────
	function showHouseDoorAnimation(r, c) {
		const charLayerEl = getCharLayerEl();
		if (!charLayerEl) return;
		const cellPx = getCellPx();
		const left = document.createElement('div');
		left.style.cssText = `
			position:absolute;
			left:${c * cellPx}px;
			top:${r * cellPx}px;
			width:${cellPx / 2}px;
			height:${cellPx}px;
			background:rgba(138,64,32,0.85);
			z-index:20;
			pointer-events:none;
			transform-origin:left center;
			animation:house-door-open-left 0.4s ease-out forwards;
		`;
		const right = document.createElement('div');
		right.style.cssText = `
			position:absolute;
			left:${c * cellPx + cellPx / 2}px;
			top:${r * cellPx}px;
			width:${cellPx / 2}px;
			height:${cellPx}px;
			background:rgba(138,64,32,0.85);
			z-index:20;
			pointer-events:none;
			transform-origin:right center;
			animation:house-door-open-right 0.4s ease-out forwards;
		`;
		charLayerEl.appendChild(left);
		charLayerEl.appendChild(right);
		setTimeout(() => { left.remove(); right.remove(); }, 450);
	}

	// ── ハートの器を得る ──────────────────────────────
	function gainHeartContainer() {
		const player = getPlayer();
		// キュー109 ③：引き継いだ周回は「引き継いだ数まで」＝増えない器もある（HP は満タンにする）。
		const carried = carriedGain(player, 'hearts');
		if (carried !== null) {
			if (carried > player.maxHearts) { player.maxHearts = carried; player.maxHp = carried * HP_PER_HEART; }
			player.hp = player.maxHp;
			return;
		}
		player.maxHearts++; player.maxHp += HP_PER_HEART; player.hp = player.maxHp;
	}

	// ── ハートのかけらを得る（実行キュー13）────────────────────
	// 端数は `player.heartPieces`（0〜HEART_PIECES_PER_HEART-1）に持つ。揃った瞬間に
	// 器1個へ換える＝器と同じ3点セット（maxHearts/maxHp/hp）は `gainHeartContainer` に任せる。
	// 戻り値＝器になったか（文言を分けるため）。
	function gainHeartPiece() {
		const player = getPlayer();
		player.heartPieces = (Number.isFinite(player.heartPieces) ? player.heartPieces : 0) + 1;
		if (player.heartPieces < HEART_PIECES_PER_HEART) return false;
		player.heartPieces -= HEART_PIECES_PER_HEART;
		gainHeartContainer();
		return true;
	}

	// ── 光の紋章を得る（実行キュー45）──────────────────────
	// 個数は `player.emblems`。`EMBLEMS_FOR_AURA` 個で剣にオーラが宿る（効果は
	// `hasSwordAura(player)` で読む＝別の旗を持たない）。戻り値＝この1個でそろったか。
	function gainEmblem() {
		const player = getPlayer();
		const before = Number.isFinite(player.emblems) ? player.emblems : 0;
		// キュー109 ③：引き継いだ周回は「引き継いだ数まで」＝そろっていたら増えない＝演出も出ない。
		const carried = carriedGain(player, 'emblems');
		player.emblems = carried ?? before + 1;
		return player.emblems === EMBLEMS_FOR_AURA && before < EMBLEMS_FOR_AURA;
	}

	// ── 剣技の巻物を得る（実行キュー100）──────────────────────
	// 個数は `player.scrolls`。回転斬りの段は `spinLevelOf(player)` で読む（別の旗を持たない）。
	// 戻り値＝拾った後の個数。キュー109 ③：引き継いだ周回は増えないことがある＝`player._scrollGained` が増えたか。
	function gainScroll() {
		const player = getPlayer();
		const before = Number.isFinite(player.scrolls) ? player.scrolls : 0;
		const carried = carriedGain(player, 'scrolls');
		player.scrolls = carried ?? before + 1;
		player._scrollGained = player.scrolls > before;
		return player.scrolls;
	}

	// ── サブアイテムを与える ──────────────────────────────
	function giveSubItem(id) {
		const player = getPlayer();
		const meta = ITEM_META[id];
		// ⚠️ ITEM_META に無い id／`grantable: false` の id ではスロットを作らない。
		// 作ると「メタの無いサブアイテム」が持ち物に並び、ポーズ画面はスプライトも
		// 名前も引けず生の id を文字で並べる（2026-09-05 のユーザー報告＝宝箱が
		// `item:'rupee'` を指定していて欄に "rupee" と出た）。ルピーは所持金であって
		// サブアイテムではない＝宝箱側は `{type:'rupee', value:N}` で書く。
		if (!meta || meta.grantable === false) {
			console.warn(`[item] 渡せないサブアイテム id: ${id}`);
			return false;
		}
		// キュー13 ③：上限つきの道具（回復薬・妖精の瓶＝各1本）は満杯なら渡さない＝false。
		// ⚠️ 呼び手（床の薬・宝箱・店・くじ）は**先に `isStackFull` で確かめて**、取らずに
		//    残す／代金を取らない。ここは最後の砦（素通りで数を増やさない）。
		if (isStackFull(player, id)) return false;
		if (meta?.type === 'passive') {
			if (id === 'heartContainer') gainHeartContainer();
			else if (id === 'heartPiece') gainHeartPiece();
			else if (id === 'emblem')    gainEmblem();
			else if (id === 'scroll')    gainScroll();
			else if (id === 'ladder')    player.hasLadder  = true;
			else if (id === 'quiver')    player.maxArrows  = (player.maxArrows  ?? 8) + 8;
			else if (id === 'bombBag')   player.maxBombs   = (player.maxBombs   ?? 8) + 8;
			else if (id === 'swiftBoots') player.hasSwiftBoots = true;
			else if (id === 'goldGarb')  player.hasGoldGarb = true;  // 見た目は呼び手の renderChars で金に変わる
			else if (id === 'fairy')     player.fairies = stackCount(player, 'fairy') + 1;
			return true;
		}
		// 矢/爆弾は上限でクランプ（quiver/bombBag 拡充後の新上限も反映）。回復薬は ITEM_STACK_MAX。
		const cap = id === 'bomb' ? (player.maxBombs ?? 8)
		          : id === 'bow'  ? (player.maxArrows ?? 8)
		          : (ITEM_STACK_MAX[id] ?? Infinity);
		// 初回取得は `defaultStack`（1セット分）＝弓矢なら10本・爆弾なら3個。
		// 無い道具は1個（笛・ロウソクは uses:Infinity ∴数を持たない）。
		if (!player.subItems[id]) {
			const first = meta?.uses === Infinity ? Infinity : (meta?.defaultStack ?? 1);
			player.subItems[id] = { count: first === Infinity ? Infinity : Math.min(first, cap) };
		} else if (meta?.uses !== Infinity) {
			// `addStack` ＝上限でクランプしつつ、上限を超えて持っている分は**減らさない**
			// （items.js の注記＝拾った・貰ったのに減るのを禁ずる）。
			player.subItems[id].count = addStack(player.subItems[id].count, 1, cap);
		}
		if (!player.activeSubItem) player.activeSubItem = id;
		maybeShowSubItemHint();
		return true;
	}

	// ── 報酬付与（チェストとガチャの共通ロジック）──────────
	// content: { type, item?, swordTier?, armorTier?, shieldTier?, boomerangTier?, value? }
	// 戻り値: メッセージ文字列（pulse は呼び出し側で行う）
	function grantReward(content) {
		const player = getPlayer();
		if (content.type === 'item') {
			// ハートのかけら＝「あと何個で器か」を文に出す（何個集めたかは画面の他の場所に
			// 出ていない∴拾った瞬間に知らせる）。4つ目は器になったことを言う。
			if (content.item === 'heartPiece') {
				const became = gainHeartPiece();
				const left = HEART_PIECES_PER_HEART - player.heartPieces;
				return became
					? `ハートのかけら が ${HEART_PIECES_PER_HEART}つ そろった！ ハートの器 になった！`
					: `ハートのかけら を手に入れた！（あと ${left} つで ハートの器）`;
			}
			// 光の紋章＝集まり具合（n/8）だけを言う。**そろうまで効果（オーラ）は明かさない**
			// （2026-10-11 ユーザー判定＝そろった瞬間の驚きにする）。そろった1個で効果を言う。
			if (content.item === 'emblem') {
				const done = gainEmblem();
				// キュー 0o: そろった瞬間の演出（紋章が1つに合わさり剣へ光を注ぐ＝game/aura-awakening.js）。
				if (done) deps.onAuraAwakened?.();
				return done
					? `光の紋章 が ${EMBLEMS_FOR_AURA}つ そろった！ 剣に 光の オーラ が 宿った！（剣が 1マス 先の 敵まで 届く）`
					: `光の紋章 を手に入れた！（${player.emblems}/${EMBLEMS_FOR_AURA}）`;
			}
			// 剣技の巻物（キュー100）＝集まり具合（n/8）。回転斬りが出る4つ目と、2マス先まで届く8つ目で
			// 初めて効果を言う（紋章と同じ＝それまでは何が起きるか明かさない）。
			if (content.item === 'scroll') {
				const n = gainScroll();
				if (!player._scrollGained) return `剣技の巻物 を手に入れた！（${n}/${SCROLLS_FOR_WIDE_SPIN}）`;
				if (n === SCROLLS_FOR_SPIN) return `剣技の巻物 を手に入れた！（${n}/${SCROLLS_FOR_WIDE_SPIN}） 回転斬り を覚えた！（剣を 溜めて 満タンで 放つと まわりの 敵を 斬る）`;
				if (n === SCROLLS_FOR_WIDE_SPIN) return `剣技の巻物 が ${SCROLLS_FOR_WIDE_SPIN}つ そろった！ 回転斬り が 2マス先 まで 届く！`;
				return `剣技の巻物 を手に入れた！（${n}/${SCROLLS_FOR_WIDE_SPIN}）`;
			}
			// 上限つきの道具が満杯（キュー13 ③）＝渡さず、そう言う。宝箱と店は先に確かめて
			// 開けない／売らない∴ここに来るのはくじ・ボス報酬だけ。
			if (isStackFull(player, content.item)) {
				return `${content.name ?? ITEM_META[content.item]?.name ?? content.item} は もう持てない…`;
			}
			// 渡せない id（未定義／床タイル専用）は「手に入れた！」と嘘をつかない＝空文字。
			// キュー95：数の付いた宝箱（`count`＝例 爆弾×5）。giveSubItem は初回 1セット・2回目以降 +1 しか
			// 渡さない∴足りない分を上限まで足す（矢・爆弾だけ＝上限の欄を持つ道具）。
			const hadBefore = !!player.subItems?.[content.item];
			// キュー109 ④：金の装束を引き継いだ周回で裏ボスをもう一度倒しても、装束を得る演出は出さない。
			const hadGarb = content.item === 'goldGarb' && !!player.hasGoldGarb;
			if (!giveSubItem(content.item)) return '';
			if ((content.count ?? 1) > 1 && (content.item === 'bomb' || content.item === 'bow')) {
				const given = hadBefore ? 1 : (ITEM_META[content.item]?.defaultStack ?? 1);
				const extra = content.count - given;
				const cap = content.item === 'bomb' ? (player.maxBombs ?? 8) : (player.maxArrows ?? 8);
				if (extra > 0) player.subItems[content.item].count = addStack(player.subItems[content.item].count, extra, cap);
				updateHud();
			}
			// 金の装束＝入手の瞬間にオーラの中で姿が変わる演出（game/garb-awakening.js）。効果は文に書かない
			// （2026-10-17 ユーザー決定「どんな効果があるのかはプレーヤー自身が体感して理解するだけで」）。
			if (content.item === 'goldGarb' && !hadGarb) deps.onGoldGarbAwakened?.();
			// ⚠️ 上限を広げる passive（矢筒・爆弾袋）は**サブアイテム欄に並ばない**
			// （`giveSubItem` の passive 分岐は早期 return ∴ヒントも出ない）＝名前だけでは
			// 何が増えたのか分からない。下の 'ladder' 分岐と同じ作法で効果を文に足す。
			// 疾風の靴は**使い方**を言う＝欄に並ばない∴ここで言わないと Shift に気づく道が無い。
			const note = content.item === 'quiver'  ? `（矢を ${player.maxArrows} 本まで 持てる）`
			           : content.item === 'bombBag' ? `（爆弾を ${player.maxBombs} 個まで 持てる）`
			           : content.item === 'swiftBoots' ? '（Shift を 押している間 速く 走れる）'
			           : content.item === 'fairy' ? '（倒れても 一度だけ よみがえる）'
			           : '';
			return `${content.name ?? content.item} を手に入れた！${note}`;
		} else if (content.type === 'weapon') {
			const tierIndex = content.swordTier ?? 0;
			const tier = SWORD_TIERS[tierIndex];
			if (equipSwordTier(tierIndex)) {
				updateHud();
				return `${tier.name} を手に入れた！（ATK+${tier.atk}）`;
			} else {
				return `${tier?.name ?? '剣'} を拾った（今の剣の方が強い）`;
			}
		} else if (content.type === 'armor') {
			const tierIndex = content.armorTier ?? 0;
			const tier = ARMOR_TIERS[tierIndex];
			if (equipArmorTier(tierIndex)) {
				updateHud();
				return `${tier.name} を手に入れた！（DEF+${tier.def}）`;
			} else {
				return `${tier?.name ?? '防具'} を拾った（今の防具の方が強い）`;
			}
		} else if (content.type === 'shield') {
			const tierIndex = content.shieldTier ?? 0;
			const tier = SHIELD_TIERS[tierIndex];
			if (equipShieldTier(tierIndex)) {
				updateHud();
				return `${tier.name} を手に入れた！`;
			} else {
				return `${tier?.name ?? 'たて'} を拾った（今の盾の方が強い）`;
			}
		} else if (content.type === 'boomerang') {
			// Phase 9-6: 銀のブーメラン（ティア差し替え。海の主の bossReward で使う）
			const tierIndex = content.boomerangTier ?? 0;
			const tier = BOOMERANG_TIERS[tierIndex];
			if (equipBoomerangTier(tierIndex)) {
				updateHud();
				return `${tier.name} を手に入れた！（ATK${tier.atk}・射程${tier.maxRange}）`;
			} else {
				return `${tier?.name ?? 'ブーメラン'} を拾った（今のブーメランの方が強い）`;
			}
		} else if (content.type === 'rupee') {
			// ⚠️ 数でない額面（旧データの `value: 'large'` など）を足すと文字列連結になり
			// 所持ルピーが "12large" に化けて HUD もセーブも壊れる∴数だけ受ける。
			const add = Number.isFinite(content.value) ? content.value : 1;
			player.rupees += add;
			return `ルピー ×${add}`;
		} else if (content.type === 'heartContainer') {
			gainHeartContainer();
			return 'ハートの器を手に入れた！';
		} else if (content.type === 'ladder') {
			player.hasLadder = true;
			return 'はしごを手に入れた！水や穴を渡れる';
		}
		return '';
	}

	// ── 宝箱を開ける ──────────────────────────────────────
	function openChest(posKey, ss) {
		const stageData = getStageData();
		const content = stageData.chestContents?.[posKey];
		// キュー13 ③：中身が上限つきの道具で満杯なら**開けない**＝宝箱はそのまま残り、
		// 薬を使ってから取りに来られる（床の矢束と同じ「持てないなら取らない」）。
		if (content?.type === 'item' && isStackFull(getPlayer(), content.item)) {
			pulse(`{{chest}} ${content.name ?? ITEM_META[content.item]?.name ?? content.item} が入っている……もう持てない！`, 2400);
			return;
		}
		ss.openedChests.add(posKey); playSound('chest');
		if (content) {
			const msg = grantReward(content);
			// 渡せない指定（未知の type／渡せない item）は空文字が返る＝宝箱の絵だけの
			// 無言の泡を出さず、空箱と同じ文にする（指定の間違いはテストで赤くする側）。
			// 出している長さは文の長さに合わせる（1文字 100ms・最短は従来の 2 秒）。
			// 効果や使い方を括弧で足した文（矢筒・疾風の靴）は 2 秒では読み切れない。
			// 文の頭の絵は**取った物の絵**（キュー37・ユーザー指摘「ゲットしたのは宝箱じゃない」）。
			// 宝箱の絵のままなのは「何も取っていない」2つ＝空箱と、上の「もう持てない」（開けない）。
			const ms = Math.max(2000, [...msg].length * 100);
			pulse(msg ? `{{${rewardIconKey(content)}}} ${msg}` : '{{chest}} 宝箱は空だった…', ms);
		} else { pulse('{{chest}} 宝箱は空だった…'); }
		renderBoard(); renderChars(); updateHud(); saveGame();
	}

	// ── ダンジョンアイテム取得 ────────────────────────────
	function pickDungeonItem(tile, posKey, ss) {
		const player = getPlayer();
		if (ss.pickedKeys.has(posKey)) return false;
		ss.pickedKeys.add(posKey);
		if (!player.dungeonItems) player.dungeonItems = {};
		if (!player.dungeonItems[getCurrentLayer()]) {
			player.dungeonItems[getCurrentLayer()] = { hasMap: false, hasCompass: false };
		}
		if (tile === TILE.ITEM_DUNGEON_MAP) {
			player.dungeonItems[getCurrentLayer()].hasMap = true;
			// field で拾ったときは「ダンジョンの地図」ではない＝ポーズ画面に出るのは
			// ルミア地方の見取り図（キュー15）∴文もそれに合わせる。
			const isField = getCurrentLayer() === 'field';
			playSound('item');
			pulse(isField ? '{{map}} ルミア地方の地図を手に入れた！' : '{{map}} ダンジョンの地図を手に入れた！');
			// キュー17-10b＝町は目的地マークを持たない＝地図を拾った時点で村の印を直接立てる
			// （会話を介さない＝commitDialogMarks とは別経路。deps.grantMark は shared/marks.js addMark の薄い包み）。
			if (isField) deps.grantMark?.({ ...FIELD_MAP_MARK });
		} else if (tile === TILE.ITEM_COMPASS) {
			player.dungeonItems[getCurrentLayer()].hasCompass = true;
			playSound('item'); pulse('{{compass}} コンパスを手に入れた！');
		}
		deps.updateDungeonHud(getCurrentLayer());
		renderBoard(); renderChars(); updateHud(); saveGame();
		return true;
	}

	// ── タイルイベント（踏んだセルの処理） ──────────────────
	function handleTileEvent() {
		const stageData = getStageData();
		const player    = getPlayer();
		const r   = toTileRow(player.y);
		const c   = toTileCol(player.x);
		const posKey = `${r},${c}`;
		const tile   = stageData.tiles[r]?.[c];
		const ss     = getSS(getCurrentLayer(), getStageKey());
		if (!tile) return;

		// キュー112b（2026-11-22 ユーザー判断「すでに理想状態になっているのであれば石は動かない状態にする」）：
		// 部屋ごとの指定 stageData.lockStonesAt（セルの配列）に乗ったら石を固める（stonesLocked＝笛でも出入りでも
		// 戻らない）。パズルが解けないと乗れないマスを指定する＝D8 `2,4` は沈めた石の泥橋の先（宝箱の小島）。
		// そこで笛を吹くと橋が消えて戻れなかった（状態空間の計測で発覚・宝箱を開ける前のはしごの上も同じ）。
		if (!ss.stonesLocked && stageData.lockStonesAt?.includes(posKey)) ss.stonesLocked = true;

		// 祭壇から離れたら再判定できるようにガードを解除する
		if (tile !== TILE.ALTAR) _lastAltarPosKey = null;

		if (tile === TILE.KEY && !ss.pickedKeys.has(posKey)) {
			// 未出現（showConditions 未達）の鍵は踏んでも拾えない＝描画とガードを一致させる。
			// これが無いと「見えない鍵の上を歩いて取る」抜け道で関門が無意味になる。
			const keyCond = stageData.showConditions?.[posKey];
			if (keyCond && !ss.conditionsMet.has(posKey)) return;
			ss.pickedKeys.add(posKey); player.keys++;
			playSound('key'); pulse('{{key}} 鍵を手に入れた！');
			renderBoard(); renderChars(); updateHud(); saveGame(); return;
		}
		if (tile === TILE.BUTTON) {
			// 飛んでいる間は押さない（キュー86・ユーザー決定 2026-10-19）。石はボタンに乗せられる＝今のまま。
			if (!player.flying && !ss.switchStates[posKey]) {
				ss.switchStates[posKey] = true;
				playSound('switch');
				refreshGates();
				evaluateConditions();
				renderBoard(); renderChars(); saveGame();
			}
			return;
		}
		if (tile === TILE.ITEM_SWORD && !ss.pickedKeys.has(posKey)) {
			ss.pickedKeys.add(posKey);
			const tierIndex = stageData.floorItems?.[posKey]?.swordTier ?? 0;
			if (equipSwordTier(tierIndex)) {
				const tier = SWORD_TIERS[tierIndex];
				playSound('item'); pulse(`{{sword}} ${tier.name}を手に入れた！（ATK+${tier.atk}）`);
			} else {
				const tier = SWORD_TIERS[tierIndex];
				playSound('item'); pulse(`{{sword}} ${tier?.name ?? '剣'}を拾った（今の剣の方が強い）`);
			}
			renderBoard(); renderChars(); updateHud(); saveGame(); return;
		}
		if (tile === TILE.ITEM_SHIELD && !ss.pickedKeys.has(posKey)) {
			ss.pickedKeys.add(posKey);
			const tierIndex = stageData.floorItems?.[posKey]?.shieldTier ?? 0;
			if (equipShieldTier(tierIndex)) {
				const tier = SHIELD_TIERS[tierIndex];
				playSound('item'); pulse(`{{shield}} ${tier.name}を手に入れた！`);
			} else {
				const tier = SHIELD_TIERS[tierIndex];
				playSound('item'); pulse(`{{shield}} ${tier?.name ?? 'たて'}を拾った（今の盾の方が強い）`);
			}
			renderBoard(); renderChars(); updateHud(); saveGame(); return;
		}
		if (tile === TILE.ITEM_ARMOR && !ss.pickedKeys.has(posKey)) {
			ss.pickedKeys.add(posKey);
			const tierIndex = stageData.floorItems?.[posKey]?.armorTier ?? 0;
			if (equipArmorTier(tierIndex)) {
				const tier = ARMOR_TIERS[tierIndex];
				playSound('item'); pulse(`{{armor}} ${tier.name}を手に入れた！（DEF+${tier.def}）`);
			} else {
				const tier = ARMOR_TIERS[tierIndex];
				playSound('item'); pulse(`{{armor}} ${tier?.name ?? '防具'}を拾った（今の防具の方が強い）`);
			}
			renderBoard(); renderChars(); updateHud(); saveGame(); return;
		}
		if (tile === TILE.ITEM_BOOMERANG && !ss.pickedKeys.has(posKey)) {
			ss.pickedKeys.add(posKey);
			// Phase 9-6: 床置きブーメランもティアを持てる（剣/盾/防具と同型）。
			// 既定は 0（木）＝既存マップのブーメランは今までどおり。
			const tierIndex = stageData.floorItems?.[posKey]?.boomerangTier ?? 0;
			const tier = BOOMERANG_TIERS[tierIndex];
			if (equipBoomerangTier(tierIndex)) {
				playSound('item'); maybeShowSubItemHint(); pulse(`{{boomerang}} ${tier.name}を手に入れた！`);
			} else {
				playSound('item'); maybeShowSubItemHint(); pulse(`{{boomerang}} ${tier?.name ?? 'ブーメラン'}を拾った（今のブーメランの方が強い）`);
			}
			renderBoard(); renderChars(); updateHud(); saveGame();
			return;
		}
		// ── 数を持つ床アイテム（矢束 '6' / 爆弾 '5'）─ 実行キュー19（2026-09-21）──
		// 仕様表は `shared/tiles.js FLOOR_STACK_TILES`（増やす道具・既定本数・必要な道具・
		// 上限欄）。**得る物が無いときはタイルを消さない**＝満タンで踏んだ矢束や、弓を
		// 持たずに踏んだ矢束が永久に失われない（拾えた時だけ `pickedKeys` に入れる）。
		if (FLOOR_STACK_TILES[tile] && !ss.pickedKeys.has(posKey)) {
			const spec  = FLOOR_STACK_TILES[tile];
			const label = TILE_META[tile]?.label ?? spec.item;
			// 弓を手にする前の矢束は拾えない（`requires`＝矢の残弾が弓スロットに載る都合。
			// 詳細は FLOOR_STACK_TILES の注記）。タイルは残る＝弓を得てから取りに来られる。
			if (spec.requires && !ownsItem(player, spec.requires)) {
				const reqName = ITEM_META[spec.requires]?.name ?? spec.requires;
				pulse(`{{${spec.icon}}} ${label}だ……${reqName}が無いと持っていけない`);
				return;
			}
			const addCount = stageData.floorItems?.[posKey]?.count ?? (ITEM_META[spec.item]?.defaultStack ?? 1);
			if (!player.subItems[spec.item]) player.subItems[spec.item] = { count: 0 };
			const cap  = player[spec.cap] ?? 8;
			const prev = player.subItems[spec.item].count;
			player.subItems[spec.item].count = addStack(prev, addCount, cap);
			if (player.subItems[spec.item].count <= prev) {
				pulse(`{{${spec.icon}}} もう持てない！`); return;
			}
			ss.pickedKeys.add(posKey);
			if (!player.activeSubItem) player.activeSubItem = spec.item;
			playSound('item'); maybeShowSubItemHint(); pulse(`{{${spec.icon}}} ${label} ×${addCount} を手に入れた！`);
			renderBoard(); renderChars(); updateHud(); saveGame();
			return;
		}
		// 回復薬は小・大とも1本まで（キュー13 ③）＝満杯なら拾わずに床に残す（矢束と同じ）。
		if (tile === TILE.ITEM_HEAL_POTION && !ss.pickedKeys.has(posKey)) {
			if (isStackFull(player, 'healPotion')) { pulse('{{potion}} 回復薬（小）は もう持てない！'); return; }
			ss.pickedKeys.add(posKey);
			giveSubItem('healPotion');
			playSound('item'); pulse('{{potion}} 回復薬（小）を手に入れた！');
			renderBoard(); renderChars(); updateHud(); saveGame(); return;
		}
		if (tile === TILE.ITEM_BIG_HEAL_POTION && !ss.pickedKeys.has(posKey)) {
			if (isStackFull(player, 'bigHealPotion')) { pulse('{{potionBig}} 回復薬（大）は もう持てない！'); return; }
			ss.pickedKeys.add(posKey);
			giveSubItem('bigHealPotion');
			playSound('item'); pulse('{{potionBig}} 回復薬（大）を手に入れた！');
			renderBoard(); renderChars(); updateHud(); saveGame(); return;
		}
		if (tile === TILE.ITEM_HEART_CONTAINER && !ss.pickedKeys.has(posKey)) {
			ss.pickedKeys.add(posKey);
			gainHeartContainer();
			playSound('item'); pulse('{{heart}} ハートの器を手に入れた！');
			renderBoard(); renderChars(); updateHud(); saveGame(); return;
		}
		if (tile === TILE.ITEM_RUPEE && !ss.pickedKeys.has(posKey)) {
			ss.pickedKeys.add(posKey); player.rupees += 1;
			playSound('rupee'); pulse('{{rupee}} ルピー ×1');
			renderBoard(); renderChars(); updateHud(); saveGame(); return;
		}
		if (tile === TILE.ITEM_RUPEE_LARGE && !ss.pickedKeys.has(posKey)) {
			ss.pickedKeys.add(posKey); player.rupees += 5;
			playSound('rupee'); pulse('{{rupeeBlue}} ルピー ×5');
			renderBoard(); renderChars(); updateHud(); saveGame(); return;
		}
		if (tile === TILE.ITEM_TRIFORCE_PIECE && !ss.pickedKeys.has(posKey)) {
			ss.pickedKeys.add(posKey); player.triforceCount++;
			console.log(`[TRIFORCE] handleTileEvent: ITEM_TRIFORCE_PIECE picked at ${posKey}, triforceCount=${player.triforceCount}`);
			playSound('item'); pulse('{{triforce}} 星の欠片を手に入れた！');
			renderBoard(); renderChars(); updateHud(); saveGame();
			checkTriforceClear();
			return;
		}
		if ((tile === TILE.ITEM_DUNGEON_MAP || tile === TILE.ITEM_COMPASS) && !ss.pickedKeys.has(posKey)) {
			pickDungeonItem(tile, posKey, ss); return;
		}
		if (tile === TILE.CHEST && !ss.openedChests.has(posKey)) {
			const chestCond = stageData.showConditions?.[posKey];
			if (chestCond && !ss.conditionsMet.has(posKey)) {
				pulse('？ 何かが封印されているようだ…', 1500);
				return;
			}
			openChest(posKey, ss); return;
		}
		if (tile === TILE.MAP_ENTER) { checkStageTransition(); return; }
		if (tile === TILE.ALTAR) {
			// 古代の祭壇：踏むたびに判定（羽衣未取得なら捧げる／取得済なら案内）。
			// 同じセルに乗りっぱなしで連打しないよう、直前に処理したセルを記録する。
			if (_lastAltarPosKey !== posKey) {
				_lastAltarPosKey = posKey;
				offerAtAltar();
			}
			return;
		}
		if (tile === TILE.HOUSE_DOOR) {
			showHouseDoorAnimation(r, c);
			return;
		}
		// フロアドロップを踏んだら拾う（雑魚撃破ドロップ・Phase 9-5c）
		deps.pickupFloorDropAt?.(r, c);
	}

	// ── ブーメランによるフィールドアイテム回収 ───────────────
	// ブーメランが通過したセル (r, c) の鍵・ルピー・回復薬を拾う。
	// 初代ゼルダ式（Phase 4-6）＝拾った瞬間に加算せず、ブーメランに「くっつけて」
	// 持ち帰り、キャッチ成立時に確定加算する。
	//   collectFieldItem(r, c)      … 拾えるアイテムがあれば carried 記述子を返す（無ければ null）。
	//                                 記述子を返す時点でタイルは pickedKeys で隠す（二重表示回避）が、
	//                                 player への加算はしない（＝運搬中）。
	//   finalizeCarried(carried)    … キャッチ成立時に player へ確定加算する。
	//   restoreCarried(carried)     … 取り逃し（戻れず消滅）時にタイルを復活させる（その場に残す）。
	// pickedKeys に登録済みならスキップ（handleTileEvent と同じガード）。
	function collectFieldItem(r, c) {
		const stageData = getStageData();
		const tile      = stageData.tiles[r]?.[c];
		if (!tile) return null;
		const ss     = getSS(getCurrentLayer(), getStageKey());
		const posKey = `${r},${c}`;
		if (ss.pickedKeys.has(posKey)) return null;
		// 未出現（showConditions 未達）のアイテムはブーメランでも運べない。
		// handleTileEvent 側だけ塞いでここを開けておくと、関門を解かずに
		// ブーメランで鍵だけ持ち帰れてしまう（＝関門が無意味になる）。
		const itemCond = stageData.showConditions?.[posKey];
		if (itemCond && !ss.conditionsMet.has(posKey)) return null;

		let info = null;
		if (tile === TILE.KEY) {
			info = { keys: 1, rupees: 0, spr: 'key',   pal: 'key',       sound: 'key',   msg: '{{boomerang}}{{key}} ブーメランが鍵を持ち帰った！' };
		} else if (tile === TILE.ITEM_RUPEE) {
			info = { keys: 0, rupees: 1, spr: 'rupee', pal: 'rupee',     sound: 'rupee', msg: '{{boomerang}}{{rupee}} ブーメランがルピーを持ち帰った！' };
		} else if (tile === TILE.ITEM_RUPEE_LARGE) {
			info = { keys: 0, rupees: 5, spr: 'rupee', pal: 'rupeeBlue', sound: 'rupee', msg: '{{boomerang}}{{rupeeBlue}} ブーメランがルピー×5を持ち帰った！' };
		}
		// 回復薬（小・大）も運べる（キュー92 の6室目・D4 `4,1`「溶岩の川向こうの薬棚」）。
		// 床の薬を踏んだときと同じく**満杯なら拾わない**＝タイルは残る（飲んでから取りに来られる）。
		// 地図・コンパスは運ばない（D2 `3,2`「地下水路の向こうの地図」がそれを前提にしている）。
		// spr/pal は床の絵（shared/tile-sprites.js）・icon は文中の絵（shared/ui-icons.js のキー）。
		const potion = tile === TILE.ITEM_HEAL_POTION    ? { id: 'healPotion',    spr: 'potion',        pal: 'potion',    icon: 'potion',    label: '回復薬（小）' }
		             : tile === TILE.ITEM_BIG_HEAL_POTION ? { id: 'bigHealPotion', spr: 'bigHealPotion', pal: 'potionBig', icon: 'potionBig', label: '回復薬（大）' }
		             : null;
		if (potion) {
			if (isStackFull(getPlayer(), potion.id)) { pulse(`{{${potion.icon}}} ${potion.label}は もう持てない！`); return null; }
			ss.pickedKeys.add(posKey);
			renderBoard(); renderChars();
			const restore = () => { ss.pickedKeys.delete(posKey); renderBoard(); renderChars(); };
			return {
				spr: potion.spr, pal: potion.pal,
				apply() {
					// 運んでいる間に別の薬で満杯になっていたら、床へ戻す（運んだ薬を消さない）。
					if (!giveSubItem(potion.id)) { restore(); pulse(`{{${potion.icon}}} ${potion.label}は もう持てない！`); return; }
					playSound('item'); pulse(`{{boomerang}}{{${potion.icon}}} ブーメランが${potion.label}を持ち帰った！`);
					renderChars(); updateHud(); saveGame();
				},
				restore,
			};
		}
		if (!info) return null;

		// タイルを隠す（運搬アイコンと重複表示させない）。加算は保留。
		// renderBoard() は char-layer を作り直す＝直後に renderChars() を呼ばないと
		// プレイヤー/敵スプライトが消える（ブーメラン飛行中に発火するのでこれが必須）。
		ss.pickedKeys.add(posKey);
		renderBoard(); renderChars();
		// carried 記述子＝運搬アイコン用の spr/pal ＋ キャッチ/取り逃し時の closure。
		return {
			spr: info.spr, pal: info.pal,
			apply() {
				const player = getPlayer();
				player.keys   += info.keys   || 0;
				player.rupees += info.rupees || 0;
				playSound(info.sound); pulse(info.msg);
				renderChars(); updateHud(); saveGame();
			},
			restore() { ss.pickedKeys.delete(posKey); renderBoard(); renderChars(); },
		};
	}

	// キャッチ成立：運搬中アイテムの効果を確定適用する。
	function finalizeCarried(carried) { carried?.apply?.(); }

	// 取り逃し：運搬中アイテムを元の位置に戻す（永久ロス回避）。
	function restoreCarried(carried) { carried?.restore?.(); }

	// ── ドロップエフェクト ────────────────────────────────
	// 10e: `iconKey` は shared/ui-icons.js UI_ICON のキー（'heart' / 'rupee' …）。
	// 絵文字ではなくアイテムと同じ絵を浮かせる＝「同じ物は同じ絵」（絵が引けない時だけ
	// `fallbackText` の文字を出す）。
	function spawnDropEffect(r, c, iconKey, color, fallbackText = '') {
		const charLayerEl = getCharLayerEl();
		if (!charLayerEl) return;
		const cellPx = getCellPx();
		const el = document.createElement('div');
		el.style.cssText = `
			position:absolute;
			left:${(c + 0.5) * cellPx}px;
			top:${(r + 0.2) * cellPx}px;
			transform:translateX(-50%);
			font-size:${Math.round(cellPx * 0.55)}px;
			color:${color};
			z-index:25;
			pointer-events:none;
			animation:drop-popup 0.6s ease-out forwards;
		`;
		const cv = iconCanvas(iconKey, Math.round(cellPx * 0.55));
		if (cv) { cv.style.position = 'static'; cv.style.transform = 'none'; el.appendChild(cv); }
		else el.textContent = fallbackText || iconKey;
		charLayerEl.appendChild(el);
		setTimeout(() => el.remove(), 650);
	}

	return {
		movePlayer,
		handleTileEvent,
		checkSwitchOff,
		syncEnemyButtons, // キュー93: 重しの敵（毒沼ヒル）がボタンを押す＝game.js gameTick が enemyTick の後に呼ぶ
		toggleSwitch,
		setActiveColor,
		giveSubItem,
		gainHeartContainer,
		spawnDropEffect,
		toggleFlight,
		collectFieldItem,
		finalizeCarried,  // Phase 4-6: ブーメラン運搬アイテムの確定加算
		restoreCarried,   // Phase 4-6: 取り逃し時にタイルを戻す
		equipSwordTier,   // Phase 7-1: テスト・外部からのティア装備
		equipArmorTier,   // Phase 7-2: 防具ティア装備
		equipShieldTier,  // Phase 7-2: 盾ティア装備
		equipBoomerangTier, // Phase 9-6: ブーメランティア装備（銀のブーメラン）
		grantReward,      // Phase 7-4: 報酬付与の共通化（チェスト/ガチャ共用）
	};
}
