#!/usr/bin/env python3
"""reusable workflow(on: workflow_call)に permissions を置いていないか検査する。

理由: reusable 側に permissions を宣言すると caller の権限を上書きし、組織全体で
startup_failure になった(2026-09-06 の事故)。必要な権限は caller が宣言する。
対象: トップレベルと job レベルの `permissions:`。
許容: 行末に `# allow-permissions: 理由`(理由必須)。
標準ライブラリのみ(runner に PyYAML を要求しない)。
"""
import re
import sys

TRIGGER = re.compile(r"^  workflow_call:")          # on: 配下のキー(インデント 2)
TOP = re.compile(r"^permissions:")                   # トップレベル
JOB = re.compile(r"^    permissions:")               # jobs.<id>.permissions(インデント 4)
ALLOW = re.compile(r"#\s*allow-permissions:\s*\S")


def check(path):
    lines = open(path, encoding="utf-8").read().splitlines()
    if not any(TRIGGER.match(l) for l in lines):
        return []
    bad = []
    for n, l in enumerate(lines, 1):
        if (TOP.match(l) or JOB.match(l)) and not ALLOW.search(l):
            bad.append(f"{path}:{n}: reusable workflow に permissions を置かない(caller で宣言する)。例外は行末に `# allow-permissions: 理由`")
    return bad


def main(argv):
    bad = [m for p in argv for m in check(p)]
    for m in bad:
        print(m)
    if bad:
        return 1
    print(f"ok: reusable workflow に未許可の permissions なし ({len(argv)} files)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
