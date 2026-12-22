#!/usr/bin/env bash
# python-test.yml の型検査 step(Set up type checker / Type check)を、同じ run: 本文のまま
# 型エラー入り fixture に対して実行し、block/warn/未導入/不正値の挙動を検証する。
# pyright が PATH に無い環境では、導入が要るケースは skip する(CI=true のときは skip せず失敗する)。
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
W="$ROOT/.github/workflows/python-test.yml"; FX="$ROOT/tests/type-check/fixture"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
python3 -c 'import yaml' 2>/dev/null || { echo "FAIL python3 に pyyaml が無い(lint.yml の venv か pip install pyyaml)"; exit 1; }
python3 -I - "$W" "$T" <<'PY' || { echo "FAIL extract"; exit 1; }
import sys, yaml
steps = yaml.safe_load(open(sys.argv[1]))["jobs"]["test"]["steps"]
for name, f in (("Set up type checker", "setup.sh"), ("Type check", "check.sh")):
    s = next(x for x in steps if x.get("name") == name)
    open(f"{sys.argv[2]}/{f}", "w").write(s["run"])
PY
fail=0
# run <name> <want_rc> <TOOL> <MODE> [PATHS]  (setup → check の順。setup が落ちたらそこで終わり)
run() {
  n="$1"; want="$2"; tool="$3"; mode="$4"; paths="${5-}"
  out="$(cd "$FX" && export TOOL="$tool" MODE="$mode" PATHS="$paths" TOOL_VERSION="" GITHUB_STEP_SUMMARY="$T/summary"
    bash -e "$T/setup.sh" && bash -e "$T/check.sh")" ; rc=$?
  if [ "$rc" = "$want" ]; then echo "ok   $n"; else echo "FAIL $n: expected rc=$want got $rc"; echo "$out" | tail -5; fail=1; fi
  LAST="$out"
}
run invalid-tool        2 foo     block
run invalid-mode        2 pyright strict
run not-installed       2 mypy    block   # mypy は PATH に無い前提
if pyright --version >/dev/null 2>&1; then
  run block-fails       1 pyright block   bad.py
  run warn-green        0 pyright warn    bad.py
  case "$LAST" in *"::warning title=type-check"*) echo "ok   warn-emits-warning";; *) echo "FAIL warn-emits-warning"; fail=1;; esac
  grep -q 'warn モード' "$T/summary" && echo "ok   warn-writes-summary" || { echo "FAIL warn-writes-summary"; fail=1; }
  run empty-paths-use-config-warn 0 pyright warn       # 対象空 = 設定(include)に任せる。型エラー→warn で緑
  run missing-path-fails-in-warn  4 pyright warn nonexistent.py  # 設定/引数ミス(rc>=2)は warn でも落ちる
else
  # CI では skip を許さない(lint.yml が版固定で入れる)。黙って緑にならないようにする。
  if [ "${CI:-}" = "true" ]; then
    echo "FAIL pyright not on PATH in CI (pyright のケースが走らない)"; fail=1
  else
    echo "skip pyright cases (pyright not on PATH)"
  fi
fi
exit $fail
