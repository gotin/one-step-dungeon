// ── 作る人の道具は手元（localhost）からだけ（実行キュー119）──────────────────────
// vite の開発サーバを `--host` で LAN に出したとき、localhost 以外から来たリクエストには
// エディタ・参考画像・プレイメモの受け口を 404 で返す（ユーザー決定 2027-01-01「その場合は404 not found でいい」）。
// 本番（www.smallisle.works）はそもそも editor/・refs/ を配らない（site/scripts/copy-games.mjs）。
// ゲーム側の `?fromEditor=1` と G キーは game/dev-tools.js が同じ基準（ホスト名）で閉じる。

const LOCAL_HOSTS = new Set(['localhost', '127.0.0.1', '[::1]']);

// `/<ゲーム>/editor/…`・`/<ゲーム>/refs/…`・プレイメモの受け口。
const LOCAL_ONLY_PATH = /^\/[^/]+\/(editor|refs)(\/|$)|^\/__playtest-notes(\/|\?|$)/;

/** Host ヘッダ（`192.168.10.2:18080`・`[::1]:18080` など）からホスト名を取り出す。 */
export function hostnameOf(hostHeader = '') {
	if (hostHeader.startsWith('[')) return hostHeader.slice(0, hostHeader.indexOf(']') + 1);
	return hostHeader.split(':')[0];
}

export function isLocalOnlyPath(url = '') {
	let path = url;
	try { path = decodeURIComponent(url); } catch { /* そのまま */ }
	return LOCAL_ONLY_PATH.test(path);
}

export function localOnlyPlugin() {
	return {
		name: 'blade-of-lumia-local-only',
		configureServer(server) {
			server.middlewares.use((req, res, next) => {
				if (LOCAL_HOSTS.has(hostnameOf(req.headers.host)) || !isLocalOnlyPath(req.url)) return next();
				res.statusCode = 404;
				res.setHeader('Content-Type', 'text/plain; charset=utf-8');
				res.end('404 Not Found');
			});
		},
	};
}
