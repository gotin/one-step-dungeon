// tests/dev-tools-local-only.spec.js — 実行キュー119：作る人の道具は手元（localhost）だけ。
//
// 本番（www.smallisle.works）では、`?fromEditor=1` のプレビューと G キーのデバッグ（無敵・すり抜け）を効かなくする。
// 本番のホスト名を再現するため、架空のホスト www.smallisle.test へのリクエストを page.route で
// 手元の vite サーバ（baseURL）へ中継する＝ページから見た location.hostname だけが本番と同じ「手元でない名前」になる。
// 対照として、同じ手順を localhost でも回す（手元では今までどおり効く＝歯の確認の相方）。
import { test, expect } from '@playwright/test';
import { waitForBoard, dismissIntroDialog } from './helpers.js';

const GAME = '/blade-of-lumia/game/';
const PROD_ORIGIN = 'http://www.smallisle.test';
const PREVIEW_QS = '?fromEditor=1&layer=field&stage=10,13&row=2&col=4';

async function proxyProdHost(page, baseURL) {
	await page.route(`${PROD_ORIGIN}/**`, async (route) => {
		const url = route.request().url().replace(PROD_ORIGIN, baseURL);
		const response = await route.fetch({ url });
		await route.fulfill({ response });
	});
}

const stageLabel = (page) => page.locator('#hud-stage-label');

test.describe('キュー119 – プレビューとデバッグは手元だけ', () => {
	test('本番のホストでは ?fromEditor=1 を付けても、ふつうのゲームとして始まる', async ({ page, baseURL }) => {
		const errors = [];
		page.on('pageerror', (e) => errors.push(e.message));
		await proxyProdHost(page, baseURL);
		await page.goto(`${PROD_ORIGIN}${GAME}${PREVIEW_QS}`);
		await waitForBoard(page);

		// セーブが無い＝新しいゲームの開始画面（field 7,14）。プレビューの 10,13 ではない。
		await expect(stageLabel(page)).toHaveText('[field] 7,14');
		await expect(stageLabel(page), '画面の座標はプレビューだけに出す').toBeHidden();
		expect(errors).toEqual([]);
	});

	test('対照：localhost では ?fromEditor=1 のプレビューが今までどおり始まる', async ({ page }) => {
		await page.goto(`${GAME}${PREVIEW_QS}`);
		await waitForBoard(page);
		await expect(stageLabel(page)).toHaveText(/^\[field\] 10,13/);
		await expect(stageLabel(page)).toBeVisible();
	});

	test('本番のホストでは G を押してもデバッグにならない', async ({ page, baseURL }) => {
		await proxyProdHost(page, baseURL);
		await page.goto(`${PROD_ORIGIN}${GAME}`);
		await waitForBoard(page);
		await expect(stageLabel(page)).toHaveText('[field] 7,14');
		// 新しいゲームは老賢者の会話から始まる＝会話の間はキーが会話に取られる∴先に閉じる。
		await dismissIntroDialog(page);

		await page.keyboard.press('g');
		await page.waitForTimeout(200);
		await expect(stageLabel(page)).not.toContainText('[DBG]');
	});

	test('対照：localhost のふつうのプレイでは G でデバッグに切り替わる', async ({ page }) => {
		await page.goto(GAME);
		await waitForBoard(page);
		await expect(stageLabel(page)).toHaveText('[field] 7,14');
		// 新しいゲームは老賢者の会話から始まる＝会話の間はキーが会話に取られる∴先に閉じる。
		await dismissIntroDialog(page);

		await page.keyboard.press('g');
		await expect(stageLabel(page)).toContainText('[DBG]');
	});

	// 開発サーバを `--host` で LAN に出したとき（ユーザー決定 2027-01-01「その場合は404 not found でいい」）。
	// Host ヘッダを LAN の IP（文書用の 192.0.2.1）にして、vite.config.mjs の localOnlyPlugin を通す。
	// IP は vite の allowedHosts の検査を通る（名前だと 403 で先に止まり、404 の確かめにならない）。
	const LOCAL_ONLY = ['/blade-of-lumia/editor/', '/blade-of-lumia/editor/editor.js', '/blade-of-lumia/refs/石碑.png', '/dungeon-world/editor/', '/__playtest-notes'];
	const ALWAYS = ['/blade-of-lumia/game/', '/blade-of-lumia/work/blade-of-lumia.json'];
	test('開発サーバ：localhost 以外から来たら、エディタ・refs・プレイメモの受け口は 404', async ({ request, baseURL }) => {
		const port = new URL(baseURL).port;
		for (const path of LOCAL_ONLY) {
			const lan = await request.get(encodeURI(path), { headers: { host: `192.0.2.1:${port}` } });
			expect(lan.status(), `LAN から ${path}`).toBe(404);
			const local = await request.get(encodeURI(path));
			expect(local.status(), `localhost から ${path}`).toBe(200);
		}
		for (const path of ALWAYS) {
			const lan = await request.get(path, { headers: { host: `192.0.2.1:${port}` } });
			expect(lan.status(), `LAN から ${path}（ゲームは配る）`).toBe(200);
		}
	});
});
