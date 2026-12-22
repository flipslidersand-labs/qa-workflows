#!/usr/bin/env bash
# python-test.yml と reviewdog-python.yml の ruff rev 抜き出し部(BEGIN/END ruff-rev-extract 区間)を取り出して検証する (#96, #168)
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
fail=0
extract_py() { # yml out
  # 区間内の python ヒアドキュメント本体(インデント10を除去)
  awk '/^ *PY$/{f=0} f{sub(/^          /,""); print} /<<.PY.$/{f=1}' "$1" > "$2"
}
check() { # name expected config-content
  printf '%s' "$3" > "$TMP/cfg.yaml"
  got="$(python3 "$TMP/extract.py" "$TMP/cfg.yaml")"
  if [ "$got" = "$2" ]; then echo "ok   $1"; else echo "FAIL $1: expected '$2' got '$got'"; fail=1; fi
}
for name in python-test reviewdog-python; do
  YML="$ROOT/.github/workflows/$name.yml"
  extract_py "$YML" "$TMP/extract.py"
  [ -s "$TMP/extract.py" ] || { echo "FAIL: $name: 抜き出しロジックが見つからない"; exit 1; }
  # 2 つの workflow の抜き出しロジックは同一でなければならない
  if [ "$name" = python-test ]; then cp "$TMP/extract.py" "$TMP/extract.ref.py"
  elif cmp -s "$TMP/extract.py" "$TMP/extract.ref.py"; then echo "ok   $name: python-test.yml と同じ抜き出しロジック"
  else echo "FAIL $name: python-test.yml と抜き出しロジックが違う"; fail=1; fi
  check "$name normal" "0.16.10" $'repos:\n  - repo: https://github.com/astral-sh/ruff-pre-commit\n    rev: v0.16.10\n    hooks:\n      - id: ruff\n'
  check "$name quoted-comment" "0.15.18" $'repos:\n- repo: https://github.com/astral-sh/ruff-pre-commit\n  rev: "v0.15.18"  # pin\n'
  check "$name no-v" "0.6.9" $'repos:\n  - repo: https://github.com/astral-sh/ruff-pre-commit\n    rev: 0.6.9\n'
  check "$name no-ruff" "" $'repos:\n  - repo: https://github.com/pre-commit/pre-commit-hooks\n    rev: v4.6.0\n    hooks:\n      - id: end-of-file-fixer\n'
  check "$name empty-file" "" ""
  check "$name mixed-ruff-last" "0.16.10" $'repos:\n  - repo: https://github.com/pre-commit/pre-commit-hooks\n    rev: v4.6.0\n  - repo: https://github.com/gitleaks/gitleaks\n    rev: v8.18.0\n  - repo: https://github.com/astral-sh/ruff-pre-commit\n    rev: v0.16.10\n'
  check "$name mixed-ruff-first" "0.16.10" $'repos:\n  - repo: https://github.com/astral-sh/ruff-pre-commit\n    rev: v0.16.10\n  - repo: https://github.com/pre-commit/pre-commit-hooks\n    rev: v4.6.0\n'
  check "$name ruff-no-rev-then-other" "" $'repos:\n  - repo: https://github.com/astral-sh/ruff-pre-commit\n    hooks:\n      - id: ruff\n  - repo: https://github.com/pre-commit/pre-commit-hooks\n    rev: v4.6.0\n'
done
# fallback 版の一致(両 workflow で同じ版)
a="$(grep -o 'RUFF_SPEC="ruff==[^"]*"' "$ROOT/.github/workflows/python-test.yml" | head -n1)"
b="$(grep -o 'RUFF_SPEC="ruff==[^"]*"' "$ROOT/.github/workflows/reviewdog-python.yml" | head -n1)"
if [ -n "$a" ] && [ "$a" = "$b" ]; then echo "ok   fallback 版が両 workflow で一致"; else echo "FAIL fallback 版が不一致: '$a' vs '$b'"; fail=1; fi
exit $fail
