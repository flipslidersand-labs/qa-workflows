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
check job-indent4-detected 1 "$F/bad-job-indent4.yml"
check allowed-passes     0 "$F/allowed.yml"
check empty-reason-fails  1 "$F/bad-empty-reason.yml"
check non-reusable-ignored 0 "$F/non-reusable.yml"
check mixed-fails         1 "$F/ok-reusable.yml" "$F/bad-job.yml"
# on: の書き方違い(文字列・配列・dict・インデント 4・引用符)でも reusable として検査される(固定データは tmp に作る)
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mk() { # name on-block...  (permissions を持つ reusable を作る)
  n="$1"; shift
  { printf '%s\n' "$@"; printf 'permissions:\n  contents: read\njobs:\n  j:\n    runs-on: x\n    steps: []\n'; } > "$T/$n.yml"
}
mk on-string 'on: workflow_call'
mk on-array 'on: [push, workflow_call]'
mk on-array-block 'on:' '  - push' '  - workflow_call'
mk on-dict-inline 'on: {workflow_call: {}}'
mk on-indent4 'on:' '    workflow_call:' '        inputs: {}'
mk on-quoted '"on":' "  'workflow_call':"
mk on-array-block-indent0 'on:' '- push' '- workflow_call'
mk on-array-block-comment 'on:' '  - push' '  - workflow_call # コメント'
mk on-dict-comment 'on:' '  workflow_call: # コメント'
for n in on-string on-array on-array-block on-dict-inline on-indent4 on-quoted on-array-block-indent0 on-array-block-comment on-dict-comment; do
  check "form-$n-detected" 1 "$T/$n.yml"
done
mk not-reusable 'on:' '  push:' '    branches: [workflow_call_x]'
check not-reusable-ignored 0 "$T/not-reusable.yml"
mk not-reusable-str 'on: push'
check not-reusable-string-ignored 0 "$T/not-reusable-str.yml"
# 実際の workflow は 0 件
check repo-workflows      0 "$ROOT"/.github/workflows/*.yml
exit $fail
