/**
 * dependabot 自動マージ caller の監査(#107)。副作用なしの純関数のみ置く。
 *  - triage(dependabot-auto-merge.yml)と promoter(dependabot-auto-merge-minor.yml)の両方を持つか
 *  - 判定集約を含む版(#108 のマージコミット以降)を指しているか
 * 404 の ref(@v1・短縮 SHA・削除済みタグ)は audit-sha-reach.mjs が拾わない(40 桁 SHA だけが対象)ため、
 * ここで unreachable として報告する(#236)。
 */
export const BASE_COMMIT = "2ca417cdbd9c5cea1919b894efff4b6cb5198d74"; // qa-workflows#108

export const CALLER_FILE_RE = /^dependabot-auto-merge.*\.yml$/;

const USES_RE =
  /^\s*(?:-\s*)?uses:\s*flipslidersand-labs\/qa-workflows\/\.github\/workflows\/(dependabot-auto-merge(?:-minor)?)\.yml@([^\s#]+)/;

/** workflow 本文から triage/promoter の uses を抽出(コメント行は除外)。 */
export function extractDependabotUses(content) {
  const out = [];
  for (const line of String(content ?? "").split("\n")) {
    const m = USES_RE.exec(line);
    if (m) out.push({ role: m[1] === "dependabot-auto-merge" ? "triage" : "promoter", ref: m[2] });
  }
  return out;
}

/**
 * 1リポの判定。uses: extractDependabotUses の結果(dependabot-auto-merge*.yml 全体分)、
 * qa-workflows の reusable を1つも使わないリポ(独自実装のもの等)は対象外。
 * fetchBaseStatus(ref) -> BASE_COMMIT...ref の compare status | null(404) | throw。
 * 戻り値: { applicable, missing: ['triage'|'promoter'], stale: [{role,ref,status}],
 *          unknown: [{role,ref}], unreachable: [{role,ref}](404・40 桁 SHA 以外),
 *          skippedSha: 404 の 40 桁 SHA の件数(audit-sha-reach が報告するので一覧から除外), ok }
 */
export function judgeDependabotCaller({ uses }, fetchBaseStatus) {
  const res = { applicable: false, missing: [], stale: [], unknown: [], unreachable: [], skippedSha: 0, ok: true };
  if (uses.length === 0) return res; // qa-workflows の caller でない(未使用/独自実装)
  res.applicable = true;
  for (const role of ["triage", "promoter"]) {
    if (!uses.some((u) => u.role === role)) res.missing.push(role);
  }
  for (const { role, ref } of uses) {
    if (ref === "main") continue; // 常に最新
    let status;
    try {
      status = fetchBaseStatus(ref);
    } catch {
      res.unknown.push({ role, ref });
      continue;
    }
    if (status === null || status === undefined) {
      // 40 桁 SHA の 404 は audit-sha-reach が報告するので二重に出さない(#244)。件数だけ残す。
      if (/^[0-9a-f]{40}$/i.test(ref)) res.skippedSha++;
      else res.unreachable.push({ role, ref }); // 404
      continue;
    }
    if (status === "ahead" || status === "identical") continue;
    else res.stale.push({ role, ref, status }); // behind / diverged
  }
  res.ok = !res.missing.length && !res.stale.length && !res.unknown.length && !res.unreachable.length;
  return res;
}

const SELF_AUTO_RE = [
  { kind: "enablePullRequestAutoMerge", re: /\benablePullRequestAutoMerge\b/ },
  { kind: "gh-pr-merge-auto", re: /\bgh\s+pr\s+merge\b[^\n]*--auto\b/ },
];

/**
 * reusable を使わず自前の github-script / gh で auto-merge を有効化するコピーの検出(#107 追記)。
 * レポート専用の純関数。workflow 本文を受け、コメント行(YAML `#`・JS `//`)を除いた
 * ヒットを { line, kind } で返す。qa-workflows の reusable を uses する行自体は対象にならない。
 */
export function detectSelfAutoMerge(content) {
  const out = [];
  const lines = String(content ?? "").split("\n");
  for (let i = 0; i < lines.length; i++) {
    let text = lines[i];
    if (/^\s*(#|\/\/)/.test(text)) continue;
    // 行末 `\` で続く行は 1 論理行に連結して判定する(報告する行番号は先頭行)
    const start = i;
    while (/\\\s*$/.test(lines[i]) && i + 1 < lines.length) {
      i++;
      text = `${text.replace(/\\\s*$/, " ")}${lines[i]}`;
    }
    for (const { kind, re } of SELF_AUTO_RE) {
      if (re.test(text)) out.push({ line: start + 1, kind });
    }
  }
  return out;
}
