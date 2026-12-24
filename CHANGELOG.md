# Changelog

All notable changes to this project are documented here. Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).
No version tags exist yet; entries are grouped under Unreleased by merge date (UTC, the GitHub merge date of each PR).

このリポはタグを打っていないため、変更は Unreleased の下にマージ日(UTC)ごとに並べる。

## [Unreleased]

### 2026-12-24

#### Added
- `gitleaks`: 実行 runner を選ぶ runner input を足す(未指定なら従来どおり vars.GATE_RUNNER) (#320)

### 2026-12-19

#### Added
- `test`: coverage artifact 名に付ける artifact-suffix input を足す (#215)

#### Changed
- `docs`: README の英語節・CHANGELOG・CLAUDE.md を足し、表と参照例を実物に合わせる (#186)
- 小さな整理(未使用 input の注記・gitleaks 版の一元化・html_url の env 化) (#230)
- `opsec`: workflow とスクリプトのコメントから非公開リポ名を外す (#231)
- pip の版固定の残り(ruff fallback・smoke の pytest)を == で固定する (#233)
- `lint`: 検査の二重実行と効果のない NEEDS_TOOLS を削る (#242)
- `lint`: 検査用 venv の pyyaml を 6.0.5 にそろえる (#245)
- `refactor`: dependabot-auto-merge・coverage-comment・word-split の重複を減らす(挙動は変えない) (#267)
- `test`: word-split・coverage-comment のテストが退行を検出できるようにする (#281)
- `rust-test`・`reviewdog-rust`・`pre-deploy`: 到達しない分岐を削る(挙動は変えない) (#284)

#### Fixed
- `dep-policy`: override・profile の @版・複数 package.json の誤合格を直す (#219)
- `ai-review`: WIF 未設定で skip し、API 失敗を指摘なしにしない (#224)
- `audit`: getFileContent のパイプをやめ gh の失敗を隠さない (#225)
- `workflows`: 取得物を固定の sha256 で照合し、pip の版を固定する (#226)
- `rust-test`: run-tests=false で coverage の集計・コメントを走らせない (#228)
- `trivy-scan`: SARIF 出力でも severity で job の成否を絞る (#229)
- `rust-test`: rustup・cargo を RUNNER_TEMP に置き job ごとに分ける (#232)
- `auto-merge`: 全 commit の作者が dependabot のときだけマージする (#239)
- `audit`: 404 の dependabot caller ref を到達不能として出力に載せる (#240)
- `pre-deploy`: 未知の audit-type で失敗させる (#241)
- `audit`: gh を execFileSync の配列引数で呼ぶ (#246)
- `ai-review`: diff 失敗を緑で通さず、HIGH 集計を 1 か所にする (#257)
- `node-test`: package.json の読み込み失敗を skip にせず失敗させる (#258)
- `rust-test`: clippy-deny の各 lint に -D を付ける (#259)
- `smoke-test`: cancelled でも rollback=true にし、curl の転送失敗を成功扱いにしない (#260)
- `audit`: コメント行の uses を導入済みにせず、ahead を main 外として報告する (#261)
- `lint`: 検査が素通りさせていた 4 箇所を塞ぐ (#262)
- `pre-deploy`: npm audit の脆弱性以外の失敗を緑にしない。fail-on-vuln=false の呼び出し元でも、lockfile 無し(ENOLOCK)・通信失敗・JSON でない出力は赤になる (#263)
- `dep-policy`: 異常終了を drift と区別し、依存指定の解析の誤りを直す。終了コード 2(profile・policy 不在、不正 YAML・expires、例外)は fail-on-drift に関わらず赤になる。期限切れ override は 2 から 1(drift)に変わり、fail-on-drift=false では警告だけになる (#264)
- `security`: reviewdog-rust ほかのキャッシュ・toolchain を job ごとの RUNNER_TEMP に分ける (#265)
- `audit-dependabot`: 40 桁 SHA の 404 を到達不能の一覧から除く(SHA の到達性は audit-sha-reach が報告する) (#266)
- `audit-dependabot`: 除いた 40 桁 SHA の件数を注記し、大文字 hex の取りこぼしを塞ぐ (#270)
- `ci`: pip のキャッシュを job ごとに分ける(dep-policy・pre-deploy・reviewdog-python) (#278)
- `dep-policy-check`: `>`・pre-release・複合指定を一致扱いにせず、壊れた JSON を失敗にする (#279)
- `lint`: check-reusable-permissions がブロック配列・行末コメントの workflow_call を見落とさない (#280)
- `smoke-test`: `:` を含む path を正しく扱う。extra-checks を指定したのに extra が実行されなかった(skipped)ときも rollback=true になる (#282)
- `ai-review`: findings に dict 以外の要素があれば step を失敗させ、差分はファイル経由で渡す (#283)

### 2026-12-17

#### Changed
- `deps`: bump github/codeql-action/upload-sarif from 4.39.2 to 4.39.6 (#159)
- `deps`: bump dtolnay/rust-toolchain from 683b588 to d915a31 (#160)
- `reusable`: pre-commit と言語別 lint の役割分担と移行方針を書く (#190)
- `lint`: 呼ばれていなかった検査 5 本を走らせ、未接続の検査を検出する (#209)
- `lint`: ツール不要の検査は tests/ に足すだけで走るようにし、登録確認はコメントを除外する (#213)

#### Fixed
- `reviewdog-python`: ruff の実行と投稿を分け、smoke で ruff の失敗を検出する (#188)
- `pre-deploy`: fail-on-vuln を効かせ、pip-audit は requirements.txt を監査する。npm-audit はこれまで検出しても落ちていなかったため、fail-on-vuln を省略(既定 true)した呼び出し元は、npm-audit では high 以上、pip-audit では重大度に関係なく脆弱性があると赤になる (#207)
- `dependabot-auto-merge-minor`: 作成者と判定時の sha を確かめてからマージする (#208)
- `pre-deploy`: pyproject.toml だけのプロジェクトも pip-audit で監査する (#212)
- `pre-deploy`: fail-on-vuln=false でも pip-audit の起動失敗を隠さない (#216)
- `api-e2e`: checkout の persist-credentials を false にする (#217)
- `smoke-test`: curl の実行中も TIMEOUT で打ち切り、check step の rollback 出力を消す (#218)
- `audit`: API の失敗を例外にし、--apply が追跡 Issue を重複して作らないようにする (#220)
- `coverage-comment`: marker を言語・作業ディレクトリごとに分け、全件取得と bot のコメントだけの上書きにする (#221)
- `reviewdog-go` / `-python` / `-rust`: fail-on-error=true のとき reviewdog の指摘で job を失敗にする(既定 false は従来どおり) (#223)

### 2026-12-15

#### Added
- `audit`: 自前 auto-merge コピーを監査レポートに出し、複数行の --auto も検出する (#170)
- `gitleaks`: 履歴を走査する scan-mode 入力を追加する (既定 dir) (#172)
- `pre-commit`: 言語共通の reusable pre-commit.yml を追加する (#169)

#### Changed
- `reusable`: pre-commit フックの版の周期更新は caller の Dependabot に任せる (#171)
- `lint`: pyright を版固定で入れて型検査テストを skip させず、job に timeout を付ける (#179)
- Dependabot が追わない固定版の一覧と次の確認日を足す (#180)
- `coverage-comment`: action.yml の script を PR 側のまま lint で実行する (#181)
- `smoke`: reviewdog-python を smoke に追加する (#183)
- `coverage-comment`: await を外すと FAIL するようスタブに遅延を入れる (#185)

#### Removed
- 起動しない eval-regression.yml を削除する (#182)

### 2026-12-14

#### Added
- `actions`: coverage-comment の composite action を先に追加する (#87) (#163)

#### Changed
- `coverage`: PR coverage comment を composite action に集約 (#87) (#162)

#### Fixed
- `python-test`: pytest-args を env + shlex で分割する (#83) (#161)

### 2026-12-13

#### Added
- `audit`: 自前の auto-merge コピーを検出する純関数を足す (#153)
- `smoke`: test 系 reusable を最小サンプルで自己呼び出しする workflow を追加 (#155)

#### Changed
- `reusable`: 参照方針を ADR-035(gitleaks は SHA 固定・他は @main)に合わせる (#152)
- `no-ai-artifacts`: qa-workflows 自身にも no-ai-artifacts を適用する (#154)

#### Fixed
- `rust`: rust-cache に cache-bin: false を付け、共有 ~/.cargo/bin を触らない (#151)
- `rust`: CARGO_HOME と RUSTUP_HOME を runner ごとに分ける (#150) (#156)
- `reviewdog-go`: self-hosted では golangci-lint のキャッシュを無効にする (#157)

### 2026-12-05

#### Changed
- `zizmor`: unpinned-uses を policy つきで有効にする(gitleaks は SHA 固定・他 reusable は @main) (#147)

### 2026-12-02

#### Changed
- `lint`: reusable の permissions 非宣言を機械で検査し、文書の誤記を直す (#146)

### 2026-12-01

#### Added
- `python-test`: 型検査の入力を追加 (既定 off・段階0) (#145)

### 2026-11-24

#### Changed
- drop a reference to an internal repository (#142)

### 2026-11-23

#### Changed
- `readme`: リリース種別を明記する (#140)

### 2026-11-22

#### Removed
- private リポへの参照ブロックを削除する (#139)

### 2026-11-08

#### Added
- `lint`: zizmor 限定 audit と || true 検出規則を追加する (#116) (#135)

### 2026-11-03

#### Added
- `scripts`: 展開状況の監査スクリプトを別リポから移設 (#73) (#75)
- `audit`: caller の pin SHA 到達可能性チェックを追加 (#77) (#120)
- `audit`: dependabot 自動マージ caller の版と triage/promoter 両方の有無を検査 (#107) (#128)
- `reviewdog`: runner input を追加し setup-go を v7 に揃える (#88) (#125)
- 全 reusable の job に timeout-minutes を設定し input 化 (#86) (#126)
- `reviewdog`: job に timeout-minutes を設定し input 化 (#86) (#129)

#### Changed
- `security`: サードパーティ action を 40 桁 SHA にピンする (#84) (#118)
- `ai-review`: job-level permissions を削除し caller 必須宣言を docs 化 (#82) (#119)
- `gitleaks`: 自リポで gitleaks reusable を呼ぶ (dogfooding) (#70) (#122)
- reusable の caller 必須 permissions/入力/推奨 job id の表と命名規約を追加 (#91) (#123)
- `lint`: eval-regression の shellcheck 指摘を修正し shellcheck を有効化 (#90) (#124)
- reusable の参照方法とバージョン固定の方針(v1 移動タグ運用)を追加 (#85) (#130)
- `smoke-test`: inputs の二重定義のドリフト検出を追加する (#89) (#132)

#### Fixed
- resolve actionlint/shellcheck issues in eval-regression workflow (#78)
- `gitleaks`: 固定 /tmp をやめ RUNNER_TEMP に取得・展開する (#99) (#117)
- `python-test`: ruff の版を .pre-commit-config.yaml の rev から読む (#96) (#121)
- `security`: input の run:/github-script 直展開を env 経由にする(第1段) (#83) (#127)
- `smoke-test`: extra-checks 失敗時も rollback=true にし、デッドな Rollback trigger を除去 (#89) (#131)
- `security`: word-splitting 前提の input を env + 配列展開にする(第2段) (#83) (#133)
- `go`: self-hosted では setup-go の cache を無効化する (#88) (#134)

### 2026-10-31

#### Added
- no-ai-artifacts reusable workflow を追加する (#114)

### 2026-10-25

#### Fixed
- `go-test`: go-version 未指定なら go.mod から読む (#113)

### 2026-10-24

#### Added
- `dep-policy`: 依存 drift 検知の reusable を追加する (#110)

#### Changed
- `errors`: 2026-10-03 セッションのエラーナレッジ2件 (#76)
- `deps`: bump actions/setup-python from 5 to 7 (#79)
- `deps`: bump actions/setup-go from 5 to 7 (#81)
- `lint`: runs-on の ubuntu-latest 既定値を除去する（#100） (#101)
- 単純形の runs-on から ubuntu-latest 既定値を除去する（#100） (#102)
- inputs.runner 形の runs-on と説明文から ubuntu-latest を除去する（#100） (#103)
- runner 選択の説明を GATE_RUNNER のみ参照（既定値なし）に更新（#100） (#104)
- `dep-policy`: setup-python を v7 にする（#79 に合わせる） (#111)

#### Fixed
- `dependabot`: 自動マージの判断を promoter に集約し全チェック成功をゲートにする (#108)

### 2026-10-19

#### Changed
- `deps`: bump aquasecurity/trivy-action from 0.28.0 to 0.36.0 (#80)
- `qa-workflows`: AGENTS.md に共通ルールへの参照を追加 (#97)
- `qa-workflows`: 共通ルールの参照ブロックを固定文言に統一 (#98)

### 2026-10-11

#### Added
- add pr-title reusable workflow (Conventional Commits check) (#92)

#### Fixed
- `gitleaks`: retry・checksum検証・fetch-depth修正 (#93)

### 2026-09-30

#### Changed
- `deps`: bump google-github-actions/setup-gcloud from 2 to 3 (#62)
- `deps`: bump dependabot/fetch-metadata from 2 to 3 (#63)
- `deps`: bump docker/setup-buildx-action from 3 to 4 (#64)
- `deps`: bump actions/github-script from 7 to 9 (#65)
- `deps`: bump actions/setup-node from 5 to 7 (#66)
- `errors`: record 3 traps from 2026-09-25..10-01 session (#67)
- reusable-workflows.md を qa-workflows へ移設し実態に合わせて更新 (#72) (#74)

#### Fixed
- `python-test`: self-hosted では setup-python の pip cache を無効化 (#61)

### 2026-09-27

#### Added
- add dependabot-auto-merge reusable workflows (#39)
- `rust-test`: rust-targets / pre-install セットアップフックを追加 (#46)

#### Changed
- `deps`: bump actions/checkout from 4 to 7 (#54)
- `deps`: bump docker/build-push-action from 6 to 7 (#55)
- `deps`: bump github/codeql-action from 3 to 4 (#56)
- `deps`: bump actions/stale from 9 to 11 (#57)
- `deps`: bump actions/upload-artifact from 4 to 7 (#58)

#### Fixed
- `go-test`: setup-go を v5 から v7 に上げ、GitHub Actions の Dependabot を足す (#5)
- `go-test`: -race 指定時に C ツールチェーンを保証し CGO_ENABLED=1 を明示 (#45)
- `node-test`: point COREPACK_HOME at RUNNER_TEMP (#44) (#53)
- `smoke-test`: stop doubling status code to 000000 (#49) (#60)

#### Removed
- remove orphaned coverage-report workflow (#50) (#52)

### 2026-09-24

#### Added
- `smoke-test`: add workflow_dispatch for standalone verification (#40) (#51)

#### Changed
- run actionlint on qa-workflows PRs (#47) (#48)

### 2026-09-10

#### Added
- PRテンプレートにtest-generator呼び出しチェック項目を追加 (#18)

#### Changed
- `e2e-playwright`: remove unused docker/setup-buildx-action step (#32)
- record YAML unquoted-colon error knowledge (#36)

#### Fixed
- `api-e2e`: pass PAT to checkout private qa-platform repo (#33)
- `smoke-test`: quote description containing unescaped colon (#35)

### 2026-09-09

#### Added
- `trivy`: add trivy-scan reusable workflow (#17)
- `ai-review`: add Vertex AI WIF authentication step (#27)
- `ai-review`: switch Claude API calls to Vertex AI rawPredict endpoint (#28)

#### Fixed
- `ci`: use GATE_RUNNER fallback for size-label/stale-pr workflows (#15)
- `go-test`: replace bc with awk for coverage threshold comparison (#16)
- `eval-regression`: pass compare result via env instead of template interpolation (#22)
- `ai-review`: honor ignore-paths input instead of hardcoded pathspec (#23)

### 2026-09-08

#### Added
- gitleaks reusable workflowを追加 (#14)

### 2026-09-07

#### Added
- `issue 776`: add stale-pr and size-label reusable workflows (#13)

#### Fixed
- `incident`: remove job-level permissions escalation causing org-wide startup_failure (#11)
- `issue 774`: use real reviewdog actions (action-ruff/action-clippy don't exist) (#12)

### 2026-09-06

#### Added
- `issue 772`: add PR coverage-diff comment to python/rust/go reusable workflows (#7)
- `issue 774`: add reviewdog reusable workflows (Python/Go/Rust) (#9)

### 2026-08-17

#### Added
- `python-test`: 非パッケージ/GPU/テスト無リポ対応の入力を追加 (unblocks Tier C, forge) (#2)

#### Changed
- `ci`: runs-on ハードコードを GATE_RUNNER フォールバックに統一 (#3)
