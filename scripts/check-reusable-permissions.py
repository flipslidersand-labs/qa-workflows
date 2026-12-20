#!/usr/bin/env python3
"""reusable workflow(on: workflow_call)に permissions を置いていないか検査する。
理由: reusable 側に permissions を宣言すると caller の権限を上書きし、組織全体で
startup_failure になった(2026-09-06 の事故)。必要な権限は caller が宣言する。
対象: トップレベルと job レベルの `permissions:`。
許容: キーと同じ行の末尾に `# allow-permissions: 理由`(理由必須)。
PyYAML(yaml.compose のノード)で判定する。字下げ・フロー/ブロック・引用符の書き方に依存しない。
"""
import re
import sys

import yaml

ALLOW = re.compile(r"#\s*allow-permissions:\s*\S")


def _get(mapping, name):
    """MappingNode から scalar キー name の (キーノード, 値ノード) を返す。無ければ None。"""
    if not isinstance(mapping, yaml.MappingNode):
        return None
    for k, v in mapping.value:
        if isinstance(k, yaml.ScalarNode) and k.value == name:
            return k, v
    return None


def is_reusable(root):
    """トップレベル on: が workflow_call を含むか。文字列・配列・dict の 3 形を読む。"""
    on = _get(root, "on")
    if on is None:
        return False
    node = on[1]
    if isinstance(node, yaml.ScalarNode):
        return node.value == "workflow_call"
    if isinstance(node, yaml.SequenceNode):
        return any(isinstance(i, yaml.ScalarNode) and i.value == "workflow_call" for i in node.value)
    return _get(node, "workflow_call") is not None


def check(path):
    text = open(path, encoding="utf-8").read()
    try:
        root = yaml.compose(text)
    except yaml.YAMLError as e:
        return [f"{path}: YAML を解析できない: {str(e).splitlines()[0] if str(e) else e}"]
    if root is None or not is_reusable(root):
        return []
    lines = text.splitlines()
    keys = []
    top = _get(root, "permissions")
    if top:
        keys.append(top[0])
    jobs = _get(root, "jobs")
    if jobs and isinstance(jobs[1], yaml.MappingNode):
        for _, job in jobs[1].value:
            p = _get(job, "permissions")
            if p:
                keys.append(p[0])
    bad = []
    for k in keys:
        n = k.start_mark.line
        if not ALLOW.search(lines[n]):
            bad.append(f"{path}:{n + 1}: reusable workflow に permissions を置かない(caller で宣言する)。例外は行末に `# allow-permissions: 理由`")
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
