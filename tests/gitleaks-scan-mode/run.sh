#!/usr/bin/env bash
# gitleaks.yml の "Run betterleaks" step を、同じ run: 本文のまま使い捨て git リポに対して実行し、
# scan-mode=dir は履歴の途中で消えた秘密を見逃し、git は検出することを確かめる(#164)。
# betterleaks は PATH か BETTERLEAKS_BIN から使う。無ければ SKIP ではなく FAIL にする
# (CI では lint.yml が版固定で導入する)。秘密の値は実行時に組み立て、リポには置かない。
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
W="$ROOT/.github/workflows/gitleaks.yml"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
GLBIN="${BETTERLEAKS_BIN:-$(command -v betterleaks || true)}"
[ -n "$GLBIN" ] && [ -x "$GLBIN" ] || { echo "FAIL betterleaks が無い(BETTERLEAKS_BIN か PATH)"; exit 1; }
python3 -c 'import yaml' 2>/dev/null || { echo "FAIL python3 に pyyaml が無い(lint.yml の venv か pip install pyyaml)"; exit 1; }
python3 -I - "$W" "$T" <<'PY' || { echo "FAIL extract"; exit 1; }
import sys, yaml
steps = yaml.safe_load(open(sys.argv[1]))["jobs"]["gitleaks"]["steps"]
s = next(x for x in steps if x.get("name") == "Run betterleaks")
open(f"{sys.argv[2]}/scan.sh", "w").write(s["run"])
PY
mkdir -p "$T/rt/betterleaks"; ln -s "$GLBIN" "$T/rt/betterleaks/betterleaks"

R="$T/repo"; mkdir "$R"
g() { git -C "$R" -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false "$@"; }
g init -q -b main
echo base > "$R/a.txt"; g add a.txt; g commit -q -m base
BASE="$(g rev-parse HEAD)"
SECRET="AKIA$(printf 'QYLPMTMS')$(printf 'XQNDJZRB')"
echo "aws_access_key_id = $SECRET" > "$R/leak.txt"; g add leak.txt; g commit -q -m add-secret
g rm -q leak.txt; g commit -q -m remove-secret
HEAD="$(g rev-parse HEAD)"
ZERO=0000000000000000000000000000000000000000

fail=0
# run <name> <want_rc> <MODE> <EVENT> <FROM> <TO> [FAIL_ON_DETECT]
run() {
  n="$1"; want="$2"; mode="$3"; ev="$4"; from="$5"; to="$6"; fod="${7:-true}"
  out="$(cd "$R" && env RUNNER_TEMP="$T/rt" FAIL_ON_DETECT="$fod" CONFIDENCE="${CONFIDENCE:-medium}" SCAN_MODE="$mode" EVENT_NAME="$ev" \
    PR_BASE_SHA="$from" PR_HEAD_SHA="$to" PUSH_BEFORE_SHA="$from" PUSH_AFTER_SHA="$to" bash -e "$T/scan.sh" 2>&1)"; rc=$?
  if [ "$rc" = "$want" ]; then echo "ok   $n"; else echo "FAIL $n: expected rc=$want got $rc"; echo "$out" | tail -5; fail=1; fi
  LAST="$out"
}
run dir-misses-removed-secret   0 dir pull_request "$BASE" "$HEAD"
run git-pr-detects              1 git pull_request "$BASE" "$HEAD"
run git-push-detects            1 git push         "$BASE" "$HEAD"
run git-new-branch-full-scan    1 git push         "$ZERO" "$HEAD"
case "$LAST" in *"全履歴"*) echo "ok   new-branch-notice";; *) echo "FAIL new-branch-notice"; fail=1;; esac
run git-unknown-range-full-scan 1 git push "1111111111111111111111111111111111111111" "$HEAD"
run git-empty-before-full-scan  1 git workflow_dispatch "" "$HEAD"
run git-range-after-removal-clean 0 git push "$HEAD" "$HEAD"
run git-fail-on-detect-false    0 git pull_request "$BASE" "$HEAD" false
case "$LAST" in *"::warning::fail-on-detect=false"*) echo "ok   warning-emitted";; *) echo "FAIL warning-emitted"; fail=1;; esac
run invalid-mode                1 history pull_request "$BASE" "$HEAD"
case "$LAST" in *"::error::scan-mode"*) echo "ok   invalid-mode-error";; *) echo "FAIL invalid-mode-error"; fail=1;; esac
exit $fail
