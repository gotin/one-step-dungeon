// ── Blade of Lumia – game.js ──────────────────────────────────
// Phase 1: マップ読み込み・プレイヤー移動（半セル）・ステージ遷移
import { TILE, BG_TILES, FOOT_SOLID_TILES, CANDLE_CLEARABLE_TILES, FLOOR_STACK_TILES } from '../shared/tiles.js';
import { buildExitRegistry as buildExitRegistryShared } from '../shared/exits.js';
import { liftGroundTiles } from '../shared/ground-layer.js';
import { ENEMY_META, ENEMY_SPEED_NORMAL } from '../shared/enemies.js';
import { startsAlert, holdsPost } from '../shared/enemy-alert.js';
import { ITEM_META, EQUIP_META, BOOMERANG_TIERS, ownsItem, addStack, EMBLEMS_FOR_AURA, SCROLLS_FOR_WIDE_SPIN } from '../shared/items.js';
import { arrowPotState, arrowPotRefillCount } from '../shared/arrow-pot.js';
import { playArrowPotFx } from './arrow-pot-effect.js';
let _arrowPotBusy = false;   // 矢の壺の演出中（二度叩きで重ねない）
import { NPC_SPRITE_MAP, NPC_DEFAULT_DIALOG } from '../shared/npcs.js';
import { ARROW_CELL_SCALE } from '../shared/tile-sprites.js';
import {
	SPRITES, PAL, drawSpriteFrame,
	makeSprite, startAnimLoop, redrawAnimSprites,
} from '../shared/sprites.js';
import {
	playSound, playBgm, stopBgm, resumeAudio,
} from '../shared/sounds.js';
// ── 定数（Phase 0-2 Step 1a: constants.js へ切り出し済み）──────
import {
	MOVE_STEP, TICK_MS, INVINCIBLE_MS, HP_PER_HEART,
	MAP_JSON_URL, SAVE_KEY, CLEARED_KEY, DIR_DELTA,
	SWORD_REACH, SWORD_COOLDOWN_MS, STONE_PUSH_COOLDOWN_MS,
	DARK_TOWER_EXIT_ID, CANDLE_FLAME_MAX, RESPAWN_MOVES,
	ATTACK_POSE_MS,
} from './constants.js';
import { applyCarry, readCarry } from './carry-over.js';
// ── セーブ/ロードの純粋変換ロジック（Phase 0-2 Step 1b: save.js へ切り出し）──
import {
	createStageState, serializeStageState, deserializeStageState, sanitizeLoadedPlayer,
} from './save.js';
// ── 通行可否判定・条件評価（Phase 0-2 Step 2: passable.js / conditions.js へ切り出し）──
import { createPassable, STATEFUL_TILES, statefulTileClosed, FLYABLE_OVER } from './passable.js';
import { createConditions } from './conditions.js';
import { createTide } from './tide.js';
// 占有範囲（AABB）の当たり判定＝大型敵（2×2）を取りこぼさないための単一の真実。
// （占有タイルで敵を探す判定は projectile.js の置き炎へ移した＝2026-08-31）
import { toTileIndex } from './hitbox.js';
// ── 描画系（Phase 0-2 Step 3: render-board.js / render-chars.js へ切り出し）──────
import { createRenderBoard, putCellSprite } from './render-board.js';
import { createRenderChars, stoneSpriteOf } from './render-chars.js';
// ── 入力・UI（Phase 0-2 Step 4: input.js / ui.js へ切り出し）──────────────────
import { initInput } from './input.js';
import { createUi, listSubItemKeys, subItemIconCanvas, subItemDisplayName } from './ui.js';
// ── 道具の早替え（X 長押し・実行キュー84）───────────────────────
import { createQuickSwap, QUICK_SWAP_TOUCH_HOLD_MS } from './quick-swap.js';
// ── 転移の石碑（キュー27）─────────────────────────────────────────
import { createWarpMenu } from './warp-menu.js';
import { initPlaytestNotes } from './playtest-notes.js';
import { isEditorPreview } from './dev-tools.js';
import { initSoundToggle } from './sound-toggle.js';
import { warpStoneId, warpLandingCandidates, WARP_NO_LANDING_TILES, listWarpStones } from '../shared/warp-stones.js';
import { noticeId } from '../shared/dialog-variants.js';
import { npcStandsAt } from '../shared/story-events.js';
import { createStoryApproach } from './story-approach.js';
import { createEndingScene } from './ending-scene.js';
import { isTestLayer } from '../shared/layers.js';
// ── 投擲物・爆弾（Phase 0-2 Step 5: projectile.js へ切り出し）───────────────
import { createProjectile } from './projectile.js';
// ── 敵AI（Phase 0-2 Step 5: enemy-ai.js へ切り出し）──────────────────────────
import { createEnemyAi } from './enemy-ai.js';
import { snapshotEnemy } from './enemy-snapshot.js';
// ── プレイヤー移動・タイルイベント（Phase 0-2 Step 5: player.js へ切り出し）──
import { createPlayer, holdMovesUntil, sinkHoldActive } from './player.js';
import { playStoneReturnFx } from './stone-return.js';
import { createAuraAwakening } from './aura-awakening.js';
import { createGarbAwakening } from './garb-awakening.js';
// ── 剣攻撃・ダメージ（Phase 0-2 Step 5: combat.js へ切り出し）───────────────
import { createCombat } from './combat.js';
// ── ボス戦・エンディング（Phase 0-2 Step 5: boss.js へ切り出し）─────────────
import { createBoss } from './boss.js';
import { createZarnelSummon } from './zarnel-summon.js';   // キュー116 ⑤
// ── チャージ攻撃・剣ビーム（Phase 3-1: charge.js へ切り出し）──────────────────
import { createCharge } from './charge.js';
import { createDebuff } from './debuff.js';
// ── 遊びの記録（探索率・宝箱・撃破数・倒れた回数＝実行キュー66）──────────────
import { collectPlayStats, sanitizeCount } from './play-stats.js';
import { initCloudSave, signInWithGoogle, signOut as cloudSignOut, deleteCloudAccount } from './cloud-save.js';   // キュー117


// ── DOM ───────────────────────────────────────────────────────
// HUD・ポーズ・会話・ダンジョン HUD の要素は ui.js が自分で引く（ここで引いても使わない）。
const boardEl          = document.getElementById('board');
const stageLabelEl     = document.getElementById('hud-stage-label');
const gameoverOverlayEl= document.getElementById('gameover-overlay');
const gameoverRetryEl  = document.getElementById('gameover-retry');
// ボス・エンディング
const bossHpbarEl      = document.getElementById('boss-hpbar');
const bossNameEl       = document.getElementById('boss-name');
const bossHpFillEl     = document.getElementById('boss-hp-fill');
const endingOverlayEl  = document.getElementById('ending-overlay');
const endingRestartEl  = document.getElementById('ending-restart');

// ── 状態 ──────────────────────────────────────────────────────
let mapData      = null;
let currentLayer = 'field';
let stageKey     = null;
let stageData    = null;
let stageState   = {};
let exitRegistry = {};

// プレイヤー：x/y はセル単位 float
let player = {
	x: 1, y: 1,          // float 座標（セル）
	hp: 6, maxHp: 6, maxHearts: 3,
	// キュー13: ハートのかけらの端数（0〜3・4つで器1個＝`player.js gainHeartPiece`）。
	heartPieces: 0,
	// キュー45: 光の紋章の個数（8つで剣にオーラ＝items.js hasSwordAura）。
	emblems: 0,
	// キュー100: 剣技の巻物の個数（4つで回転斬り・8つで2マス先まで＝items.js spinLevelOf）。
	scrolls: 0,
	// キュー13 ③: 妖精の瓶の本数（上限1＝items.js ITEM_STACK_MAX・倒れたとき combat.js が使う）。
	fairies: 0,
	atk: 2, def: 0, keys: 0,
	weapon: null, shield: null, armor: null,
	subItems: {}, activeSubItem: null,
	rupees: 0, triforceCount: 0,
	// Phase 9-5a: 矢/爆弾の所持上限（quiver/bombBag で +8 ずつ拡張・最大 32）。
	maxArrows: 8, maxBombs: 8,
	// Phase 9-5b: ステージ移動カウンタ（雑魚リスポーン判定用）。
	stageMoves: 0,
	// Phase 1-3: 翼の羽衣（古代の祭壇で授かる）。暗黒の塔の入り口を通れるようになる。
	hasWingRobe: false,
	// Phase 1-5: 飛行中フラグ（翼の羽衣で離陸中。SKY/WATER を越えられる）。
	flying: false,
	// Phase 4-1: はしご所持フラグ。両隣が地上の水/穴を1セルだけ自動で渡れる。
	hasLadder: false,
	// 実行キュー13（2026-09-29 試作）：疾風の靴。持っていると Shift を押している間だけ速く歩ける
	// （input.js processHeldKeys・DASH_SPEED）。関門の鍵にはしない（IDEA 鉄則）。
	hasSwiftBoots: false,
	// 実行キュー76⑤：金の装束（金翼の邪竜の討伐報酬）。見た目が金・剣が速い・跳ね返しが速い。
	hasGoldGarb: false,
	// Phase 6-1b: 撃破済みボスのタイル文字を記録する Set。NPC 台詞の切り替えに使用。
	defeatedBosses: new Set(),
	// Phase 7-1: 剣ティア（-1=剣なし, 0=木, 1=銅, 2=銀, 3=聖）。
	swordTier: -1,
	// Phase 7-2: 防具ティア（-1=なし, 0=布, 1=鎖, 2=伝説）/ 盾ティア（-1=なし, 0=木, 1=鉄, 2=ミラー）。
	armorTier: -1,
	shieldTier: -1,
	// Phase 9-6: ブーメランティア（-1=未所持, 0=木, 1=銀）。
	boomerangTier: -1,
	// Phase 7-4: ガチャ天井カウンタ。キー="layer:stageKey:posKey"→引いた回数。プレーンオブジェクトなので saveGame で自動保持。
	gachaPulls: {},
	// キュー36: 最大ハートの景品をもう出したくじ（キーは gachaPulls と同じ→true）。1台1回限り。
	gachaPrizeTaken: {},
	// キュー27: 灯った転移の石碑の id（"layer:stage:r,c"）。素の配列＝JSON でそのまま保存できる。
	litWarpStones: [],
	// キュー64: 読み終えた「印を出す版」の id（`shared/dialog-variants.js noticeId()`）。素の配列＝そのまま保存できる。
	readNotices: [],
	// キュー103: 記した出来事の名前（`npcData.setsFlag`）・話しかけに来た人の id（`approachId()`）。素の配列。
	storyFlags: [],
	approachedNpcs: [],
	// キュー65: 遊んでいた時間（ミリ秒）＝step() が世界を進めた分だけ足す（game/play-time.js）。
	playMs: 0,
	// キュー66: 倒した雑魚の延べ数・ゲームオーバーの回数（game/play-stats.js）。
	kills: 0,
	deaths: 0,
	// キュー16: 目的地マーク。NPC・看板が教えた場所を地図に残す。
	// { layer, stage:"x,y", label, kind } の配列＋選択中の id（"layer:x,y"）。
	// ⚠️ 素の配列・文字列にする＝saveGame は player を展開して JSON にする∴
	//    Set / Map にすると保存で `{}` に潰れる（defeatedBosses は専用の変換がある）。
	mapMarks: [],
	selectedMarkId: null,
	// キュー21 F1: 倒したボスが落とし、まだ拾っていない星の欠片 { layer, stage, x, y }。
	// 絵（DOM）と拾う座標（pendingTriforcePos）は部屋を出る／再読込で消えるので、
	// 所在はここ（＝セーブに入る素のオブジェクト）に持ち、入室・描き直しのたびに置き直す。
	pendingTriforce: null,
};

let enemies = [];
let heroDir = 'down';

// ── フロアドロップ（Phase 9-5c）──────────────────────────────────
// 雑魚撃破時にマップ上に一時出現するアイテム。踏むと拾える。
// { r, c, type, until, el, cellPx } の配列（until＝ゲームの時間で消える時刻）。ステージ遷移で全消去。
// ドロップ表示用スプライト（[spr, pal]）＝マップ配置アイテムと同じ絵に揃える（4種とも絵がある）。
const FLOOR_DROP_SPRITES = {
	rupee: ['rupee', 'rupee'],
	heart: ['heart', 'heart'],
	bomb:  ['bombItem', 'bombItem'],
	arrow: ['arrow', 'arrow'],
};
// dot32（32ドット絵）はセル全面に貼るのが既定（10d）＝rupee/heart/bombItem は
// 絵の側の透明余白で正しい大きさに見える。だが arrow の絵（shared/sprites-obj32.js
// arrowGrid()）は余白なしでセルいっぱいの縦向き矢＝全面貼りだと撃った矢
// （game/projectile.js PROJ_SPRITE_SCALE 基準の cellPx*0.35）の約2.9倍になる。
// 絵（3箇所で共有）を描き直さず、落ちアイテムの箱だけ縮める。
// ⚠ 床タイルの矢束（'6'・キュー19）も同じ見かけに揃える＝値は
//   shared/tile-sprites.js の ARROW_CELL_SCALE 1か所だけに置く（2か所に数字を
//   書くと片方だけ直して「落ちている矢と床の矢の大きさが違う」に戻る）。
const FLOOR_DROP_SPRITE_SCALE = { arrow: ARROW_CELL_SCALE };
let activeFloorDrops = [];

let gameTimer       = null;
// ── 論理時間（Phase 0-1）─────────────────────────────────────
// gameTime は step() が 1 フレームごとに TICK_MS 加算する「ゲーム内の論理時刻」(ms)。
// クールダウン・無敵時間・敵AI・爆弾の導火線などゲーム状態に影響するタイマーは
// すべて gameNow() を基準にする（Date.now() ではなく）。これによりテストから
// step(frames) でフレーム単位に決定論的な検証ができる。視覚演出（setTimeout 等）は
// 実時間のままで構わない。
let gameTime        = 0;
function gameNow() { return gameTime; }
let isPaused        = false;
let isDialog        = false;
let isGameover      = false;
let isTransitioning = false;
let warpMenu = null;   // キュー27: 転移の石碑の行き先一覧（createWarpMenu）
let quickSwap = null;  // キュー84: X 長押しの道具の早替え（createQuickSwap）
let storyApproach = null;  // キュー103: 向こうから歩いてきて話しかける人（createStoryApproach）
let endingScene = null;    // キュー108: ザーネルを倒した後の場面（createEndingScene）
let zarnelSummon = null;   // キュー116 ⑤: 女王の周回の闇のザーネルが手下を呼ぶ（createZarnelSummon）
let invincibleUntil = 0;
// MAP_ENTER 遷移直後クールダウン：遷移先に着いた直後は同じ入り口に乗っても再遷移しない
let mapEnterCooldownUntil = 0;
// 疾風の靴＋Shift で走っている最中か（input.js processHeldKeys が毎 tick 立てる）。
// player に持たせない＝セーブに載る必要が無い一時状態（読み手は描画の transition だけ）。
let isDashing       = false;

// ── デバッグモード ────────────────────────────────────────────
// Gキーで切り替え。無敵 + 敵すり抜け + 全アイテム即取得可能
let debugMode = false;

// ── 星の欠片・待機位置（魔王撃破後に出現した欠片の位置） ──
// null = 出現していない。{ x, y } = 拾い待ち
let pendingTriforcePos = null;

// char-layer DOM 要素（キャラクター絶対配置コンテナ）
// Phase 0-2 Step 3: render-board.js と render-chars.js が共有する参照ラッパー。
// renderBoard() が新しい char-layer を作成したとき .value を更新し、
// game.js も含めた読み手は .value 経由で常に最新の要素を読む（別の変数に写して持たない）。
const charLayerElRef = { value: null };  // ← 両モジュールが共有する参照ラッパー

// ── Phase 0-2 Step 4: input.js factory の戻り値を保持（window.__game から参照）──
// initInput 後に _inputModule に代入される。宣言はここに置くことで TDZ を回避。
let _inputModule = null;

// ── ボス撃破・星の欠片収集の状態フラグ（boss.js factory が参照） ──────
// boss.js（createBoss）の deps が getter/setter 経由で読み書きするため、
// factory 呼び出し時点で初期化済みになるよう前方で宣言する。
let _bossDefeating = false;          // ボス撃破演出 実行中フラグ（二重実行防止）
let _pendingTriforcePieceEl = null;  // 出現中の星の欠片 DOM 要素
let _collectingTriforce = false;     // 二重収集防止フラグ
// 剣・石押しのクールダウン論理時刻（combat.js / player.js factory が参照）
// ⚠️ 初期値は `-SWORD_COOLDOWN_MS`＝**起動直後の1振り目を待たせない**。0 にすると
//    `now - last < SWORD_COOLDOWN_MS` が gameTime 0 で成立してしまい、ロード直後の
//    クールダウン1本分（8-4 で 100→300ms）だけ剣が死ぬ（step() で手動に tick を進める
//    テストでは「2フレーム進めてから振る」等の回避策が要っていた＝実害の裏返し）。
let lastSwordTime = -SWORD_COOLDOWN_MS;
let lastStonePushTime = 0;

// ── ユーティリティ ────────────────────────────────────────────
// float 座標 → タイル整数座標（丸めの規則は hitbox.js の toTileIndex が単一の真実＝
// 占有セルを出す enemyOccupiesTile と必ず同じ規則になる）
function toTileRow(y) { return toTileIndex(y); }
function toTileCol(x) { return toTileIndex(x); }

// CSS セルサイズを取得（--cell 変数）
function getCellPx() {
	return parseFloat(getComputedStyle(document.documentElement).getPropertyValue('--cell')) || 48;
}

// セルサイズを整数px に計算して --cell を更新する（格子線防止）
// transform: scale() を使わず --cell を直接変更することでサブピクセルを完全排除
//
// HUD を盤面に重ねない（2026-10-17 ユーザー判定「オーバーレイしてると重なってるところが見づらくて邪魔。
// 別のレーンとして表示する方がよさそう」→ 決定「画面の形で切り替える。それでも変だったら常に上の帯で」）：
//   レーン方式（横長）＝盤面の左右の余白に HUD を収める。右の余白に右の HUD（装備・SUB・所持金）の
//     実際の幅が入り、左にも目的地表示の最低幅（HUD_LANE_MIN_PX）があるときだけ。盤面は画面いっぱい。
//   帯方式（正方形〜縦長）＝上に HUD 専用の帯を取り、盤面はその下の残りの高さに収める。
//   スマホ幅（600px 未満）は mobile.css の段組み（今まで）。
const BASE_CELL = 48;
const HUD_LANE_MIN_PX = 150;
function fitCell(w, h) {
	return Math.max(8, Math.floor(Math.min(w / (stageData.cols * BASE_CELL), h / (stageData.rows * BASE_CELL)) * BASE_CELL));
}
// redrawChars＝セルの大きさが変わったらキャラ・石・落とし物を描き直す（回転・リサイズ・HUD の帯の高さの変化）。
// 位置と寸法は px で書いてある＝描き直さないと次の描き直しまで別の場所に見えた（キュー82⑦・Fable 実装レビュー #15）。
// 画面に入るとき（enterStage）はこの後で renderBoard＋renderChars を呼ぶ＝描き直しは要らない。
function updateBoardScale({ redrawChars = false } = {}) {
	if (!stageData) return;
	const prevCell = getCellPx();
	observeMarkGuide();
	const W = window.innerWidth, H = window.innerHeight;
	const hud = document.getElementById('hud');
	const wrap = document.getElementById('board-wrap');
	let cell = fitCell(W, H);
	let mode = 'mobile';
	if (W >= 600 && hud) {
		const laneW = (W - stageData.cols * cell) / 2;
		// 右の HUD の幅は文字の大きさ（vw）で決まり盤面に依らない＝そのまま測れる（padding は #hud の左右 1.5vw）
		const rightW = (document.getElementById('hud-right')?.offsetWidth ?? 0) + W * 0.015;
		mode = laneW >= Math.max(rightW, HUD_LANE_MIN_PX) ? 'lane' : 'band';
		hud.classList.toggle('hud-lane', mode === 'lane');
		hud.classList.toggle('hud-band', mode === 'band');
		hud.style.setProperty('--lane-w', `${Math.floor(laneW)}px`);
		placeMarkGuide(mode === 'lane');
		if (mode === 'band') {
			// 帯の高さ＝HUD の実際の高さ（目的地表示を上の中央に置いた後で測る）。HUD の大きさが後から
			// 変わったら（絵の読み込み・ハートの増減・目的地の表示切替）observeHudSize が測り直す。
			const bandH = Math.ceil(hud.offsetHeight);
			_hudBandH = bandH;
			cell = fitCell(W, H - bandH);
			// 高さも書く＝responsive.css の `height: 100vh` のままだと、下げた分だけ盤面が画面の下へずれる（撮って踏んだ）
			if (wrap) { wrap.style.top = `${bandH}px`; wrap.style.height = `${H - bandH}px`; }
		} else if (wrap) { wrap.style.top = ''; wrap.style.height = ''; }
	} else {
		hud?.classList.remove('hud-lane', 'hud-band');
		placeMarkGuide(false);
		if (wrap) { wrap.style.top = ''; wrap.style.height = ''; }
	}
	document.documentElement.style.setProperty('--cell', `${cell}px`);
	boardEl.style.transform = ''; // scaleは不使用
	fitMarkGuide();
	if (redrawChars && cell !== prevCell) fx.renderChars();
}

// 目的地表示の置き場所。レーン方式ならハートの下（#hud-left）へ移して2段組み（.in-lane）、
// それ以外は上の中央（#hud-center）。
function placeMarkGuide(inLane) {
	const guide  = document.getElementById('hud-mark-guide');
	const left   = document.getElementById('hud-left');
	const center = document.getElementById('hud-center');
	if (!guide || !left || !center) return;
	const home = inLane ? left : center;
	if (guide.parentElement !== home) home.appendChild(guide);
	guide.classList.toggle('in-lane', inLane);
}

// レーンの中の目的地表示を、折り返さない大きさまで縮める（**実際に測る**＝文字数からの見積もりは
// 余白と2段目（◎ この画面）を甘く見て折り返した・2026-10-17 ユーザーのスクショ）。
// 規則＝名前は6文字以下なら1行・それより長ければ2行まで／2段目（点・矢印・距離）は1行。
// 名前が変わったときも測り直す（MutationObserver・下の observeMarkGuide）。
function fitMarkGuide() {
	const guide = document.getElementById('hud-mark-guide');
	if (!guide) return;
	guide.style.removeProperty('--mark-u');
	if (!guide.classList.contains('in-lane') || guide.classList.contains('hidden')) return;
	const label = document.getElementById('hud-mark-label');
	const dist  = document.getElementById('hud-mark-dist');
	const maxLines = (label?.textContent?.length ?? 0) > 6 ? 2 : 1;
	// 測り始め＝今の文字の大きさ ÷ 11（--mark-u の計算後の値は「calc(…)」の文字のままで数値に読めない）
	let u = (parseFloat(getComputedStyle(guide).fontSize) || 11) / 11;
	const fits = () => {
		const fs = parseFloat(getComputedStyle(guide).fontSize) || 11;
		const lines = label ? Math.round(label.getBoundingClientRect().height / (fs * 1.25)) : 1;
		const distOne = !dist || dist.getBoundingClientRect().height < fs * 1.6;
		// 名前の箱からのはみ出し（2px＝括弧などの字形の張り出しは許す）
		const labelIn = !label || label.scrollWidth <= label.clientWidth + 2;
		return lines <= maxLines && distOne && labelIn && guide.scrollWidth <= guide.clientWidth + 1;
	};
	for (let i = 0; i < 20 && !fits(); i++) {
		u *= 0.92;
		guide.style.setProperty('--mark-u', `${u}px`);
	}
}
let _markGuideObserved = false;
let _hudBandH = 0;
function observeMarkGuide() {
	if (_markGuideObserved) return;
	const guide = document.getElementById('hud-mark-guide');
	if (!guide) return;
	_markGuideObserved = true;
	// 帯方式の高さは HUD の実際の高さ＝測った後で HUD が縮む／伸びると、帯に空きができたり盤面に
	// 重なったりする（読み込み直後に測って帯の中に大きな空きが出た・撮って確認）∴変わったら合わせ直す。
	const hud = document.getElementById('hud');
	if (hud && typeof ResizeObserver !== 'undefined') {
		new ResizeObserver(() => {
			if (hud.classList.contains('hud-band') && Math.abs(Math.ceil(hud.offsetHeight) - _hudBandH) > 1) updateBoardScale({ redrawChars: true });
		}).observe(hud);
	}
	// 名前・距離の文字と表示の切替（hidden）が変わったら測り直す。測り直しは style しか触らない＝自分を呼び直さない。
	new MutationObserver(() => fitMarkGuide())
		.observe(guide, { subtree: true, childList: true, characterData: true, attributes: true, attributeFilter: ['class'] });
}

// ── セーブ・ロード ────────────────────────────────────────────
// シリアライズ/デシリアライズ等の純粋ロジックは save.js に切り出し済み。
// ここでは localStorage への read/write と状態の再代入（game.js のスコープ
// に閉じた副作用）のみを担当する。
function getSS(lk, sk) {
	const k = `${lk}_${sk}`;
	if (!stageState[k]) {
		stageState[k] = createStageState();
		// Phase 4-5 ②: stageData.initLitTorches で事前点灯かがり火を初期化
		const sd = mapData?.layers?.[lk]?.stages?.[sk];
		for (const pk of sd?.initLitTorches ?? []) {
			stageState[k].litTorches.add(pk);
		}
		// Phase 5-1: stageData.initActiveColor で色スイッチの初期色を設定
		if (sd?.initActiveColor) {
			stageState[k].activeColor = sd.initActiveColor;
		}
	}
	return stageState[k];
}

function saveGame() {
	try {
		const playerForSave = { ...player, defeatedBosses: [...(player.defeatedBosses ?? [])] };
		localStorage.setItem(SAVE_KEY, JSON.stringify({
			player: playerForSave,
			stageState: serializeStageState(stageState),
			currentLayer, stageKey, heroDir,
		}));
	} catch (e) { console.warn('saveGame failed:', e); }
}

// キュー66: ゲームオーバーの回数を足す。
// ⚠️ ここで saveGame() は呼ばない＝HP 0・倒れた瞬間の部屋の状態をセーブに残さない（リトライは
// 今までどおりセーブを書かずに続ける）。そのかわり**回数だけ**既存のセーブへ書き足す＝
// ゲームオーバーの画面でタブを閉じて「続きから」でも回数が消えない。
function recordDeath() {
	player.deaths = sanitizeCount(player.deaths) + 1;
	try {
		const raw = localStorage.getItem(SAVE_KEY);
		if (!raw) return;
		const data = JSON.parse(raw);
		if (!data?.player) return;
		data.player.deaths = player.deaths;
		localStorage.setItem(SAVE_KEY, JSON.stringify(data));
	} catch (e) { console.warn('recordDeath failed:', e); }
}

// キュー66: 遊びの記録（ポーズ画面と THE END で読む）。
function getPlayStats() {
	return collectPlayStats(mapData, stageState, player);
}

function loadGame() {
	try {
		const raw = localStorage.getItem(SAVE_KEY);
		if (!raw) return false;
		const data = JSON.parse(raw);
		player       = sanitizeLoadedPlayer({ ...player, ...data.player }, ITEM_META);
		player.defeatedBosses = new Set(data.player?.defeatedBosses ?? []);
		// キュー116：女王の周回か（会話の版 `queen`）。勇者の絵と同じくクリアの印から決める＝古いセーブにも効く
		player.queenRun = hasCleared();
		heroDir      = data.heroDir ?? 'down';
		currentLayer = data.currentLayer ?? 'field';
		stageKey     = data.stageKey ?? null;
		stageState   = deserializeStageState(data.stageState);
		return true;
	} catch (e) { console.warn('loadGame failed:', e); return false; }
}

// ── マップ読み込み ────────────────────────────────────────────
async function loadMapData() {
	const res = await fetch(MAP_JSON_URL);
	mapData   = await res.json();
	liftGroundTiles(mapData);   // キュー42：tiles 層の地面は下地へ（shared/ground-layer.js）
	buildExitRegistry();
}

function buildExitRegistry() {
	// 2026-09-05（実行キュー 0w）＝走査そのものを shared/exits.js へ寄せた
	// （エディタも同じ解決を必要とする＝手書きの対応表を2つ持たない）。
	// 挙動は不変＝`{layer,stage,cell,row,col}` のうち row/col/layer/stage を使うのは
	// これまでと同じ（`cell` は解決器の内部でも使う共有の追加フィールド）。
	exitRegistry = buildExitRegistryShared(mapData);
}

function getStageData(lk, sk) {
	return mapData?.layers?.[lk]?.stages?.[sk] ?? null;
}

// ── ステージ開始 ──────────────────────────────────────────────
function enterStage(lk, sk, pRow, pCol) {
	// 行き先が無い（出口・笛の行き先の書き間違い）＝何も変えずに今の画面に留まる。直す前は層と画面の名前だけを
	// 先に書き換えてから気づいていた＝盤面が null になり次の一歩で例外（キュー82⑩・Fable 実装レビュー #16）。
	const nextStageData = getStageData(lk, sk);
	if (!nextStageData) { console.error(`Stage not found: ${lk}/${sk}`); return; }
	// キュー93: 燃え広がりの途中で画面を出る＝残りを今の画面のうちに燃やし切る（projectile.js flushFireSpread）。
	// 置いていかないと、半分燃えた導火線が「手の届かない所の茂み」として残り、戻っても点け直せない。
	if (stageKey !== null) fx.flushFireSpread();
	// 別のステージに移動する場合、現在ステージの石を元の位置にリセット
	// （壁際に挟まって取り出せなくなった石をリセットするため）
	if (stageKey !== null && (currentLayer !== lk || stageKey !== sk)) {
		const prevSS = getSS(currentLayer, stageKey);
		// キュー95（D6 `2,0`）：爆風で倒れた枯れ木も部屋を出ると立ち直る（倒す向きを誤ったらやり直せる）。
		// 宝箱を開けた後は戻っても失う物は無い＝解いたかどうかで分けない（石の解決済みスナップショットとは別）。
		if (prevSS.fallenTrees && Object.keys(prevSS.fallenTrees).length > 0) prevSS.fallenTrees = {};
		// キュー95（D6 `4,1`「野火の掃討」）：stage.regrowBushes の部屋だけ、燃やした／切った茂みが部屋を出ると戻る
		// （火を点ける向きを誤ったらやり直せる）。普段の茂みは戻らない＝隠し通路や bushBurned の仕掛けを崩さない
		// ∴部屋ごとの指定にした。bushBurned（一度でも燃やした）の旗は戻さない＝出現した物は消えない。
		if (getStageData(currentLayer, stageKey)?.regrowBushes && prevSS.cutBushes?.size > 0) prevSS.cutBushes = new Set();
		// キュー112（D8 `4,4`「倒木の渡し」・2026-11-21 ユーザー提案「ここにも爆弾を置いておく方がいい」）：
		// stage.restockFloorItems の部屋だけ、拾った床の矢束・爆弾（FLOOR_STACK_TILES）が部屋を出ると戻る
		// （やり直すたびに使う弾を、入り直せば補える）。上限は矢筒・爆弾袋のまま＝集めて溜めることはできない。
		if (getStageData(currentLayer, stageKey)?.restockFloorItems && prevSS.pickedKeys?.size > 0) {
			const sdPrev = getStageData(currentLayer, stageKey);
			for (const k of [...prevSS.pickedKeys]) {
				const [r, c] = k.split(',').map(Number);
				if (FLOOR_STACK_TILES[sdPrev.tiles?.[r]?.[c]]) prevSS.pickedKeys.delete(k);
			}
		}
		if (prevSS.stonePositions && Object.keys(prevSS.stonePositions).length > 0) {
			if (prevSS.stonesLocked) {
				// Phase 4.56: ロック済み＝崩れないので石位置は常に保持（防御的にスナップショットも残す）。
				prevSS.solvedStonePositions = { ...prevSS.stonePositions };
			} else {
				// 全ボタンの上に石が乗っているか確認
				const prevSD = getStageData(currentLayer, stageKey);
				const buttons = [];
				for (let r = 0; r < (prevSD?.rows ?? 0); r++) {
					for (let c = 0; c < (prevSD?.cols ?? 0); c++) {
						if (prevSD.tiles[r][c] === TILE.BUTTON) buttons.push(`${r},${c}`);
					}
				}
				const allSolved = buttons.length > 0 && buttons.every(pk => {
					const [br, bc] = pk.split(',').map(Number);
					return Object.values(prevSS.stonePositions).some(st => st.r === br && st.c === bc);
				});
				if (allSolved) {
					// パズル解決済み：石位置スナップショットを保存してリセットしない
					prevSS.solvedStonePositions = { ...prevSS.stonePositions };
				} else if (prevSD?.keepStonesOnExit) {
					// キュー112（2026-11-22・D8 `1,2` 笛の間）：この部屋の石は出ても戻らない＝戻すのは笛だけ
					// （笛で石を戻す手を解き筋に使う部屋で、出入りが笛の代わりにならないように）。
					// 入ったときに石が着地セルに居れば、下の enterStage の着地の手当てが石を戻す。
				} else {
					// 未解決：通常リセット（スナップショットも消す）
					prevSS.stonePositions = {};
					prevSS.solvedStonePositions = null;
					// 石で押されていたボタンも戻す。戻さないと再入室後、最初の一歩（player.js
					// checkSwitchOff）まで「押された」ままになる（石2個の部屋で1個だけ乗せて出たとき）。
					for (const pk of buttons) if (prevSS.switchStates?.[pk]) prevSS.switchStates[pk] = false;
				}
			}
		}
	}

	clearAllFloorDrops();
	applyTestSetup(lk, nextStageData);

	// Phase 9-5b: 別ステージへの移動時にカウンタを増やし、フィールド雑魚のリスポーンを判定する。
	const isStageChange = stageKey !== null && (currentLayer !== lk || stageKey !== sk);
	if (isStageChange) {
		player.stageMoves = (player.stageMoves ?? 0) + 1;
		// field レイヤーに再入する際、一定回数移動が経過していたら雑魚を復活させる。
		if (lk === 'field') {
			const ss = getSS(lk, sk);
			if ((player.stageMoves - (ss.lastKillMove ?? 0)) >= RESPAWN_MOVES) {
				// isBoss=true の敵（W/V 等の中ボス含む）と noRespawn フラグ付きはスキップ
				const sd = getStageData(lk, sk);
				if (sd) {
					for (const posKey of [...(ss.defeatedEnemies)]) {
						const [r, c] = posKey.split(',').map(Number);
						const tile = sd.tiles?.[r]?.[c];
						if (!tile) continue;
						const meta = ENEMY_META[tile];
						if (!meta || meta.isBoss || meta.noRespawn) continue;
						ss.defeatedEnemies.delete(posKey);
					}
				}
			}
		}
		// キュー93 の5室目（D8 `3,1`「ヒルの重し」）：部屋の仕掛けの部品になっている敵は、入り直すたびに戻る
		// （stage.enemiesRespawn）。ダンジョンの敵は普段は戻らない＝重しのヒルを倒すとコンパスへ二度と届かない。
		// ボスと noRespawn は field と同じく戻さない。
		const nextSD = getStageData(lk, sk);
		if (nextSD?.enemiesRespawn) {
			const ss = getSS(lk, sk);
			for (const posKey of [...ss.defeatedEnemies]) {
				const [r, c] = posKey.split(',').map(Number);
				const meta = ENEMY_META[nextSD.tiles?.[r]?.[c]];
				if (!meta || meta.isBoss || meta.noRespawn) continue;
				ss.defeatedEnemies.delete(posKey);
			}
		}
	}

	currentLayer = lk;
	stageKey     = sk;
	stageData    = nextStageData;

	getSS(lk, sk).visited = true;

	// パズル解決済みのステージに再入する場合、石位置スナップショットを復元する
	{
		const ss = getSS(lk, sk);
		if (ss.solvedStonePositions && Object.keys(ss.stonePositions).length === 0) {
			ss.stonePositions = { ...ss.solvedStonePositions };
		}
	}

	// float 座標でプレイヤーを配置（整数セル中央 = そのセルの中心）
	player.x = pCol ?? 1;
	player.y = pRow ?? 1;
	// キュー112（2026-11-22）：石が出ても戻らない部屋（keepStonesOnExit）で、動かした石が着地セルに
	// 残っていたら石を元の位置へ戻す（重なったままだと勇者がどの向きにも動けない＝笛の手当てと同じ理由）。
	if (nextStageData?.keepStonesOnExit) {
		const ssIn = getSS(lk, sk);
		const r0 = Math.floor(player.y), r1 = Math.ceil(player.y);
		const c0 = Math.floor(player.x), c1 = Math.ceil(player.x);
		const blocked = !ssIn.stonesLocked && Object.values(ssIn.stonePositions ?? {}).some((st) =>
			st.r >= r0 && st.r <= r1 && st.c >= c0 && st.c <= c1);
		if (blocked) ssIn.stonePositions = {};
	}

	// 画面が変わっても飛行は続ける（キュー86・2026-10-19 ユーザー決定＝PLAN 1-5 改善 TODO）。降りるのは F／🪽 だけ。
	// 旧＝到着セルが歩けるセルなら自動で降ろしていた＝飛んで画面をまたぐたびに飛び直しが要った。
	// 入口（MAP_ENTER）は飛んでいると入れない∴別のマップへは必ず歩いて着く＝ダンジョンに飛んだまま入ることは無い。

	// ステージ遷移時に飛翔物・設置爆弾・置いた炎・幻影をリセット
	// （炎は「1画面に3つまで」＝画面をまたいで持ち出せない＝constants.js CANDLE_FLAME_MAX）
	// （幻影＝Z の像は char-layer の別 DOM ∴画面を出たら必ず捨てる＝別のステージへ
	//   持ち込まれると「持ち主の居ない魔王」が歩く。持ち主が居ない像は enemyTick 冒頭の
	//   pruneMirages も掃くが、こちらは画面遷移そのものの後始末＝二重の守り）
	fx.clearProjectiles();
	fx.clearBombs();
	fx.clearFlames();
	fx.clearMirages();
	zarnelSummon?.reset();   // キュー116 ⑤：呼び出しの予告と時計を画面ごとに捨てる
	fx.clearThorns();
	fx.cancelCharge();   // チャージ中の遷移はキャンセル（Phase 3-1）
	// ボス部屋ロックをリセット（非ボス部屋に移動したとき）
	if (!stageData.isBossRoom) bossRoomLocked = false;

	enemies = buildEnemies(stageData, lk, sk);

	// 解決済み石パズルのゲートを再入時に開く
	checkStoneOnSwitch();
	// キュー94: 潮の満ち引きの部屋は入るたびに満ちから始める（game/tide.js）
	fx.resetTide();

	updateBoardScale();
	fx.renderBoard();
	fx.renderChars();
	fx.updateHud();

	const layerData = mapData.layers[lk];
	const bgm = layerData?.bgm ?? 'field';
	playBgm(bgm);
	fx.updateDungeonHud(lk);
	if (stageData.isBossRoom) fx.startBossBattle(lk, sk);
	// 別の画面へ移ったらここで保存する＝到着した画面・盤の中の座標が残る（画面端・入口・笛・転移の石碑の
	// どれもここを通る）。直す前は遷移を始めた瞬間に書いていた＝出発側の画面と盤の外にはみ出した座標
	// （y:-0.5 など）が残り、続きからで入口の外から始まった（キュー83・Fable 実装レビュー #13）。
	// 同じ画面に入り直す呼び出し（はじめから・続きから・リトライ・プレビューの開始）では書かない＝
	// リトライは倒れた瞬間の部屋をセーブに残さない（recordDeath の注）。
	// キュー108：ザーネルを倒した後の場面は見た目のために画面を移すだけ＝書かない
	// （書くと途中で閉じたとき「島や村に立った・未クリア」のセーブが残り、エンディングに戻れなくなる）。
	if (isStageChange && !endingScene?.isBusy()) saveGame();
}


// ── 敵生成 ────────────────────────────────────────────────────
function buildEnemies(sd, lk, sk) {
	const ss = getSS(lk, sk);
	const result = [];
	sd.tiles.forEach((rowArr, r) => {
		rowArr.forEach((tile, c) => {
			if (!ENEMY_META[tile]) return;
			const posKey = `${r},${c}`;
			if (ss.defeatedEnemies.has(posKey)) return;
			result.push(makeEnemyEntity(sd, tile, r, c, posKey));
		});
	});
	return result;
}

// 敵1体の体（buildEnemies と、戦いの途中で呼び出される手下〈キュー116 ⑤ zarnel-summon.js〉が同じ形を使う）。
function makeEnemyEntity(sd, tile, r, c, id) {
	const posKey = `${r},${c}`;
	const m = ENEMY_META[tile];
	return {
		id,
		type:  tile,
		x:     c,     // float 座標
		y:     r,
		hp:    m.hp, maxHp: m.hp,
		atk:   m.atk, def: m.def,
		speed: m.speed ?? ENEMY_SPEED_NORMAL,
		// Phase 9-6 深洋O: 遊泳属性。isPassableForEnemy が self.move を見て
		// 水/陸の通行可否を切り替える（未指定=陸棲）。これを渡さないと水棲敵が
		// 陸を歩けてしまう。moveSpeed は両生の地形別速度（将来の enemy-ai 用）。
		move:  m.move, moveSpeed: m.moveSpeed,
		// 隠れ↔出現する敵（潜み鮫・地中蟲）は「隠れた状態」で登場する。
		// 周期の進行は enemy-ai.js の tickHide（gameNow 基準）が担当。
		hidden: !!m.hide,
		sprite: m.sprite, pal: m.pal,
		// Phase 3-2: 占有セル数（大型敵）。省略時は 1×1。
		w:      m.size?.w ?? 1,
		h:      m.size?.h ?? 1,
		accum:  0,
		dir:    sd.enemyDirs?.[posKey] ?? 'down',
		// キュー60: マップで「追う」を指定された（部屋まるごと／この配置）さまよう雑魚は
		// 最初から気づいている＝さまよわない（判定は shared/enemy-alert.js が単一の真実）。
		alwaysAlert: startsAlert(sd, posKey, tile),
		// キュー93: マップで「持ち場」を指定された敵は歩かない（shared/enemy-alert.js holdsPost）。
		holdPost: holdsPost(sd, posKey, tile),
		el:     null,   // DOM element（後で設定）
	};
}


function getHeroSpriteName() {
	// Phase 5.5g3: 剣を振っている間だけ「構えのポーズ」に差し替える（初代ゼルダ式の
	// 2レイヤー構成の①）。player._atkUntil は論理時間（combat.js が設定、
	// tickAttackPose が戻す）＝step() の手動 tick でも実ループでも同じ挙動になる。
	const atk = player?._atkUntil != null && gameNow() < player._atkUntil;
	// 金の装束（キュー76⑤）＝尖った金の髪の絵（shared/sprites-player.js `heroDGold` 等）。
	const gold = player?.hasGoldGarb ? 'Gold' : '';
	// キュー108／109（2026-11-15 ユーザー指定「この女王キャラでゲームできるように」）＝クリア後は女王ルミアの絵。
	// 女王の金の装束は絵を替えない＝同じ絵で髪の色だけ金（getHeroPalName が 'queenGold'）。
	if (hasCleared()) {
		const d = { down: 'D', right: 'R', left: 'R', up: 'U' }[heroDir] ?? 'D';
		return `queen${d}${atk ? 'Atk' : ''}`;
	}
	if (atk) {
		return ({ down: 'heroDAtk', right: 'heroRAtk', left: 'heroRAtk', up: 'heroUAtk' }[heroDir] ?? 'heroDAtk') + gold;
	}
	return ({ down: 'heroD', right: 'heroR', left: 'heroR', up: 'heroU' }[heroDir] ?? 'heroD') + gold;
}

// クリア済みなら姫パレット、未クリアなら勇者パレットを返す。
// 金の装束（キュー76⑤）を持っていれば、それぞれの金版（服と下衣だけ金）。
function getHeroPalName() {
	// キュー108／109：女王ルミアの絵は専用の色。金の装束を持てば髪が金（queenGold・キュー109 ④）。
	if (hasCleared()) return player.hasGoldGarb ? 'queenGold' : 'queen';
	return player.hasGoldGarb ? 'heroGold' : 'hero';
}

// ── factory が作った関数の置き場（キュー85 #27）────────────────────────────
// 各 factory は createXxx(deps) で生成され、戻り値の関数を `install({ … })` で下の `fx` に入れる。
// game.js の中の呼び出しは `fx.名前(…)`。旧実装は 91 本の `let 名前 = () => {}` を前方宣言して後で
// 上書きしていた＝配線が漏れても既定値（空関数）が**黙って何もしない**ため気づけず、実際に
// 「代入だけで1度も呼ばれない受け皿」が 18 本溜まっていた（キュー85 #10）。`fx` には既定値が無い＝
// 入れ忘れた名前を呼べば TypeError で表に出る。同じ名前を2度入れても throw（黙って上書きしない）。
const fx = Object.create(null);
// 共通の状態 getter＝**状態を読むだけで、どの factory でも同じ意味の物**だけ。各 factory へは
// `{ ...base, …固有の deps }` で渡す（factory は自分が要る名前だけを分割代入で読むので、
// 余分に渡しても動きは変わらない）。値が違う物・名前が違う物はここへ入れず各呼び出しに残す。
const base = {
	getPlayer:       () => player,
	getStageData:    () => stageData,
	getEnemies:      () => enemies,
	getCurrentLayer: () => currentLayer,
	getStageKey:     () => stageKey,
	getHeroDir:      () => heroDir,
	getCharLayerEl:  () => charLayerElRef.value,
	getCellPx,
	toTileRow,
	toTileCol,
	gameNow,
	getSS,
};
function install(fns) {
	for (const [name, fn] of Object.entries(fns)) {
		if (name in fx) throw new Error(`fx: ${name} は配線済み（二重の install）`);
		fx[name] = fn;
	}
}

// ── 状態フラグ getter/setter（Phase 0-2 Step 4: ui.js / input.js に注入するため）──
// game.js の let 変数を外部モジュールが読み書きできるよう getter/setter を用意する。
// 直接参照を避けることで read-only binding 問題を回避する。
function getIsDialog()    { return isDialog; }
function setIsDialog(v)   { isDialog = v; }
function getIsShop()      { return isShop; }
function setIsShop(v)     { isShop = v; }
function getIsPaused()    { return isPaused; }
function setIsPaused(v)   { isPaused = v; }

// ── 通行可否・条件評価（Phase 0-2 Step 2: passable.js / conditions.js へ切り出し）──
// これらの関数は再代入される可変状態を参照するため、状態 getter と依存関数を
// factory に注入して生成する（getter 経由で常に最新状態を読む）。生成された
// 関数は呼び出し側を変えずにそのまま使える。
const { isPassable, tilePassable, isPassableForEnemy, ladderOrientationAt, isWaterAt } = createPassable({
	...base,
	getDebugMode:    () => debugMode,
	// キュー76③-3: 立っている金の棘（phase 'up'）＝石と同じ「そこに在る物体」。
	getThorns:       () => fx.getThorns(),
});

const { checkStoneOnSwitch, evaluateConditions, refreshGates } = createConditions({
	...base,
	renderBoard:     () => fx.renderBoard(),
	renderChars:     () => fx.renderChars(),
});

// ── 描画系（Phase 0-2 Step 3: render-board.js / render-chars.js へ切り出し）──────
// render-board は charLayerElRef.value に新しい char-layer を書き込み、
// render-chars と game.js はその .value を読む。
{
	const _rb = createRenderBoard({
		...base,
		getBoardEl:      () => boardEl,
		getStageLabelEl: () => stageLabelEl,
		charLayerElRef,
		getDoorwayState,
		isWarpStoneLit: (posKey) => (player.litWarpStones ?? []).includes(warpStoneId(currentLayer, stageKey, posKey)),
		isNpcPresent:   (posKey) => npcStandsAt(stageData?.npcData?.[posKey], player, currentLayer, stageKey, posKey),
		afterRender:    () => { fx.refreshUnreadMarks(); fx.refreshArrowPots(); },
	});

	const _rc = createRenderChars({
		...base,
		charLayerElRef,
		getHeroSpriteName: () => getHeroSpriteName(),
		getHeroPalName:    () => getHeroPalName(),
		getGameNow:        () => gameNow(),
		getIsDashing:      () => isDashing,
		ladderOrientationAt,
	});

	// factory が作った関数を置き場 fx へ入れる
	install({
		renderBoard: () => _rb.renderBoard(),
		// キュー21 F1: renderChars は char-layer を空にして描き直す∴拾う前の星の欠片の絵も
		// 毎回消える。描き直しの後で「この部屋に拾う前の欠片があれば置き直す」を必ず続ける。
		renderChars: () => { _rc.renderChars(); fx.syncPendingTriforce(); reattachFloorDrops(); },
		moveCharEl: _rc.moveCharEl,
		removeCharEl: _rc.removeCharEl,
		updatePlayerCharEl: _rc.updatePlayerCharEl,
	});
}

// ── UI・入力（Phase 0-2 Step 4: ui.js / input.js へ切り出し）────────────────
// createUi: HUD/ポーズ/ダイアログ/ショップを factory で生成し fx へ入れる
// initInput: キーボード・モバイル・スワイプリスナーを登録し heldKeys / processHeldKeys を返す
{
	const _ui = createUi({
		...base,
		getMapData:        () => mapData,
		getPlayStats,
		startGameLoop,
		stopGameLoop,
		saveGame,
		getIsDialog,  setIsDialog,
		getIsShop,    setIsShop,
		getIsPaused,  setIsPaused,
		// 店が渡す道具・報酬（キュー13 ③）。⚠️ 矢印で包む＝この2つは下の player 生成
		// （`_player`）で後から差し替わる∴関数そのものを渡すと空の初期値を掴んだままになる。
		giveSubItem:       (id) => fx.giveSubItem(id),
		grantReward:       (content) => fx.grantReward(content),
	});

	// factory が作った関数を置き場 fx へ入れる
	install({
		updateHud: _ui.updateHud,
		pulse: _ui.pulse,
		updateDungeonHud: _ui.updateDungeonHud,
		grantMark: _ui.grantMark,
		refreshUnreadMarks: _ui.refreshUnreadMarks,
		refreshArrowPots: _ui.refreshArrowPots,
		startDialog: (r, c, tileChar, extraLines) => _ui.startDialog(r, c, tileChar, stageData, NPC_DEFAULT_DIALOG, player, extraLines),
		advanceDialog: _ui.advanceDialog,
		togglePause: _ui.togglePause,
		pauseSelectPrev: _ui.pauseSelectPrev,
		pauseSelectNext: _ui.pauseSelectNext,
		pauseMarkPrev: _ui.pauseMarkPrev,
		pauseMarkNext: _ui.pauseMarkNext,
		openShop: _ui.openShop,
		closeShop: _ui.closeShop,
		shopSelectPrev: _ui.shopSelectPrev,
		shopSelectNext: _ui.shopSelectNext,
		shopBuy: _ui.shopBuy,
		// 第3引数＝看板が教える目的地（キュー16）。呼び元が渡さなければ null＝従来どおり。
		openDialog: (name, lines, mark, onClose, notice) => _ui.openDialog(name, lines, mark, onClose, notice),
		// 台詞と目的地マークを同じ進行状態から解決する（キュー17-2）。
		pickDialogVariant: (data, p, map) => _ui.pickDialogVariant(data, p, map),
	});

	// maybeShowSubItemHint は ui.js の openDialog を通して開く
	install({
		maybeShowSubItemHint: () => {
			if (player._shownSubItemHint) return;
			player._shownSubItemHint = true;
			_ui.openDialog('！ ヒント', [
				'サブアイテムを手に入れた！',
				'Escapeキー（または ≡ボタン）を押すと\nアイテム切り替え画面を開けます。',
				'左右キーでBボタンに使うアイテムを\n切り替えることができます。',
				'Xキーを押し続けても、その場で\nすばやく持ち替えられます。',
			]);
		},
	});

	// キュー108: ザーネルを倒した後の場面（game/ending-scene.js）
	zarnelSummon = createZarnelSummon({
		getEnemies:   () => enemies,
		// 動的に湧いた敵の DOM は renderChars でしか生えない（combat.js の分裂と同じ）
		addEnemy:     (e) => { enemies = [...enemies, e]; fx.renderChars(); },
		getPlayer:    () => player,
		getStageData: () => getStageData(currentLayer, stageKey),
		isPassableForEnemy,
		makeEnemy:    (type, r, c, id) => makeEnemyEntity(getStageData(currentLayer, stageKey), type, r, c, id),
		gameNow,
		getCharLayerEl: () => charLayerElRef.value,
		getCellPx:    () => getCellPx(),
		playSound,
		isBossDefeating: () => _bossDefeating,
	});
	endingScene = createEndingScene({
		getCharLayerEl: () => charLayerElRef.value,
		getCellPx:      () => getCellPx(),
		getPlayer:      () => player,
		// renderChars は char-layer を空にする＝場面の女王まで消える∴向きだけ描き直す（story-approach の faceHero と同じ）
		setHeroDir:     (d) => { heroDir = d; fx.updatePlayerCharEl(); },
		enterStage:     (lk, sk, r, c) => enterStage(lk, sk, r, c),
		// 世界が戻る場面：今の画面のタイル（怨念のもや Ψ のマスを知る）
		getTileAt:      (r, c) => getStageData(currentLayer, stageKey)?.tiles?.[r]?.[c],
		openDialog:     (name, lines, mark, onClose) => _ui.openDialog(name, lines, mark, onClose),
		stopGameLoop,
		playSound,
	});
	// キュー103: 向こうから歩いてきて話しかける人（game/story-approach.js）
	storyApproach = createStoryApproach({
		getPlayer:       () => player,
		getStageData:    () => stageData,
		getCurrentLayer: () => currentLayer,
		getStageKey:     () => stageKey,
		getCharLayerEl:  () => charLayerElRef.value,
		getCellPx:       () => getCellPx(),
		tilePassable:    (r, c) => tilePassable(r, c),
		toTileRow, toTileCol,
		startDialog: (r, c, t, onClose) => _ui.startDialog(r, c, t, stageData, NPC_DEFAULT_DIALOG, player, [], onClose),
		stopGameLoop, startGameLoop,
		cancelCharge: () => fx.cancelCharge(),
		faceHero: (dir) => { heroDir = dir; fx.updatePlayerCharEl(); },
		saveGame:     () => saveGame(),
		refreshUnreadMarks: () => fx.refreshUnreadMarks(),
		redraw: () => { fx.renderBoard(); fx.renderChars(); },
	});

	// キュー27: 転移の石碑の行き先一覧と転移の演出（game/warp-menu.js）
	warpMenu = createWarpMenu({
		...base,
		getMapData:   () => mapData,
		getFieldGlance: () => _ui.getFieldGlance(),   // キュー107：行き先の地図
		stopGameLoop, startGameLoop,
		setIsTransitioning: (v) => { isTransitioning = !!v; },
		playSound, saveGame,
		pulse:        (t, ms) => fx.pulse(t, ms),
		readLines:    (ws) => {
			// 本文は signData か npcData（読み取りと同じ順＝combat.js）。signData だけ見ると、本文が npcData 側の
			// 入口の碑（水の迷宮の石碑など）で名前「転移の石碑」・本文「…」になっていた（キュー43）。
			const st = mapData?.layers?.[ws.layer]?.stages?.[ws.stage];
			const posKey = `${ws.r},${ws.c}`;
			const sd = st?.signData?.[posKey] ?? st?.npcData?.[posKey] ?? {};
			const v = fx.pickDialogVariant(sd, player, mapData);
			// 読んだ版の記し方は openSignDialog と同じ（転移の石碑は印が無くても基本でない版を記す）
			const readKey = v.noticeKey ?? v.variantKey;
			fx.openDialog(sd.name ?? '転移の石碑', v.lines, v.mark, null,
				readKey ? noticeId(ws.layer, ws.stage, posKey, readKey) : null);
		},
		travelTo:     (ws) => {
			const dest = getStageData(ws.layer, ws.stage);
			if (!dest) return false;
			const destSS = getSS(ws.layer, ws.stage);
			const cell = warpLandingCandidates(ws).find(([r, c]) =>
				r >= 0 && c >= 0 && r < (dest.rows ?? dest.tiles.length) && c < (dest.cols ?? dest.tiles[0].length)
				&& !WARP_NO_LANDING_TILES.has(dest.tiles[r]?.[c])   // 入口 `>` に降りない（キュー43）
				&& !arrivalIsWall(dest, r, c, destSS));
			if (!cell) return false;
			enterStage(ws.layer, ws.stage, cell[0], cell[1]);
			heroDir = cell[0] > ws.r ? 'up' : cell[0] < ws.r ? 'down' : cell[1] > ws.c ? 'left' : 'right';   // 碑の方を向いて立つ
			mapEnterCooldownUntil = gameNow() + 1500;
			return true;
		},
		renderBoard:  () => fx.renderBoard(),
		renderChars:  () => fx.renderChars(),
	});

	// キュー84: X 長押しの道具の早替え（game/quick-swap.js）。開けるのは「歩ける」間だけ。
	quickSwap = createQuickSwap({
		...base,
		listItems:  (p) => listSubItemKeys(p),
		iconOf:     (id, p, px) => subItemIconCanvas(id, p, px),
		nameOf:     (id, p) => subItemDisplayName(id, p),
		canOpen:    () => !!stageKey && !isPaused && !isDialog && !isGameover && !isTransitioning
			&& !getIsShop() && !warpMenu?.isOpen() && !warpMenu?.isWarping() && !_bossDefeating
			&& !storyApproach?.isBusy(),
		stopGameLoop, startGameLoop,
		cancelCharge: () => fx.cancelCharge(),
		updateHud:  () => fx.updateHud(),
		playSound,
	});

	const _in = initInput({
		getIsDialog:     () => getIsDialog(),
		getIsShop:       () => getIsShop(),
		getIsPaused:     () => getIsPaused(),
		// キュー27: 転移の石碑の行き先一覧（店と同じく ↑↓／決定／Escape だけを受ける）
		getIsWarpMenu:   () => !!warpMenu?.isOpen(),
		warpMenuPrev:    () => warpMenu?.selectPrev(),
		warpMenuNext:    () => warpMenu?.selectNext(),
		warpMenuChoose:  () => warpMenu?.choose(),
		warpMenuClose:   () => warpMenu?.close(),
		getIsWarping:    () => !!warpMenu?.isWarping(),
		// ボス終幕（onBossDefeated / onBossYielded）の間は入力を全部飲む。
		// ループは stopGameLoop で止まっているが**入力ハンドラは生きていた**∴連打すると
		// 「剣を持っていない！」「◯◯ を使用！」等が共有バー（#msg-bar）へ割り込んで
		// 終幕の台詞を上書きしていた（2026-08-20 ユーザー報告「よくやった、若き剣よ が
		// 表示されなかった」の実因＝実測で再現した）。
		// キュー103: 向こうから歩いてくる人の演出中も同じく飲む（game/story-approach.js）。
		// 終わりの場面（キュー108）は会話を挟む＝会話が開いている間は読み進めのキーを通す（それ以外は飲む）
		getIsCutscene:   () => _bossDefeating || !!storyApproach?.isBusy() || (!!endingScene?.isBusy() && !isDialog),
		movePlayer:  (dir) => fx.movePlayer(dir),
		swordAttack: () => fx.swordAttack(),
		startCharge:   () => fx.startCharge(),
		releaseCharge: () => fx.releaseCharge(),
		cancelCharge:  () => fx.cancelCharge(),
		useSubItem:  () => useSubItem(),
		// キュー84: X 長押しの道具の早替え
		getIsQuickSwap:   () => !!quickSwap?.isOpen(),
		quickSwapPress:   (ms, touch) => quickSwap?.press(ms, touch),
		quickSwapRelease: () => quickSwap?.release(),
		quickSwapCancel:  () => quickSwap?.cancel(),
		quickSwapPrev:    () => quickSwap?.selectPrev(),
		quickSwapNext:    () => quickSwap?.selectNext(),
		quickSwapTouchHoldMs: QUICK_SWAP_TOUCH_HOLD_MS,
		toggleFlight: () => fx.toggleFlight(),
		togglePause: fx.togglePause,
		toggleDebugMode,
		// 実行キュー58：M キー＝BGM・効果音をまとめて切り替え（ポーズ画面のボタンは片方ずつ）
		toggleSound: initSoundToggle({ pulse: (t, ms) => fx.pulse(t, ms) }).toggleAll,
		advanceDialog: fx.advanceDialog,
		closeShop: fx.closeShop,
		shopSelectPrev: fx.shopSelectPrev,
		shopSelectNext: fx.shopSelectNext,
		shopBuy: fx.shopBuy,
		pauseSelectPrev: fx.pauseSelectPrev,
		pauseSelectNext: fx.pauseSelectNext,
		pauseMarkPrev: fx.pauseMarkPrev,
		pauseMarkNext: fx.pauseMarkNext,
		hasCleared,
		canDash:    () => !!player.hasSwiftBoots,
		setDashing: (v) => { isDashing = !!v; },
	});

	// processHeldKeys は factory 生成版を fx へ入れる
	// _inputModule に保存することで window.__game 定義後も参照できる
	install({
		processHeldKeys: _in.processHeldKeys,
	});
	_inputModule = _in;  // window.__game の queueInput/releaseInput から参照するため保持
}

// ── プレイヤー側の一時デバフ窓（Phase 5.5k k-7: debuff.js へ切り出し）─────────
// 敵AI（攻撃で立てる）・combat.js（剣の門）・charge.js（溜めの門）より先に生成する。
// takeDamage は後方の combat ブロックで fx へ入る＝ wrapper 経由で読む
// （呼ばれるのは tick の中＝その時点では入っている＝既存の factory 群と同じ作法）。
{
	const _debuff = createDebuff({
		...base,
		takeDamage: (amt, opts) => fx.takeDamage(amt, opts),
		pulse:      (t, d) => fx.pulse(t, d),
		updatePlayerCharEl: () => fx.updatePlayerCharEl(),
	});
	install({
		inflictDebuff: _debuff.inflictDebuff,
		isSwordSealed: _debuff.isSwordSealed,
		isPoisoned: _debuff.isPoisoned,
		tickPlayerDebuffs: _debuff.tickPlayerDebuffs,
		clearPlayerDebuffs: _debuff.clearDebuffs,
	});
}

// ── 投擲物・爆弾 / 敵AI（Phase 0-2 Step 5: projectile.js / enemy-ai.js へ切り出し）──
// createProjectile / createEnemyAi の factory を生成し、fx へ入れる。
// deps は getters 経由で常に最新の game.js 状態を読む。
{
	const _proj = createProjectile({
		...base,
		dealDamageToEnemy:  (e, dmg, atkType, srcX, srcY) => fx.dealDamageToEnemy(e, dmg, atkType, srcX, srcY),
		takeDamage:         (amt) => fx.takeDamage(amt),
		evaluateConditions: () => evaluateConditions(),
		renderBoard:        () => fx.renderBoard(),
		renderChars:        () => fx.renderChars(),
		saveGame:           () => saveGame(),
		updateHud:          () => fx.updateHud(),
		pulse:              (t, d) => fx.pulse(t, d),
		hasCleared,
		collectFieldItem:   (r, c) => fx.collectFieldItem(r, c),
		collectFloorDrop:   (r, c) => collectBoomerangDrop(r, c),
		finalizeCarried:    (carried) => fx.finalizeCarried(carried),
		restoreCarried:     (carried) => fx.restoreCarried(carried),
		toggleSwitch:       (r, c) => fx.toggleSwitch(r, c),
		setActiveColor:     (r, c) => fx.setActiveColor(r, c),
		// キュー95：爆風で大いが栗を転がす（転がる先の通行判定・踏み板の更新）
		tilePassable:       (r, c) => tilePassable(r, c),
		checkStoneOnSwitch: () => checkStoneOnSwitch(),
		// Phase 7-2: 盾は剣振り中・チャージ中はオフ
		getLastSwordTime:   () => lastSwordTime,
		getIsCharging:      () => fx.getIsCharging(),
	});

	const _ai = createEnemyAi({
		...base,
		isPassableForEnemy,
		// Phase 8-4 (4) 0d-3（8体目 I 沼地の大蝦蟇）: 舌の引き寄せはプレイヤーを動かす∴
		// プレイヤー側の通行判定を渡す（引数の順は x, y＝敵側と逆・combat.js と同じ形）。
		isPassable:            (nx, ny, axis) => isPassable(nx, ny, axis),
		moveCharEl:            (id, x, y) => fx.moveCharEl(id, x, y),
		takeDamage:            (amt) => fx.takeDamage(amt),
		dealDamageToEnemy:     (e, dmg, atkType) => fx.dealDamageToEnemy(e, dmg, atkType),
		fireEnemyProjectile:   _proj.fireEnemyProjectile,
		isShieldBlockingDir:   _proj.isShieldBlockingDir,
		showShieldBlockEffect: _proj.showShieldBlockEffect,
		showShieldPierceEffect: _proj.showShieldPierceEffect,
		getDebugMode:          () => debugMode,
		// Phase 5-3: 敵が石を押すパズル
		tilePassable:          (r, c) => tilePassable(r, c),
		// Phase 9-6: 両生敵（海の主）の地形別速度に使う水判定
		isWaterAt:             (r, c) => isWaterAt(r, c),
		checkStoneOnSwitch:    () => checkStoneOnSwitch(),
		evaluateConditions:    () => evaluateConditions(),
		renderBoard:           () => fx.renderBoard(),
		renderChars:           () => fx.renderChars(),
		// Phase 5.5k k-5: ルピー喰いの吸血は所持ルピーを減らす＝HUD 更新とメッセージが要る
		updateHud:             () => fx.updateHud(),
		pulse:                 (t, d) => fx.pulse(t, d),
		// Phase 5.5k k-7: 攻撃を当てた敵の meta.inflict をプレイヤー側の窓に立てる
		inflictDebuff:         (meta) => fx.inflictDebuff(meta),
		// キュー93: 突進で水・溶岩へ突っ込んで沈み切った敵を倒す
		killEnemy:             (e) => fx.killEnemy(e),
		// キュー95: 呪い火 ψ に縦横で接した茂みは燃える（enemy-ai.js scorchAround）
		igniteBush:            (r, c) => _proj.igniteBushAt(r, c, '{{bush}} 呪い火が 茂みに 燃え移った！'),
		// キュー95: 突進猪（dash.breaksWalls）が頭からぶつかった壊せる壁は砕ける（enemy-ai.js tickDash）
		breakWall:             (r, c) => _proj.breakWallAt(r, c, '猪の 突進が 壊せる壁を 砕いた！'),
		// キュー95: 突進猪（dash.fellsTrees）が頭からぶつかった枯れ木は猪の進む向きへ倒れる
		fellTree:              (r, c, dir) => _proj.fellTreeByImpact(r, c, dir),
	});

	// factory が作った関数を置き場 fx へ入れる
	install({
		projectileTick: _proj.projectileTick,
		clearProjectiles: _proj.clearProjectiles,
		clearBombs: _proj.clearBombs,
		bombTick: _proj.bombTick,
		placeBomb: _proj.placeBomb,
		clearFlames: _proj.clearFlames,
		placeCandleFlame: (r, c) => _proj.placeCandleFlame(r, c),
		flameTick: _proj.flameTick,
		getPlacedFlames: () => _proj.getPlacedFlames(),
		spreadFireFrom: (r, c) => _proj.spreadFireFrom(r, c),
		burnEnemiesBesideFire: (r, c) => _proj.burnEnemiesBesideFire(r, c),
		burstBurrAt: (r, c) => _proj.burstBurrAt(r, c),
		flushFireSpread: () => _proj.flushFireSpread(),
		getFireSpread: () => _proj.getFireSpread(),
		addProjectile: (config) => _proj.addProjectile(config),
		getProjectiles: () => _proj.getProjectiles(),
		isShieldBlockingDir: _proj.isShieldBlockingDir,
		showShieldBlockEffect: _proj.showShieldBlockEffect,
		showExplosionEffect: _proj.showExplosionEffect,
		enemyTick: _ai.enemyTick,
		detachLeech: _ai.detachLeech,
		crashSoar: _ai.crashSoar,
		noticeEnemy: _ai.noticeEnemy,
		slumberEnemies: _ai.slumberEnemies,
		sinkEnemiesOnCells: _ai.sinkEnemiesOnCells,
		getMirages: _ai.getMirages,
		destroyMirage: _ai.destroyMirage,
		clearMirages: _ai.clearMirages,
		getThorns: _ai.getThorns,
		destroyThorn: _ai.destroyThorn,
		clearThorns: _ai.clearThorns,
	});
}

// ── チャージ攻撃・剣ビーム（Phase 3-1）──────────────────────────
// addProjectile が上のブロックで設定済みなので、ここで charge factory を生成する。
{
	const _charge = createCharge({
		...base,
		getIsDialog:         () => isDialog,
		getIsPaused:         () => isPaused,
		getIsGameover:       () => isGameover,
		getIsTransitioning:  () => isTransitioning,
		addProjectile:       (config) => fx.addProjectile(config),
		hasCleared,
		// Phase 5.5k k-7: 剣封じ中は溜めも始まらない／溜め中に封じられたら中断される
		isSwordSealed:       () => fx.isSwordSealed(),
		// 実行キュー100：満タンで放したときの回転斬り（combat.js は後のブロックで作る∴fx 経由で遅く引く）
		spinAttack:          () => fx.spinAttack?.(),
	});
	install({
		startCharge: _charge.startCharge,
		releaseCharge: _charge.releaseCharge,
		cancelCharge: _charge.cancelCharge,
		tickCharge: _charge.tickCharge,
		getIsCharging: _charge.isCharging,
	});
}

// ── プレイヤー / 戦闘 / ボス（Phase 0-2b: player.js / combat.js / boss.js 統合）──
// 3 モジュールは相互依存（combat→boss の onBossDefeated、player→combat/boss の
// swordAttack/checkTriforceClear、boss→proj の showExplosionEffect）するため、
// 1 つのブロックでまとめて factory を生成し、fx へ入れる。
// deps はすべて getter/wrapper 経由なので、後方で宣言される let（bossRoomLocked 等）も
// 呼び出し時には初期化済みで TDZ にかからない。
{
	const _boss = createBoss({
		...base,
		getPlayStats,
		setEnemies:     (v) => { enemies = v; },
		getMapData:     () => mapData,
		getBossRoomLocked:  () => bossRoomLocked,
		setBossRoomLocked:  (v) => { bossRoomLocked = v; },
		getBossDefeating:   () => _bossDefeating,
		setBossDefeating:   (v) => { _bossDefeating = v; },
		getPendingTriforcePieceEl: () => _pendingTriforcePieceEl,
		setPendingTriforcePieceEl: (v) => { _pendingTriforcePieceEl = v; },
		getExitRegistry: () => exitRegistry,
		evaluateConditions: () => evaluateConditions(),
		playFinale:      (done) => endingScene?.play(done),   // キュー108：ザーネルを倒した後の場面
		lockBossDoors:   () => lockBossDoors(),
		unlockBossDoors: () => unlockBossDoors(),
		renderBoard:  () => fx.renderBoard(),
		renderChars:  () => fx.renderChars(),
		updateHud:    () => fx.updateHud(),
		pulse:        (t, d) => fx.pulse(t, d),
		saveGame:     () => saveGame(),
		stopGameLoop, startGameLoop,
		showExplosionEffect: (r, c) => fx.showExplosionEffect(r, c),
		// Phase 9-6: stageData.bossReward の授与（player.js の共通付与口を注入）
		grantReward:  (content) => fx.grantReward(content),
		bossHpbarEl, bossNameEl, bossHpFillEl,
		endingOverlayEl,
		hasCleared, saveCleared,
		getPendingTriforcePos: () => pendingTriforcePos,
		setPendingTriforcePos: (v) => { pendingTriforcePos = v; },
		getCollectingTriforce: () => _collectingTriforce,
		setCollectingTriforce: (v) => { _collectingTriforce = v; },
		setIsGameover: (v) => { isGameover = v; },
	});

	const _combat = createCombat({
		...base,
		recordDeath,
		setEnemies:     (v) => { enemies = v; },
		getIsDialog:    () => isDialog,
		getIsPaused:    () => isPaused,
		getIsGameover:  () => isGameover,
		getIsTransitioning: () => isTransitioning,
		setIsGameover:  (v) => { isGameover = v; },
		getInvincibleUntil: () => invincibleUntil,
		setInvincibleUntil: (v) => { invincibleUntil = v; },
		getLastSwordTime:   () => lastSwordTime,
		setLastSwordTime:   (v) => { lastSwordTime = v; },
		getDebugMode:   () => debugMode,
		evaluateConditions: () => evaluateConditions(),
		removeCharEl:  (id) => fx.removeCharEl(id),
		updatePlayerCharEl: () => fx.updatePlayerCharEl(),
		updateHud:     () => fx.updateHud(),
		pulse:         (t, d) => fx.pulse(t, d),
		saveGame:      () => saveGame(),
		stopGameLoop, startGameLoop,
		onBossDefeated:  (b) => _boss.onBossDefeated(b),
		// Phase 9-6: yieldAt ボス（海の主）の合格判定と戦闘終了演出
		shouldBossYield: (b) => _boss.shouldBossYield(b),
		onBossYielded:   (b) => _boss.onBossYielded(b),
		updateBossHpBar: (b) => _boss.updateBossHpBar(b),
		checkBossPhase:  (b) => _boss.checkBossPhase(b),
		// ⚠️ posKey も渡す＝くじの天井・1回限りのキー（`layer:stageKey:posKey`）の一部。
		//    キュー36（2026-09-30）まで `(sd) => openShop(sd)` で落としていた＝キーが
		//    `field:9,9:` になり、同じ画面のくじが全部1つの天井を共有する形だった。
		openShop:    (sd, posKey) => fx.openShop(sd, posKey),
		startDialog: (r, c, t) => fx.startDialog(r, c, t),
		hasCleared,
		getHeroSpriteName, getHeroPalName,   // 下向きの構えで拳を剣の上に重ねる（combat.js drawSwordHeld）
		isShieldBlockingDir:   (dx, dy) => fx.isShieldBlockingDir(dx, dy),
		showShieldBlockEffect: (x, y) => fx.showShieldBlockEffect(x, y),
		// Phase 5.5k k-4: 盾騎士の正面ブロックはプレイヤーを1歩弾き返す＝押した先の
		// 通行可否と DOM 位置更新が要る（この2つは combat では新規の依存）。
		isPassable:       (nx, ny) => isPassable(nx, ny),
		moveCharEl:       (id, x, y) => fx.moveCharEl(id, x, y),
		// Phase 5.5k k-5: 被弾トリガー（分裂した小型の置き場所／張り付きを剥がす）。
		// 張り付きの状態機械の持ち主は enemy-ai.js＝書き手を1か所に保つために委譲する。
		tilePassable:     (r, c) => tilePassable(r, c),
		detachLeech:      (e) => fx.detachLeech(e),
		// Phase 8-4 (4) 0d-3（6体目 U）: 矢が刺さったら滞空を墜落へ落とす（＝弱点が機構の解除鍵）。
		crashSoar:        (e, meta) => fx.crashSoar(e, meta),
		noticeEnemy:      (e) => fx.noticeEnemy(e),
		// Phase 8-4 (4) 0d-3（12体目 Z）: 幻影は剣の一撃で消える（HP を持たない置き物）。
		// 剣の当たり判定は combat.js の1か所だけ＝そこに像の配列を渡す（判定を2つ書かない）。
		getMirages:       () => fx.getMirages(),
		destroyMirage:    (id) => fx.destroyMirage(id),
		// キュー76③-3: 金の棘も剣の一撃で壊れる（幻影と同じ当たり判定を通す）。
		getThorns:        () => fx.getThorns(),
		destroyThorn:     (id) => fx.destroyThorn(id),
		spawnDropEffect:  (r, c, icon, color) => fx.spawnDropEffect(r, c, icon, color),
		spawnFloorDrop:   (r, c, type) => spawnFloorDrop(r, c, type),
		getStageMoves:    () => player.stageMoves ?? 0,
		toggleSwitch:     (r, c) => fx.toggleSwitch(r, c),
		setActiveColor:   (r, c) => fx.setActiveColor(r, c),
		gameoverOverlayEl,
		// Phase 5.5k k-7: 剣封じ（#13 呪い火）＝剣だけが振れない（会話/看板は通る）
		isSwordSealed:    () => fx.isSwordSealed(),
		// 看板は startDialog を通らない∴「教える目的地」（sd.mark）を第3引数で渡す（キュー16）。
		// 17-0: 踏破後台詞（linesAfterBoss）は看板タイル（石碑）にも付く∴ NPC と同じ選択規則を通す。
		// 17-2: マークも同じ進行状態から選ぶ（markAfterBoss）∴ sd.mark 直渡しをやめる。
		// キュー27: 転移の石碑は (r,c) から碑を引いて warp-menu に渡す（灯す・行き先の一覧）。
		// 矢の壺（2026-11-15）＝弓を持っていて矢が0本のときだけ矢が湧く（shared/arrow-pot.js）
		// 叩くと矢が壺から飛び出して勇者に届く演出（game/arrow-pot-effect.js）＝本数は最後の1本が届いてから増やす。
		useArrowPot: (r, c) => {
			if (_arrowPotBusy) return;
			const state = arrowPotState(player);
			if (state === 'noBow') { fx.pulse('矢の壺だ。弓が無いと使えない'); return; }
			if (state === 'hasArrows') { fx.pulse('矢の壺だ。矢を使い切ると、ここから矢が湧く'); return; }
			const n = arrowPotRefillCount(player);
			const atLayer = currentLayer, atStage = stageKey;
			_arrowPotBusy = true;
			playArrowPotFx({
				layer: charLayerElRef.value, cellPx: getCellPx(),
				pot: { r, c }, hero: { x: player.x, y: player.y }, count: n,
				potCell: document.querySelector(`#board .cell[data-row="${r}"][data-col="${c}"]`),
				onEach: () => playSound('dropArrow'),
				onDone: () => {
					_arrowPotBusy = false;
					// 演出の間に画面を出た・矢を拾った等＝もう「0本」でなければ増やさない（壺で矢を集めさせない）
					if (currentLayer !== atLayer || stageKey !== atStage || arrowPotState(player) !== 'ready') return;
					player.subItems.bow.count = n;
					playSound('item');
					fx.pulse(`{{arrow}} 壺から矢が湧いた！ ×${n}`);
					fx.updateHud();
					saveGame();
				},
			});
		},
		openSignDialog: (sd, r, c, tile) => {
			const v = fx.pickDialogVariant(sd, player, mapData);
			const isWarp = tile === TILE.WARP_STONE && warpMenu;
			// キュー64: 印を出す版なら、読み終えたら「読んだ版」に記す id も渡す。
			// 転移の石碑は印の有無によらず、基本でない版（踏破後の行き先の案内など）を読んだら記す
			// （2026-11-14 ユーザー指摘「一覧が先に出ると、変わった碑文を読まない」＝未読なら一覧より先に本文）。
			const readKey = v.noticeKey ?? (isWarp ? v.variantKey : null);
			const notice = readKey ? noticeId(currentLayer, stageKey, `${r},${c}`, readKey) : null;
			const show = (onClose) => fx.openDialog(sd.name ?? '看板', v.lines, v.mark, onClose, notice);
			if (isWarp) {
				const ws = { id: warpStoneId(currentLayer, stageKey, `${r},${c}`), layer: currentLayer, stage: stageKey, r, c, name: sd.name ?? '転移の石碑' };
				const unread = !!notice && !(player.readNotices ?? []).includes(notice);
				warpMenu.onRead(ws, show, { unread });
				return;
			}
			show(null);
		},
		renderBoard:  () => fx.renderBoard(),
		renderChars:  () => fx.renderChars(),
	});

	// キュー 0o: 光の紋章が8つそろった瞬間の演出（世界を止めて紋章を剣へ注ぐ）。
	const _awakening = createAuraAwakening({
		getCharLayerEl: () => charLayerElRef.value,
		getCellPx:      () => getCellPx(),
		getPlayer:      () => player,
		setFrozen:      (v) => { isTransitioning = !!v; },
		setHeroDir:     (v) => { heroDir = v; },
		refreshPlayer:  () => { player._atkUntil = null; fx.updatePlayerCharEl?.(); },
		clearSwordHeld: () => document.querySelectorAll('.sword-held, .sword-aura').forEach((el) => el.remove()),
		playSound,
	});
	// 金の装束を手に入れた瞬間の演出（オーラの中で姿が変わる＝紋章の演出と同じ部品・2026-10-17）。
	const _garbAwakening = createGarbAwakening({
		getCharLayerEl: () => charLayerElRef.value,
		getCellPx:      () => getCellPx(),
		getPlayer:      () => player,
		setFrozen:      (v) => { isTransitioning = !!v; },
		setHeroDir:     (v) => { heroDir = v; },
		refreshPlayer:  () => { player._atkUntil = null; fx.updatePlayerCharEl?.(); },
		clearSwordHeld: () => document.querySelectorAll('.sword-held, .sword-aura').forEach((el) => el.remove()),
		playSound,
	});
	const _player = createPlayer({
		...base,
		// ⚠️ 宝箱から得たときは grantReward の直後に renderBoard() が char-layer を空に作り直す
		//    （[[blade-renderboard-pairs-renderchars]]）＝その場で絵を足すと消される。世界は今止めて、
		//    絵は宝箱の描き直しが済んでから出す（実際の宝箱で踏んだ・2026-10-11）。
		onAuraAwakened: () => { isTransitioning = true; setTimeout(() => _awakening.play(), 0); },
		// 金の装束も同じ理由で、宝箱の描き直しが済んでから出す。
		onGoldGarbAwakened: () => { isTransitioning = true; setTimeout(() => _garbAwakening.play(), 0); },
		setHeroDir:     (v) => { heroDir = v; },
		getIsDialog:    () => isDialog,
		getIsPaused:    () => isPaused,
		getIsGameover:  () => isGameover,
		getIsTransitioning: () => isTransitioning,
		getIsCharging:  () => fx.getIsCharging(),
		drawSwordHeld:  () => fx.drawSwordHeld(),
		getLastStonePushTime: () => lastStonePushTime,
		setLastStonePushTime: (v) => { lastStonePushTime = v; },
		getLastSwordTime:     () => lastSwordTime,
		setLastSwordTime:     (v) => { lastSwordTime = v; },
		isPassable:   (nx, ny, axis) => isPassable(nx, ny, axis),
		tilePassable: (r, c) => tilePassable(r, c),
		checkStoneOnSwitch: () => checkStoneOnSwitch(),
		evaluateConditions: () => evaluateConditions(),
		refreshGates: () => refreshGates(),
		checkStageTransition: () => checkStageTransition(),
		updatePlayerCharEl: () => fx.updatePlayerCharEl(),
		moveCharEl:   (id, x, y) => fx.moveCharEl(id, x, y),
		renderBoard:  () => fx.renderBoard(),
		renderChars:  () => fx.renderChars(),
		updateHud:    () => fx.updateHud(),
		pulse:        (t, d) => fx.pulse(t, d),
		saveGame:     () => saveGame(),
		stopGameLoop, startGameLoop,
		checkTriforceClear:   () => _boss.checkTriforceClear(),
		offerAtAltar:         () => _boss.offerAtAltar(),
		maybeShowSubItemHint: () => fx.maybeShowSubItemHint(),
		getHeroSpriteName, getHeroPalName,
		hasCleared,
		updateDungeonHud: (lk) => fx.updateDungeonHud(lk),
		pickupFloorDropAt: (r, c) => pickupFloorDropAt(r, c),
		grantMark: (m) => fx.grantMark(m),
	});

	// factory が作った関数を置き場 fx へ入れる
	install({
		movePlayer: _player.movePlayer,
		toggleSwitch: _player.toggleSwitch,
		syncEnemyButtons: _player.syncEnemyButtons,
		setActiveColor: _player.setActiveColor,
		giveSubItem: _player.giveSubItem,
		gainHeartContainer: _player.gainHeartContainer,
		spawnDropEffect: _player.spawnDropEffect,
		toggleFlight: _player.toggleFlight,
		collectFieldItem: _player.collectFieldItem,
		finalizeCarried: _player.finalizeCarried,
		restoreCarried: _player.restoreCarried,
		equipSwordTier: _player.equipSwordTier,
		equipArmorTier: _player.equipArmorTier,
		equipShieldTier: _player.equipShieldTier,
		equipBoomerangTier: _player.equipBoomerangTier,
		grantReward: _player.grantReward,

		swordAttack: _combat.swordAttack,
		spinAttack: _combat.spinAttack,
		drawSwordHeld: _combat.drawSwordHeld,
		clearSwordHeld: _combat.clearSwordHeld,
		ensureSwordHeld: _combat.ensureSwordHeld,
		dealDamageToEnemy: _combat.dealDamageToEnemy,
		takeDamage: _combat.takeDamage,
		killEnemy: _combat.killEnemy,   // キュー93: 水・溶岩に沈んだ敵（enemy-ai.js startSink）

		startBossBattle: _boss.startBossBattle,
		startEnding: _boss.startEnding,
		checkPendingTriforce: _boss.checkPendingTriforce,
		syncPendingTriforce: _boss.syncPendingTriforce,
	});
}

// ── 潮の満ち引き（キュー94・game/tide.js）──────────────────────────
{
	const _tide = createTide({
		...base,
		getDebugMode:       () => debugMode,
		sinkEnemiesOnCells: (cells, now) => fx.sinkEnemiesOnCells(cells, now),
		takeDamage:         (amt, opts) => fx.takeDamage(amt, opts),
		renderBoard:        () => fx.renderBoard(),
		renderChars:        () => fx.renderChars(),
	});
	install({
		resetTide: _tide.resetTide,
		tickTide: _tide.tickTide,
		getTideState: _tide.getTideState,
	});
}

// ── ドアウェイシステム（Phase 6.5） ──────────────────────────
// ボス部屋ロック状態：true の間はステージ遷移・MAP_ENTER を完全ブロック
let bossRoomLocked = false;

// ステージ内のドアウェイ開閉状態を管理
// getSS().doorwayStates["r,c"] = 'open' | 'closed' | 'boss_open' | 'boss_closed'
// DOORWAY       : 常に open（変化なし）
// DOORWAY_BOSS  : 初期 'open'、入室後 'boss_closed'、ボス撃破で 'open'
// DOORWAY_LOCKED: 初期 'closed'、条件達成で 'open'

function getDoorwayState(posKey) {
	const ss = getSS(currentLayer, stageKey);
	if (!ss.doorwayStates) ss.doorwayStates = {};
	const tile = stageData?.tiles
		?.[parseInt(posKey.split(',')[0])]
		?.[parseInt(posKey.split(',')[1])];
	if (tile === TILE.DOORWAY) return 'open';
	return ss.doorwayStates[posKey] ?? (tile === TILE.DOORWAY_LOCKED ? 'closed' : 'open');
}

function setDoorwayState(posKey, state) {
	const ss = getSS(currentLayer, stageKey);
	if (!ss.doorwayStates) ss.doorwayStates = {};
	ss.doorwayStates[posKey] = state;
}

// ボス入室時：DOORWAY_BOSS タイルを全て閉じる
function lockBossDoors() {
	if (!stageData) return;
	for (let r = 0; r < stageData.rows; r++) {
		for (let c = 0; c < stageData.cols; c++) {
			if (stageData.tiles[r][c] === TILE.DOORWAY_BOSS) {
				setDoorwayState(`${r},${c}`, 'boss_closed');
			}
		}
	}
	fx.renderBoard(); fx.renderChars();
}

// ボス撃破時：DOORWAY_BOSS タイルを全て開く
function unlockBossDoors() {
	if (!stageData) return;
	for (let r = 0; r < stageData.rows; r++) {
		for (let c = 0; c < stageData.cols; c++) {
			if (stageData.tiles[r][c] === TILE.DOORWAY_BOSS) {
				setDoorwayState(`${r},${c}`, 'open');
			}
		}
	}
	fx.renderBoard(); fx.renderChars();
}

// 条件達成時：DOORWAY_LOCKED タイルを開く（posKey指定または全て）
function unlockLockedDoor(posKey) {
	setDoorwayState(posKey, 'open');
	playSound('gateOpen');
	fx.renderBoard(); fx.renderChars();
}

// 徒歩で決して立てない「壁」タイル集合（山・木・柵・水・穴・空・家・看板・
// かがり火・スイッチ等）＝**タイル種別だけで確定する**もの。
// connectivity.mjs の HARD_BLOCKED と同じ基準 → traps 指標とエンジン挙動が一致。
//
// ⚠️ Phase 9-6 ⑥-landing（2026-07-29）: 開閉しうるタイルはここに入れない＝
// STATEFUL_TILES（'T'/'='/'('/')'/'!'/'|'/'u'/'*'）は着地先の ss を見て「今」の
// 状態で判定する（arrivalIsWall）。従来は '|' を常に壁（開いていても着地拒否＝
// 過剰ブロック）・'T'/'='/'!' 等を常に素通り（閉じていても着地許可＝門のすり抜け）
// として扱っていた＝どちらも「状態を見ていない」1つの判定漏れだった。
// ⚠️ SWITCH/SWITCH_RED/SWITCH_BLUE/TORCH は tilePassable では通行可だが、着地では
// 従来どおり常にブロックを維持する（footprintBlocked/traps の既存ベースラインの前提）。
// 徒歩で常に立てない物は `shared/tiles.js FOOT_SOLID_TILES`（通行・接続の検査と同じ集合・キュー85 #5）。
const ARRIVAL_WALL_TILES = new Set([
	...FOOT_SOLID_TILES,
	TILE.SWITCH, TILE.SWITCH_RED, TILE.SWITCH_BLUE,
]);

// 着地セルが「今」通行不可か（種別で確定する壁 or 状態を見て閉じている開閉タイル）。
// tilePassable（passable.js）と statefulTileClosed を共有する＝同じ条件を2箇所に
// 書かないことで「通行判定は状態を見るのに着地判定は見ない」食い違いを防ぐ。
function arrivalTileBlocked(tile, posKey, destSS) {
	if (ARRIVAL_WALL_TILES.has(tile)) return true;
	// 2026-08-06 バグ修正（ユーザー報告「鍵をとって左のステージに移動したらドアの上に埋まって
	// 動けなくなった」）: 閉じた鍵扉への着地を拒否する。
	// 旧実装は 'D' を常に着地可としていた（「境界を跨ぐとき source 側の通行判定が先に鍵を
	// ガードする」＝越えられた時点で開いている、という前提だった）。ところが扉の開閉は
	// **部屋ごと**（ss.openedDoors／player.js collectDoorRun は部屋内の連結成分だけ）∴
	// 同じ扉を両画面に D で描くと、手前側を開けて抜けた先の D は閉じたまま残り、その
	// **閉じた扉セルの中に着地**する。半セル移動＋floor(v+0.5) のタイル解決では、そこから
	// 4方向すべての次の半歩が同じ扉セルに解決される＝一切動けない（鍵は消費済みで自力では
	// 開けられず、セーブにも残る恒久詰み）。⑥-landing 以前は半セル着地で当たり箱が内側の床に
	// 半分乗り、閉じた扉をすり抜けて入れていた＝上のコメント (b) のバグで偶然通れていた。
	// ここでブロックすると、鍵が足りないまま境界扉へ向かった時点で遷移が拒否される（＝
	// 押し戻して元の部屋に留まる）。両面 D 自体は migrate-boundary-doors.mjs で片面化済み。
	if (tile === TILE.DOOR) return !destSS?.openedDoors?.has(posKey);
	if (STATEFUL_TILES.has(tile)) return statefulTileClosed(tile, posKey, destSS);
	return false;   // 床・';' 通路・':' ボス扉など＝着地可
}

// Phase 9-6: 水は tiles 層でも bgTiles 下地でもよい（水の単一ソース化で湖/海/堀は
// bgTiles '~' へ移行済み）。まだロードしていない遷移先ステージの (r,c) の「実効タイル」を
// 返す＝tiles 水 OR bgTiles 水なら '~'。passable.js の isWaterAt と同じ畳み込みを、
// stageData 未ロードの遷移先タイル配列に対して自己完結で行う。
function effArrivalTile(stage, r, c) {
	const t = stage.tiles?.[r]?.[c];
	if (t === TILE.WATER) return t;
	if (stage.bgTiles?.[`${r},${c}`] === TILE.WATER) return TILE.WATER;
	return t;
}

// 遷移先ステージの着地 footprint が徒歩不可の壁を含むか？（すり抜け防止判定）。
// Phase 9-6 ⑥-landing（2026-07-29）以降、着地座標は整数セル＝footprint は 1×1 セル
// だが、飛行や将来の半セル着地でも壊れないよう floor(n)〜floor(n+0.999) の走査は残す
// （整数なら r0===r1 で1セルだけを見る）。
// 水/穴は、はしご所持かつ 1セル幅の橋なら渡れるので壁扱いしない。
// destSS は着地先ステージの stageState＝開閉しうるタイル（門/破壊壁/茂み/石）の
// 「今」の状態を見るために必要（種別だけで判定すると閉じた門をすり抜ける）。
function arrivalIsWall(destStage, nRow, nCol, destSS) {
	const r0 = Math.floor(nRow), r1 = Math.floor(nRow + 0.999);
	const c0 = Math.floor(nCol), c1 = Math.floor(nCol + 0.999);
	for (let r = r0; r <= r1; r++) {
		for (let c = c0; c <= c1; c++) {
			const tile = effArrivalTile(destStage, r, c);  // tiles 水/bgTiles 水を '~' に畳む
			if (tile === undefined) continue;         // 範囲外セルは無視（端クランプ側）
			if (!arrivalTileBlocked(tile, `${r},${c}`, destSS)) continue;
			if (player.hasLadder && (tile === TILE.WATER || tile === TILE.PIT)
				&& isBorderLadderBridge(destStage, r, c, destSS)) continue;   // 溶岩は含めない（はしごで渡れない）
			return true;                              // footprint 内に壁 → めり込む
		}
	}
	return false;
}

// 飛行中の着地判定（キュー76・2026-10-16）。飛行中は水/空/溶岩/木/柵などの上に
// 「浮いたまま」着けるが、**山・壁・家・閉じた門は飛んでも越えられない**（passable.js
// FLYABLE_OVER の規則）。旧実装は飛行中に着地判定そのものを飛ばしていた∴画面端の山の
// 中へ遷移でき、そこから隣のセルへ出られた＝山で囲った画面（field 10,15 の金翼の淵）へ
// 羽衣で横から入れる抜け道になっていた。飛行中も「飛んで越えられない物」への着地だけは拒む。
function arrivalIsWallFlying(destStage, nRow, nCol, destSS) {
	const r0 = Math.floor(nRow), r1 = Math.floor(nRow + 0.999);
	const c0 = Math.floor(nCol), c1 = Math.floor(nCol + 0.999);
	for (let r = r0; r <= r1; r++) {
		for (let c = c0; c <= c1; c++) {
			const tile = effArrivalTile(destStage, r, c);  // tiles 水/bgTiles 水を '~' に畳む
			if (tile === undefined) continue;
			if (tile === TILE.WATER || FLYABLE_OVER.has(tile)) continue;
			if (arrivalTileBlocked(tile, `${r},${c}`, destSS)) return true;
		}
	}
	return false;
}

// 遷移先の (r,c) が、はしごで渡れる 1セル幅の水/穴橋か（軸不問）。橋脚＝水/穴/
// 壁でない通行可タイル。passable.js の isLadderBridge と同じ考え方を、まだロード
// していない遷移先ステージのタイル配列に対して自己完結で判定する。
function isBorderLadderBridge(s, r, c, destSS) {
	const bank = (br, bc) => {
		const t = effArrivalTile(s, br, bc);         // tiles 水/bgTiles 水を '~' に畳む
		if (t === undefined) return false;
		if (t === ' ') return true;                 // 床
		// 壁でも水/穴でもない＝陸（bgTiles 水は橋脚にならない）。閉じた門も橋脚にならない
		// ＝passable.js isLadderBank が tilePassable を要求するのと同じ基準。
		return !arrivalTileBlocked(t, `${br},${bc}`, destSS);
	};
	return (bank(r - 1, c) && bank(r + 1, c)) || (bank(r, c - 1) && bank(r, c + 1));
}

// ── ステージ端遷移チェック ────────────────────────────────────
function checkStageTransition() {
	if (isTransitioning) return;
	// ボス部屋ロック中は全方向の退出を禁止
	if (bossRoomLocked) {
		fx.pulse('扉が閉じている！', 1200);
		return;
	}
	const { x, y } = player;
	const { rows, cols } = stageData;

	let newKey = null, newLayer = currentLayer;
	let newRow = Math.round(y), newCol = Math.round(x);
	const [sx, sy] = stageKey.split(',').map(Number);

	// Phase 9-6 ⑥-landing（2026-07-29）: 着地は「境界セルそのもの」の整数座標。
	// 旧実装は境界から半セル内側（0.5 / rows-1.5）に落としていた＝プレイヤーの当たり箱
	// （1セル幅）が境界の行/列と1つ内側の行/列の**2行に跨る**ため、
	//   (a) 1つ内側に石/看板/スイッチがあると遷移が無言でキャンセルされる（見えない壁・
	//       ユーザーが実プレイで踏んだ 68件）／
	//   (b) 逆に境界セルが閉じた門だと、当たり箱が内側の床に半分乗るので**門をすり抜けて**
	//       入れてしまう
	// の両方が起きていた。整数着地なら footprint は境界セル1つだけ＝どちらも構造的に消える。
	if (y < 0)    { newKey = `${sx},${sy - 1}`; newRow = rows - 1; newCol = x; }
	else if (y >= rows) { newKey = `${sx},${sy + 1}`; newRow = 0; newCol = x; }
	else if (x < 0)    { newKey = `${sx - 1},${sy}`; newRow = y; newCol = cols - 1; }
	else if (x >= cols) { newKey = `${sx + 1},${sy}`; newRow = y; newCol = 0; }

	if (newKey && getStageData(newLayer, newKey)) {
		// 到着セルが壁（山・木・柵・水など徒歩で立てないタイル）だと、遷移しても
		// 壁の中にめり込む → そこから隣の床へ動けて「壁をすり抜けた」ように見える
		// バグになる。到着が徒歩不可なら遷移をキャンセルし、出ようとした方向にだけ
		// 押し戻して元のステージに留める（反対軸はいじらない＝斜めズレを起こさない）。
		// ※ 本来は「端が壁に面したマップを作らない」ことで防ぐべき事象だが、エンジン
		//   側でも入り込みを起こさない安全網を張る（該当マップの是正は別途）。
		const destStage = getStageData(newLayer, newKey);
		// 飛行中は水/空へ着地して留まれる（塔の空島入口など）＝飛んで越えられる物の上は通す。
		// ただし山・壁・閉じた門など「飛んでも越えられない物」への着地は拒む（arrivalIsWallFlying）。
		// 徒歩時は到着 footprint が壁ならブロックする（はしごで渡れる 1セル幅の
		// 水/穴橋は正当な渡りなので通す）。着地は float 座標（newRow/newCol）で判定。
		// 着地先の状態（開閉しうる門/破壊壁/茂み/石が「今」開いているか）を渡す。
		// getSS は未登録キーなら初期状態を生成して返す＝未訪問ステージでも安全。
		const destSS = getSS(newLayer, newKey);
		if (player.flying ? arrivalIsWallFlying(destStage, newRow, newCol, destSS)
		                  : arrivalIsWall(destStage, newRow, newCol, destSS)) {
			// 押し戻しも整数へ（着地と対称）。出ようとした軸だけを境界セルに戻す＝
			// プレイヤーが元々居たセルそのものなので、その場で遷移が再トリガーされない。
			if (y < 0) player.y = 0;
			else if (y >= rows) player.y = rows - 1;
			else if (x < 0) player.x = 0;
			else if (x >= cols) player.x = cols - 1;
			fx.moveCharEl('player', player.x, player.y);
			fx.updatePlayerCharEl();
			return;
		}
		isTransitioning = true;
		playSound('stageTransition');
		// セーブは移った後（enterStage の末尾）＝ここで書くと出発側の画面と盤の外の座標が残る（キュー83）
		setTimeout(() => {
			// 遷移の 100ms の間に倒れた（石押しの後始末など世界の外から）＝ゲームオーバーの裏で画面を変えない
			if (isGameover) return;
			enterStage(newLayer, newKey, newRow, newCol);
			isTransitioning = false;
		}, 100);
		return;
	}

	// Phase 1-5: 遷移先ステージが無い端に出てしまった場合（飛行で木境界を
	// 越えると、隣ステージの無い縁に到達できる）はマップ内へクランプして
	// 引き戻す。これで「場外の虚空に出て詰む」のを防ぐ。
	if (newKey && !getStageData(newLayer, newKey)) {
		const margin = 0.5;
		player.x = Math.min(Math.max(x, margin), cols - 1 - margin);
		player.y = Math.min(Math.max(y, margin), rows - 1 - margin);
		fx.moveCharEl('player', player.x, player.y);
		fx.updatePlayerCharEl();
		return;
	}

	// MAP_ENTER タイル（'>' タイルが実際に置かれている場所のみ発動）
	// mapEnters のメタデータだけ存在してもタイルが '>' でなければ遷移しない
	if (gameNow() < mapEnterCooldownUntil) return;
	// 飛んでいる間は入口に入らない（キュー86・ユーザー決定 2026-10-19）。入口の上で降りれば入る（player.js toggleFlight）。
	if (player.flying) return;
	const r = toTileRow(y), c = toTileCol(x);
	const posKey = `${r},${c}`;
	const tileAtPos = stageData.tiles[r]?.[c];
	const enter  = stageData.mapEnters?.[posKey];
	if (tileAtPos === TILE.MAP_ENTER && enter?.destId && exitRegistry[enter.destId]) {
		// Phase 4-2: 隠し入口（showConditions で gate された MAP_ENTER）は、
		// 条件未達のうちは描画されないだけでなく遷移もしない（笛で出現させるまで通れない）。
		const ssTr = getSS(currentLayer, stageKey);
		if (stageData.showConditions?.[posKey] && !ssTr.conditionsMet.has(posKey)) return;
		// Phase 1-5: 暗黒の塔の入り口は翼の羽衣がないと通れない（飛行ゲート）。
		// 入り口自体が空島にあり飛行しないと到達できないが、安全策として明示判定する。
		if (enter.destId === DARK_TOWER_EXIT_ID && !player.hasWingRobe) {
			fx.pulse('{{wingRobe}} 翼の羽衣が なければ 暗黒の塔へは 渡れない', 2500);
			return;
		}
		const dest = exitRegistry[enter.destId];
		isTransitioning = true;
		playSound('stageTransition');
		setTimeout(() => {
			if (isGameover) return;   // 上の画面端の遷移と同じ（倒れた後に画面を変えない）
			enterStage(dest.layer, dest.stage, dest.row, dest.col);
			isTransitioning = false;
			// 遷移後 1.5 秒間は MAP_ENTER 再遷移を無効化
			mapEnterCooldownUntil = gameNow() + 1500;
		}, 100);
	}
}

// ── プレイヤー移動・タイルイベント・石押し・宝箱・サブアイテム付与は player.js へ ──
// ── 剣攻撃・ダメージ・撃破・ゲームオーバーは combat.js へ ──
// ── ボス戦・HPバー・撃破演出・エンディング・星の欠片収集は boss.js へ ──
//   （Phase 0-2b で旧本体を削除。factory 生成版は fx に入っている）

// ── デバッグモード切り替え ─────────────────────────────────────
function toggleDebugMode() {
	debugMode = !debugMode;
	const label = debugMode ? '🛠 DEBUG ON（無敵・すり抜け）' : '🛠 DEBUG OFF';
	fx.pulse(label, 1500);
	// HUD ラベルに [DBG] 表示
	stageLabelEl.textContent = `[${currentLayer}] ${stageKey}${debugMode ? ' [DBG]' : ''}`;
}

// ── ゲームオーバー後のリトライ ────────────────────────────────
function retryGame() {
	isGameover = isPaused = isDialog = isTransitioning = false;
	invincibleUntil = 0;
	gameoverOverlayEl.classList.add('hidden');
	player.hp = player.maxHp;
	// Phase 5.5k k-7: 一時デバフはリトライに持ち越さない（倒された原因の毒/封印を
	// 抱えたまま再開すると立て直せない）。⚠️ 部屋移動では消さない＝毒/封印は
	// 部屋を跨いで後を引く（gameTime は連続している）。
	fx.clearPlayerDebuffs();
	fx.updateHud();
	enterStage(currentLayer, stageKey, player.y, player.x);
	startGameLoop();
}

// ── クリア済みフラグ（CLEARED_KEY は constants.js から import 済み）──────────
function hasCleared() {
	return !!localStorage.getItem(CLEARED_KEY);
}

function saveCleared() {
	localStorage.setItem(CLEARED_KEY, '1');
}

// ── フロアドロップ管理（Phase 9-5c）──────────────────────────────
// 落とし物の絵（セルの大きさで位置と寸法が決まる）。renderChars は char-layer を空にして作り直す＝
// 落とし物は自分で付け直す（reattachFloorDrops）。
function buildFloorDropEl(dr, dc, type) {
	const cellPx = getCellPx();
	const el = document.createElement('div');
	el.style.cssText = `
		position:absolute;
		left:${(dc + 0.5) * cellPx}px;
		top:${(dr + 0.5) * cellPx}px;
		transform:translate(-50%,-50%);
		z-index:20;
		pointer-events:none;
	`;
	// ドロップの見た目は、マップに落ちているアイテムと同じスプライトに揃える
	// （絵文字テキストだと落下ルピー ◆ と配置ルピー rupee スプライトで見た目が食い違う）。
	const sprMap = FLOOR_DROP_SPRITES[type];
	const cv = sprMap ? makeSprite(sprMap[0], sprMap[1], false) : null;
	if (cv) {
		// 大きさの決め方は盤面と同じ入口（render-board.js の putCellSprite）に任せる
		// ＝32 ドットに描き直したアイテムはセル全面に貼られる（10d）。ここに 'item-sprite'
		// だけを付けていると、同じアイテムが「落ちている間だけ小さい」ことになる。
		putCellSprite(el, cv, 'item-sprite');
		// ⚠ 種別ごとの縮小（キュー18）＝dot32 のセル全面貼りをインライン style で上書き。
		// style 属性は CSS クラスより詳細度が高いので dot32 クラスの上からでも効く。
		const scale = FLOOR_DROP_SPRITE_SCALE[type];
		if (scale) {
			const sz = Math.round(cellPx * scale) + 'px';
			cv.style.width = sz;
			cv.style.height = sz;
		}
	} else {
		// 絵の無い型（データの書き間違い）は「?」で出す＝消えて見えなくなるより気づける
		el.style.fontSize = `${Math.round(cellPx * 0.55)}px`;
		el.style.color = '#fff';
		el.textContent = '?';
	}
	return el;
}

// renderChars（char-layer を空にして作り直す）の後に落とし物の絵を付け直す。セルの大きさが変わっていたら
// （回転・リサイズ）作り直す。直す前＝スイッチ・宝箱・押した石の描き直しのたびに落とし物の絵だけが消え、
// 拾えるのに見えなかった（キュー82⑦・Fable 実装レビュー #15 を直す途中で見つけた）。
function reattachFloorDrops() {
	const charLayerEl = charLayerElRef.value;
	if (!charLayerEl) return;
	const cellPx = getCellPx();
	for (const d of activeFloorDrops) {
		if (d.el?.isConnected && d.cellPx === cellPx) continue;
		d.el?.remove();
		d.el = buildFloorDropEl(d.r, d.c, d.type);
		d.cellPx = cellPx;
		charLayerEl.appendChild(d.el);
	}
}

// 重複座標を隣接マスにずらす（最大8方向探索）。
const DROP_OFFSETS = [[0,0],[0,1],[1,0],[0,-1],[-1,0],[1,1],[-1,-1],[1,-1],[-1,1]];
// lifeMs＝消えるまでの時間（既定 5 秒）。テスト層の置きっぱなし（applyTestSetup）は Infinity。
function spawnFloorDrop(r, c, type, lifeMs = FLOOR_DROP_LIFE_MS) {
	// 占有されていない座標を探す
	let dr = r, dc = c;
	for (const [or, oc] of DROP_OFFSETS) {
		const nr = r + or, nc = c + oc;
		if (!activeFloorDrops.some(d => d.r === nr && d.c === nc)) {
			dr = nr; dc = nc; break;
		}
	}
	const el = buildFloorDropEl(dr, dc, type);
	charLayerElRef.value?.appendChild(el);
	// 寿命 5 秒はゲームの時間で数える（tickFloorDrops）＝ポーズ・会話の間は減らない
	// （直す前は実時間の setTimeout＝看板を読んでいる間に消えた・キュー82⑨・Fable 実装レビュー #24）
	const drop = { r: dr, c: dc, type, until: gameNow() + lifeMs, el, cellPx: getCellPx() };
	activeFloorDrops.push(drop);
}
const FLOOR_DROP_LIFE_MS = 5000;

// キュー90: テスト層の画面だけ＝入るたびに落とし物を床に置き、プレイヤーの状態を揃える
// （落とし物を拾った音の試し場＝敵を倒す運と、プレビューは無敵で HP が減らない、を外す）。
// 画面データの `testSetup: { player: { hp, bombs, arrows }, floorDrops: [{ r, c, type }] }`。
// ⚠️ ゲームの層では読まない＝本編のマップに書いても効かない（isTestLayer で門をかける）。
function applyTestSetup(lk, sd) {
	const ts = sd?.testSetup;
	if (!ts || !isTestLayer(lk)) return;
	const p = ts.player;
	if (p) {
		if (p.hp != null) player.hp = Math.max(1, Math.min(player.maxHp, p.hp));
		if (p.bombs != null) player.subItems.bomb = { count: p.bombs };
		if (p.arrows != null) player.subItems.bow = { count: p.arrows };
		if (!player.activeSubItem && player.subItems.bow) player.activeSubItem = 'bow';
	}
	for (const d of ts.floorDrops ?? []) spawnFloorDrop(d.r, d.c, d.type, Infinity);
}
function tickFloorDrops() {
	const now = gameNow();
	for (const d of [...activeFloorDrops]) if (now >= d.until) removeFloorDrop(d);
}
function removeFloorDrop(drop) {
	drop.el?.remove();
	activeFloorDrops = activeFloorDrops.filter(d => d !== drop);
}
function clearAllFloorDrops() {
	for (const d of activeFloorDrops) d.el?.remove();
	activeFloorDrops = [];
}
// ドロップ種別の効果を player に適用する（踏んで拾う／ブーメランキャッチ共通）。
function applyFloorDropEffect(type) {
	const maxB = player.maxBombs ?? 8;
	const maxA = player.maxArrows ?? 8;
	if (type === 'bomb') {
		// キュー41: 爆弾を拾う前は落とし物の爆弾を渡さない（出る側＝combat.js の重みも 0＝二重の関門）。
		// 渡すとスロットが生えて `ownsItem(player,'bomb')` が真になり、爆弾の報酬より前に置ける。
		if (!ownsItem(player, 'bomb')) return;
		const prev = player.subItems.bomb.count;
		player.subItems.bomb.count = addStack(prev, 3, maxB);
		if (player.subItems.bomb.count > prev) {
			playSound('dropBomb'); fx.pulse('{{bomb}} ×3'); fx.updateHud(); saveGame();
		} else playSound('dropFull');
	} else if (type === 'arrow') {
		// 実行キュー19: 弓を手にしていない間は矢を渡さない（渡すと `subItems.bow` が
		// 生えて `ownsItem(player,'bow')` が真になり、弓入手前に弓が撃てる）。
		// 出る側（combat.js のドロップ重み）でも 0 にしてあり、ここは二重の関門。
		if (!ownsItem(player, 'bow')) return;
		const prev = player.subItems.bow.count;
		player.subItems.bow.count = addStack(prev, 3, maxA);
		if (player.subItems.bow.count > prev) {
			playSound('dropArrow'); fx.pulse('{{arrow}} ×3'); fx.updateHud(); saveGame();
		} else playSound('dropFull');
	} else if (type === 'heart') {
		const prev = player.hp;
		player.hp = Math.min(player.maxHp, player.hp + 1);
		if (player.hp > prev) {
			playSound('dropHeart'); fx.pulse('{{heart}} HP+1'); fx.updateHud(); saveGame();
		} else playSound('dropFull');
	} else if (type === 'rupee') {
		// キュー90: マップのルピーと同じ「チャリン」（旧＝共通の 'item'）。
		player.rupees = (player.rupees ?? 0) + 1;
		playSound('rupee'); fx.pulse('{{rupee}} ルピー ×1'); fx.updateHud(); saveGame();
	}
}

function pickupFloorDropAt(r, c) {
	const drop = activeFloorDrops.find(d => d.r === r && d.c === c);
	if (!drop) return;
	removeFloorDrop(drop);
	applyFloorDropEffect(drop.type);
}

// ブーメランが通過したセルの敵ドロップを "運搬" する（Phase 4-6）。
// 拾った瞬間はドロップを画面から消す（加算保留）＝キャッチで apply、取り逃しで restore。
function collectBoomerangDrop(r, c) {
	const drop = activeFloorDrops.find(d => d.r === r && d.c === c);
	if (!drop) return null;
	removeFloorDrop(drop);
	const type    = drop.type;
	const sprMap  = FLOOR_DROP_SPRITES[type];
	return {
		spr: sprMap?.[0] ?? 'rupee', pal: sprMap?.[1] ?? 'rupee',
		apply() { applyFloorDropEffect(type); },
		// 取り逃し＝ドロップは失われる（no-op）。敵ドロップは元々ステージ遷移で
		// clearAllFloorDrops により消える儚い存在で、ブーメラン未キャッチ消滅も遷移時のみ。
		// 遷移後は別ステージなので撒き直すと誤ったステージに湧く＝何もしないのが正しい。
		restore() {},
	};
}

// ── ショップ状態（ui.js factory が getter/setter 経由で操作）────────────────
let isShop = false;

// ── リアルタイムループ ────────────────────────────────────────
// driver（setInterval）は「実時間で step(1) を駆動」するだけ。
// 世界を進めるロジックは step() に集約し、テストからは __game.step(n) を
// 直接呼ぶことで実時間ゼロ・決定論的にフレームを進められる（Phase 0-1）。
function startGameLoop() {
	if (gameTimer) clearInterval(gameTimer);
	gameTimer = setInterval(() => step(1), TICK_MS);
}
function stopGameLoop() {
	if (gameTimer) { clearInterval(gameTimer); gameTimer = null; }
}

// gameTick: 1 フレーム分の「世界の更新」（純粋ロジック）。
// 互換のため関数名は残すが、実体は step(1) と同じ。
function gameTick() {
	if (isPaused || isDialog || isGameover || isTransitioning) return;
	// キュー84: 道具の早替えの枠が開いている間は世界を止める（ループは止めてある＝step() からの tick も進めない）
	if (quickSwap?.isOpen()) return;
	// キュー103: 向こうから話しかけに来る人が居れば、その演出を始めてこの tick は止める
	// （画面に入った直後・ボスを倒した直後・出来事を記した直後のどれもここが入口）。
	// キュー108：終わりの場面の間は世界を進めない。会話を閉じると ui.js がループを再開する＝場面の途中で
	// 沼の画面の毒を受けた（2026-11-15 ユーザー報告「エンディングのシーンの間に毒をうけたと表示されてた」）。
	if (endingScene?.isBusy()) return;
	if (storyApproach?.tryStart()) return;
	fx.processHeldKeys();   // 押しっぱなしキーで毎tick移動
	// 移動で画面端・入口を越えて遷移が始まったら、この tick の残り（敵・弾・爆弾・炎）は走らせない
	// ＝盤外座標の勇者が遷移の音の後に被弾しない（キュー82④・Fable 実装レビュー #14）。
	if (isTransitioning || isGameover) return;
	fx.tickCharge();        // チャージゲージ更新（剣ビーム・Phase 3-1）
	fx.enemyTick();
	zarnelSummon?.tick();   // キュー116 ⑤：女王の周回の闇のザーネルが手下を呼ぶ
	fx.syncEnemyButtons();   // 重しの敵（毒沼ヒル）がボタンに乗った／降りた＝敵が動いた直後に決め直す（キュー93）
	fx.tickTide();           // 潮の満ち引き（キュー94）＝敵が動いた後に満ちる＝この tick で砂州に乗った敵も呑む
	fx.projectileTick();
	fx.bombTick();
	fx.flameTick();          // 置いた炎の寿命と「踏んだ敵を焼く」判定（2026-08-31）
	tickFloorDrops();     // 落とし物の寿命（ゲームの時間・キュー82⑨）
	                      // ＝enemyTick の**後**に置く∴同じ tick で炎に入った敵はその tick で焼ける
	// Phase 5.5k k-7.5: **接触ダメージは廃止した**（2026-08-17 ユーザー決定②
	// 「接触だけでは攻撃を受けることはないようにする」）。ここには checkEnemyContact() が
	// あった＝「触れたら痛い」の唯一の入口。今は敵の攻撃はすべてモーションを持つ
	// （体当たり＝enemy-ai.js の slam・剣・投擲）∴触れただけでは何も起きない。
	fx.tickPlayerDebuffs(); // 剣封じ・毒の窓を論理時間で進める（Phase 5.5k k-7）
	                     // ＝enemyTick（slam の解決でデバフが立つ）の後に置く
	fx.checkPendingTriforce(); // 魔王撃破後の星の欠片収集チェック
	tickAttackPose();    // 剣の構えポーズを論理時間で解除（Phase 5.5g3）
	redrawAnimSprites();
}

// Phase 5.5g3: 攻撃ポーズの期限切れ。論理時間で判定するので step() でも実ループでも同じ。
function tickAttackPose() {
	// Phase 5.5g6: チャージ（剣ビームの溜め）中は剣を出しっぱなしにする＝
	// ポーズの窓（_atkUntil）を毎tick延長し続ける。窓は1つだけに保つのが要点で、
	// これ1つで「ポーズの絵・構えた剣・盾の防御無効・足止め」が全部同期する。
	// ∴ 溜め中は盾で防御できない（剣を突き出し盾は利き手側へ回っている絵と一致）。
	if (fx.getIsCharging()) {
		const wasIdle = player._atkUntil == null;
		player._atkUntil = gameNow() + ATTACK_POSE_MS;
		if (wasIdle) fx.updatePlayerCharEl();   // 剣を振らずに溜めだけ始めた場合の絵合わせ
		fx.ensureSwordHeld();
		return;
	}
	if (player._atkUntil == null) return;
	if (gameNow() < player._atkUntil) return;
	player._atkUntil = null;
	fx.clearSwordHeld();
	fx.updatePlayerCharEl();
}

// step(frames): frames 分だけ世界を進める。
// 1 フレームごとに論理時間 gameTime を TICK_MS 加算してから gameTick() を実行する。
// 凍結状態（ポーズ・ダイアログ・ゲームオーバー・遷移中）では gameTick が早期 return し、
// gameTime も進めない（＝世界が止まる）。
function step(frames = 1) {
	for (let i = 0; i < frames; i++) {
		if (isPaused || isDialog || isGameover || isTransitioning) return;
		gameTime += TICK_MS;
		// キュー65: クリアタイム＝遊んでいた時間だけ。世界が止まっている間（上の return）と
		// タブが隠れている間は数えない。
		if (typeof document === 'undefined' || document.visibilityState !== 'hidden') {
			player.playMs = (player.playMs ?? 0) + TICK_MS;
		}
		gameTick();
	}
}

// ── 笛を奏でる（Phase 4-2／resetStones は 2026-08-04 PLAN 4.7）───────────
// 効果は現在ステージの stageData.fluteEffect で決まる：
//   { type:'reveal' } → ss.flutePlayed=true → evaluateConditions() で
//                       flutePlayed トリガーの隠しタイル（入口/アイテム）が出現
//   { type:'warp', destId } → exitRegistry[destId] のワープポイントへ移動
//   { type:'resetStones' } → 石パズルが色ゲート等で画面外に出られない状態に嵌ったときの
//                       救済＝enterStage の石リセットと同じ規則をその場で発動する
//                       （全ボタンに石が乗って解決済みなら不発＝解けたパズルは壊さない）
//   { type:'slumber', ms, enemies? } → その画面の敵（enemies のタイル文字・省略時はボス以外）が
//                       ms のあいだ泥に沈んで眠る＝上を歩ける・攻撃しない・攻撃も通らない
//                       （キュー93・D8 `0,1`＝笛の戦闘側の役。眠っている間は吹き直しても延びない）
//   未設定           → 何も起きない（音だけ鳴る）
function playFlute() {
	if (isDialog || isPaused || isGameover || isTransitioning) return;
	resumeAudio();
	playSound('flute');  // 魔法の音色（笛の短いメロディ）
	const fe = stageData?.fluteEffect;
	if (!fe) {
		fx.pulse('{{flute}} 不思議な音色が響いた…… 特に何も起きない', 1800);
		return;
	}
	if (fe.type === 'slumber') {
		const { slept, already } = fx.slumberEnemies(fe.enemies ?? null, fe.ms ?? 4000);
		if (slept > 0) fx.pulse(fe.message ?? '{{flute}} 音色に 誘われ 泥の 底へ 沈んでいった……', 2000);
		else if (already > 0) fx.pulse('{{flute}} もう 眠っている', 1500);
		else fx.pulse('{{flute}} 音色は響いたが 特に何も起きない', 1800);
		return;
	}
	if (fe.type === 'reveal') {
		const ss = getSS(currentLayer, stageKey);
		if (ss.flutePlayed) { fx.pulse('{{flute}} もう何かが現れている', 1500); return; }
		ss.flutePlayed = true;
		evaluateConditions();
		fx.renderBoard(); fx.renderChars();
		fx.pulse(fe.message ?? '{{flute}} 音色に応えて 何かが現れた！', 2200);
		saveGame();
		return;
	}
	// 2026-08-04（PLAN 4.7）：石パズルが色ゲート等で画面外に出られない状態に嵌ったときの
	// 救済＝ステージ移動と同じリセット（enterStage の石リセットと同じ規則）をその場で発動する。
	// ⚠️ 全ボタンに石が乗って解決済み（stonesLocked、または未ロックでも全ボタン充足）なら
	// リセットしない＝解けたパズルを台無しにしない（enterStage と同じ防御）。
	if (fe.type === 'resetStones') {
		if (sinkHoldActive()) return;   // 石が飛んでいる／沈んでいる間は吹き直さない（キュー112b）
		const ss = getSS(currentLayer, stageKey);
		if (!ss.stonePositions || Object.keys(ss.stonePositions).length === 0) {
			fx.pulse('{{flute}} 音色は響いたが 特に何も起きない', 1800);
			return;
		}
		if (ss.stonesLocked) {
			fx.pulse('{{flute}} 音色は響いたが 石はもう動かない', 1800);
			return;
		}
		const buttons = [];
		for (let r = 0; r < (stageData?.rows ?? 0); r++) {
			for (let c = 0; c < (stageData?.cols ?? 0); c++) {
				if (stageData.tiles[r][c] === TILE.BUTTON) buttons.push(`${r},${c}`);
			}
		}
		const allSolved = buttons.length > 0 && buttons.every((pk) => {
			const [br, bc] = pk.split(',').map(Number);
			return Object.values(ss.stonePositions).some((st) => st.r === br && st.c === bc);
		});
		if (allSolved) {
			fx.pulse('{{flute}} 音色は響いたが 石はもう動かない', 1800);
			return;
		}
		// キュー112（2026-11-22・D8 `1,2` の設計中に発覚）：石の戻る場所（動かした石の元のセル）に勇者が
		// 重なっていたら戻さない。戻すと石が勇者に重なり、どの向きにも動けなくなる（実機で確認＝D8 `2,4`）。
		// 勇者の占める範囲は半マスの位置で2セルにまたがる（passable.js と同じ丸め）。
		{
			const r0 = Math.floor(player.y), r1 = Math.ceil(player.y);
			const c0 = Math.floor(player.x), c1 = Math.ceil(player.x);
			const onOrigin = Object.keys(ss.stonePositions).some((k) => {
				const [or, oc] = k.split(',').map(Number);
				return or >= r0 && or <= r1 && oc >= c0 && oc <= c1;
			});
			if (onOrigin) {
				fx.pulse('{{flute}} 音色は響いたが 石の 戻る 場所に 立っている', 1800);
				return;
			}
			// キュー112b（2026-11-22・ユーザーの問い「逆に脱出できなくなるステージはない？」を状態空間で測って発覚）：
			// 沈んだ石の足場（冷えた溶岩・埋まった泥）に立って吹くと、石が戻って足元が溶岩／泥に戻り、どの向きにも
			// 動けなくなる（D8 `2,4` で実測＝ダメージも無く永久に詰む）。石の戻る場所と同じく不発にする。
			const onSunk = Object.values(ss.stonePositions).some((st) => {
				if (!st.sunk) return false;
				const [sr, sc] = st.sunk.split(',').map(Number);
				return sr >= r0 && sr <= r1 && sc >= c0 && sc <= c1;
			});
			if (onSunk) {
				fx.pulse('{{flute}} 音色は響いたが 沈んだ 石の 上に 立っている', 1800);
				return;
			}
		}
		// キュー112b：戻る石の一覧（今いた所 → 元の位置）を、状態を戻す前に取っておく＝演出（stone-return.js）に渡す。
		// 沈んだ石は沈んだセルから浮かび上がる。
		const flights = Object.entries(ss.stonePositions).map(([key, st]) => {
			const [or, oc] = key.split(',').map(Number);
			const [fr, fc] = st.sunk ? st.sunk.split(',').map(Number) : [st.r, st.c];
			return { key, fr, fc, or, oc, sprite: stoneSpriteOf(stageData, key) };
		}).filter((f) => f.fr !== f.or || f.fc !== f.oc);
		ss.stonePositions = {};
		ss.activeColor = null;
		refreshGates();
		evaluateConditions();
		fx.renderBoard(); fx.renderChars();
		// 状態は戻し終えた＝演出は見た目だけ。飛んでいる間は勇者を止める（石と勇者が重なって見えないように）。
		const fxMs = playStoneReturnFx(charLayerElRef.value?.parentElement, getCellPx(), flights);
		if (fxMs > 0) holdMovesUntil(Date.now() + fxMs);
		fx.pulse(fe.message ?? '{{flute}} 音色に応えて 石が元の位置に戻った！', 2200);
		saveGame();
		return;
	}
	if (fe.type === 'warp') {
		// 直接座標指定 {layer, stage, row, col} を優先、なければ destId → exitRegistry
		let dest;
		if (fe.layer && fe.stage) {
			dest = { layer: fe.layer, stage: fe.stage, row: fe.row ?? 5, col: fe.col ?? 5 };
		} else if (fe.destId) {
			dest = exitRegistry[fe.destId];
		}
		if (!dest) { fx.pulse('{{flute}} 音色は響いたが 行き先が見つからない', 1800); return; }
		if (isTransitioning) return;
		isTransitioning = true;
		showFluteWarpEffect();
		playSound('stageTransition');
		fx.pulse(fe.message ?? '{{flute}} 竜巻が巻き起こり 運ばれていく！', 2000);
		setTimeout(() => {
			// 画面端・入口の遷移と同じ門＝倒れた後に画面を変えない（enterStage は移った後に保存する＝
			// 倒れたまま HP 0 を書かないため。遷移の間は世界が止まる∴今の作りでは倒れる経路は無い・キュー83）
			if (isGameover) return;
			enterStage(dest.layer, dest.stage, dest.row, dest.col);
			isTransitioning = false;
			mapEnterCooldownUntil = gameNow() + 1500;
		}, 400);
		return;
	}
	fx.pulse('{{flute}} 不思議な音色が響いた……', 1800);
}

// 笛ワープの渦巻き演出（プレイヤーの上に一時 div を出す）
function showFluteWarpEffect() {
	const charLayerEl = charLayerElRef.value;
	if (!charLayerEl) return;
	const cellPx = getCellPx();
	const el = document.createElement('div');
	el.className = 'flute-warp';
	el.style.cssText = `position:absolute;left:${(player.x - 0.5) * cellPx}px;top:${(player.y - 0.5) * cellPx}px;width:${cellPx * 2}px;height:${cellPx * 2}px;z-index:30;pointer-events:none;`;
	charLayerEl.appendChild(el);
	setTimeout(() => el.remove(), 700);
}

// ── ロウソクを使う（Phase 4-3／2026-08-31 で「炎を置く」道具になった）──────────
// 前方1マスに対して次の順で解決する。**この順番が要点**：
//   ① かがり火（TORCH）→ 点灯（既存のギミック鍵。置き炎に化けさせない）
//   ② 未燃の茂み（BUSH）・怨念のもや（CURSE_MIST・キュー88）→ 燃やす／祓う（cutBushes を再利用して通行可化＋bushBurned を立てる）
//   ③ それ以外（燃え尽きた茂みを含む）→ **その場に炎を置く**（constants.js CANDLE_FLAME_*）
// ⚠️ ①② では敵にダメージを与えない。以前は「茂みの有無に関わらず前方の敵を焼く」だったが、
//    それを残すと**かがり火や茂みを向いて連打する**だけで炎の上限を無視して殴り続けられる
//    ＝2026-08-31 に塞いだ穴（ユーザー報告「ロウソクの炎が連打できてしまう」）が復活する。
//    燃え尽きた茂み（ss.cutBushes に入ったタイル）は床と同じ扱い＝③へ流す∴「一度燃やした
//    場所には炎が置けない」という嘘の穴は作らない。
// 敵への炎ダメージは③の炎（projectile.js placeCandleFlame → burnEnemiesOnFlame）が
// **唯一の入口**＝「置いた瞬間に重なっている敵へ1回」「後から踏んだ敵へ1回」を同じ式で扱う。
// 2026-08-30 の修正（2×2 の敵は占有4タイルのどれを向いても当たる＝enemyOccupiesTile で
// 見る）はそちらへ引き継いだ。
function playCandle() {
	if (isDialog || isPaused || isGameover || isTransitioning) return;
	resumeAudio();
	const [dy, dx] = DIR_DELTA[heroDir];
	const ndx = dx / MOVE_STEP;
	const ndy = dy / MOVE_STEP;
	const tr = toTileRow(player.y + ndy);
	const tc = toTileCol(player.x + ndx);
	const tile = stageData.tiles[tr]?.[tc];
	const posKey = `${tr},${tc}`;

	playSound('fire');

	// ⓪ 大いが栗（キュー95 の7室目）→ 火に触れた栗は爆ぜる（projectile.js burstBurrAt）。
	//    動いた栗の居るセルのタイルは床のまま＝タイルでなく今の位置で見る（①より先）。
	if (fx.burstBurrAt(tr, tc)) {
		showCandleFireEffect(player.x + ndx, player.y + ndy);
		return;
	}

	// 前方が TORCH なら点灯
	if (tile === TILE.TORCH) {
		const ss = getSS(currentLayer, stageKey);
		if (ss.litTorches.has(posKey)) {
			showCandleFireEffect(player.x + ndx, player.y + ndy);
			fx.pulse('{{candle}} もう火がついている', 1400);
		} else {
			ss.litTorches.add(posKey);
			evaluateConditions();
			fx.renderBoard(); fx.renderChars();
			showCandleFireEffect(player.x + ndx, player.y + ndy);
			fx.pulse('{{torch}} かがり火に火をつけた！', 1600);
			saveGame();
		}
		return;
	}

	const ss = getSS(currentLayer, stageKey);
	if (!ss.cutBushes) ss.cutBushes = new Set();

	// 未燃の茂み・怨念のもや以外はすべて③「炎を置く」へ流す（燃え尽きた跡も床と同じ扱い）。
	if (!CANDLE_CLEARABLE_TILES.has(tile) || ss.cutBushes.has(posKey)) {
		placeFlameAhead(tr, tc, player.x + ndx, player.y + ndy);
		return;
	}

	ss.cutBushes.add(posKey);   // 茂みを燃やす／もやを祓う（通行可化・既存パイプライン）
	ss.bushBurned = true;       // ロウソク固有：bushBurned トリガーを立てる
	// キュー93: 茂みの火は縦横につながった茂み（と消えたかがり火）へ燃え広がる（projectile.js）。
	// もやは燃え広がらない＝祓う物であって燃える物ではない。
	// キュー95（D6 `4,1`）：燃えた茂みは縦横に接した敵を1回焼く（projectile.js burnEnemiesBesideFire）。
	// 前方の敵を直接焼くのではない（上の ⚠️＝連打の穴）＝茂みは燃え尽きる∴1本の茂みが焼くのは1回きり。
	if (tile === TILE.BUSH) fx.burnEnemiesBesideFire(tr, tc);
	const spreading = tile === TILE.BUSH ? fx.spreadFireFrom(tr, tc) : 0;
	evaluateConditions();       // 隠し通路/入口/アイテムを出現させる
	fx.renderBoard(); fx.renderChars();
	// 炎演出は renderBoard/renderChars が char-layer を作り直した後に出す
	// （先に出すと再描画で消えてしまうため）。
	showCandleFireEffect(player.x + ndx, player.y + ndy);
	fx.pulse(tile === TILE.CURSE_MIST ? '{{candle}} 聖なる炎が 怨念を祓った！'
		: spreading > 0 ? '{{bush}} 茂みが燃え上がり、火が 燃え広がる！' : '{{bush}} 茂みが燃え上がった！', 1800);
	// 燃え広がる間はセーブしない＝燃え尽きたときに projectile.js が1回だけセーブする
	// （ここで保存すると「火元だけ燃えた」状態が残り、再読込で導火線が途切れる）。
	if (spreading === 0) saveGame();
}

// 前方1マスに炎を置く（2026-08-31）。置けたかどうかを必ず言葉で返す＝
// 「押したのに何も起きない」を作らない（上限・重複・置けない床の3つを区別する）。
// ⚠️ 置ける床の判定は `tilePassable`（passable.js）＝**歩ける床の上でだけ燃える**。
//    壁・水・溶岩・閉じた扉の上で炎が燃える嘘を作らない（水に火を置ける絵は、
//    後から「水で消える」等の例外を要求してしまう）。
function placeFlameAhead(tr, tc, flameX, flameY) {
	if (!tilePassable(tr, tc)) {
		// 従来の一瞬の炎演出だけ出す＝「火は点いたが置き場所がない」が読める。
		showCandleFireEffect(flameX, flameY);
		fx.pulse('{{candle}} 炎が揺らめいた…… ここには置けない', 1600);
		return;
	}
	const result = fx.placeCandleFlame(tr, tc);
	if (result === 'full') {
		showCandleFireEffect(flameX, flameY);
		fx.pulse(`{{candle}} 炎はもう ${CANDLE_FLAME_MAX} つ燃えている！`, 1600);
		return;
	}
	if (result === 'exists') {
		fx.pulse('{{candle}} ここはもう燃えている', 1400);
		return;
	}
	if (result === 'burned') {
		fx.pulse('{{candle}} 炎が敵を焼いた！', 1400);
		return;
	}
	fx.pulse('{{candle}} 炎を置いた（敵が踏めば焼ける）', 1600);
}

// ロウソクの炎演出（前方セルに一時 div を出す）
function showCandleFireEffect(cx, cy) {
	const charLayerEl = charLayerElRef.value;
	if (!charLayerEl) return;
	const cellPx = getCellPx();
	const el = document.createElement('div');
	el.className = 'candle-fire';
	el.style.cssText = `position:absolute;left:${cx * cellPx}px;top:${cy * cellPx}px;width:${cellPx}px;height:${cellPx}px;z-index:25;pointer-events:none;`;
	charLayerEl.appendChild(el);
	setTimeout(() => el.remove(), 600);
}

// ── サブアイテム使用 ─────────────────────────────────────────
function useSubItem() {
	// 演出で世界を止めている間（isTransitioning＝金の装束・光の紋章の演出／転移／画面遷移）も使わない。
	// 金の装束の演出は閃光まで hasGoldGarb を一時的に下ろす＝ここで撃つと saveGame が「装束なし」で書く
	// （キュー82①・Fable 実装レビュー #1）。剣の swordAttack と同じ門。
	if (isDialog || isPaused || isGameover || isTransitioning) return;
	const id = player.activeSubItem;
	if (!id) { fx.pulse('サブアイテムがない！'); return; }
	const meta = ITEM_META[id];
	const si   = player.subItems[id];
	// ⚠️ ここで残弾 0 を弾かない＝**残弾切れは道具ごとの言い方で断る**（矢なら「矢がない！」・
	//    爆弾なら「爆弾がない！」）。空でもスロットは残る決まりになった（items.js の 🔴 注記）
	//    ∴ここで一括して「アイテムがない！」と言うと、弓を持っているのに持っていないような
	//    文が出る。スロットそのものが無い場合だけがここ。
	if (!si) { fx.pulse('アイテムがない！'); return; }
	if (meta?.type === 'consumable') {
		if (!si.count) { fx.pulse(`${meta?.name ?? id}がない！`); return; }
		if (player.hp >= player.maxHp) { fx.pulse('HP は満タン！'); return; }
		player.hp = Math.min(player.maxHp, player.hp + (meta.healAmount ?? 5));
		if (si.count !== Infinity) si.count--;
		if (si.count <= 0) { delete player.subItems[id]; player.activeSubItem = Object.keys(player.subItems)[0] ?? null; }
		playSound('heal'); fx.pulse(`HP を回復した！ (${player.hp}/${player.maxHp})`);
		fx.updateHud(); saveGame(); return;
	}
	if (id === 'boomerang') {
		// 飛翔中ならキャッチ待ち（**黙って断る**＝2026-09-21 ユーザー決定。矢の同時2本と同じ
		// 理由で、飛んでいる間に押すのは普通の撃ち方∴文を出すと帯が点きっぱなしになる。
		// 告知は「ブーメランが画面に見えている」こと自体。爆弾＝上限も断り文も無い）。
		if (fx.getProjectiles().some(p => p.type === 'boomerang' && p.owner === 'player')) return;
		const [dy, dx] = DIR_DELTA[heroDir];
		const ndx = dx / MOVE_STEP;
		const ndy = dy / MOVE_STEP;
		resumeAudio(); playSound('slash');
		// Phase 9-6: ティアで性能が決まる（BOOMERANG_TIERS が単一の真実）。
		// 未定義セーブは 0（木）扱い＝既存挙動そのまま。
		const bt = BOOMERANG_TIERS[player.boomerangTier ?? 0] ?? BOOMERANG_TIERS[0];
		fx.addProjectile({
			owner: 'player', type: 'boomerang',
			x: player.x + ndx * 0.5, y: player.y + ndy * 0.5,
			startX: player.x, startY: player.y,
			dx: ndx, dy: ndy,
			speed: bt.speed * (hasCleared() ? 2 : 1),  // 二周目は2倍速
			atk: bt.atk,  // ブーメランは固定ダメージ（剣ATK不使用）
			returning: false,
			maxRange: bt.maxRange,
			pal: bt.pal,  // ティアの見た目（木＝boomerang／銀＝boomerangSilver）
		});
		return;
	}
	if (id === 'flute') {
		playFlute(); return;
	}
	if (id === 'candle') {
		playCandle(); return;
	}
	if (id === 'bomb') {
		fx.placeBomb(); return;
	}
	if (id === 'bow') {
		// 矢を発射（ブーメランより大幅に速い・貫通・1消費）。
		// ⚠️ 画面内に飛んでいる自分の矢は**同時2本まで**（3本目は1本目が消えてから）。
		// DECISIONS 2026-08-30（5）決定2＝弓は piercing かつクールダウン無し∴連打の唯一の
		// 制約が矢の残数だった（U 嵐の鷲王の直線移動と重なって過剰ダメージが出た）。
		// ブーメラン（同時1本＝上の分岐）と同じ作法＝新しい絵/文なしで「画面に見えている」
		// こと自体が告知になる。矢は貫通のため必ず壁か画面外まで飛んで消える＝謎は詰まらない。
		if (fx.getProjectiles().filter(p => p.type === 'arrow' && p.owner === 'player').length >= 2) {
			// ⚠️ **上限に当たったときは黙って断る**（2026-09-21 ユーザー報告＝「矢が飛んでいる！」は
			//    要らない）。連打が普通の撃ち方＝3本目は戦闘中ずっと来る∴文を出すと帯が点きっぱなし
			//    になる。上の設計どおり告知は「矢が2本飛んでいる画面」そのもの＝爆弾（上限なし∴
			//    断り文も無い）と同じ静けさに揃える。
			return;
		}
		if (si.count <= 0) { fx.pulse('矢がない！'); return; }
		si.count--;
		// ⚠️ 撃ち切ってもスロットは消さない（2026-09-21 ユーザー報告の直し）。消すと
		//    `ownsItem(player,'bow')` が偽に戻り、矢束を踏んでも「弓矢が無いと持っていけない」
		//    と拒まれる＝二度と矢を補充できない詰みになる（items.js の 🔴 注記）。
		const [dy, dx] = DIR_DELTA[heroDir];
		const ndx = dx / MOVE_STEP;
		const ndy = dy / MOVE_STEP;
		resumeAudio(); playSound('slash');
		fx.addProjectile({
			owner: 'player', type: 'arrow',
			x: player.x + ndx * 0.5, y: player.y + ndy * 0.5,
			dx: ndx, dy: ndy,
			speed: hasCleared() ? 9.0 : 4.5,  // 二周目は2倍速
			atk: 5,  // 弓矢は固定ダメージ（剣ATK不使用）
			piercing: true, // 貫通フラグ（checkProjHitで利用）
		});
		fx.updateHud(); saveGame(); return;
	}
	fx.pulse(`${meta?.name ?? id} を使用！`);
}

// ── 初期化 ────────────────────────────────────────────────────
const titleOverlayEl  = document.getElementById('title-overlay');
const confirmOverlayEl = document.getElementById('confirm-overlay');
const btnContinueEl   = document.getElementById('btn-continue');
const btnNewgameEl    = document.getElementById('btn-newgame');
const btnConfirmYesEl = document.getElementById('btn-confirm-yes');
const btnConfirmNoEl  = document.getElementById('btn-confirm-no');

// 新規ゲーム開始（セーブデータを消して最初から）
// startPos（mapData.startPos）を優先して使用し、field ハードコードを排除
function startNewGame() {
	localStorage.removeItem(SAVE_KEY);
	// ※ CLEARED_KEY はここで削除しない：クリア済みフラグは二周目（姫状態）に引き継ぐ
	stageState = {};

	// startPos がある場合はそちらを使う
	const sp = mapData?.startPos;
	if (sp?.layer && sp?.stage) {
		currentLayer = sp.layer;
		stageKey     = sp.stage;
	} else {
		// fallback: 全レイヤーの最初のステージを使う
		currentLayer = Object.keys(mapData?.layers ?? {})[0] ?? 'field';
		stageKey     = Object.keys(mapData?.layers?.[currentLayer]?.stages ?? {})[0] ?? '0,0';
	}

	// PLAYER タイルまたは startPos の row/col から開始位置を決定
	let startRow = sp?.row ?? 1;
	let startCol = sp?.col ?? 1;
	const sd = getStageData(currentLayer, stageKey);
	if (sd && sp == null) {
		// startPos がない場合は PLAYER タイルを探す
		outer: for (let r = 0; r < sd.rows; r++) {
			for (let c = 0; c < sd.cols; c++) {
				if (sd.tiles[r][c] === TILE.PLAYER) { startRow = r; startCol = c; break outer; }
			}
		}
	}

	// player を初期状態にリセット
	player = {
		x: startCol, y: startRow,
		hp: 6, maxHp: 6, maxHearts: 3,
		heartPieces: 0,
		emblems: 0,
		scrolls: 0,
		fairies: 0,
		atk: 2, def: 0, keys: 0,
		weapon: null, shield: null, armor: null,
		subItems: {}, activeSubItem: null,
		rupees: 0, triforceCount: 0,
		maxArrows: 8, maxBombs: 8,
		hasWingRobe: false,
		flying: false,
		hasLadder: false,
		hasSwiftBoots: false,
		hasGoldGarb: false,
		defeatedBosses: new Set(),
		swordTier: -1,
		armorTier: -1,
		shieldTier: -1,
		boomerangTier: -1,
		gachaPulls: {},
		gachaPrizeTaken: {},
		litWarpStones: [],
		readNotices: [],
		storyFlags: [],
		approachedNpcs: [],
		playMs: 0,
		kills: 0,
		deaths: 0,
		mapMarks: [],
		selectedMarkId: null,
		pendingTriforce: null,
	};
	// キュー109：クリア後の周回（女王）は最後のクリアの強さ（剣・盾・鎧・ハートの器・紋章・巻物・金の装束）から始める。
	// 道具は引き継がない（game/carry-over.js の冒頭）。記録の無い古いクリアは素のまま。
	if (hasCleared()) applyCarry(player, readCarry(localStorage));
	// キュー116：会話の版・人の出現の `queen`（loadGame と同じ決め方）。立てるのは周回の始まりの場面の後＝
	// 場面の島に「女王の周回だけ出る石の剣士」（field 11,19）が先に立っていると、石になる前の剣士と重なる。
	player.queenRun = false;
	heroDir = 'down';
	resumeAudio();
	const begin = () => {
		player.queenRun = hasCleared();
		heroDir = 'down';
		enterStage(currentLayer, stageKey, player.y, player.x);
		startGameLoop();
		openIntroDialog();
	};
	// キュー116：女王の周回は、剣士が石になる場面から始まる（周回の理由＝女王が剣士の呪いを解く旅）。
	// 場面の間は enterStage がセーブを書かない（isBusy）＝途中で閉じてもセーブは残らない（続きからは無い）。
	if (hasCleared() && endingScene) {
		// 場面の enterStage が今の画面と勇者の位置を島へ動かす∴始まりの場所を覚えておいて戻す
		const start = { lk: currentLayer, sk: stageKey, x: player.x, y: player.y };
		endingScene.playCurse(() => {
			currentLayer = start.lk; stageKey = start.sk; player.x = start.x; player.y = start.y;
			begin();
		}, { gold: !!player.hasGoldGarb });
		return;
	}
	begin();
}

// キュー21 F2（2026-10-11 ユーザー案）：「はじめから」の直後、開始画面の人のうち
// `introLines` を持つ者（老賢者）が向こうから話しかけてくる。旧仕様は向いて攻撃キーで
// 話しかけないと目的（星の欠片8つ）が出ず、話し方の案内は話しかけた後の村人の台詞にしか無かった。
// 足す行（introLines）で話し方を教える＝この会話を読めば、次から自分で話しかけられる。
// 「続きから」では起こさない（ここは startNewGame からしか呼ばない）。
// 位置は座標で決め打ちせずデータから探す＝エディタで老賢者を動かしても追従する。
function openIntroDialog() {
	const sd = getStageData(currentLayer, stageKey);
	for (const [pk, entry] of Object.entries(sd?.npcData ?? {})) {
		if (!Array.isArray(entry?.introLines) || !entry.introLines.length) continue;
		const [r, c] = pk.split(',').map(Number);
		const tile = sd.tiles[r]?.[c];
		if (!tile || !NPC_SPRITE_MAP[tile]) continue;   // 人のいないセルの会話データは使わない
		fx.startDialog(r, c, tile, entry.introLines);
		return;
	}
}

// タイトルダイアログのボタンイベント
btnContinueEl.addEventListener('click', () => {
	titleOverlayEl.classList.add('hidden');
	enterStage(currentLayer, stageKey, player.y, player.x);
	resumeAudio();
	// キュー108：ザーネルを倒した後の場面の途中で閉じていた（「場面待ち」の印がある）→ 場面を最初から流す
	// （ループは場面が止めたまま・終わればスタッフロール＝startEnding がセーブを消す）。
	if (player.finalePending && endingScene) {
		endingScene.play(() => fx.startEnding());
		return;
	}
	startGameLoop();
});

btnNewgameEl.addEventListener('click', () => {
	titleOverlayEl.classList.add('hidden');
	// キュー117：セーブが無い（「続きから」を隠している）ときは消すものが無い＝確認せずに始める
	if (btnContinueEl.style.display === 'none') { startNewGame(); return; }
	// 確認ダイアログを表示
	confirmOverlayEl.classList.remove('hidden');
});

btnConfirmYesEl.addEventListener('click', () => {
	confirmOverlayEl.classList.add('hidden');
	startNewGame();
});

btnConfirmNoEl.addEventListener('click', () => {
	// タイトルに戻る
	confirmOverlayEl.classList.add('hidden');
	titleOverlayEl.classList.remove('hidden');
});

// ── キュー117：ログインしてセーブを預ける（タイトルのアカウント欄・退会・別の画面で開かれた）──
const titleAccountEl   = document.getElementById('title-account');
const accountDeleteEl  = document.getElementById('account-delete-overlay');
const takeoverEl       = document.getElementById('takeover-overlay');

function showAccountArea(user) {
	titleAccountEl?.classList.remove('hidden');
	document.getElementById('title-account-guest')?.classList.toggle('hidden', !!user);
	document.getElementById('title-account-user')?.classList.toggle('hidden', !user);
	const nameEl = document.getElementById('title-account-name');
	if (nameEl) nameEl.textContent = user ? (user.name || user.email) : '';
	// キュー118：ポーズにも同じ欄（遊んでいる途中の入口）
	document.getElementById('pause-account')?.classList.remove('hidden');
	document.getElementById('pause-account-guest')?.classList.toggle('hidden', !!user);
	document.getElementById('pause-account-user')?.classList.toggle('hidden', !user);
	const pauseNameEl = document.getElementById('pause-account-name');
	if (pauseNameEl) pauseNameEl.textContent = user ? (user.name || user.email) : '';
}

// 退会の確認をどこから開いたか（'title' | 'pause'）＝「戻る」で元の枠へ帰す
let accountDeleteFrom = 'title';
function openAccountDelete(from) {
	accountDeleteFrom = from;
	if (from === 'title') titleOverlayEl.classList.add('hidden');   // 枠を1つずつ出す（矢印で選ぶボタンが混ざらない）
	accountDeleteEl?.classList.remove('hidden');                     // ポーズの上には重ねて出す（z-index が上）
}
function closeAccountDelete() {
	accountDeleteEl?.classList.add('hidden');
	if (accountDeleteFrom === 'title') titleOverlayEl.classList.remove('hidden');
}

// 後から別の画面（別のブラウザ・別のタブ）が開かれた＝この画面はもう保存できない∴世界を止めて知らせる。
// 「こちらで続ける」＝読み直す＝起動の claim でこの画面が書ける画面に戻り、ログイン先の最新のセーブを読む。
function showTakeover() {
	stopGameLoop();
	_inputModule?.heldKeys?.clear();
	takeoverEl?.classList.remove('hidden');
}

document.getElementById('btn-takeover')?.addEventListener('click', () => location.reload());
document.getElementById('btn-login')?.addEventListener('click', () => {
	signInWithGoogle().catch((e) => { console.warn(e); fx.pulse?.('ログインを始められませんでした'); });
});
document.getElementById('btn-logout')?.addEventListener('click', () => { cloudSignOut(); });
document.getElementById('btn-account-delete')?.addEventListener('click', () => openAccountDelete('title'));
document.getElementById('btn-account-delete-no')?.addEventListener('click', closeAccountDelete);
document.getElementById('btn-account-delete-yes')?.addEventListener('click', () => {
	deleteCloudAccount().catch((e) => { console.warn(e); closeAccountDelete(); });
});
// キュー118：ポーズのアカウント欄。ログインとログアウトは、押した瞬間の状態を先にセーブする
// （ログイン＝戻ったらその手元をログイン先へ上げる＝ユーザーの問い「ログイン操作をするタイミングで保存状態を今の状態にする」）。
document.getElementById('pause-login')?.addEventListener('click', () => {
	saveGame();
	signInWithGoogle({ uploadLocal: true }).catch((e) => { console.warn(e); fx.pulse?.('ログインを始められませんでした'); });
});
document.getElementById('pause-logout')?.addEventListener('click', () => { saveGame(); cloudSignOut(); });
document.getElementById('pause-account-delete')?.addEventListener('click', () => openAccountDelete('pause'));

// ゲームオーバー「リトライ」ボタン
gameoverRetryEl?.addEventListener('click', () => { retryGame(); });
// エンディング「つづき…」ボタン（キュー116・2026-11-22 ユーザー提案）＝そのまま女王の周回を始める
// ＝剣士が石になる場面（ending-scene playCurse）から。旧＝ページを読み直してタイトルへ戻っていた。
// 女王の周回の終わり（boss.js が data-next='title' を付ける）＝再会で話が閉じる∴ページを読み直してタイトルへ。
endingRestartEl?.addEventListener('click', () => {
	if (endingRestartEl.dataset.next === 'title') { location.reload(); return; }
	document.getElementById('ending-overlay')?.classList.add('hidden');
	startNewGame();
});

async function init() {
	// URL パラメータ解析
	const params     = new URLSearchParams(location.search);
	// キュー119：プレビューは手元（localhost）だけ。本番で ?fromEditor=1 を付けても、ふつうのゲームとして始まる。
	const fromEditor = isEditorPreview();
	// 画面の座標（[field] 3,0）は作る人のための表示＝プレビューのときだけ見せる（2026-10-17 ユーザー指摘
	// 「プレビューのときだけ？ gameモードのときは表示されないっけ？」＝実はゲームモードでも出ていた）。
	// 文字は今までどおり更新する（テストが textContent を読む）＝見た目だけ隠す。
	if (!fromEditor) stageLabelEl.style.display = 'none';
	const paramLayer = params.get('layer');
	const paramStage = params.get('stage');
	const paramRow   = params.get('row');
	const paramCol   = params.get('col');

	if (fromEditor) {
		// エディタプレビューモード：実際のJSONを優先して読み込み（確実に最新データを使う）
		// localStorage は古い可能性があるためフォールバックのみ
		// ※ 以前あった ps_mapSrc（別 JSON を読ませるテスト用の口）は廃止した。
		//   ギミック検証ステージはライブマップの test_mechanics レイヤーに入っている
		//   （2026-07-25・エディタで開けないフィクスチャは作業しづらい）。
		try {
			await loadMapData(); // 実際のJSONファイルを読む
		} catch {
			// JSONファイルが読めない場合はlocalStorageにフォールバック
			const saved = localStorage.getItem('bladeOfLumiaMapData');
			if (saved) {
				try { mapData = JSON.parse(saved); } catch { /* 無視 */ }
			}
		}
		if (!mapData) {
			const saved = localStorage.getItem('bladeOfLumiaMapData');
			if (saved) try { mapData = JSON.parse(saved); } catch { /* 無視 */ }
		}
		// localStorage の控え（エディタが保存した古いマップ）を読んだ場合もここを通す
		if (mapData) liftGroundTiles(mapData);
		buildExitRegistry();

		// 開始位置をパラメータから取得
		const lk = paramLayer ?? 'field';
		const sk = paramStage ?? Object.keys(mapData.layers?.[lk]?.stages ?? {})[0] ?? '0,0';
		const pr = parseInt(paramRow ?? '1', 10);
		const pc = parseInt(paramCol ?? '1', 10);

		// ── プレビュー設定パラメータを適用 ──────────────────────
		const psAtk      = params.get('ps_atk');
		const psDef      = params.get('ps_def');
		const psRupees   = params.get('ps_rupees');
		const psTriforce = params.get('ps_triforce');
		const psHearts   = params.get('ps_hearts');   // 2026-08-24: ハートの器の数（耐久の実測用）
		const psWeapon   = params.get('ps_weapon');
		const psSword    = params.get('ps_sword');    // 2026-08-24: 剣ティア（0..3・ATK/ビーム/貫通の実測用）
		const psShield   = params.get('ps_shield');
		const psArmor    = params.get('ps_armor');
		const psBow      = params.get('ps_bow');
		const psBoomerang= params.get('ps_boomerang');
		const psSilverBoomerang = params.get('ps_silverboomerang');  // Phase 9-6: 銀ティア
		const psStarBoomerang   = params.get('ps_starboomerang');    // キュー20b ⑤-b: 星ティア（塔 2,5 の報酬）
		const psBomb     = params.get('ps_bomb');
		const psFlute    = params.get('ps_flute');
		const psCandle   = params.get('ps_candle');
		const psCleared  = params.get('ps_cleared');
		const psWingRobe = params.get('ps_wingrobe');
		const psLadder   = params.get('ps_ladder');
		const psSwiftBoots = params.get('ps_swiftboots');  // 実行キュー13: 疾風の靴
		const psGoldGarb = params.get('ps_goldgarb');  // 実行キュー76⑤: 金の装束
		const psEmblems  = params.get('ps_emblems');   // 実行キュー45: 光の紋章の個数（8＝剣にオーラ）
		const psScrolls  = params.get('ps_scrolls');   // 実行キュー100: 剣技の巻物の個数（4＝回転斬り・8＝2マス先まで）
		const psDefeated = params.get('ps_defeated');  // 実行キュー23: 撃破済みボス（タイル文字のカンマ区切り）
		const psMap      = params.get('ps_map');       // 2026-09-19: 地図の所持（目的地マークの見え方の確認用）
		const psCompass  = params.get('ps_compass');   // キュー114: コンパスの所持（ダンジョンのボス部屋の印の確認用）
		const psLit      = params.get('ps_lit');       // 2026-11-14: 灯っている転移の石碑（id の `;` 区切り）

		if (psAtk      !== null) player.atk    = parseInt(psAtk,  10) || 2;
		if (psDef      !== null) player.def    = parseInt(psDef,  10) || 0;
		if (psRupees   !== null) player.rupees = parseInt(psRupees, 10) || 0;
		if (psTriforce !== null) player.triforceCount = parseInt(psTriforce, 10) || 0;
		// ハートの器の数。**3つの値は HP_PER_HEART で結ばれている**（`maxHearts` は HUD が
		// 描くハートの数・`maxHp` が実際の耐久）∴片方だけ書くと HUD と実 HP がずれる
		// （gainHeartContainer と同じ3点セットを守る）。hp は満タンから始める。
		// ボスの強さを判定するときは「ハート3個で無理／10個なら勝てる」を分けて測れる必要がある。
		if (psHearts !== null) {
			const hearts = Math.max(1, parseInt(psHearts, 10) || 3);
			player.maxHearts = hearts;
			player.maxHp     = hearts * HP_PER_HEART;
			player.hp        = player.maxHp;
		}
		if (psWeapon   === '1') { player.weapon = 'sword'; if (!player._equip) player._equip = {}; player._equip.swordName = '剣'; }
		// 剣ティア（Phase 8-4・2026-08-24）＝`ps_shield`/`ps_armor` と同型に `equipSwordTier()` を通す。
		// **`ps_weapon` だけでは `swordTier` が -1 のまま**＝ためビーム（ティア1以上）も貫通（ティア2以上）も
		// 出ない∴「その地点の装備で戦う」検証には剣ティアが要る（ボスの強さの判定に効く）。
		// ⚠️ `equipSwordTier()` は atk を `BASE_ATK + ティアの atk` で**再計算する**∴上の `ps_atk` を上書きする。
		//    これは意図＝装備を指定したなら ATK は装備から導出されるのが正しい（ATK を直接いじりたい場合は
		//    `ps_sword` を渡さない＝エディタの「指定なし」）。
		if (psSword    !== null) fx.equipSwordTier(parseInt(psSword, 10));
		// 盾／防具ティア（Phase 7-2 → 2026-08-25 に曖昧さを解消）＝**値は常にティア番号**。
		// 負値（`-1`）または欠落＝装備なし。⚠️ 旧実装は `'1'` を「チェックボックス ON＝ティア0」と
		// 読んでいたため **(a) ティア1（鉄の盾 reflect 0.5 ／青銅の鎧 DEF 2）が指定できず**
		// （DT max の DEF 2 を `ps_def=2` で代用する羽目になった）**(b) `ps_armor=0`＝チェック OFF
		// でもティア0 を装備していた**＝「外す」が表現できなかった。進行地点プリセットはティア番号で
		// 埋める設計∴ここを直すまで DT max が再現できない。
		// ⚠️ `equipArmorTier()` は def を `BASE_DEF + ティアの def` で再計算する∴上の `ps_def` を
		//    上書きする（`ps_sword` が `ps_atk` を上書きするのと同じ＝装備を指定したなら数値は装備の帰結）。
		if (psShield   !== null) { const t = parseInt(psShield, 10); if (t >= 0) fx.equipShieldTier(t); }
		if (psArmor    !== null) { const t = parseInt(psArmor,  10); if (t >= 0) fx.equipArmorTier(t); }
		if (psWingRobe === '1') player.hasWingRobe = true;
		if (psLadder   === '1') player.hasLadder = true;
		if (psSwiftBoots === '1') player.hasSwiftBoots = true;
		if (psGoldGarb === '1') player.hasGoldGarb = true;
		if (psEmblems !== null) {
			const n = parseInt(psEmblems, 10);
			player.emblems = Number.isFinite(n) ? Math.min(EMBLEMS_FOR_AURA, Math.max(0, n)) : 0;
		}
		if (psScrolls !== null) {
			const n = parseInt(psScrolls, 10);
			player.scrolls = Number.isFinite(n) ? Math.min(SCROLLS_FOR_WIDE_SPIN, Math.max(0, n)) : 0;
		}
		// ⚠️ 本数は**上限（`maxArrows`/`maxBombs`）ちょうど＝満タン**で渡す。上限を超える
		//    本数を直接入れると「矢束を踏んだら減る」状態を作ってしまう（2026-09-21）。
		if (psBow      === '1') { player.subItems.bow       = { count: player.maxArrows ?? 8 };  if (!player.activeSubItem) player.activeSubItem = 'bow'; }
		// 2026-11-15：矢の本数（矢の壺の確かめ用＝ps_bow=1&ps_arrows=0 で「弓はあるが矢が0本」）
		const psArrows = params.get('ps_arrows');
		if (psArrows !== null && player.subItems.bow && /^\d+$/.test(psArrows)) player.subItems.bow.count = Math.min(Number(psArrows), player.maxArrows ?? 8);
		if (psBoomerang=== '1') fx.equipBoomerangTier(0);   // 木のブーメラン（所持＋ティア0）
		// Phase 9-6: 銀のブーメラン。ps_boomerang が無くても単独で所持状態になる。
		if (psSilverBoomerang === '1') fx.equipBoomerangTier(1);
		// キュー20b ⑤-b: 星のブーメラン（ティア2）。銀と同じく単独で所持状態になる
		// （`equipBoomerangTier` は下位を拒否するだけ＝銀と両方 1 でも星が残る）。
		if (psStarBoomerang === '1') fx.equipBoomerangTier(2);
		if (psBomb     === '1') { player.subItems.bomb      = { count: player.maxBombs ?? 8 };   if (!player.activeSubItem) player.activeSubItem = 'bomb'; }
		if (psFlute    === '1') { player.subItems.flute     = { count: Infinity };  if (!player.activeSubItem) player.activeSubItem = 'flute'; }
		if (psCandle   === '1') { player.subItems.candle    = { count: Infinity };  if (!player.activeSubItem) player.activeSubItem = 'candle'; }
		// 地図の所持（2026-09-19）＝**目的地マーク（キュー16）は地図を持つ層でしか見えない**
		// （`ui.js hasLayerMap()` が HUD の矢印・ポーズ画面の地図と一覧・「地図に「X」を記した！」の
		// 3箇所を塞ぐ）∴地図を拾う道を歩かないプレビューでは、会話に書いた印を確かめられなかった。
		// ⚠️ `dungeonItems` は**層ごと**（`{ [層キー]: { hasMap, hasCompass } }`）∴1層だけ立てると
		//    「field の印を見るには field に居なければならない」という別の壁が残る。プレビューは
		//    確認の道具＝マップに在る全層へ立てる（コンパスは別物∴触らない＝ボス部屋は伏せたまま）。
		if (psMap === '1') {
			player.dungeonItems ??= {};
			for (const layerKey of Object.keys(mapData?.layers ?? {})) {
				(player.dungeonItems[layerKey] ??= { hasMap: false, hasCompass: false }).hasMap = true;
			}
		}
		if (psCompass === '1') {
			player.dungeonItems ??= {};
			for (const layerKey of Object.keys(mapData?.layers ?? {})) {
				(player.dungeonItems[layerKey] ??= { hasMap: false, hasCompass: false }).hasCompass = true;
			}
		}
		// 撃破済みボス（実行キュー23）＝会話の「進行で切り替わる版」（`linesAfterBoss` /
		// `markAfterBoss`）と目的地の矢印がこれで切り替わる。エディタで版を書いたあと
		// **実ゲームでその版が出るところ**まで確認できるようにするための口
		// （それまでは `window.__game.addDefeatedBoss()` を手で叩く必要があった＝テスト専用の道）。
		// ⚠️ `defeatedBosses` は Set（保存時だけ配列に変換される）∴ここも Set で入れる。
		if (psDefeated !== null) {
			player.defeatedBosses = new Set(psDefeated.split(',').map((s) => s.trim()).filter(Boolean));
		}
		// 灯っている転移の石碑（2026-11-14）＝読まずに灯った状態から始める。踏破で碑文が変わる石碑は
		// 「灯っている＋ボスを倒した」で初めて変わった碑文が先に出る∴上の ps_defeated と組み合わせて使う。
		// id は `field:9,9:3,9` の形＝`,` と `:` を含む∴区切りは `;`。マップに無い id は落とす
		// （古い URL を開いても一覧に幽霊の行き先が出ない）。
		if (psLit !== null) {
			const known = new Set(listWarpStones(mapData).map((ws) => ws.id));
			player.litWarpStones = [...new Set(psLit.split(';').map((s) => s.trim()).filter((id) => known.has(id)))];
		}
		// 姫状態（クリア済みフラグ）の設定
		if (psCleared === '1') {
			localStorage.setItem(CLEARED_KEY, '1');
		} else {
			localStorage.removeItem(CLEARED_KEY);
		}
		player.queenRun = psCleared === '1';   // キュー116：プレビューでも女王の周回の会話を確かめられる

		console.log('[Game] player after ps apply:', JSON.stringify({
			atk: player.atk, def: player.def, rupees: player.rupees,
			hp: player.hp, maxHp: player.maxHp, maxHearts: player.maxHearts,
			weapon: player.weapon, shield: player.shield, armor: player.armor,
			subItems: player.subItems, activeSubItem: player.activeSubItem,
			triforceCount: player.triforceCount,
			defeatedBosses: [...(player.defeatedBosses ?? [])],
			// 地図は層ごと∴数だけ出す（全層ぶんの中身を並べると読めない）。
			layersWithMap: Object.keys(player.dungeonItems ?? {}).filter((k) => player.dungeonItems[k]?.hasMap).length,
		}));

		// デバッグモード ON（エディタプレビューは常に無敵）
		debugMode = true;
		enterStage(lk, sk, pr, pc);
		startGameLoop();
		// 実行キュー57：プレイメモ（N キー）＝プレビューだけで使う開発用の道具
		initPlaytestNotes({
			getLocation:   () => ({ layer: currentLayer, stage: stageKey, row: Math.round(player.y), col: Math.round(player.x) }),
			getIsPaused:   () => isPaused,
			setIsPaused:   (v) => { isPaused = v; },
			stopGameLoop,
			startGameLoop,
			clearHeldKeys: () => _inputModule?.heldKeys?.clear(),
			pulse:         (t, ms) => fx.pulse(t, ms),
		});
		return;
	}

	await loadMapData();
	// キュー117：ログイン中ならログイン先のセーブを手元に写してから読む（ログイン先を優先＝ユーザー決定）。
	// サイトの API に届かない（開発用の vite サーバ）ときは何もしない＝下は今までどおり。
	const cloud = await initCloudSave({ onTakenOver: showTakeover });
	const hasSave = loadGame();

	// サイトの上では、セーブが無くてもタイトルを出す＝ログインの入口（新しいブラウザで続きを引くため・ユーザー決定）。
	if (cloud.available) {
		showAccountArea(cloud.user);
		titleOverlayEl.classList.remove('hidden');
		btnContinueEl.style.display = hasSave && stageKey ? '' : 'none';
		return;
	}

	if (!hasSave || !stageKey) {
		// セーブデータなし → 即新規ゲーム開始
		startNewGame();
	} else {
		// セーブデータあり → タイトルダイアログを表示
		titleOverlayEl.classList.remove('hidden');
		// 「続きから」ボタンのみ有効にする（セーブあり前提）
		btnContinueEl.style.display = '';
	}
}

// ── Phase 0-2 Step 6: main.js へのエントリポイント切り出し用 export ────────────
// main.js が import して使う。game.js 自身は init() を自動実行しない。
export {
	init,
	updateBoardScale,
	step,
	useSubItem,
};
// factory が作った4つは `fx` の置き場にある（キュー85 #27）。旧 `export { movePlayer, … }` は `let` の生きた束縛だった
// ＝呼び出しの時点の関数を渡す薄い関数にする（main.js の呼び方は変えない）。
export function movePlayer(...a) { return fx.movePlayer(...a); }
export function swordAttack(...a) { return fx.swordAttack(...a); }
export function getProjectiles(...a) { return fx.getProjectiles(...a); }
export function startEnding(...a) { return fx.startEnding(...a); }
// テスト用：実時間ループ（setInterval(step,120)）の停止/再開を公開。
// window.__game.step(n) で手動 tick する検証は、実ループが裏で並走していると
// wall-clock 依存で余分な tick が入り込み結果が揺れる（flaky の原因）。
// 手動 step 前に stopGameLoop すれば実ループの割り込みを排除できる。
export function callStopGameLoop() { return stopGameLoop(); }
export function callStartGameLoop() { return startGameLoop(); }
// テスト用：飛行トグルを公開（main.js の __game から呼ぶ）
export function callToggleFlight() { return fx.toggleFlight(); }
// テスト用：チャージ攻撃（剣ビーム）を公開（Phase 3-1）
export function callStartCharge() { return fx.startCharge(); }
export function callReleaseCharge() { return fx.releaseCharge(); }
export { startAnimLoop, redrawAnimSprites } from '../shared/sprites.js';

// テスト用フック（main.js 側の window.__game から呼ばれる）
export function getGameState() {
	return {
		gameTime,
		currentLayer,
		stageKey,
		player: {
			x: player.x, y: player.y, hp: player.hp, maxHp: player.maxHp,
			maxHearts: player.maxHearts ?? 3,
			heartPieces: player.heartPieces ?? 0,
			emblems: player.emblems ?? 0,
			scrolls: player.scrolls ?? 0,
			fairies: player.fairies ?? 0,
			hasWingRobe: !!player.hasWingRobe, flying: !!player.flying,
			hasLadder: !!player.hasLadder,
			hasSwiftBoots: !!player.hasSwiftBoots, dashing: isDashing,
			hasGoldGarb: !!player.hasGoldGarb,
			defeatedBosses: [...(player.defeatedBosses ?? [])],
			// キュー103: 記した出来事・話しかけに来た人・その演出中か
			storyFlags: [...(player.storyFlags ?? [])],
			approachedNpcs: [...(player.approachedNpcs ?? [])],
			storyApproachBusy: !!storyApproach?.isBusy(),
			hasFlute: !!player.subItems?.flute,
			hasCandle: !!player.subItems?.candle,
			hasBoomerang: !!player.subItems?.boomerang,
			activeSubItem: player.activeSubItem,
			keys: player.keys ?? 0,
			rupees: player.rupees ?? 0,
			def: player.def ?? 0,
			swordTier: player.swordTier ?? -1,
			armorTier: player.armorTier ?? -1,
			shieldTier: player.shieldTier ?? -1,
			// Phase 9-6: ブーメランティア（-1=未所持, 0=木, 1=銀）
			boomerangTier: player.boomerangTier ?? -1,
			// Phase 9-5a: 弾数上限（容量拡充確認用）
			maxArrows: player.maxArrows ?? 8,
			maxBombs: player.maxBombs ?? 8,
			// Phase 5.5k k-7: 一時デバフ窓（論理時刻。null＝掛かっていない）。
			// 窓そのものを出す＝テストが「いつ切れるか」を境界 tick で測れる。
			sealUntil:   player._sealUntil ?? null,
			swordSealed: fx.isSwordSealed(),
			poisonUntil: player._poisonUntil ?? null,
			poisonNextAt: player._poisonNextAt ?? null,
			poisonDmg:   player._poisonDmg ?? null,
			poisoned:    fx.isPoisoned(),
			// Phase 8-4 (4) 0d-3（4体目 J）: 被弾直後の無敵窓（論理時刻。0＝掛かっていない）。
			// これが無いと「攻撃が当たったのに HP が減らない」を測るテストが
			// **無敵で吸われた**のか**当たり判定が壊れた**のか区別できない
			// （締め上げは噛みつきと同じ間合いで起きる＝直前の噛みつきの無敵窓と重なりうる）。
			invincibleUntil,
		},
		heroDir,
		enemyCount: enemies.length,
		isPaused, isDialog, isGameover, isTransitioning,
		// キュー84: X 長押しの道具の早替えの枠（開いているか・選んでいる道具）
		quickSwapOpen: !!quickSwap?.isOpen(),
		quickSwapSelected: quickSwap?.selected() ?? null,
		// Phase 9-6: ボス部屋ロック（true の間は全方向の退出を禁止＝checkStageTransition）
		bossRoomLocked,
		// Phase 9-6: ボス終幕の演出中（onBossDefeated / onBossYielded が走っている間）。
		// 終幕は async でメッセージを順に見せる＝「演出が終わったか」をテストが待てるように出す。
		bossDefeating: _bossDefeating,
		// 剣ビームの溜め中か（charge.js isCharging）。溜めの光（.charge-aura）は描き直しで DOM が消えることが
		// あり当てにならない∴状態はこちらで見る（2026-10-17 撃破後に動けないバグの番人用）。
		charging: fx.getIsCharging(),
	};
}

export function getInputModule() {
	return _inputModule;
}

// テスト用：現在ステージのスイッチ/ゲート/かがり火の状態スナップショット（Phase 4-5）
export function getStageStateSnapshot() {
	const ss = getSS(currentLayer, stageKey);
	return {
		switchStates:  { ...ss.switchStates },
		openGates:     [...ss.openGates],
		openedDoors:   [...(ss.openedDoors ?? [])],
		switchToggles: [...(ss.switchToggles ?? [])],
		litTorches:    [...(ss.litTorches ?? [])],
		conditionsMet: [...ss.conditionsMet],
		openedChests:  [...(ss.openedChests ?? [])],   // Phase 9-6: 封印付き宝箱の開封確認用
		activeColor:   ss.activeColor ?? null,
		brokenWalls:   [...(ss.brokenWalls ?? [])],
		stonePositions: { ...(ss.stonePositions ?? {}) },  // Phase 5-3: 敵が押した石の確認用
		stonesLocked:  !!ss.stonesLocked,  // Phase 4.56
		fallenTrees:   { ...(ss.fallenTrees ?? {}) },  // キュー95（D6 `2,0`）: 爆風で倒れた枯れ木
		flutePlayed:   !!ss.flutePlayed,   // Phase 5.5h: killAllAndFlute の検証用
		// 実行キュー19: 拾った床アイテムのセル＝「踏んだのに拾えなかった矢束が残るか」の
		// 観測用。⚠️ このスナップショットはホワイトリスト∴ここに足さない欄はテストから
		// 常に undefined／空になる（[[blade-snapshot-api-names]]）。
		pickedKeys:    [...(ss.pickedKeys ?? [])],
		// キュー21 F7: ボス扉（':'）の開閉＝'boss_closed'／'open'。撃破後に閉じ込められないかの観測用。
		doorwayStates: { ...(ss.doorwayStates ?? {}) },
		// キュー88: 茂み・怨念のもやが消えたセル（剣／ロウソク）と、ロウソクの合図。
		cutBushes:     [...(ss.cutBushes ?? [])],
		bushBurned:    !!ss.bushBurned,
		// キュー94: 潮の満ち引き（tideCycle の部屋だけ・他は null）
		tide:          fx.getTideState(),
	};
}

// Phase 8-4 (4) 0d-3（9体目 { 海の主）: その敵が今「陸に乗っている」セル数。
// ⚠️ 占有範囲の出し方は passable.js `isPassableForEnemy`／enemy-ai.js `surgeLandCount` と
//    **同じ式**にする（半セル位置の 2×2 は 3 タイルに跨る）＝ここだけ違う丸めを使うと
//    「機構は水から出ていないのにテストだけ陸と読む」種類のずれが生える。
function enemyLandCells(e) {
	const ew = e.w ?? 1, eh = e.h ?? 1;
	const c0 = Math.floor(e.x), c1 = Math.floor(e.x + ew - 1 + 0.999);
	const r0 = Math.floor(e.y), r1 = Math.floor(e.y + eh - 1 + 0.999);
	let land = 0;
	for (let r = r0; r <= r1; r++) {
		for (let c = c0; c <= c1; c++) if (!isWaterAt(r, c)) land++;
	}
	return land;
}

// 敵のスナップショットを返す（テスト用：hp などの状態確認）。写し方の約束は enemy-snapshot.js の冒頭
// （キュー85 #11＝旧 390 行のホワイトリストを「実体の全欄を写す」に置き換えた）。
export function getEnemiesSnapshot() {
	return enemies.map(e => snapshotEnemy(e, { landCells: enemyLandCells(e) }));
}

// テスト用：任意の座標に擬似敵を注入する
// ゲーム中の敵データに直接追加するため、DOM 要素は作らない（hp 減少だけ確認）
// speed（Phase 8-4 (4) 0d-2.6）＝既定 0（＝歩かない＝距離が動かない状態で拍だけ測れる）。
// ⚠️ resolveEnemySpeed は `e.speed ?? meta.speed` を読む∴**meta を patch しても歩かない**。
//    「硬直中は動かない／明けたら動く」のように歩く駆動が必要な本はここで速度を渡す。
export function injectTestEnemy(x, y, hp = 5, w = 1, h = 1, type = 'E', speed = 0) {
	const id = `test-${Date.now()}-${Math.random().toString(36).slice(2)}`;
	enemies.push({
		id, type, // 既定 'E'（ENEMY_META にないため isBoss=false）。弱点テストは実タイプを渡す
		x, y,
		hp, maxHp: hp,
		atk: 0, def: 0,
		speed,
		w, h,            // Phase 3-2: 占有セル数（大型敵テスト用）
		sprite: 'slime', pal: 'slime',
		accum: 0, dir: 'down', el: null,
	});
	return id;
}

// テスト用：指定 id の敵に直接ダメージを与える（弱点属性 Phase 3-3 の検証用）。
// atkType を渡すと弱点判定（倍率）が効く。
// srcX/srcY（Phase 5.5k k-4）＝攻撃の発生源座標。省略すると「無方向の攻撃」扱い＝
// 向き依存のブロック（ガード・盾騎士）を素通りする∴**方向を測るテストでは必ず渡す**。
export function dealDamageToEnemyById(id, dmg, atkType, srcX, srcY) {
	const e = enemies.find(x => x.id === id);
	if (e) fx.dealDamageToEnemy(e, dmg, atkType, srcX, srcY);
}

// テスト用：敵の投擲物を注入する（盾跳ね返し Phase 7-2 の検証用）。
// dx/dy は飛んでくる方向（プレイヤーへ向かう向き）。
export function injectEnemyProjectileForTest(x, y, dx, dy, atk = 4, speed = 2) {
	return fx.addProjectile({ owner: 'enemy', type: 'arrow', x, y, dx, dy, atk, speed });
}

// テスト用：指定 id の敵をスタンさせる（ブーメランスタン Phase 3-4 の検証用）。
export function stunEnemyById(id, durationMs) {
	const e = enemies.find(x => x.id === id);
	if (e) e.stunUntil = gameTime + durationMs;
}

// テスト用：指定 id の敵の実体フィールドを直接書き換える（0d-3・11体目 X）。
// ⚠️ `setEnemyMetaForTest` は `ENEMY_META[type]` を書き換えるだけ＝`speed` のように
//    スポーン時に entity へ写された値（`resolveEnemySpeed` の `e.speed ?? meta.speed`）は
//    META を後から patch しても効かない（entity はもう出来ている）。この口は entity 自身を
//    直接書く＝`speed:0` で移動だけを止めて機構の時計（詔の器など）は動かし続けたいとき用。
export function setEnemyFieldForTest(id, patch) {
	const e = enemies.find(x => x.id === id);
	if (e) Object.assign(e, patch);
}

// Phase 6-1b: テスト用 — 撃破ボスフラグを直接追加する
export function addDefeatedBossForTest(bossType) {
	if (!player.defeatedBosses) player.defeatedBosses = new Set();
	player.defeatedBosses.add(bossType);
}

// テスト用：player オブジェクトへの参照を返す（Phase 7-1 剣ティアテスト用）
export function getPlayerForTest() { return player; }
export function getPlayStatsForTest() { return getPlayStats(); }

// テスト用：exitRegistry への参照を返す（実行キュー 0w＝shared/exits.js との等価性を測る）
export function getExitRegistryForTest() { return exitRegistry; }

// テスト用: heroDir を直接向ける。movePlayer は先頭で必ず heroDir を更新するが、
// 「壁で弾かれる向き」が無い画面（例: かがり火列が通り抜けられる D5）では
// 半歩踏んで半歩戻す方式が rewind で heroDir を反転させてしまう。位置を変えず
// 向きだけ確定させたい検証（道具の発射方向）でこれを使う。
export function callSetHeroDir(dir) { heroDir = dir; }

// テスト用：equipSwordTier をゲームモジュール外から呼べるよう再公開する（Phase 7-1）
export function callEquipSwordTier(tierIndex) { return fx.equipSwordTier(tierIndex); }

// テスト用：防具/盾ティア装備を外部から呼べるよう再公開する（Phase 7-2）
export function callEquipArmorTier(tierIndex)  { return fx.equipArmorTier(tierIndex); }
export function callEquipShieldTier(tierIndex) { return fx.equipShieldTier(tierIndex); }

// テスト用：ブーメランティア装備を外部から呼べるよう再公開する（Phase 9-6）
export function callEquipBoomerangTier(tierIndex) { return fx.equipBoomerangTier(tierIndex); }

// テスト用：updateHud を外部から呼べるよう再公開する（Phase 7-1）
export function callUpdateHud() { return fx.updateHud(); }

// テスト用：gainHeartContainer を外部から呼べるよう再公開する（Phase 7-3）
export function callGainHeartContainer() { return fx.gainHeartContainer(); }

// Phase 7-4: grantReward テスト用（player への付与を確認するため）
export function callGrantReward(content) { return fx.grantReward(content); }

// Phase 9-5a: giveSubItem テスト用（容量拡充アイテムの passive 分岐を確認するため）
export function callGiveSubItem(id) { return fx.giveSubItem(id); }
// キュー109：周回の守り（上乗せなし）を確かめる口＝プレイヤーが HP を失う唯一の入口をそのまま呼ぶ
export function callTakeDamage(amount) { return fx.takeDamage(amount); }

// 2026-08-31: 置いた炎の一覧（テスト用）。上限・寿命・「1つの炎は1体に1回」を
// 外から観測できる唯一の窓（`burnedCount` がその炎が焼いた敵の数）。
export function getPlacedFlamesSnapshot() { return fx.getPlacedFlames(); }
// キュー93: 燃え広がりの予定の残り（テスト用）。空になった時点で燃え尽きている。
export function getFireSpreadSnapshot() { return fx.getFireSpread(); }

// 2026-09-04（12体目 Z）: 幻影の一覧（テスト用）。像は敵ではない（`getEnemies()` に居ない）
// ∴敵のスナップショットからは数えられない＝**この配列が像の数の唯一の真実**（絵・収束の
// 打点・テストが同じ数を読む＝§7-7）。`id` は剣の一撃（`destroyMirage`）の宛先でもある。
export function getMiragesSnapshot() {
	return fx.getMirages().map((m) => ({
		id: m.id, ownerId: m.ownerId, type: m.type,
		x: m.x, y: m.y, dir: m.dir, sprite: m.sprite, pal: m.pal, flipX: !!m.flipX,
		speed: m.speed ?? null,
	}));
}

// キュー76③-3（Ω）: 金の棘の一覧（テスト用）。棘は敵ではない∴この配列が唯一の真実
// （絵・通行・剣・テストが同じ配列を読む）。`id` は剣の一撃（`destroyThorn`）の宛先。
export function getThornsSnapshot() {
	return fx.getThorns().map((t) => ({
		id: t.id, ownerId: t.ownerId, r: t.r, c: t.c, phase: t.phase, at: t.at, until: t.until,
	}));
}

// Phase 9-5c: フロアドロップ一覧（テスト用）
export function getFloorDropsSnapshot() {
	return activeFloorDrops.map(d => ({ r: d.r, c: d.c, type: d.type }));
}
// テスト用：落とし物の絵が盤面に付いているか・置かれた位置（renderChars の作り直しで消えない＝キュー82⑦）
export function getFloorDropViewsSnapshot() {
	return activeFloorDrops.map(d => ({ r: d.r, c: d.c, shown: !!d.el?.isConnected, left: parseFloat(d.el?.style.left ?? 'NaN') }));
}

// テスト用：キャラ層を描き直す（スイッチ・宝箱などの描き直しと同じ入口）
export function callRenderChars() { fx.renderChars(); }

// Phase 9-5c: プレイヤーをフロアドロップ座標に移動させて拾わせる（テスト用）
export function callPickupFloorDropAt(r, c) { return pickupFloorDropAt(r, c); }

// Phase 4-6: 指定座標に敵ドロップを撒く（ブーメラン運搬テスト用）
export function callSpawnFloorDrop(r, c, type) { return spawnFloorDrop(r, c, type); }

// Phase 9-5b: リスポーンテスト用 — 現在の stageMoves を返す
export function getStageMoves() { return player.stageMoves ?? 0; }

// Phase 9-5b: リスポーンテスト用 — 指定ステージへ強制遷移する
export function callEnterStage(lk, sk, r, c) { return enterStage(lk, sk, r, c); }

// Phase 9-5b: リスポーンテスト用 — 指定ステージの defeatedEnemies スナップショット
export function getDefeatedEnemiesSnapshot(lk, sk) {
	return [...getSS(lk, sk).defeatedEnemies];
}
