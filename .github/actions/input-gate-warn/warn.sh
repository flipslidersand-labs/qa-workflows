#!/usr/bin/env bash
# env: ENFORCE / OUTCOME / TITLE / BRANCH / GITHUB_STEP_SUMMARY(未設定なら stdout)
set -u
[ "${OUTCOME:-}" = "failure" ] && [ "${ENFORCE:-}" != "true" ] || exit 0
echo "::warning title=${TITLE}::${TITLE} が失敗しましたが、この PR は依存の入力ファイルを変更していないため警告にします。${BRANCH} / 週次 schedule で検知します"
{
  echo "### ${TITLE}: 失敗 (入力ファイル未変更の PR・job は緑)"
  echo "この PR の変更で起きた問題ではありません。${BRANCH} と週次 schedule の run を確認してください。"
} >> "${GITHUB_STEP_SUMMARY:-/dev/stdout}"
