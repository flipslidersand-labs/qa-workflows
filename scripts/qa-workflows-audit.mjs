#!/usr/bin/env node
/**
 * org全リポでqa-workflows(flipslidersand-labs/qa-workflows)の reusable workflow
 * 導入状況を監査する。ローカルディスクのチェックアウトではなく必ず GitHub 上の
 * default branch を見る(2026-09-13 セッションでローカル未fetchによる大量の
 * 偽陰性が判明したため。see: reference_reusable_workflow_branch_protection_check_name)。
 *
 * Usage:
 *   node scripts/qa-workflows-audit.mjs                 # レポートのみ(dry-run)
 *   node scripts/qa-workflows-audit.mjs --apply          # 実際にissueをclose/create
 *   node scripts/qa-workflows-audit.mjs --apply --repo=owner/name  # 1リポのみ
 *
 * 自動化する範囲は「機械的に判定できること」に限定する:
 *   - 導入済みなのに open の追跡issueが残っている → 自動close
 *   - 未導入・CI(.github/workflows)あり・言語判定できる・追跡issue無し → issue作成
 * それ以外(独自CIの方が高機能だから置換すべきでない、lint/format修正が
 * 大規模すぎるので分割すべき、等の質的判断)は自動化せず、レポートに
 * "needs-review" として出すだけに留める。
 */
import { execFileSync } from "child_process";
import { getFileContent as getFileContentWith } from "./audit-file-content.mjs";
import {
  extractPinnedShas,
  checkPins,
  isAdopted,
  assertRepoListWithinLimit,
} from "./audit-sha-reach.mjs";
import {
  BASE_COMMIT,
  CALLER_FILE_RE,
  detectSelfAutoMerge,
  extractDependabotUses,
  judgeDependabotCaller,
} from "./audit-dependabot.mjs";

const args = process.argv.slice(2);
const apply = args.includes("--apply");
const repoFilter = args.find((a) => a.startsWith("--repo="))?.split("=")[1];

const TRACKED_ORGS = ["flipslidersand", "flipslidersand-labs"];
const TRACKING_ISSUE = "flipslidersand-labs/qa-workflows#37";

const REUSABLE_BY_MANIFEST = [
  { file: "go.mod", reusable: "go-test.yml", lang: "Go" },
  { file: "Cargo.toml", reusable: "rust-test.yml", lang: "Rust" },
  { file: "pyproject.toml", reusable: "python-test.yml", lang: "Python" },
  { file: "requirements.txt", reusable: "python-test.yml", lang: "Python" },
  { file: "package.json", reusable: "node-test.yml", lang: "Node" },
];

const print = (msg) => process.stdout.write(`${msg}\n`);

// 引数は配列で渡し、シェルを通さない(他リポ由来の ref・パスをシェルに解釈させない)。
function gh(args) {
  return execFileSync("gh", args, {
    encoding: "utf8",
    stdio: ["pipe", "pipe", "pipe"],
  }).trim();
}

// API 失敗(非 0 終了)・JSON 不正は例外にする。「0 件」と区別できないと
// --apply が追跡 Issue を見落として重複作成する(#198)。
function ghJson(args) {
  return JSON.parse(gh(args));
}

const NOT_FOUND_RE = /404|Not Found|No common ancestor/i;
const isNotFound = (e) => NOT_FOUND_RE.test(String(e.stderr ?? e.message));

const REPO_LIST_LIMIT = 300;

function getActiveRepos(org) {
  const all = ghJson([
    "repo", "list", org, "--limit", String(REPO_LIST_LIMIT),
    "--json", "nameWithOwner,isArchived,defaultBranchRef",
  ]);
  // archived 除外の前の件数で判定する(上限到達なら取りこぼしがありうる)。
  assertRepoListWithinLimit(all.length, REPO_LIST_LIMIT, org);
  return all
    .filter((r) => !r.isArchived)
    .map((r) => ({ name: r.nameWithOwner, branch: r.defaultBranchRef?.name }));
}

// 404(空リポ・workflows ディレクトリ無し)だけ「無い」として扱い、他の失敗は throw。
function ghOrDefault(args, parse, fallback) {
  try {
    return parse(gh(args));
  } catch (e) {
    if (isNotFound(e)) return fallback;
    throw e;
  }
}

function listRootFiles(repo, branch) {
  return ghOrDefault(
    ["api", `repos/${repo}/contents?ref=${branch}`, "--jq", "[.[].name]"],
    JSON.parse,
    [],
  );
}

function listWorkflowFiles(repo, branch) {
  return ghOrDefault(
    [
      "api",
      `repos/${repo}/contents/.github/workflows?ref=${branch}`,
      "--jq",
      '[.[] | select(.type=="file") | .name]',
    ],
    JSON.parse,
    [],
  );
}

const getFileContent = (repo, branch, path) =>
  getFileContentWith(repo, branch, path, gh);

const issueTitle = (lang) => `qa-workflows reusable workflow (${lang}) 導入`;

function detectLanguage(repo, branch) {
  const rootFiles = listRootFiles(repo, branch);
  for (const { file, reusable, lang } of REUSABLE_BY_MANIFEST) {
    if (rootFiles.includes(file)) return { lang, reusable };
  }
  return null;
}

// 検索結果の先頭ではなく、題が createIssue の題と完全一致するものだけを追跡 Issue とする。
function findTrackingIssue(repo, lang) {
  if (!lang) return null;
  const issues = ghJson([
    "issue", "list", "--repo", repo,
    "--search", "qa-workflows reusable workflow",
    "--state", "open", "--limit", "100", "--json", "number,title",
  ]);
  return issues.find((i) => i.title === issueTitle(lang))?.number ?? null;
}

function auditRepo(repo, branch) {
  const workflowFiles = listWorkflowFiles(repo, branch);
  const hasCi = workflowFiles.length > 0;
  const detected = detectLanguage(repo, branch);

  let adopted = false;
  const pinnedShas = new Set();
  const dependabotUses = [];
  const selfAutoMerge = [];
  if (hasCi) {
    for (const f of workflowFiles) {
      const content = getFileContent(repo, branch, `.github/workflows/${f}`);
      if (detected && isAdopted(content, detected.reusable)) adopted = true;
      for (const sha of extractPinnedShas(content)) pinnedShas.add(sha);
      if (CALLER_FILE_RE.test(f)) dependabotUses.push(...extractDependabotUses(content));
      for (const h of detectSelfAutoMerge(content)) selfAutoMerge.push({ file: f, ...h });
    }
  }

  const trackingIssue = findTrackingIssue(repo, detected?.lang);

  return {
    repo,
    branch,
    hasCi,
    lang: detected?.lang ?? "unknown",
    adopted,
    trackingIssue,
    selfAutoMerge,
    pins: checkPins([...pinnedShas], (sha) => fetchStatus("main", sha)),
    dependabot: judgeDependabotCaller(
      { uses: dependabotUses },
      (ref) => fetchStatus(BASE_COMMIT, ref),
    ),
  };
}

// qa-workflows の base...ref の compare status。404 は null、それ以外の失敗は throw。
function fetchStatus(base, ref) {
  return ghOrDefault(
    [
      "api",
      `repos/flipslidersand-labs/qa-workflows/compare/${base}...${ref}`,
      "--jq",
      ".status",
    ],
    (out) => out,
    null,
  );
}

function closeStaleIssue(result) {
  gh([
    "issue", "close", String(result.trackingIssue), "--repo", result.repo,
    "--comment",
    `自動監査(scripts/qa-workflows-audit.mjs)により、既にreusable workflowが導入済みと確認できたためクローズする。関連: ${TRACKING_ISSUE}`,
  ]);
  print(`  → closed #${result.trackingIssue} (already adopted)`);
}

function createIssue(result) {
  const body = [
    `全リポ横断監査(scripts/qa-workflows-audit.mjs)でCI(.github/workflows)は存在するがqa-workflows reusable workflow(${result.lang})未導入と判定。`,
    "",
    "対応方針・落とし穴は memory `project_qa_platform_reusable_workflows` および qa-workflows README参照。",
    "",
    `関連: ${TRACKING_ISSUE}`,
  ].join("\n");
  const out = gh([
    "issue", "create", "--repo", result.repo,
    "--title", issueTitle(result.lang), "--body", body,
  ]);
  print(`  → created ${out}`);
}

async function main() {
  print(
    `🔍 qa-workflows 導入状況監査${apply ? "" : " [dry-run, --applyで実際に変更]"}\n`,
  );

  let targets = [];
  if (repoFilter) {
    targets = [
      {
        name: repoFilter,
        branch: gh([
          "repo", "view", repoFilter,
          "--json", "defaultBranchRef", "--jq", ".defaultBranchRef.name",
        ]),
      },
    ];
  } else {
    for (const org of TRACKED_ORGS) {
      targets.push(...getActiveRepos(org));
    }
  }

  const needsReview = [];
  const closed = [];
  const alreadyTracked = [];
  const skippedNoCiOrLang = [];
  const unreachablePins = [];
  const outsideMainPins = [];
  const unknownPins = [];
  const dependabotIssues = [];
  const selfAutoMergeRepos = [];
  // 全リポの監査(読み取り)が成功してから副作用を実行する。途中で API 失敗なら何も作らない。
  const actions = [];

  for (const { name: repo, branch } of targets) {
    if (repo === "flipslidersand-labs/qa-workflows") continue; // provider repo itself
    const r = auditRepo(repo, branch);

    for (const p of r.pins) {
      if (p.outsideMain) {
        print(`⛔ ${repo}: pin SHA ${p.sha} main 外 (${p.status})`);
        outsideMainPins.push({ repo, ...p });
      } else if (p.reachable === false) {
        print(`⛔ ${repo}: pin SHA ${p.sha} 到達不能 (${p.status})`);
        unreachablePins.push({ repo, ...p });
      } else if (p.reachable === null) {
        print(`❓ ${repo}: pin SHA ${p.sha} 確認不能 (API エラー)`);
        unknownPins.push({ repo, ...p });
      }
    }

    const d = r.dependabot;
    if (d.applicable && !d.ok) {
      const parts = [
        ...d.missing.map((m) => `${m} 欠落`),
        ...d.stale.map((s) => `${s.role} 旧版 @${s.ref.slice(0, 7)} (${s.status})`),
        ...d.unknown.map((u) => `${u.role} @${u.ref.slice(0, 7)} 確認不能`),
        ...d.unreachable.map((u) => `${u.role} @${u.ref.slice(0, 40)} 到達不能(404)`),
      ];
      print(`🔧 ${repo}: dependabot 自動マージ caller 要更新: ${parts.join(", ")}`);
      dependabotIssues.push({ repo, ...d });
    }
    if (d.applicable && d.skippedSha > 0) {
      print(`ℹ️ ${repo}: dependabot caller の 40 桁 SHA の 404 ${d.skippedSha} 件は SHA 到達性の節で報告`);
    }

    if (r.selfAutoMerge.length > 0) {
      const where = r.selfAutoMerge.map((h) => `${h.file}:${h.line}(${h.kind})`).join(", ");
      print(`🔁 ${repo}: 自前 auto-merge コピー(reusable へ移行候補): ${where}`);
      selfAutoMergeRepos.push({ repo, hits: r.selfAutoMerge });
    }

    if (r.adopted) {
      if (r.trackingIssue) {
        print(`✅ ${repo}: adopted, stale issue #${r.trackingIssue}`);
        if (apply) actions.push(() => closeStaleIssue(r));
        closed.push(r);
      }
      continue;
    }

    if (!r.hasCi || r.lang === "unknown") {
      skippedNoCiOrLang.push(r);
      continue;
    }

    if (r.trackingIssue) {
      alreadyTracked.push(r);
      continue;
    }

    print(`🆕 ${repo}: not adopted, lang=${r.lang}, no tracking issue`);
    if (apply) actions.push(() => createIssue(r));
    needsReview.push(r);
  }

  for (const act of actions) act();

  print("\n--- Summary ---");
  print(`stale issues closed (adopted already): ${closed.length}`);
  print(`new issues candidates (created if --apply): ${needsReview.length}`);
  print(
    `already tracked (open issue exists, left as-is): ${alreadyTracked.length}`,
  );
  print(`skipped (no CI or unknown language): ${skippedNoCiOrLang.length}`);
  print(`unreachable pinned SHAs (diverged/404): ${unreachablePins.length}`);
  print(`pinned SHAs outside main (ahead): ${outsideMainPins.length}`);
  print(`pinned SHAs unverifiable (API error): ${unknownPins.length}`);
  print(
    `dependabot caller needing update (旧版/triage・promoter欠落/確認不能/到達不能): ${dependabotIssues.length}`,
  );
  print(`自前 auto-merge コピーを使うリポ(レポートのみ・Issue 化しない): ${selfAutoMergeRepos.length}`);
  for (const { repo } of selfAutoMergeRepos) print(`  - ${repo}`);
  print(
    "\n注意: このスクリプトは機械的判定のみ行う。「独自CIの方が高機能」「lint修正が大規模」等の質的判断は行わないため、" +
      "作成されたissueは着手前に必ず該当リポのCI内容を確認すること。",
  );
}

main().catch((e) => {
  process.stderr.write(`audit failed: ${e.stderr ?? e.message}\n`);
  process.exit(1);
});
