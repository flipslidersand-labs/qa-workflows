// 実行: node --test tests/audit-file-content/audit-file-content.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { getFileContent } from "../../scripts/audit-file-content.mjs";
import { execFileSync } from "node:child_process";
import { chmodSync, existsSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";

const b64 = (s) => Buffer.from(s, "utf8").toString("base64");

test("getFileContent: base64 を Node 側でデコードして返す(改行入りも可)", () => {
  const text = "name: ci\non: push\n日本語\n";
  const encoded = b64(text).replace(/(.{20})/g, "$1\n");
  const run = () => encoded;
  assert.equal(getFileContent("o/r", "main", "a.yml", run), text);
});

test("getFileContent: 404 は空文字を返す", () => {
  const run = () => {
    throw Object.assign(new Error("fail"), { stderr: "gh: Not Found (HTTP 404)" });
  };
  assert.equal(getFileContent("o/r", "main", "a.yml", run), "");
});

test("getFileContent: 404 以外の gh 失敗は例外を投げる(空文字で隠さない)", () => {
  const run = () => {
    throw Object.assign(new Error("fail"), { stderr: "HTTP 500: Server Error" });
  };
  assert.throws(() => getFileContent("o/r", "main", "a.yml", run), /fail/);
});

test("getFileContent: gh には配列の引数を渡し、値を分割・展開しない", () => {
  let got;
  const run = (a) => {
    got = a;
    return b64("x");
  };
  getFileContent("o/r", "b $(id)", "a b.yml", run);
  assert.ok(Array.isArray(got));
  assert.ok(got.includes("repos/o/r/contents/a b.yml?ref=b $(id)"));
});

// 偽の gh を PATH 先頭に置き、監査スクリプトを実際に走らせる。
// ブランチ名に $(...)・空白・引用符を入れても、シェルで実行・分割されないことを確かめる。
test("監査スクリプト: $() を含む ref でもコマンドが実行されず、引数が分割されない", () => {
  const dir = mkdtempSync(join(tmpdir(), "audit-gh-"));
  const mark = join(dir, "PWNED");
  const log = join(dir, "argv.jsonl");
  const evil = `x $(touch ${mark}) "q" 'r'`;
  const fake = `#!/usr/bin/env node
const fs = require("fs");
const a = process.argv.slice(2);
fs.appendFileSync(${JSON.stringify(log)}, JSON.stringify(a) + "\\n");
if (a[0] === "repo" && a[1] === "view") console.log(${JSON.stringify(evil)});
else if (a[0] === "api" && a[1].includes("/contents/.github/workflows")) console.log('["ci.yml"]');
else if (a[0] === "api" && a[1].includes("/contents/.github/")) console.log(Buffer.from("name: x").toString("base64"));
else if (a[0] === "api" && a[1].includes("/contents")) console.log('["package.json"]');
else if (a[0] === "issue" && a[1] === "list") console.log("[]");
else if (a[0] === "issue" && a[1] === "create") console.log("https://example.invalid/1");
`;
  const bin = join(dir, "gh");
  writeFileSync(bin, fake);
  chmodSync(bin, 0o755);
  const script = resolve(import.meta.dirname, "../../scripts/qa-workflows-audit.mjs");
  execFileSync(process.execPath, [script, "--apply", "--repo=o/r"], {
    env: { ...process.env, PATH: `${dir}:${process.env.PATH}` },
    encoding: "utf8",
  });
  assert.equal(existsSync(mark), false, "$() がシェルで実行された");
  const calls = readFileSync(log, "utf8").trim().split("\n").map((l) => JSON.parse(l));
  const apiCalls = calls.filter((c) => c[0] === "api");
  assert.ok(apiCalls.length >= 2);
  for (const c of apiCalls) assert.ok(c[1].endsWith(`?ref=${evil}`), c[1]);
  const create = calls.find((c) => c[0] === "issue" && c[1] === "create");
  assert.ok(create, "issue create が呼ばれていない");
  assert.equal(create[create.indexOf("--repo") + 1], "o/r");
  assert.equal(create[create.indexOf("--title") + 1], "qa-workflows reusable workflow (Node) 導入");
});
