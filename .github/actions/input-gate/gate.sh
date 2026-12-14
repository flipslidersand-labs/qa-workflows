#!/usr/bin/env bash
# input-gate の判定本体。env: EVENT / PATTERN / TITLE / GITHUB_OUTPUT(未設定なら stdout)
# 迷ったら enforce=true(fail-closed): PR 以外・差分取得失敗・pattern 空。
set -u
out="${GITHUB_OUTPUT:-/dev/stdout}"
enforce=true
if [ "${EVENT:-}" = "pull_request" ]; then
  if [ -z "${PATTERN:-}" ]; then
    echo "::warning title=${TITLE:-gate}::input-pattern が空のため enforce にします"
  elif changed=$(git diff --name-only HEAD^1 HEAD); then
    if printf '%s\n' "$changed" | grep -qE -- "$PATTERN"; then
      enforce=true
    else
      enforce=false
    fi
  else
    echo "::warning title=${TITLE:-gate}::git diff に失敗したため enforce にします(checkout の fetch-depth: 2 が必要)"
  fi
fi
echo "enforce=$enforce" >> "$out"
echo "event=${EVENT:-} enforce=$enforce" >&2
