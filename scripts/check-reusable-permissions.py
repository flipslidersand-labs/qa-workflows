#!/usr/bin/env python3
"""reusable workflow(on: workflow_call)に permissions を置いていないか検査する。

理由: reusable 側に permissions を宣言すると caller の権限を上書きし、組織全体で
startup_failure になった(2026-09-06 の事故)。必要な権限は caller が宣言する。
対象: トップレベルと job レベルの `permissions:`。
許容: 行末に `# allow-permissions: 理由`(理由必須)。
標準ライブラリのみ(runner に PyYAML を要求しない)。on: の 3 形(文字列・配列・dict)は行を読んで判定する。
"""
import re
import sys

ON_KEY = re.compile(r"""^(?:on|"on"|'on')\s*:\s*(.*)$""")   # トップレベルの on:
WC = re.compile(r"""(?<![\w-])["']?workflow_call["']?(?![\w-])""")
WC_ITEM = re.compile(r"""^(?:-\s*)?["']?workflow_call["']?\s*(?::.*)?$""")
TOP = re.compile(r"^permissions:")                   # トップレベル
JOB = re.compile(r"^    permissions:")               # jobs.<id>.permissions(インデント 4)
ALLOW = re.compile(r"#\s*allow-permissions:\s*\S")


def is_reusable(lines):
    """トップレベル on: が workflow_call を含むか。文字列・配列・dict の 3 形(インライン/ブロック)を読む。"""
    for i, l in enumerate(lines):
        m = ON_KEY.match(l)
        if not m:
            continue
        rest = re.sub(r"\s+#.*$", "", m.group(1)).strip()
        if rest:                                    # on: workflow_call / on: [a, workflow_call] / on: {workflow_call: {}}
            return bool(WC.search(rest))
        body = []                                   # ブロック形: 次のトップレベル行までの内容行
        for nxt in lines[i + 1:]:
            if not nxt.strip() or nxt.lstrip().startswith("#"):
                continue
            if not nxt[0].isspace() and not re.match(r"-(\s|$)", nxt):   # インデント 0 のブロック配列は on: の本体
                break
            body.append(nxt)
        if not body:
            return False
        first = min(len(b) - len(b.lstrip()) for b in body)   # on: 直下のインデント(2 とは限らない)
        return any(len(b) - len(b.lstrip()) == first and WC_ITEM.match(re.sub(r"\s+#.*$", "", b.strip())) for b in body)
    return False


def check(path):
    lines = open(path, encoding="utf-8").read().splitlines()
    if not is_reusable(lines):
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
