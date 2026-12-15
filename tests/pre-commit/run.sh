#!/usr/bin/env bash
# pre-commit.yml の実行 step が repo: local の失敗フックで落ち、成功フックで通ることを確かめる (#166)。
# 実行コマンドは workflow から抜き出す(workflow を書き換えるとここも追随する)。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WF="$ROOT/.github/workflows/pre-commit.yml"

if ! command -v pre-commit >/dev/null 2>&1; then
  echo "SKIP: pre-commit not installed"
  exit 0
fi

CMD="$(grep -E '^\s+run: pre-commit run ' "$WF" | head -n1 | sed -E 's/^\s+run: //')"
[ -n "$CMD" ] || { echo "FAIL: run command not found in pre-commit.yml"; exit 1; }
echo "command: $CMD"

# 版固定(==)が入っていること
grep -qE 'pre-commit==[0-9]+\.[0-9]+\.[0-9]+' "$WF" || { echo "FAIL: pre-commit not pinned with =="; exit 1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
mkdir -p "$HOME"

mk_repo() { # $1=dir $2=hook entry
  mkdir -p "$1"
  git -C "$1" init -q
  git -C "$1" config user.email t@example.com
  git -C "$1" config user.name t
  printf 'x\n' > "$1/a.txt"
  cat > "$1/.pre-commit-config.yaml" <<EOF
repos:
  - repo: local
    hooks:
      - id: probe
        name: probe
        language: system
        entry: "$2"
        pass_filenames: false
        always_run: true
EOF
  git -C "$1" add a.txt .pre-commit-config.yaml
}

fail=0

mk_repo "$TMP/bad" "false"
if (cd "$TMP/bad" && bash -c "$CMD" >"$TMP/bad.log" 2>&1); then
  echo "FAIL: failing hook did not fail the job"; fail=1
elif ! grep -q 'probe.*Failed' "$TMP/bad.log"; then
  echo "FAIL: job failed but not because the hook failed"; cat "$TMP/bad.log"; fail=1
else
  echo "ok: failing hook fails the job"
fi

mk_repo "$TMP/good" "true"
if (cd "$TMP/good" && bash -c "$CMD" >"$TMP/good.log" 2>&1); then
  echo "ok: passing hook passes"
else
  echo "FAIL: passing hook failed"; cat "$TMP/good.log"; fail=1
fi

exit "$fail"
