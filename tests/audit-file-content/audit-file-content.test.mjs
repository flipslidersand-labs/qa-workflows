// 実行: node --test tests/audit-file-content/audit-file-content.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { getFileContent } from "../../scripts/audit-file-content.mjs";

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
