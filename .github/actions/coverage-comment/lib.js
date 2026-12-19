'use strict';
// coverage comment の本文生成と upsert。action.yml の github-script から require する。
// tests/coverage-comment/run.sh が node で直接検査する。

const MARKER_PREFIX = 'qa-workflows-coverage-comment';
const BOT_LOGIN = 'github-actions[bot]';

// 言語と working-directory ごとに別のマーカーにする（monorepo で互いのコメントを上書きしない）。
// encodeURIComponent で `-->` や改行がコメント構文を壊さないようにする。末尾が ` -->` なので前方一致の取り違えも起きない。
function markerFor(language, workingDirectory) {
  const lang = encodeURIComponent(String(language || '').toLowerCase());
  const wd = encodeURIComponent(String(workingDirectory || '.'));
  return '<!-- ' + MARKER_PREFIX + ':lang=' + lang + ';wd=' + wd + ' -->';
}

// pct が空なら計測失敗の本文にする。error があれば失敗理由として添える。
function buildBody({ language, pct, threshold, workingDirectory, error }) {
  const MARKER = markerFor(language, workingDirectory);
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
// コメントは paginate で全件見る。上書きは作成者が github-actions[bot] のものだけ（他人が marker を真似ても触らない）。
async function upsert({ github, context, body, marker }) {
  const { owner, repo } = context.repo;
  const issue_number = context.issue.number;
  const comments = await github.paginate(github.rest.issues.listComments, { owner, repo, issue_number, per_page: 100 });
  const existing = comments.find((c) => c.body && c.body.includes(marker) &&
    c.user && c.user.login === BOT_LOGIN);
  if (existing) {
    await github.rest.issues.updateComment({ owner, repo, comment_id: existing.id, body });
    return 'update';
  }
  await github.rest.issues.createComment({ owner, repo, issue_number, body });
  return 'create';
}

module.exports = { markerFor, buildBody, upsert };
