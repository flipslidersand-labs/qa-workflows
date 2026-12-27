# 分析: qa-workflows

- 更新日: 2026-12-27
- 対象: `39ee25c`
- 結論: 自分のテストは厚く、直近 300 回の CI で失敗は 1 回だけ。一番の弱点は、変更が呼び出し元にどう届くかを、事前にも事後にも機械で確かめていないこと。

このファイルは、改修の前に読む指針と問題点の一覧です。数字の推移は [metrics.csv](metrics.csv)、リポの概要と使い方は [README](../README.md) にあります。書いてあるのは、このリポの中身と GitHub の記録から言えることだけです。呼び出し元のリポと、実行する機械は見ていません。

## 指針

- main に入れた変更は、`@main` で呼ぶリポの次の実行からすぐ効く。input・secret・job id・既定値を変える前に、`docs/reusable-workflows.md` の「破壊的変更の定義」を読む。機能を足すときは、既定では今までと同じ動きになる input にする。
- `gitleaks.yml` だけは逆で、呼び出し元が SHA で固定するので、直しても届かない。変えた PR の本文に「呼び出し元の SHA 更新が要る」と書く。
- 再利用 workflow(`on: workflow_call`)に `permissions:` を書かない。要る権限は、`docs/reusable-workflows.md` の「caller 早見表」に書く。
- 実行ファイルとキャッシュは、必ず `$RUNNER_TEMP` の下に置く。`/tmp` の固定名やホームに置くと、同じ機械で同時に動く job とぶつかる。置き場を足したら `tests/cache-isolation/run.sh` にも足す。
- 判定のシェルを直すときは、YAML の中の目印(`TRIAGE_LABEL_BEGIN`、`GATE_JQ_BEGIN`、`BEGIN smoke-…` など)を残す。テストは YAML から本体を取り出して動かす。追加の道具が要らないテストは、`tests/<名前>/run.sh` を置くだけで lint が走らせる。
- 道具の版を上げるときは、版と sha256 を一緒に変える。rustup は `rust-test.yml` と `reviewdog-rust.yml`、ruff の既定版は `python-test.yml` と `reviewdog-python.yml` で同じ値にする。
- `smoke-test`・`pre-deploy`・`api-e2e`・`e2e-playwright` には、R6 の方針が決まるまで機能を足さない。

## 観点別の評価

| 観点 | 評価 | 根拠 |
|---|---|---|
| 目的と構成 | 注意 | workflow は 27 本で、22 本が配る用、5 本がこのリポ自身の CI。役割ははっきりしている。ただし 4 本は呼び出し元が見つかっていないのに、手入れが続いている(R6) |
| 正しさとテスト | 注意 | `tests/` に `run*.sh` が 21 本と `*.test.mjs` が 3 本あり、つなぎ忘れると lint が落ちる。2026-12-20〜26 の実行 300 件で失敗は 1 件(PR の題の検査)。一方、このリポの CI で実際に呼んでいるのは 22 本中 9 本(R5)。依存更新の自動マージには判定の穴が残る(R3・R4) |
| 運用と監視 | 注意 | 全リポを見る監査 `scripts/qa-workflows-audit.mjs` があるが、手で動かす道具で、古い版の gitleaks を使い続けるリポは報告しない(R1)。変更の影響を事前に見る検査も無い(R2) |
| 進み方 | 良い | 2026-12-20 以降に main へ 24 コミット。open の Issue は 9 件、うち 4 件が `needs-human`。open の PR 3 本のうち 2 本は衝突したまま止まっている(R9) |
| 文書 | 良い | 22 本の input と既定値を `docs/reusable-workflows.md` と突き合わせ、漏れは `dep-policy` の `runner` だけだった。README の一覧も英日とも 22 本そろう。手で管理する版の表はずれ始めている(R8) |

補足: 同じ機械で同時に動いた Rust の job が落ちる #150 は open だが、直し方の案にある「job ごとに置き場を分ける」は `rust-test.yml` に入っている。残りは、再発が無いことを確かめて閉じるだけ。再発の有無は未確認。

## 改善点

### R1 古い版の gitleaks を固定しているリポを、監査で見つける

- 優先: 高
- 観点: 運用と監視
- 状態: 未着手
- 根拠: 別のリポの CI が `/tmp/gitleaks: Text file busy` で落ちた。このリポでは 2026-11-03 の `4c33d1e`(#117)で直っていて、`39ee25c` の workflow 27 本に、`/tmp` の固定パスへ実行ファイルを置く箇所は 0(`/tmp` の文字は `gitleaks.yml` の説明コメント 1 行だけ)。直す前の版は `/tmp/gitleaks` に展開していた。落ちたリポが古い SHA を固定している、という説明が合うが未確認(落ちた実行の `uses:` の SHA を見れば分かる)。`scripts/audit-sha-reach.mjs` は main から辿れる SHA をすべて正常とするので、古い版は報告に出ない。`tests/cache-isolation/run.sh` も gitleaks と `/tmp` は見ていない。外部の action が中でどこに置くかは未確認
- 直し方: 監査に「gitleaks の固定 SHA が `4c33d1e` より前なら旧版」と出す判定を足す。`scripts/audit-dependabot.mjs` の `BASE_COMMIT` と同じやり方でよい(JavaScript のまま)。同じ PR で `tests/cache-isolation/run.sh` に、コメント以外の `/tmp` があれば落とす検査を足す
- 完了条件: `4c33d1e` の 1 つ前の SHA を旧版、`4c33d1e` 以降を正常とするテストが通る。workflow に `/tmp/x` への展開を書くと lint が落ちる
- Issue: なし

### R2 呼び出し元を壊す変更を、PR の時点で機械が見つける

- 優先: 高
- 観点: 運用と監視
- 状態: 未着手
- 根拠: `docs/reusable-workflows.md` は、input や secret の削除・改名、job id の変更、既定値の意味の変更を「破壊的変更」と決め、影響するリポを確かめてから入れるとしている。だが、それを見つける検査は `lint.yml` に無く、書く人の注意に頼っている。`CHANGELOG.md` の 2026-12-19 には、呼び出し元の結果が赤に変わりうると書いた変更が 2 件ある(#263・#264)
- 直し方: PR の base と head で、`on.workflow_call` の input・secret・output の名前、必須かどうか、既定値、job id と job の `name` を比べる小さなコマンドを Rust で足す。違いがあれば落とし、PR に決めたラベルが付いているときだけ通す。シェルの中身による挙動の変化は見つけられないので、CHANGELOG に書く決まりは残す
- 完了条件: input を 1 つ消した例・job id を変えた例・既定値を変えた例で落ち、任意の input を足した例では通るテストがある
- Issue: なし

### R3 依存更新の仕分けで、値がそろわない patch を手動に回す

- 優先: 高
- 観点: 正しさとテスト
- 状態: 未着手
- 根拠: `dependabot-auto-merge.yml` は、依存ごとの種類と版の件数が合わないと「手動に回す」印を立てる。しかし PR 全体の種類が patch のときは、その印を見ずに待ち時間 0 の `dependabot/patch-pending` を付ける。また `IFS=, read -ra` は末尾の空の要素を捨てるので、件数の違いに気づけない場合がある(`a,` が 1 件になることを bash で確かめた)。全チェックの成功は条件に残る。実際の PR でどれだけ起きるかは未確認
- 直し方: 「値が信用できない」の印を、0.x の minor の印と分ける。印が立ったら、patch でも minor でも `dependabot/major` にする。件数は区切りの数から数える。`tests/dependabot-triage/run.sh` の「グループ・値なし: patch は patch」は期待値を変えるか、残す理由を書く
- 完了条件: グループの PR で、値なし・件数の不一致・末尾が空の 3 つが、patch でも minor でも `dependabot/major` になるテストが通る
- Issue: #328

### R4 待ち時間の違うラベルが 2 つ付いた PR を、長い方で待つ

- 優先: 中
- 観点: 正しさとテスト
- 状態: 未着手
- 根拠: `dependabot-auto-merge-minor.yml` は `patch:0` の回を `minor:24` より先に回し、判定は `minor-pending` も付いているかを見ない。2 つのラベルが付くと、minor の更新でも待ち時間なしでマージの対象になる。手動に回した PR から `dependabot/ci-red` と `dependabot/behind` が外れる動きと、手動の条件が `docs/reusable-workflows.md` に無いことも残っている
- 直し方: patch の回では、`dependabot/minor-pending` も付いた PR を飛ばす。判定が `manual` のときはラベルに触らない。docs に 1 行足す。方針は Issue のコメントで決まっている
- 完了条件: 両方のラベルが付いた緑の PR が patch の回でマージされず、minor の回で 24 時間を待つテストが `tests/auto-merge-gate/` にある
- Issue: #327

### R5 このリポの CI で一度も呼んでいない workflow を減らす

- 優先: 中
- 観点: 正しさとテスト
- 状態: 未着手
- 根拠: `reusable-smoke-self.yml` と 3 本の `*-self.yml` が呼ぶのは 9 本。残り 13 本は、構文の検査や、一部を取り出したテストだけで main に入る。その中には、ほかのリポの CI で使う前提の `trivy-scan`・`pre-commit`・`reviewdog-go` がある。動かないと、`@main` で呼ぶリポで初めて分かる
- 直し方: まず `reviewdog-go`・`pre-commit`・`trivy-scan` の 3 本を `reusable-smoke-self.yml` から呼ぶ。対象は `tests/smoke/` の小さな見本にし、権限は今の `contents: read` のままにする。`pre-commit` には見本の設定ファイルを足す。残りは、呼ばない理由を同じファイルのコメントに書く
- 完了条件: PR の CI に 3 本の job が出て緑になる。呼ばない workflow の名前と理由が、`reusable-smoke-self.yml` にすべて並んでいる
- Issue: なし

### R6 呼び出し元の無い 4 本を、残すか終わりにするか決める

- 優先: 中
- 観点: 目的と構成
- 状態: 未着手
- 根拠: #286 は、`smoke-test`・`pre-deploy`・`api-e2e`・`e2e-playwright` の呼び出し元が見当たらないと書いている(検索漏れはありうる。今回は数え直していない)。それでも 2026-12-13 以降に、この 4 本を触るコミットが 15 本ある。`api-e2e` と `e2e-playwright` は docker compose のプロジェクト名を決めていないので、同じリポの job が同じ Docker で同時に動くと、コンテナを取り合う。`api-e2e` の `down -v` は、相手の分まで消しうる。`e2e-playwright` は呼び出し元に `infra/playwright/docker-compose.yml` がある前提だが、docs に書いていない
- 直し方: おすすめは、4 本を README と docs で「非推奨・新しく使わない」と書き、機能の追加を止めること。公開リポなので、すぐには消さない。残すと決めた物だけ、`COMPOSE_PROJECT_NAME` に実行の番号と試行の番号を入れ、前提のファイルを docs に書く
- 完了条件: 4 本それぞれの扱いが README の英日の表と docs にある。残す場合は、compose を使う step すべてに実行ごとのプロジェクト名がある
- Issue: #286

### R7 trivy-scan が落ちた理由を、ログだけで分かるようにする

- 優先: 中
- 観点: 運用と監視
- 状態: 未着手
- 根拠: `trivy-scan.yml` は結果を SARIF のファイルに書き、見つかれば job を落とす。結果を表示する step は無い。SARIF の送信は `security-events: write` が無いと失敗するが、`continue-on-error` で流す。この権限を付けていない呼び出し元では、赤になっても何が見つかったか分からないはず。実際のログは未確認
- 直し方: 失敗したときだけ動く step を足し、件数と見る場所(Security タブと、要る権限)を `::error::` で 1 行出す。中身の一覧は、公開リポのログにも残るので出さない。runner に jq が無い場合があるので、SARIF は Python で数える。検出と、道具そのものの失敗は、文を分ける
- 完了条件: 見つかった SARIF・0 件の SARIF・ファイルなしの 3 つで、出る文が違うテストがある
- Issue: なし

### R8 手で書いている版の表を、機械で突き合わせる

- 優先: 低
- 観点: 文書
- 状態: 未着手
- 根拠: `docs/reusable-workflows.md` の「Dependabot が追わない固定版」は手で直す表で、次の確認日は 2027-03-16。すでにずれている。`lint.yml` の pyyaml は「2 か所」とあるが 3 か所。`rust-test.yml` と `reviewdog-rust.yml` の rustup(1.29.4)、`api-e2e.yml` の k6(2.4.0)、`reviewdog-rust.yml` の reviewdog(v0.21.3)は表に無い
- 直し方: workflow の中の固定版を集めて、表と比べる検査を足す。R2 のコマンドに 2 つ目の働きとして入れると、道具が増えない。先に表の 4 点を直す
- 完了条件: 表に無い固定版を workflow に足すと lint が落ちる。今の表で検査が通る
- Issue: #294(固定版の定期監査が残り)

### R9 止まっている PR 2 本と、Node の既定の版を片づける

- 優先: 低
- 観点: 進み方
- 状態: 未着手
- 根拠: #143(Node の既定を 20 から 22 へ)は 2026-11-29 から、#148(依存スキャンの共通部品)は 2026-12-06 から更新が無く、どちらも main と衝突している。`node-test.yml` の既定は今も 20 で、このリポの `lint.yml` は 22 を使う。#143 の本文は、既定の変更で動きが変わる呼び出し元は 3 リポだけと書いている(2026-11-29 の調べ。今回は確かめていない)
- 直し方: 既定の版を上げるかを人が決める。上げるなら呼び出し元を調べ直し、今の main から小さな PR を作り直す。#148 は、使うリポが今もあるなら作り直し、無ければ閉じる
- 完了条件: 2 本ともマージか close になり、Node の既定の版と、上げる手順が docs にある
- Issue: #294(既定の版を上げるかの判断待ち)
