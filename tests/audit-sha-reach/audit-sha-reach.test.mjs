// 実行: node --test tests/audit-sha-reach/audit-sha-reach.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  extractPinnedShas,
  isReachable,
  checkPins,
  isAdopted,
  assertRepoListWithinLimit,
} from "../../scripts/audit-sha-reach.mjs";

const SHA_A = "a".repeat(40);
const SHA_B = "b".repeat(40);

test("extractPinnedShas: SHA pin のみ抽出し @main・短縮SHA・コメント行は除外", () => {
  const content = [
    "jobs:",
    "  a:",
    `    uses: flipslidersand-labs/qa-workflows/.github/workflows/node-test.yml@${SHA_A} # pin`,
    "  b:",
    "    uses: flipslidersand-labs/qa-workflows/.github/workflows/go-test.yml@main",
    "  c:",
    "    uses: flipslidersand-labs/qa-workflows/.github/workflows/go-test.yml@abc1234",
    `  # uses: flipslidersand-labs/qa-workflows/.github/workflows/x.yml@${SHA_B}`,
    `    uses: other/repo/.github/workflows/x.yml@${SHA_B}`,
    `    uses: flipslidersand-labs/qa-workflows/.github/workflows/python-test.yml@${SHA_A}`,
  ].join("\n");
  assert.deepEqual(extractPinnedShas(content), [SHA_A]);
});

test("extractPinnedShas: SHA 無し/空は空配列", () => {
  assert.deepEqual(extractPinnedShas(""), []);
  assert.deepEqual(extractPinnedShas(undefined), []);
});

test("isReachable: identical/behind だけ到達可能、ahead(main 外)・diverged は不能", () => {
  for (const s of ["identical", "behind"]) assert.equal(isReachable(s), true);
  for (const s of ["ahead", "diverged", "not-found"]) assert.equal(isReachable(s), false);
});

test("checkPins: ahead は到達不能かつ outsideMain として別に報告", () => {
  const res = checkPins([SHA_A, SHA_B], (sha) => (sha === SHA_A ? "ahead" : "diverged"));
  assert.deepEqual(
    res.map((r) => [r.status, r.reachable, r.outsideMain]),
    [
      ["ahead", false, true],
      ["diverged", false, false],
    ],
  );
});

const REUSABLE = "node-test.yml";
const USES = `flipslidersand-labs/qa-workflows/.github/workflows/${REUSABLE}@main`;

test("isAdopted: 有効な uses 行は導入済み(- uses: も可)", () => {
  assert.equal(isAdopted(`jobs:\n  a:\n    uses: ${USES}\n`, REUSABLE), true);
  assert.equal(isAdopted(`    steps:\n      - uses: ${USES}\n`, REUSABLE), true);
});

test("isAdopted: コメント行の uses・別 reusable・文字列中の言及は導入済みにしない", () => {
  assert.equal(isAdopted(`  # uses: ${USES}\n`, REUSABLE), false);
  assert.equal(isAdopted(`#uses: ${USES}\n`, REUSABLE), false);
  assert.equal(isAdopted(`    run: echo ${USES}\n`, REUSABLE), false);
  assert.equal(
    isAdopted(`    uses: flipslidersand-labs/qa-workflows/.github/workflows/go-test.yml@main\n`, REUSABLE),
    false,
  );
  assert.equal(isAdopted("", REUSABLE), false);
});

test("assertRepoListWithinLimit: 上限未満は通り、上限到達で throw", () => {
  assert.doesNotThrow(() => assertRepoListWithinLimit(299, 300, "org"));
  assert.throws(() => assertRepoListWithinLimit(300, 300, "org"), /300/);
});

test("checkPins: 正常/diverged/404/例外を注入した fetch で判定", () => {
  const table = { [SHA_A]: "behind", [SHA_B]: "diverged", [("c".repeat(40))]: null };
  const res = checkPins(
    [SHA_A, SHA_B, "c".repeat(40), "d".repeat(40)],
    (sha) => {
      if (sha === "d".repeat(40)) throw new Error("network");
      return table[sha];
    },
  );
  assert.deepEqual(
    res.map((r) => [r.status, r.reachable]),
    [
      ["behind", true],
      ["diverged", false],
      ["not-found", false],
      ["error", null],
    ],
  );
});

test("checkPins: SHA 無しなら fetch を呼ばず空", () => {
  let called = 0;
  assert.deepEqual(checkPins([], () => (called++, "ahead")), []);
  assert.equal(called, 0);
});
