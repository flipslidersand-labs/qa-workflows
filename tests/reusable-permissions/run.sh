#!/usr/bin/env bash
# scripts/check-reusable-permissions.py を固定データで検証する
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
S="$ROOT/scripts/check-reusable-permissions.py"; F="$ROOT/tests/reusable-permissions/fixtures"
fail=0
check() { # name expected_rc files...
  n="$1"; want="$2"; shift 2
  python3 "$S" "$@" >/dev/null 2>&1; rc=$?
  if [ "$rc" = "$want" ]; then echo "ok   $n"; else echo "FAIL $n: expected rc=$want got $rc"; fail=1; fi
}
check no-permissions-ok   0 "$F/ok-reusable.yml"
check top-level-detected  1 "$F/bad-top.yml"
check job-level-detected  1 "$F/bad-job.yml"
check allowed-passes      0 "$F/allowed.yml"
check empty-reason-fails  1 "$F/bad-empty-reason.yml"
check non-reusable-ignored 0 "$F/non-reusable.yml"
check mixed-fails         1 "$F/ok-reusable.yml" "$F/bad-job.yml"
# 実際の workflow は 0 件
check repo-workflows      0 "$ROOT"/.github/workflows/*.yml
exit $fail
