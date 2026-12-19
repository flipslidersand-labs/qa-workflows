#!/usr/bin/env bash
# workflow 内の `|| true`(失敗の握りつぶし = 偽の緑の温床)を検出する (#116)。
# 許容する箇所は、同じ行の末尾に `# allow-true: 理由` を書く(理由必須)。
# 使い方: check-or-true.sh [file...]   省略時は .github/workflows/*.yml
# 終了コード: 0=違反なし / 1=許容印の無い `|| true` あり / 2=grep が失敗(検査できていない)
set -u
if [ "$#" -eq 0 ]; then set -- .github/workflows/*.yml; fi
# `|| true` の後ろが語境界(`|| trueish` は対象外)。コメント行そのものは除外。
# grep の終了コード: 0=一致あり / 1=一致なし(正常) / 2 以上=エラー(読めないファイル等)。エラーを「違反なし」にしない。
raw=$(grep -nHE '\|\|[[:space:]]*'"'?"'true([^[:alnum:]_-]|$)' -- "$@")
rc=$?
if [ "$rc" -ge 2 ]; then
  echo "::error::grep が失敗した(終了コード $rc)。検査できていないので失敗にする" >&2
  exit 2
fi
# 以降の grep -v は、全行が除外されると 1 を返すだけ(この script は -e を使わないので無害)
hits=$(printf '%s\n' "$raw" | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#')
bad=$(printf '%s\n' "$hits" | grep -vE '# allow-true: *[^[:space:]]' | grep -v '^$')
if [ -n "$bad" ]; then
  echo "::error::'|| true' に allow-true の理由が無い(失敗の握りつぶしを避けるか、行末に '# allow-true: 理由' を書く):"
  printf '%s\n' "$bad"
  exit 1
fi
echo "ok: '|| true' の無許可箇所なし ($(printf '%s\n' "$hits" | grep -c . ) 件は allow-true 付き)"
