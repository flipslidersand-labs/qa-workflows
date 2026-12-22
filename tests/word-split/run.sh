#!/usr/bin/env bash
# word-splitting 前提 input が、read -r -a 配列展開 / shlex で期待どおりの argv になること、
# 各 workflow がその方式を実際に使っていることを検査する (#83)。
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WF="$ROOT/.github/workflows"
fail=0
TMPD="$(mktemp -d)"; trap 'rm -rf "$TMPD"' EXIT
# clippy-deny: lint ごとに -D を付ける (workflow と同じ組み立て)。空なら -D を付けない
deny_argv() { (V="$1" bash -c 'read -r -a DENY_ARR <<< "$V"; DENY_FLAGS=(); for lint in ${DENY_ARR[@]+"${DENY_ARR[@]}"}; do DENY_FLAGS+=(-D "$lint"); done; printf "<%s>" clippy -- ${DENY_FLAGS[@]+"${DENY_FLAGS[@]}"}; echo'); }
deny_expect() { # name value expected
  n="$(deny_argv "$2")"
  if [ "$n" = "$3" ]; then echo "ok   deny  $1: $n"; else echo "FAIL deny $1: got=$n want=$3"; fail=1; fi
}
deny_expect one "warnings" "<clippy><--><-D><warnings>"
deny_expect two "warnings clippy::pedantic" "<clippy><--><-D><warnings><-D><clippy::pedantic>"
deny_expect empty "" "<clippy><-->"
# 各 workflow が実際にこの配列化を使っていることの確認
chk() { grep -qF -- "$2" "$WF/$1" && echo "ok   uses  $1: $2" || { echo "FAIL $1 に '$2' が無い"; fail=1; }; }
chk python-test.yml 'read -r -a TEST_PATH_ARR <<< "$TEST_PATH"'
chk go-test.yml 'read -r -a FLAGS <<< "$TEST_FLAGS"'
chk rust-test.yml 'read -r -a DEPS <<< "$SYSTEM_DEPS"'
chk rust-test.yml 'read -r -a CLIPPY_ARR <<< "$CLIPPY_ARGS"'
chk rust-test.yml 'read -r -a DENY_ARR <<< "$CLIPPY_DENY"'
chk rust-test.yml 'DENY_FLAGS+=(-D "$lint")'
chk rust-test.yml 'read -r -a TEST_ARR <<< "$TEST_ARGS"'
# pytest-args: env + shlex + mapfile -d ''
chk python-test.yml 'PYTEST_ARGS: ${{ inputs.pytest-args }}'
chk python-test.yml "mapfile -d '' -t PYTEST_ARR"
if grep -qF -- 'pytest "${TEST_PATH_ARR[@]}" ${{ inputs.pytest-args }}' "$WF/python-test.yml"; then
  echo "FAIL python-test.yml に pytest-args の直展開が残っている"; fail=1
fi
chk python-test.yml '> "$RUNNER_TEMP/pytest-args.bin"'
# workflow と同じく bash -e・一時ファイル経由(shlex の失敗で step が落ちる)
SHOW_OK='show pre ${ARR[@]+"${ARR[@]}"} post'
SHOW_BAD='show pre ${ARR[@]+${ARR[@]}} post' # 退行版 (unquote)。検査が赤になることの確認用
sh_new() { (cd "$TMPD" && PYTEST_ARGS="$1" RUNNER_TEMP="$TMPD" bash -e -c 'python3 -c '"'"'import os,shlex,sys; sys.stdout.write("".join(a + "\0" for a in shlex.split(os.environ["PYTEST_ARGS"])))'"'"' > "$RUNNER_TEMP/pytest-args.bin"; mapfile -d "" -t ARR < "$RUNNER_TEMP/pytest-args.bin"; show() { printf "<%s>" "$@"; echo; }; '"${2:-$SHOW_OK}" 2>/dev/null); }
same_sh() { # name value expected_argv
  n="$(sh_new "$2")"
  if [ "$n" = "$3" ]; then echo "ok   shlex  $1: $n"; else echo "FAIL shlex $1: got=$n want=$3"; fail=1; fi
}
same_sh k-and '-k "a and b"' "<pre><-k><a and b><post>"
same_sh m-single "-m 'not integration'" "<pre><-m><not integration><post>"
same_sh empty "" "<pre><post>"
same_sh multi-cov "--cov=a --cov=b" "<pre><--cov=a><--cov=b><post>"
same_sh empty-arg '-k ""' "<pre><-k><><post>"
same_sh plugin "-p no:asyncio" "<pre><-p><no:asyncio><post>"
# glob は実際に展開されうるよう、cwd (TMPD) に .txt を作ってから検査する
touch "$TMPD/a.txt" "$TMPD/b.txt"
n="$(sh_new '*.txt')"
if [ "$n" = "<pre><*.txt><post>" ]; then echo "ok   shlex no-glob: $n"; else echo "FAIL shlex glob: $n"; fail=1; fi
# unquote に退行した展開 (引用符なし) では glob が展開され、上の期待値と食い違う
n="$(sh_new '*.txt' "$SHOW_BAD")"
if [ "$n" != "<pre><*.txt><post>" ]; then echo "ok   shlex glob-mutant 検出: $n"; else echo "FAIL shlex glob-mutant が検出されない: $n"; fail=1; fi
n="$(sh_new '$HOME')"
if [ "$n" = '<pre><$HOME><post>' ]; then echo "ok   shlex no-dollar: $n"; else echo "FAIL shlex dollar: $n"; fail=1; fi
# 引用符の不整合は step を落とす(引数を黙って捨てて pytest を走らせない)
if sh_new '-k "not gpu' >/dev/null; then echo "FAIL shlex unbalanced: 失敗しなかった"; fail=1; else echo "ok   shlex unbalanced: 失敗する"; fi
exit $fail
