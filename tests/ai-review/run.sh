#!/usr/bin/env bash
# ai-review.yml の payload 生成(BEGIN/END ai-review-payload)と応答の解釈(BEGIN/END ai-review-parse)を
# 取り出して検証する (#275)。YML を環境変数で差し替えれば修正前のコードにも当てられる。
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
YML="${YML:-$ROOT/.github/workflows/ai-review.yml}"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
extract() { awk -v n="$1" '$0 ~ "# END " n {f=0} f{sub(/^          /,""); print} $0 ~ "# BEGIN " n {f=1}' "$YML"; }
extract ai-review-payload > "$TMP/payload.sh"
[ -s "$TMP/payload.sh" ] || { echo "FAIL: payload 部が見つからない"; exit 1; }
extract ai-review-parse > "$TMP/parse.sh"
[ -s "$TMP/parse.sh" ] || { echo "FAIL: parse 部が見つからない"; exit 1; }
fail=0

# 応答 text を response.json に包んで parse 部を実行する
parse() { # name expected-rc text [expected-high]
  export RUNNER_TEMP="$TMP/rt"; rm -rf "$RUNNER_TEMP"; mkdir -p "$RUNNER_TEMP"
  python3 -c 'import json,sys; json.dump({"content":[{"text":sys.argv[1]}]}, open(sys.argv[2],"w"))' "$3" "$RUNNER_TEMP/response.json"
  bash "$TMP/parse.sh" > "$TMP/stdout" 2> "$TMP/stderr"; rc=$?
  [ "$rc" -ne 0 ] && rc=1
  ok=1
  [ "$rc" = "$2" ] || ok=0
  if [ "$2" = 1 ]; then
    grep -q '^::error::' "$TMP/stdout" "$TMP/stderr" || ok=0
    [ -n "${5:-}" ] && { grep -q "$5" "$TMP/stdout" "$TMP/stderr" || ok=0; }
  else
    [ "$(cat "$RUNNER_TEMP/high_count")" = "${4:-0}" ] || ok=0
  fi
  if [ "$ok" = 1 ]; then echo "ok   $1"; else echo "FAIL $1: rc=$rc"; cat "$TMP/stdout" "$TMP/stderr"; fail=1; fi
}
parse empty-array        0 '[]' 0
parse valid-high         0 '[{"severity":"HIGH","file":"a","line":1,"message":"m"}]' 1
parse null-element       1 '[null]' '' '1 件'
parse mixed-elements     1 '[{"severity":"LOW"}, "x", 3]' '' '2 件'
parse not-array          1 '{"a":1}'

# 1 行 200KB の差分を env に載せず、ファイル経由で payload に入れられる
export RUNNER_TEMP="$TMP/rt"; rm -rf "$RUNNER_TEMP"; mkdir -p "$RUNNER_TEMP"
python3 -c 'print("+" + "x" * 200000); print("+ok")' > "$RUNNER_TEMP/review.diff"
env -u DIFF bash "$TMP/payload.sh" 2> "$TMP/stderr"
rc=$?
size="$(python3 -c 'import json,sys; p=json.load(open(sys.argv[1])); print(len(p["messages"][0]["content"]))' "$RUNNER_TEMP/payload.json" 2>/dev/null || echo 0)"
if [ "$rc" = 0 ] && [ "$size" -gt 200000 ]; then
  echo "ok   long-line-diff-via-file"
else
  echo "FAIL long-line-diff-via-file: rc=$rc size=$size"; cat "$TMP/stderr"; fail=1
fi
exit $fail
