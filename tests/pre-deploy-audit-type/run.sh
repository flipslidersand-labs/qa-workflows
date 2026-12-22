#!/usr/bin/env bash
# pre-deploy.yml の Validate audit-type step が、未知の audit-type で失敗し、
# 既知の 3 値では成功する(none は job の if でスキップ)ことを確かめる。ツール不要（awk と bash のみ）。
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
wf="$root/.github/workflows/pre-deploy.yml"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# 検査対象 step の run ブロックを取り出す
awk '
  /^      - name: Validate audit-type$/ { in_step = 1; next }
  in_step && /^        run: \|$/ { in_run = 1; next }
  in_run && /^          / { sub(/^          /, ""); print; next }
  in_run && /^$/ { print; next }
  in_run { exit }
' "$wf" > "$tmp/guard.sh"

if [ ! -s "$tmp/guard.sh" ]; then
  echo "FAIL: Validate audit-type step が見つからない" >&2
  exit 1
fi

# job の if と guard step の順序: guard は dependency-audit の最初の step であること
first_step="$(awk '
  /^  dependency-audit:/ { j = 1; next }
  j && /^    steps:/ { s = 1; next }
  j && s && /^      - / { print; exit }
' "$wf")"
if [ "$first_step" != "      - name: Validate audit-type" ]; then
  echo "FAIL: Validate audit-type が dependency-audit の最初の step ではない: $first_step" >&2
  exit 1
fi

fail=0
# none は job の if で job ごとスキップされ、guard step には届かない
if ! awk '/^  dependency-audit:/ { j = 1; next } j && /^    if: inputs\.audit-type != .none.$/ { f = 1; exit } END { exit !f }' "$wf"; then
  echo "FAIL: dependency-audit の if が none をスキップしていない" >&2
  fail=1
fi
for v in trivy pip-audit npm-audit; do
  if ! AUDIT_TYPE="$v" bash "$tmp/guard.sh" > /dev/null 2>&1; then
    echo "FAIL: 既知の値 '$v' が拒否された" >&2
    fail=1
  fi
done
for v in "" trivvy pip_audit NPM-AUDIT "none " "trivy;x"; do
  if out="$(AUDIT_TYPE="$v" bash "$tmp/guard.sh" 2>&1)"; then
    echo "FAIL: 未知の値 '$v' が通った" >&2
    fail=1
  elif ! printf '%s' "$out" | grep -q '^::error::'; then
    echo "FAIL: 未知の値 '$v' で ::error:: が出ていない" >&2
    fail=1
  fi
done

if [ "$fail" -ne 0 ]; then
  exit 1
fi
echo "OK: pre-deploy audit-type guard"
