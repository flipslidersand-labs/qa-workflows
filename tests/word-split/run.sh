#!/usr/bin/env bash
# word-splitting 前提 input の「直展開(旧)」と「read -r -a 配列展開(新)」で
# 実行コマンド(argv)が同一になることを比較する (#83 第2段)。
# 差が出る想定のケースは DIFF として明示し、期待どおり差が出ていることを確認する。
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WF="$ROOT/.github/workflows"
fail=0
# 旧: 値が run: にソースとして直展開される (引用符・glob を shell が解釈)
old() { (cd "$TMPD" && bash -c 'show() { printf "<%s>" "$@"; echo; }; show pre '"$1"' post'); }
# 新: env 経由 + read -r -a + "${ARR[@]}"
new() { (cd "$TMPD" && V="$1" bash -c 'read -r -a ARR <<< "$V"; show() { printf "<%s>" "$@"; echo; }; show pre "${ARR[@]}" post'); }
TMPD="$(mktemp -d)"; trap 'rm -rf "$TMPD"' EXIT
touch "$TMPD/a.txt" "$TMPD/b.txt"
same() { # name value
  o="$(old "$2")"; n="$(new "$2")"
  if [ "$o" = "$n" ]; then echo "ok   same  $1: $n"; else echo "FAIL $1: old=$o new=$n"; fail=1; fi
}
differs() { # name value  (差が出ることが期待値)
  o="$(old "$2")"; n="$(new "$2")"
  if [ "$o" != "$n" ]; then echo "ok   DIFF  $1: old=$o new=$n"; else echo "FAIL $1: 差が出る想定なのに同一: $o"; fail=1; fi
}
same empty ""
same single "-v"
same go-flags "-race -timeout 60s"
same multi-cov "--cov=scripts --cov=experiments --cov=e5svc"
same cargo-scope "-p trace-nest -p trace-nest-common --all-targets"
same deny "clippy::correctness"
same deps "libssl-dev pkg-config"
same extra-spaces "  -v    -x  "
differs quoted-k '-k "a and b"'
differs quoted-m "-m 'not integration'"
differs glob "*.txt"
differs dollar '$HOME'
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
# 新方式(shlex)と旧(shell 解釈)の argv 一致。glob/$ は展開されない(DIFF)
sh_old() { old "$1"; }
chk python-test.yml '> "$RUNNER_TEMP/pytest-args.bin"'
# workflow と同じく bash -e・一時ファイル経由(shlex の失敗で step が落ちる)
sh_new() { (cd "$TMPD" && PYTEST_ARGS="$1" RUNNER_TEMP="$TMPD" bash -e -c 'python3 -c '"'"'import os,shlex,sys; sys.stdout.write("".join(a + "\0" for a in shlex.split(os.environ["PYTEST_ARGS"])))'"'"' > "$RUNNER_TEMP/pytest-args.bin"; mapfile -d "" -t ARR < "$RUNNER_TEMP/pytest-args.bin"; show() { printf "<%s>" "$@"; echo; }; show pre ${ARR[@]+"${ARR[@]}"} post' 2>/dev/null); }
same_sh() {
  o="$(sh_old "$2")"; n="$(sh_new "$2")"
  if [ "$o" = "$n" ]; then echo "ok   shlex same  $1: $n"; else echo "FAIL shlex $1: old=$o new=$n"; fail=1; fi
}
same_sh k-and '-k "a and b"'
same_sh m-single "-m 'not integration'"
same_sh empty ""
same_sh multi-cov "--cov=a --cov=b"
same_sh empty-arg '-k ""'
same_sh plugin "-p no:asyncio"
n="$(sh_new '*.txt')"
if [ "$n" = "<pre><*.txt><post>" ]; then echo "ok   shlex no-glob: $n"; else echo "FAIL shlex glob: $n"; fail=1; fi
n="$(sh_new '$HOME')"
if [ "$n" = '<pre><$HOME><post>' ]; then echo "ok   shlex no-dollar: $n"; else echo "FAIL shlex dollar: $n"; fail=1; fi
# 引用符の不整合は step を落とす(引数を黙って捨てて pytest を走らせない)
if sh_new '-k "not gpu' >/dev/null; then echo "FAIL shlex unbalanced: 失敗しなかった"; fail=1; else echo "ok   shlex unbalanced: 失敗する"; fi
exit $fail
