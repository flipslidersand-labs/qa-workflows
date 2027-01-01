#!/usr/bin/env bash
# 言語の理由: 既存の tests/*/run.sh と同じく lint が置くだけで走らせる形にし、YAML を pyyaml で読む。
# python-test.yml の coverage artifact の送信が、1 回の接続失敗では job を赤にせず、
# 2 回続けて失敗すれば赤にする形になっていることを検査する (#336)。
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
W="$ROOT/.github/workflows/python-test.yml"
python3 -c 'import yaml' 2>/dev/null || { echo "FAIL python3 に pyyaml が無い(lint.yml の venv か pip install pyyaml)"; exit 1; }
python3 -I - "$W" <<'PY'
import sys, yaml

steps = yaml.safe_load(open(sys.argv[1], encoding="utf-8"))["jobs"]["test"]["steps"]
fail = 0


def check(name, cond):
    global fail
    print(("ok   " if cond else "FAIL ") + name)
    fail |= not cond


up = [i for i, s in enumerate(steps) if str(s.get("uses", "")).startswith("actions/upload-artifact@")]
check("送信の step が 2 つ(本体と流し直し)", len(up) == 2)
if len(up) == 2:
    first, retry = steps[up[0]], steps[up[1]]
    cond = "steps.%s.outcome == 'failure'" % first.get("id")
    check("本体は id を持つ", bool(first.get("id")))
    check("本体の失敗だけでは job を落とさない", first.get("continue-on-error") is True)
    check("流し直しは本体が失敗したときだけ", cond in str(retry.get("if", "")))
    check("流し直しの失敗は job を落とす", "continue-on-error" not in retry)
    check("流し直しは本体と同じ版・同じ入力", (first.get("uses"), first.get("with")) == (retry.get("uses"), retry.get("with")))
    wait = [s for s in steps[up[0] + 1 : up[1]] if "sleep" in str(s.get("run", ""))]
    check("流し直しの前に、失敗したときだけ待つ", len(wait) == 1 and cond in str(wait[0].get("if", "")))
sys.exit(fail)
PY
