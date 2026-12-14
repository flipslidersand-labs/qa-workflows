'use strict';
// coverage comment の本文生成と upsert。action.yml の github-script から require する。
// tests/coverage-comment/run.sh が node で直接検査する。

const MARKER = '<!-- qa-workflows-coverage-comment -->';

// pct が空なら計測失敗の本文にする。error があれば失敗理由として添える。
function buildBody({ language, pct, threshold, workingDirectory, error }) {
  if (pct === undefined || pct === null || pct === '') {
    return MARKER + '\n### 📊 ' + language + ' coverage\n' +
      (error || 'coverage 計測に失敗しました');
  }
  const t = Number(threshold);
  const status = Number(pct) >= t ? '✅' : '❌';
  return MARKER + '\n### 📊 ' + language + ' coverage: **' + pct + '%** ' + status +
    '\n\n閾値: ' + t + '% | working-directory: `' + workingDirectory + '`';
}

// marker 付きの既存コメントがあれば update、無ければ create する。
async function upsert({ github, context, body }) {
  const { owner, repo } = context.repo;
  const issue_number = context.issue.number;
  const { data: comments } = await github.rest.issues.listComments({ owner, repo, issue_number });
  const existing = comments.find((c) => c.body && c.body.includes(MARKER));
  if (existing) {
    await github.rest.issues.updateComment({ owner, repo, comment_id: existing.id, body });
    return 'update';
  }
  await github.rest.issues.createComment({ owner, repo, issue_number, body });
  return 'create';
}

module.exports = { MARKER, buildBody, upsert };
