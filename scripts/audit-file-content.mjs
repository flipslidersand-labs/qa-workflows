// リポのファイル内容を gh api で取得する。デコードは Node 側で行い、
// パイプ(`| base64 -d`)を使わないので gh の失敗がそのまま例外になる。
// 404 は「ファイル無し」として空文字、それ以外の失敗は throw する。
export function getFileContent(repo, branch, path, gh) {
  try {
    const b64 = gh([
      "api",
      `repos/${repo}/contents/${path}?ref=${branch}`,
      "--jq",
      ".content",
    ]);
    return Buffer.from(b64, "base64").toString("utf8");
  } catch (e) {
    if (/404|Not Found/i.test(String(e.stderr ?? e.message))) return "";
    throw e;
  }
}
