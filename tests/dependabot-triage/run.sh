#!/usr/bin/env bash
# dependabot-auto-merge.yml(triage)のラベル付けを固定データでテストする(#322)。
# 判定本体はワークフローから直接取り出す（テストした物 = 動く物）。
# 言語の理由: 判定本体が workflow 内の bash で、lint.yml が tests/*/run*.sh を自動で回すため。
# 実行: bash tests/dependabot-triage/run.sh   （追加ツール不要）
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
wf="$here/../../.github/workflows/dependabot-auto-merge.yml"

# TRIAGE_LABEL_BEGIN の次の行から TRIAGE_LABEL_END の前の行まで
LABEL_SH="$(awk '/# TRIAGE_LABEL_BEGIN/{f=1; next} /# TRIAGE_LABEL_END/{exit} f' "$wf")"
[ -n "$LABEL_SH" ] || { echo "ラベル付けの本体をワークフローから取り出せない" >&2; exit 2; }

# gh の代わり: 付けようとしたラベルと外そうとしたラベルを 1 行で出す。外す方は先頭に "-" を付ける
# （gh pr edit <url> --add-label a --remove-label b → "a -b"）
stub="$(mktemp -d)"
trap 'rm -rf "$stub"' EXIT
cat >"$stub/gh" <<'SH'
#!/usr/bin/env bash
out=()
while [ "$#" -gt 0 ]; do
  if [ "$1" = "--add-label" ]; then out+=("${2#dependabot/}"); shift
  elif [ "$1" = "--remove-label" ]; then out+=("-${2#dependabot/}"); shift; fi
  shift
done
echo "${out[*]}"
SH
chmod +x "$stub/gh"

M=version-update:semver-minor
P=version-update:semver-patch
J=version-update:semver-major
fail=0

# check <名前> <期待ラベル(dependabot/ を除く。空白区切り。外す方は先頭に "-"。無しは "")> <security> <update-type> <new-version> <DEP_TYPES> <DEP_VERSIONS> [DEP_GROUP] [CUR_LABELS]
check() {
  local name="$1" expect="$2" got
  # 本番の既定シェル(bash -e)と同じ条件で回す
  got="$(PATH="$stub:$PATH" PR_URL="https://example.invalid/pr/1" IS_SECURITY="$3" UPDATE_TYPE="$4" \
    NEW_VERSION="$5" DEP_TYPES="$6" DEP_VERSIONS="$7" DEP_GROUP="${8:-}" CUR_LABELS="${9:-}" bash -e -c "$LABEL_SH")"
  if [ "$got" = "$expect" ]; then
    printf 'ok   %-58s %s\n' "$name" "${got:-(ラベルなし)}"
  else
    printf 'FAIL %-58s expected=[%s] got=[%s]\n' "$name" "$expect" "$got"
    fail=1
  fi
}

# --- 単独の PR（結果はこれまでと同じ）---
check "単独 patch 1.x"                          patch-pending false "$P" 1.2.4   "$P" 1.2.4
check "単独 patch 0.x (0.x でも patch は patch)" patch-pending false "$P" 0.14.10 "$P" 0.14.10
check "単独 minor 1.x"                          minor-pending false "$M" 1.48.0  "$M" 1.48.0
check "単独 minor 0.x → major"                  major         false "$M" 0.15.0  "$M" 0.15.0
check "単独 minor v0.x → major"                 major         false "$M" v0.15.0 "$M" v0.15.0
check "単独 major"                              major         false "$J" 2.0.0   "$J" 2.0.0
check "単独 minor 10.x は 0.x ではない"         minor-pending false "$M" 10.1.0  "$M" 10.1.0

# --- グループの PR（update-type は PR 内の最大、new-version は先頭の依存）---
# 実例の形: 先頭が 1.x の patch、残りが 1.x の minor
check "グループ minor: 全部 1.x"                 minor-pending false "$M" 1.7.12 "$P,$M,$M,$M,$M,$M" 1.7.12,1.48.0,1.48.0,1.48.0,1.48.0,1.86.0
# 実例の形: 全部 patch、2 番目以降が 0.x
check "グループ patch: 0.x の patch を含む"      patch-pending false "$P" 1.54.2 "$P,$P,$P,$P,$P,$P" 1.54.2,0.14.10,0.14.10,1.0.105,4.6.10,0.14.10
# 直した穴: 0.x の minor が先頭に無い
check "グループ minor: 2 番目が 0.x の minor"    major         false "$M" 1.54.2 "$P,$M"       1.54.2,0.15.0
check "グループ minor: 末尾が 0.x の minor"      major         false "$M" 1.48.0 "$M,$P,$M"    1.48.0,1.0.105,0.15.0
# 先頭が 0.x の patch でも、minor が 1.x だけなら minor（先頭の版だけで major にしない）
check "グループ minor: 先頭が 0.x の patch"      minor-pending false "$M" 0.14.10 "$P,$M"      0.14.10,1.48.0
check "グループ minor: 0.x の patch と 1.x の minor" minor-pending false "$M" 1.48.0 "$M,$P"   1.48.0,0.14.10
# 版が取れない minor は安全側
check "グループ minor: 途中の minor の版が空"    major         false "$M" 1.48.0 "$M,$M,$P"    1.48.0,,1.0.105
check "グループ minor: 末尾の minor の版が空"    major         false "$M" 1.48.0 "$M,$M"       1.48.0,
check "グループ minor: 件数が合わない"           major         false "$M" 1.48.0 "$M,$M,$M"    1.48.0,1.49.0
check "グループ major を含む"                    major         false "$J" 1.48.0 "$M,$J"       1.48.0,2.0.0

# 種別が空の依存（版から計算できなかったもの）は minor と同じに見る
check "グループ minor: 種別が空で版が 0.x"       major         false "$M" 0.15.0 ",$M"         0.15.0,1.48.0
check "グループ minor: 種別が空で版が 1.x"       minor-pending false "$M" 1.48.0 ",$M"         1.2.0,1.48.0

# --- グループの PR なのに依存ごとの値が無い（先頭の版では判定できないので手動）---
check "グループ・値なし: minor + 先頭 1.x → major" major       false "$M" 1.5.0 "" "" minor-and-patch
check "グループ・値なし: patch は patch"         patch-pending false "$P" 1.5.1 "" "" minor-and-patch
check "グループ・値なし: major"                  major         false "$J" 2.0.0 "" "" minor-and-patch

# --- 単独の PR で依存ごとの値が無いとき（これまでの判定に落ちる）---
check "値なし: minor + 先頭 0.x → major"         major         false "$M" 0.5.0 "" ""
check "値なし: minor + 先頭 1.x"                 minor-pending false "$M" 1.5.0 "" ""
check "値なし: patch"                            patch-pending false "$P" 0.5.1 "" ""

# --- security（patch / minor は自動処理から外す）---
check "security + patch"                         security-review       true "$P" 1.2.4  "$P" 1.2.4
check "security + minor"                         security-review       true "$M" 1.48.0 "$M" 1.48.0
check "security + 0.x の minor"                  security-review       true "$M" 0.15.0 "$M" 0.15.0
check "security + major"                         "security-review major" true "$J" 2.0.0 "$J" 2.0.0

# --- update-type が取れないときは何も付けない ---
check "update-type が空"                         "" false "" "" "" ""

# --- PR が更新されて判定が変わったら、前の判定ラベルを外す(#325) ---
L=dependencies,rust
MP="$L,dependabot/minor-pending"
PP="$L,dependabot/patch-pending"
MJ="$L,dependabot/major"
check "更新: minor-pending → 0.x の minor が入った"  "major -minor-pending"         false "$M" 1.54.2 "$P,$M" 1.54.2,0.15.0 minor-and-patch "$MP"
check "更新: minor-pending → major が入った"         "major -minor-pending"         false "$J" 1.48.0 "$M,$J" 1.48.0,2.0.0  minor-and-patch "$MP"
check "更新: patch-pending → minor が入った"         "minor-pending -patch-pending" false "$M" 1.2.4  "$P,$M" 1.2.4,1.48.0  minor-and-patch "$PP"
check "更新: patch-pending → major が入った"         "major -patch-pending"         false "$J" 2.0.0  "$J"    2.0.0         ""              "$PP"
check "更新: major → 0.x の minor が抜けた"          "minor-pending -major"         false "$M" 1.48.0 "$M,$P" 1.48.0,1.0.105 minor-and-patch "$MJ"
check "更新: minor-pending → 全部 patch になった"    "patch-pending -minor-pending" false "$P" 1.2.4  "$P,$P" 1.2.4,1.0.105 minor-and-patch "$MP"
check "更新: 待機ラベルが 2 つ残っている"            "major -patch-pending -minor-pending" false "$J" 2.0.0 "$J" 2.0.0 "" "$PP,dependabot/minor-pending"
# security になったら待機ラベルを外す。security-review は足すだけで、外さない
check "更新: minor-pending → security"               "security-review -minor-pending" true "$M" 1.48.0 "$M" 1.48.0 "" "$MP"
check "更新: patch-pending → security"               "security-review -patch-pending" true "$P" 1.2.4  "$P" 1.2.4  "" "$PP"
check "更新: security-review 付き → 通常の minor"    "minor-pending"                false "$M" 1.48.0 "$M" 1.48.0 "" "$L,dependabot/security-review"
# 判定が変わらないときは、外す引数を出さない
check "更新: minor-pending のまま"                   "minor-pending"                false "$M" 1.48.0 "$M" 1.48.0 "" "$MP"
check "更新: major のまま"                           "major"                        false "$J" 2.0.0  "$J" 2.0.0  "" "$MJ"
check "更新: 判定に関係ないラベルは外さない"         "patch-pending"                false "$P" 1.2.4  "$P" 1.2.4  "" "$L,dependabot/behind,dependabot/ci-red"
# 名前の一部が同じだけのラベルには当たらない
check "更新: 似た名前のラベルは外さない"             "patch-pending"                false "$P" 1.2.4  "$P" 1.2.4  "" "$L,dependabot/minor-pending-old,x-dependabot/major"
# update-type が取れないときは、判定できないので待機ラベルを外す(安全側)
check "更新: update-type が空 + minor-pending"       "-minor-pending"               false "" "" "" "" "" "$MP"

if [ "$fail" -ne 0 ]; then
  echo "失敗あり" >&2
  exit 1
fi
echo "全て通過"
