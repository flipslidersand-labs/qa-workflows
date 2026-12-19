#!/usr/bin/env bash
# zizmor.yml の unpinned-uses の policy が意図どおりに効くことを検査する(P7)。
# 期待: 検出されるのは「gitleaks の @main」と「第三者 action のタグ参照」の 2 件だけ。
#   通る: qa-workflows の他の reusable の @main / gitleaks の SHA 固定 / 公式 actions/* のタグ / 第三者の SHA 固定
# zizmor の版上げで policy の意味が変わっても、ここで気づく。zizmor が無い環境では skip。
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
command -v zizmor >/dev/null 2>&1 || { echo "skip: zizmor が無い"; exit 0; }
# 本番と同じフラグ(--min-severity など)で回すため、scripts/run-zizmor.sh 経由で実行する。色は NO_COLOR で切る
out="$(NO_COLOR=1 bash "$ROOT/scripts/run-zizmor.sh" "$ROOT/tests/zizmor-policy/fixture/.github/workflows" 2>&1)"
# 他の audit(artipacked など)の指摘に同じ行が文脈で出るので、unpinned-uses の指摘ブロックだけを見る
out="$(printf '%s\n' "$out" | awk '/^(error|warning|note|info)\[/{p=($0 ~ /unpinned-uses/)} p')"
fail=0
# 出力が空(色の制御文字などで見出しが拾えない)と、「通る」側のケースが空振りで通ってしまう。検出が 0 件なら失敗にする
if [ -z "$out" ]; then echo "FAIL unpinned-uses の指摘が 1 件も取れない(出力の形式が変わった?)"; exit 1; fi
chk() { # 名前 検索語 期待(yes/no)
  if printf '%s\n' "$out" | grep -qF -- "$2"; then got=yes; else got=no; fi
  if [ "$got" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 (検出=$got 期待=$3)"; fail=1; fi
}
chk "gitleaks@main は検出"            "gitleaks.yml@main" yes
chk "第三者のタグ参照は検出"           "someorg/third-party@v1" yes
chk "qa-workflows の他 reusable @main は通る" "python-test.yml@main" no
chk "gitleaks の SHA 固定は通る"       "gitleaks.yml@6025fa78" no
chk "公式 actions/* のタグは通る"      "actions/checkout@v7" no
chk "第三者の SHA 固定は通る"          "someorg/pinned@3d3c42e5" no
exit $fail
