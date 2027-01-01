#!/usr/bin/env bash
# 言語の理由: 既存の tests/*/run.sh と同じく lint が置くだけで走らせる形にし、YAML を pyyaml で読む。
# go-test / python-test / rust-test の coverage artifact の送信が、1 回の接続失敗では job を赤にせず、
# 2 回続けて失敗すれば赤にする形になっていることを検査する (#336, #338)。
# 流し直しに overwrite: true があることも検査する。この検査は YAML の形を読むだけで、流し直しは実行しない。
# overwrite で 1 回目の失敗の後の名前の衝突(finalize の前後とも)を避けられるかは確かめていない (#340)。
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
D="$ROOT/.github/workflows"
python3 -c 'import yaml' 2>/dev/null || { echo "FAIL python3 に pyyaml が無い(lint.yml の venv か pip install pyyaml)"; exit 1; }
python3 -I - "$D/go-test.yml" "$D/python-test.yml" "$D/rust-test.yml" <<'PY'
import os, sys, yaml

fail = 0


def check(name, cond):
    global fail
    print(("ok   " if cond else "FAIL ") + label + ": " + name)
    fail |= not cond


for path in sys.argv[1:]:
    label = os.path.basename(path)
    steps = yaml.safe_load(open(path, encoding="utf-8"))["jobs"]["test"]["steps"]
    up = [i for i, s in enumerate(steps) if str(s.get("uses", "")).startswith("actions/upload-artifact@")]
    check("送信の step が 2 つ(本体と流し直し)", len(up) == 2)
    if len(up) != 2:
        continue
    first, retry = steps[up[0]], steps[up[1]]
    cond = "steps.%s.outcome == 'failure'" % first.get("id")
    # 本体の if に流し直し用の条件を足した形が、待ちと流し直しの if。
    base = str(first.get("if", "")).removeprefix("${{").removesuffix("}}").strip()
    want = "${{ %s && %s }}" % (base, cond)
    check("本体は id を持つ", bool(first.get("id")))
    check("本体の失敗だけでは job を落とさない", first.get("continue-on-error") is True)
    check("本体は overwrite しない(同名の呼び出しを黙って上書きしない)", "overwrite" not in first.get("with", {}))
    check("流し直しは本体が失敗したときだけ", retry.get("if") == want)
    check("流し直しの失敗は job を落とす", "continue-on-error" not in retry)
    check(
        "流し直しは本体と同じ版・同じ入力 + overwrite",
        (retry.get("uses"), retry.get("with")) == (first.get("uses"), {**first.get("with", {}), "overwrite": True}),
    )
    wait = [s for s in steps[up[0] + 1 : up[1]] if "sleep" in str(s.get("run", ""))]
    check("流し直しの前に、失敗したときだけ待つ", len(wait) == 1 and wait[0].get("if") == want)
sys.exit(fail)
PY
