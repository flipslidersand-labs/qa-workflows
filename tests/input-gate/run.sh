#!/usr/bin/env bash
# input-gate / input-gate-warn の判定を一時 git repo で検証する
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
GATE="$ROOT/.github/actions/input-gate/gate.sh"
WARN="$ROOT/.github/actions/input-gate-warn/warn.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

# base(main) と、PR を想定した merge commit(HEAD^1 = base)を作る
mkrepo() { # dir file-to-change
  git init -q -b main "$1" && cd "$1" || exit 1
  echo a > Cargo.lock; mkdir -p sub; echo a > sub/Cargo.lock; echo a > README.md
  git add Cargo.lock sub/Cargo.lock README.md && git commit -qm base
  git checkout -q -b pr; mkdir -p "$(dirname "$2")"; echo b >> "$2"; git add "$2"; git commit -qm change
  git checkout -q main; git merge -q --no-ff pr -m merge
}
PAT='(^|/)Cargo\.(toml|lock)$|^\.github/workflows/audit\.yml$'
gate() { # name event want pattern
  : > "$T/out"
  EVENT="$2" PATTERN="$4" TITLE=t GITHUB_OUTPUT="$T/out" bash "$GATE" >"$T/log" 2>&1
  got=$(cat "$T/out")
  if [ "$got" = "enforce=$3" ]; then echo "ok   $1"; else echo "FAIL $1: want enforce=$3 got '$got'"; fail=1; fi
}
warned() { # name: 直前の gate が ::warning を出したこと(fail-closed の理由が見える)
  if grep -q '^::warning title=t::' "$T/log"; then echo "ok   $1"; else echo "FAIL $1: no warning"; fail=1; fi
}
(mkrepo "$T/in" Cargo.lock >/dev/null; cd "$T/in"
  gate pr-input-changed          pull_request true  "$PAT"
  gate push-always               push         true  "$PAT"
  gate schedule-always           schedule     true  "$PAT"
  gate dispatch-always           workflow_dispatch true "$PAT"
  gate empty-pattern-failclosed  pull_request true  ""; warned empty-pattern-warns
) || fail=1
(mkrepo "$T/nested" sub/Cargo.lock >/dev/null; cd "$T/nested"
  gate pr-nested-input-changed   pull_request true  "$PAT"
) || fail=1
(mkrepo "$T/other" README.md >/dev/null; cd "$T/other"
  gate pr-input-untouched        pull_request false "$PAT"
  gate pr-untouched-but-push     push         true  "$PAT"
  gate lookalike-not-matched     pull_request false '(^|/)Cargo\.lockx$'
) || fail=1
(mkrepo "$T/self" .github/workflows/audit.yml >/dev/null; cd "$T/self"
  gate pr-own-workflow-changed   pull_request true  "$PAT"
) || fail=1
# 浅い履歴(HEAD^1 が無い)は fail-closed
(git init -q -b main "$T/shallow" && cd "$T/shallow" && echo a > README.md && git add README.md && git commit -qm one
  gate no-parent-failclosed      pull_request true  "$PAT"; warned no-parent-warns
) || fail=1

warn() { # name enforce outcome want(yes|no)
  got=$(ENFORCE="$2" OUTCOME="$3" TITLE=audit BRANCH=main GITHUB_STEP_SUMMARY=/dev/stdout bash "$WARN" 2>&1)
  case "$4:$got" in
    yes:*"::warning title=audit::"*"### audit"*) echo "ok   $1" ;;
    no:) echo "ok   $1" ;;
    *) echo "FAIL $1: want=$4 got '$got'"; fail=1 ;;
  esac
}
warn warn-when-soft-failure   false failure yes
warn silent-when-enforced     true  failure no
warn silent-when-success      false success no
warn silent-when-skipped      false skipped no
exit $fail
