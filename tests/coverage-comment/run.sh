#!/usr/bin/env bash
# .github/actions/coverage-comment の lib.js (本文生成・marker 検索・update/create) と action.yml の script: を node で検査する。
# あわせて 3 つの reusable が composite action を @main で参照し、github-script を直に持たないことを確認する。
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
ACT="$ROOT/.github/actions/coverage-comment"
WF="$ROOT/.github/workflows"
fail=0
ok() { echo "ok   $1"; }
ng() { echo "FAIL $1"; fail=1; }

if ! command -v node >/dev/null 2>&1; then echo "node が無い"; exit 1; fi

out="$(ACT="$ACT" node -e '
const lib = require(process.env.ACT + "/lib.js");
const assert = require("assert");
const M = lib.markerFor("Go", ".");
const BOT = { login: "github-actions[bot]" };
const t = (name, fn) => { try { fn(); console.log("ok   " + name); } catch (e) { console.log("FAIL " + name + ": " + e.message); process.exitCode = 1; } };
const ta = async (name, fn) => { try { await fn(); console.log("ok   " + name); } catch (e) { console.log("FAIL " + name + ": " + e.message); process.exitCode = 1; } };

t("marker: 言語・wd で変わる", () => {
  assert.strictEqual(M, "<!-- qa-workflows-coverage-comment:lang=go;wd=. -->");
  assert.notStrictEqual(lib.markerFor("Python", "."), M);
  assert.notStrictEqual(lib.markerFor("Go", "svc"), M);
  assert.strictEqual(lib.markerFor("GO", "."), M);
});
t("marker: wd の --> や改行で構文を壊さない", () => {
  const m = lib.markerFor("Go", "a-->\nb");
  assert.ok(!m.slice(0, -4).includes("-->") && !m.includes("\n"));
});
t("pass: 閾値以上は ✅", () => {
  const b = lib.buildBody({ language: "Go", pct: "85.0", threshold: "80", workingDirectory: "." });
  assert.ok(b.startsWith(M + "\n"));
  assert.ok(b.includes("### 📊 Go coverage: **85.0%** ✅"));
  assert.ok(b.includes("閾値: 80% | working-directory: `.`"));
});
t("fail: 閾値未満は ❌", () => {
  const b = lib.buildBody({ language: "Python", pct: "79.9", threshold: "80", workingDirectory: "src" });
  assert.ok(b.includes("**79.9%** ❌"));
});
t("境界: 閾値ちょうどは ✅", () => {
  assert.ok(lib.buildBody({ language: "Rust", pct: "80.0", threshold: "80", workingDirectory: "." }).includes("✅"));
});
t("pct 空 + error: 失敗理由を出す", () => {
  const b = lib.buildBody({ language: "Rust", pct: "", threshold: "80", workingDirectory: ".", error: "lcov.info の読み込みに失敗しました: x" });
  assert.ok(b.startsWith(lib.markerFor("Rust", ".")));
  assert.ok(b.includes("### 📊 Rust coverage\nlcov.info の読み込みに失敗しました: x"));
  assert.ok(!b.includes("%**"));
});
t("pct 空 + error 空: 既定文言", () => {
  assert.ok(lib.buildBody({ language: "Go", pct: "", threshold: "80", workingDirectory: "." }).includes("coverage 計測に失敗しました"));
});
t("working-directory の特殊文字は本文に出るだけ (評価されない)", () => {
  const b = lib.buildBody({ language: "Go", pct: "90", threshold: "80", workingDirectory: "a`${process.exit(9)}`" });
  assert.ok(b.includes("a`${process.exit(9)}`"));
});

const mk = (comments) => {
  const calls = [];
  const listComments = async () => ({ data: comments.slice(0, 30) });
  // paginate は 30 件ずつの擬似ページングで全件を返す。listComments を直接呼ぶと先頭 30 件しか見えない。
  const github = { paginate: async (fn, args) => { assert.strictEqual(fn, listComments); return comments; },
    rest: { issues: {
    listComments,
    updateComment: async (a) => calls.push(["update", a]),
    createComment: async (a) => calls.push(["create", a]),
  } } };
  const context = { repo: { owner: "o", repo: "r" }, issue: { number: 7 } };
  return { calls, github, context };
};
(async () => {
  await ta("marker 付き既存コメントは update (1 件に保つ)", async () => {
    const m = mk([{ id: 1, body: "other" }, { id: 2, body: M + "\nold", user: BOT }, { id: 3, body: null }]);
    const r = await lib.upsert({ github: m.github, context: m.context, body: "new", marker: M });
    assert.strictEqual(r, "update");
    assert.strictEqual(m.calls.length, 1);
    assert.strictEqual(m.calls[0][0], "update");
    assert.strictEqual(m.calls[0][1].comment_id, 2);
    assert.strictEqual(m.calls[0][1].body, "new");
  });
  await ta("marker 無しなら create", async () => {
    const m = mk([{ id: 1, body: "other" }]);
    const r = await lib.upsert({ github: m.github, context: m.context, body: "new", marker: M });
    assert.strictEqual(r, "create");
    assert.strictEqual(m.calls[0][1].issue_number, 7);
  });
  await ta("Python と Go は別コメント (互いを上書きしない)", async () => {
    const MP = lib.markerFor("Python", ".");
    const m = mk([{ id: 1, body: MP + "\npy", user: BOT }]);
    assert.strictEqual(await lib.upsert({ github: m.github, context: m.context, body: "go", marker: M }), "create");
    const m2 = mk([{ id: 1, body: MP + "\npy", user: BOT }, { id: 2, body: M + "\ngo", user: BOT }]);
    await lib.upsert({ github: m2.github, context: m2.context, body: "go2", marker: M });
    assert.strictEqual(m2.calls[0][1].comment_id, 2);
  });
  await ta("30 件超でも既存を見つけて update (重複しない)", async () => {
    const cs = Array.from({ length: 45 }, (_, i) => ({ id: i + 1, body: "c" + i, user: BOT }));
    cs[40] = { id: 41, body: M + "\nold", user: BOT };
    const m = mk(cs);
    assert.strictEqual(await lib.upsert({ github: m.github, context: m.context, body: "n", marker: M }), "update");
    assert.strictEqual(m.calls[0][1].comment_id, 41);
  });
  await ta("作成者が bot でない marker 付きコメントは上書きしない", async () => {
    const m = mk([{ id: 1, body: M + "\nspoof", user: { login: "mallory" } }, { id: 2, body: M + "\nnouser" }]);
    assert.strictEqual(await lib.upsert({ github: m.github, context: m.context, body: "n", marker: M }), "create");
  });
})();
' 2>&1)"
echo "$out"
if echo "$out" | grep -q '^FAIL'; then fail=1; fi
if ! echo "$out" | grep -q '^ok'; then ng "node 出力に ok が無い"; fi

# action.yml 本体: github-script の script: を取り出し、スタブの github/context で実行する (PR 側のファイルのまま)。
SCRIPT_FILE="$(mktemp)"
trap 'rm -f "$SCRIPT_FILE"' EXIT
awk '/^        script: \|$/ {f=1; next} f && /^          / {sub(/^          /, ""); print; next} f {exit}' "$ACT/action.yml" > "$SCRIPT_FILE"
if [ -s "$SCRIPT_FILE" ]; then ok "action.yml: script: を抽出"; else ng "action.yml: script: を抽出できない"; fi

# input -> env の配線 (input 名と env 名の取り違えを検出)
for pair in language:COV_LANGUAGE pct:COV_PCT threshold:COV_THRESHOLD working-directory:COV_WORKING_DIRECTORY error:COV_ERROR; do
  i="${pair%%:*}"; e="${pair##*:}"
  if grep -q "^        $e: \${{ inputs.$i }}\$" "$ACT/action.yml"; then ok "action.yml: inputs.$i -> $e"; else ng "action.yml: inputs.$i -> $e の配線が無い"; fi
done
if grep -q '^        COV_ACTION_PATH: \${{ github.action_path }}$' "$ACT/action.yml"; then ok "action.yml: COV_ACTION_PATH"; else ng "action.yml: COV_ACTION_PATH が無い"; fi

out2="$(ACT="$ACT" SCRIPT_FILE="$SCRIPT_FILE" node -e '
const fs = require("fs");
const assert = require("assert");
const lib = require(process.env.ACT + "/lib.js");
const M = lib.markerFor("Go", "svc");
const BOT = { login: "github-actions[bot]" };
const script = fs.readFileSync(process.env.SCRIPT_FILE, "utf8");
const AsyncFunction = Object.getPrototypeOf(async function () {}).constructor;
const run = async (env, comments) => {
  const calls = [];
  // 実環境の API は非同期。action の await が外れると calls が揃う前に script が終わるよう、遅延を入れる。
  const sleep = () => new Promise((r) => setTimeout(r, 5));
  const listComments = async () => { await sleep(); return { data: comments.slice(0, 1) }; };
  const github = { paginate: async (fn) => { await sleep(); assert.strictEqual(fn, listComments); return comments; }, rest: { issues: {
    listComments,
    updateComment: async (a) => { await sleep(); calls.push(["update", a]); },
    createComment: async (a) => { await sleep(); calls.push(["create", a]); },
  } } };
  const context = { repo: { owner: "o", repo: "r" }, issue: { number: 9 } };
  const saved = { ...process.env };
  Object.assign(process.env, { COV_ACTION_PATH: process.env.ACT, COV_ERROR: "" }, env);
  try { await new AsyncFunction("github", "context", "require", script)(github, context, require); }
  finally { for (const k of Object.keys(process.env)) if (!(k in saved)) delete process.env[k]; Object.assign(process.env, saved); }
  return calls;
};
const ta = async (name, fn) => { try { await fn(); console.log("ok   " + name); } catch (e) { console.log("FAIL " + name + ": " + e.message); process.exitCode = 1; } };
(async () => {
  const env = { COV_LANGUAGE: "Go", COV_PCT: "91.5", COV_THRESHOLD: "80", COV_WORKING_DIRECTORY: "svc" };
  await ta("action script: 既存 marker コメント無し -> create に env 由来の本文", async () => {
    const c = await run(env, [{ id: 1, body: "x" }]);
    assert.strictEqual(c.length, 1);
    assert.strictEqual(c[0][0], "create");
    assert.strictEqual(c[0][1].issue_number, 9);
    assert.ok(c[0][1].body.startsWith(M));
    assert.ok(c[0][1].body.includes("Go coverage: **91.5%** ✅"));
    assert.ok(c[0][1].body.includes("working-directory: `svc`"));
  });
  await ta("action script: 既存 marker コメント有り -> update (create しない)", async () => {
    const c = await run({ ...env, COV_PCT: "50" }, [{ id: 5, body: M + "\nold", user: BOT }]);
    assert.strictEqual(c.length, 1);
    assert.strictEqual(c[0][0], "update");
    assert.strictEqual(c[0][1].comment_id, 5);
    assert.ok(c[0][1].body.includes("**50%** ❌"));
  });
  await ta("action script: pct 空 + error -> 失敗理由が本文に出る", async () => {
    const c = await run({ ...env, COV_PCT: "", COV_ERROR: "boom" }, []);
    assert.ok(c[0][1].body.includes("Go coverage\nboom"));
  });
})();
' 2>&1)"
echo "$out2"
if echo "$out2" | grep -q '^FAIL'; then fail=1; fi
if ! echo "$out2" | grep -q '^ok   action script'; then ng "action script の検査が走っていない"; fi

# reusable 側: composite を @main で参照し、github-script を直に持たない
for w in go-test python-test rust-test; do
  f="$WF/$w.yml"
  if grep -q 'flipslidersand-labs/qa-workflows/.github/actions/coverage-comment@main' "$f"; then ok "$w: composite を @main で参照"; else ng "$w: composite 参照が無い"; fi
  if grep -q 'actions/github-script' "$f"; then ng "$w: github-script が残っている"; else ok "$w: github-script なし"; fi
  if grep -q -- 'uses: \./' "$f"; then ng "$w: ./ 参照 (caller 側を指す)"; else ok "$w: ./ 参照なし"; fi
  if grep -A3 -- '- name: PR coverage comment' "$f" | grep -q 'continue-on-error: true'; then ok "$w: continue-on-error 維持"; else ng "$w: continue-on-error が無い"; fi
  if grep -q '^      token:' "$f"; then ok "$w: secrets.token 宣言を維持"; else ng "$w: secrets.token が消えた"; fi
done

# rust-test: run-tests=false では coverage の計測結果が無いので、集計・コメント step を走らせない
for s in 'Compute coverage percentage' 'PR coverage comment'; do
  if grep -A3 -- "- name: $s" "$WF/rust-test.yml" | grep -q 'if:.*inputs\.run-tests && inputs\.run-coverage'; then ok "rust-test: $s は run-tests を条件に持つ"; else ng "rust-test: $s の if に inputs.run-tests が無い"; fi
done

exit "$fail"
