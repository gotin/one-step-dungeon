// ── Blade of Lumia – 作る人の道具を手元だけに閉じる ── 実行キュー119 ──────────────
//
// ユーザー決定（2027-01-01）：エディタの機能は手元（ローカル）でしか動かないようにする。
// 本番（www.smallisle.works）では、次の3つを効かなくする（手元では今までどおり）：
//   - `?fromEditor=1` のプレビュー（好きな画面・`ps_` の装備で無敵のまま始まる）
//     ＝本番で開くと、画面を替えるたびに本物のセーブを上書きしていた。
//   - G キーのデバッグ（無敵・すり抜け）＝ふつうのプレイでも切り替わっていた。
//   - プレビューに付いてくる物（プレイメモの N キー・画面の座標の表示・クリアタイムを書かない扱い）。
// エディタ本体と参考画像（editor/・refs/）は、本番に配らない（site/scripts/copy-games.mjs）。
//
// 「手元」＝ページのホスト名が localhost・127.0.0.1・[::1] のとき。
// Vite の開発サーバ（18080）・サイトの開発サーバ（3000）・Playwright はどれもこれで開く。
// Vercel のプレビュー（*.vercel.app）は本番と同じ扱い＝閉じる。

const LOCAL_HOSTS = new Set(['localhost', '127.0.0.1', '[::1]']);

export function isLocalDev(loc = globalThis.location) {
	return LOCAL_HOSTS.has(loc?.hostname ?? '');
}

// `?fromEditor=1` のプレビューとして開いたか（手元のときだけ true）。
export function isEditorPreview(loc = globalThis.location) {
	return isLocalDev(loc) && new URLSearchParams(loc?.search ?? '').get('fromEditor') === '1';
}
