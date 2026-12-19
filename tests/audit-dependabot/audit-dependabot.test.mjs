// 実行: node --test tests/audit-dependabot/audit-dependabot.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  extractDependabotUses,
  judgeDependabotCaller,
  detectSelfAutoMerge,
} from "../../scripts/audit-dependabot.mjs";

import { spawnSync } from "node:child_process";
import { chmodSync, mkdtempSync, readFileSync, writeFileSync, existsSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const AUDIT = fileURLToPath(new URL("../../scripts/qa-workflows-audit.mjs", import.meta.url));

// 偽 gh を PATH 先頭に置いて qa-workflows-audit.mjs を --apply で実行する。
// issueListOut が null なら `issue list` を API 失敗(非 0 終了)にする。
function runAudit({ issueListOut }) {
  const dir = mkdtempSync(join(tmpdir(), "audit-fake-gh-"));
  const log = join(dir, "calls.log");
  const gh = join(dir, "gh");
  const issueList =
    issueListOut === null
      ? 'echo "API rate limit exceeded" >&2; exit 1'
      : `echo '${JSON.stringify(issueListOut)}'`;
  writeFileSync(
    gh,
    [
      "#!/bin/bash",
      `echo "$*" >> "${log}"`,
      'case "$*" in',
      '  "repo view"*) echo main ;;',
      '  *"contents/.github/workflows/ci.yml"*) printf "name: ci" | base64 ;;',
      '  *"contents/.github/workflows"*) echo \'["ci.yml"]\' ;;',
      '  *"contents?ref"*) echo \'["go.mod"]\' ;;',
      `  "issue list"*) ${issueList} ;;`,
      '  "issue create"*) echo https://example.invalid/new ;;',
      '  *) echo "[]" ;;',
      "esac",
    ].join("\n"),
  );
  chmodSync(gh, 0o755);
  const r = spawnSync(process.execPath, [AUDIT, "--apply", "--repo=o/r"], {
    encoding: "utf8",
    env: { ...process.env, PATH: `${dir}:${process.env.PATH}` },
  });
  const calls = existsSync(log) ? readFileSync(log, "utf8") : "";
  return { status: r.status, calls, out: r.stdout + r.stderr };
}

test("audit --apply: API 失敗(issue list)では何も作らず非 0 で終わる", () => {
  const r = runAudit({ issueListOut: null });
  assert.notEqual(r.status, 0);
  assert.doesNotMatch(r.calls, /issue create/);
});

test("audit --apply: 題が完全一致しない先頭の検索結果は追跡 Issue とみなさず作成する", () => {
  const r = runAudit({ issueListOut: [{ number: 5, title: "qa-workflows reusable workflow の議論" }] });
  assert.equal(r.status, 0);
  assert.match(r.calls, /issue create/);
});

test("audit --apply: 題が完全一致する Issue があれば作成しない", () => {
  const r = runAudit({ issueListOut: [{ number: 7, title: "qa-workflows reusable workflow (Go) 導入" }] });
  assert.equal(r.status, 0);
  assert.doesNotMatch(r.calls, /issue create/);
});

const OLD = "5f38244" + "0".repeat(33);
const NEW = "2ca417cd" + "0".repeat(32);
const W = "flipslidersand-labs/qa-workflows/.github/workflows";
const triage = (ref) => ({ role: "triage", ref });
const promoter = (ref) => ({ role: "promoter", ref });
const fetchBy = (table) => (ref) => {
  if (!(ref in table)) throw new Error("unexpected " + ref);
  const v = table[ref];
  if (v instanceof Error) throw v;
  return v;
};

test("extractDependabotUses: triage/promoter 抽出、コメント行・他 reusable は除外", () => {
  const c = [
    `    uses: ${W}/dependabot-auto-merge.yml@${NEW} # note`,
    `    uses: ${W}/dependabot-auto-merge-minor.yml@main`,
    `  # uses: ${W}/dependabot-auto-merge.yml@${OLD}`,
    `    uses: ${W}/node-test.yml@${OLD}`,
  ].join("\n");
  assert.deepEqual(extractDependabotUses(c), [triage(NEW), promoter("main")]);
  assert.deepEqual(extractDependabotUses(undefined), []);
});

test("新版 SHA(ahead/identical)は ok", () => {
  const r = judgeDependabotCaller(
    { uses: [triage(NEW), promoter(OLD)] },
    fetchBy({ [NEW]: "identical", [OLD]: "ahead" }),
  );
  assert.equal(r.ok, true);
});

test("旧版 SHA(behind/diverged)は stale", () => {
  const r = judgeDependabotCaller(
    { uses: [triage(OLD), promoter(NEW)] },
    fetchBy({ [OLD]: "behind", [NEW]: "diverged" }),
  );
  assert.equal(r.ok, false);
  assert.deepEqual(r.stale, [
    { role: "triage", ref: OLD, status: "behind" },
    { role: "promoter", ref: NEW, status: "diverged" },
  ]);
});

test("@main は新版扱いで API を呼ばない", () => {
  const r = judgeDependabotCaller(
    { uses: [triage("main"), promoter("main")] },
    () => assert.fail("API を呼んではいけない"),
  );
  assert.equal(r.ok, true);
});

test("片方欠落(promoter 無し)は missing", () => {
  const r = judgeDependabotCaller(
    { uses: [triage("main")] },
    fetchBy({}),
  );
  assert.deepEqual(r.missing, ["promoter"]);
  assert.equal(r.ok, false);
});

test("両方欠落(reusable を使わない独自実装/未使用)は対象外で誤検出しない", () => {
  const r = judgeDependabotCaller({ uses: [] }, fetchBy({}));
  assert.equal(r.applicable, false);
  assert.equal(r.ok, true);
});

test("404 の ref(@v1・短縮 SHA・40 桁 SHA)は unreachable に出す / API 例外は unknown", () => {
  const r = judgeDependabotCaller(
    { uses: [triage("v1"), promoter("5f38244")] },
    fetchBy({ v1: null, "5f38244": undefined }),
  );
  assert.deepEqual(r.unreachable, [
    { role: "triage", ref: "v1" },
    { role: "promoter", ref: "5f38244" },
  ]);
  assert.equal(r.skippedSha, 0);
  assert.equal(r.ok, false);
});

test("40 桁 SHA の 404 は unreachable に出さず(audit-sha-reach の担当)、件数だけ skippedSha に数える", () => {
  const r = judgeDependabotCaller({ uses: [triage(OLD), promoter(NEW)] }, fetchBy({ [OLD]: null, [NEW]: undefined }));
  assert.deepEqual(r.unreachable, []);
  assert.equal(r.skippedSha, 2);
  assert.equal(r.ok, true);
  // API 例外は従来どおり unknown
  const r2 = judgeDependabotCaller(
    { uses: [triage(OLD), promoter(NEW)] },
    fetchBy({ [OLD]: null, [NEW]: new Error("net") }),
  );
  assert.deepEqual(r2.unreachable, []);
  assert.equal(r2.skippedSha, 1);
  assert.deepEqual(r2.unknown, [{ role: "promoter", ref: NEW }]);
  assert.equal(r2.ok, false);
  // SHA とタグ混在: タグだけ残る
  const r3 = judgeDependabotCaller({ uses: [triage(OLD), promoter("v1")] }, fetchBy({ [OLD]: null, v1: null }));
  assert.deepEqual(r3.unreachable, [{ role: "promoter", ref: "v1" }]);
  assert.equal(r3.skippedSha, 1);
});

test("大文字 hex の 40 桁 ref の 404 は skippedSha に数えず unreachable に残る(PIN_RE と同じ範囲)", () => {
  const UP = "5F38244" + "A".repeat(33);
  const r = judgeDependabotCaller({ uses: [triage(UP), promoter(NEW)] }, fetchBy({ [UP]: null, [NEW]: null }));
  assert.deepEqual(r.unreachable, [{ role: "triage", ref: UP }]);
  assert.equal(r.skippedSha, 1);
});

// 複数リポ(--repo なし)で実行する偽 gh。リポ a は triage に ref を固定する caller を持ち(compare は 404)、
// 未導入なので --apply なら Issue 作成の対象。リポ b は workflows 一覧が 500 で失敗する(failB)。
function runAuditMulti({ failB, ref = "v1" }) {
  const dir = mkdtempSync(join(tmpdir(), "audit-fake-gh-"));
  const log = join(dir, "calls.log");
  const gh = join(dir, "gh");
  const caller =
    "jobs:\n  t:\n    uses: flipslidersand-labs/qa-workflows/.github/workflows/dependabot-auto-merge.yml@" + ref + "\n" +
    "  p:\n    uses: flipslidersand-labs/qa-workflows/.github/workflows/dependabot-auto-merge-minor.yml@main\n";
  writeFileSync(
    gh,
    [
      "#!/bin/bash",
      `echo "$*" >> "${log}"`,
      'case "$*" in',
      `  "repo list flipslidersand-labs "*) echo '[{"nameWithOwner":"o/a","isArchived":false,"defaultBranchRef":{"name":"main"}},{"nameWithOwner":"o/b","isArchived":false,"defaultBranchRef":{"name":"main"}}]' ;;`,
      '  "repo list "*) echo "[]" ;;',
      '  *"compare/"*) echo "gh: Not Found (HTTP 404)" >&2; exit 1 ;;',
      failB ? '  *"repos/o/b/contents/.github/workflows"*) echo "HTTP 500" >&2; exit 1 ;;' : "",
      '  *"repos/o/b/contents/.github/workflows"*) echo \'["ci.yml"]\' ;;',
      '  *"contents/.github/workflows/dependabot-auto-merge.yml"*) printf "%s" \'' + caller.replace(/'/g, "") + "' | base64 ;;",
      '  *"contents/.github/workflows/ci.yml"*) printf "name: ci" | base64 ;;',
      '  *"repos/o/a/contents/.github/workflows"*) echo \'["ci.yml","dependabot-auto-merge.yml"]\' ;;',
      '  *"contents?ref"*) echo \'["go.mod"]\' ;;',
      '  "issue list"*) echo "[]" ;;',
      '  "issue create"*) echo https://example.invalid/new ;;',
      '  *) echo "[]" ;;',
      "esac",
    ].join("\n"),
  );
  chmodSync(gh, 0o755);
  const r = spawnSync(process.execPath, [AUDIT, "--apply"], {
    encoding: "utf8",
    env: { ...process.env, PATH: `${dir}:${process.env.PATH}` },
  });
  const calls = existsSync(log) ? readFileSync(log, "utf8") : "";
  return { status: r.status, calls, out: r.stdout + r.stderr };
}

test("audit(複数リポ): 404 になる @v1 の ref が出力に出る", () => {
  const r = runAuditMulti({ failB: false });
  assert.equal(r.status, 0, r.out);
  assert.match(r.out, /o\/a: dependabot 自動マージ caller 要更新: triage @v1 到達不能\(404\)/);
  assert.match(r.out, /dependabot caller needing update .*: 1\b/);
  assert.match(r.calls, /issue create/); // 全リポ成功なら副作用は実行される(失敗側テストの対照)
});

test("audit(複数リポ): skippedSha が 1 以上なら注記が 1 行出る / 0 なら出ない", () => {
  const sha = runAuditMulti({ failB: false, ref: "a".repeat(40) });
  assert.equal(sha.status, 0, sha.out);
  const lines = sha.out.split("\n").filter((l) => l.includes("SHA 到達性の節で報告"));
  assert.equal(lines.length, 1, sha.out);
  assert.match(lines[0], /40 桁 SHA の 404 1 件は SHA 到達性の節で報告/);
  const tag = runAuditMulti({ failB: false });
  assert.doesNotMatch(tag.out, /SHA 到達性の節で報告/);
});

test("audit --apply(複数リポ): 後ろのリポで API 失敗なら、先のリポの副作用も実行しない", () => {
  const r = runAuditMulti({ failB: true });
  assert.notEqual(r.status, 0);
  assert.match(r.calls, /repos\/o\/b\/contents/);
  assert.doesNotMatch(r.calls, /issue create/);
});

test("detectSelfAutoMerge: 自前の gh --auto / enablePullRequestAutoMerge を検出、コメント行は除外", () => {
  const c = [
    "      - run: gh pr merge --auto --squash \"$URL\"",
    "        # gh pr merge --auto in comment",
    "          // enablePullRequestAutoMerge in comment",
    "            mutation { enablePullRequestAutoMerge(input: {}) { clientMutationId } }",
    "      - run: gh pr merge \"$URL\" --squash",
    `    uses: ${W}/dependabot-auto-merge.yml@main`,
  ].join("\n");
  assert.deepEqual(detectSelfAutoMerge(c), [
    { line: 1, kind: "gh-pr-merge-auto" },
    { line: 4, kind: "enablePullRequestAutoMerge" },
  ]);
  assert.deepEqual(detectSelfAutoMerge(undefined), []);
});

test("detectSelfAutoMerge: 行末 \\ で続く複数行の gh pr merge ... --auto を先頭行で検出", () => {
  const c = [
    "      - run: |",
    "          gh pr merge \"$URL\" \\",
    "            --squash \\",
    "            --auto",
    "          gh pr merge \"$URL\" \\",
    "            --squash",
  ].join("\n");
  assert.deepEqual(detectSelfAutoMerge(c), [{ line: 2, kind: "gh-pr-merge-auto" }]);
});
