#!/usr/bin/env bash
# pr-title.yml が出す修正コマンド(gh pr edit)が、悪意あるタイトルでもシェルに展開されず、
# 貼り付けて実行するとタイトルがそのまま引数になることを検査する。
# 展開させないことが検査対象なので、タイトルは単引用符で渡す
# shellcheck disable=SC2016,SC1003
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WF="$ROOT/.github/workflows/pr-title.yml"
fail=0
TMPD="$(mktemp -d)"; trap 'rm -rf "$TMPD"' EXIT

# workflow の run: ブロックを取り出す(10 桁インデントを外す)
awk '/^        run: \|$/ {on=1; next} on {sub(/^          /, ""); print}' "$WF" > "$TMPD/step.sh"
if ! [ -s "$TMPD/step.sh" ]; then echo "FAIL run ブロックを取り出せない"; exit 1; fi

check() { # name title
  local name="$1" title="$2" out cmd got want
  : > "$TMPD/summary"
  out="$(PR_TITLE="$title" PR_NUMBER=7 ALLOWED_TYPES="feat fix chore" GITHUB_STEP_SUMMARY="$TMPD/summary" bash "$TMPD/step.sh" 2>&1)"
  cmd="$(printf '%s\n' "$out" | awk '/^修正コマンド:$/ {getline; sub(/^  /, ""); print; exit}')"
  if [ -z "$cmd" ]; then echo "FAIL $name: 修正コマンドが出ていない"; fail=1; return; fi
  if ! grep -qF -- "$cmd" "$TMPD/summary"; then echo "FAIL $name: Summary のコマンドがログと違う"; fail=1; return; fi
  # 貼り付けて実行したのと同じ形で評価する(gh は引数を <> で囲んで出す関数に置換)
  got="$(cd "$TMPD" && bash -c 'gh() { printf "<%s>" "$@"; }; '"$cmd")"
  want="<pr><edit><7><--title><chore: $title>"
  if [ "$got" = "$want" ]; then echo "ok   $name"; else echo "FAIL $name: got=$got want=$want"; fail=1; fi
}

check dollar-paren 'update deps $(touch pwned)'
check backtick 'update deps `touch pwned`'
check trailing-backslash 'update deps \'
check double-quote 'say "hi"'
check single-quote "it's here"
check dollar-var 'use $HOME'
if [ -e "$TMPD/pwned" ]; then echo "FAIL コマンド置換が実行された"; fail=1; fi
exit $fail
