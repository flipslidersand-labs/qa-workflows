# Reusable Workflows — input 仕様

各リポの `.github/workflows/*.yml` から `uses:` で呼び出す共通 workflow の **input / secret 仕様の正本**。
実際の定義は `.github/workflows/<name>.yml` の `on.workflow_call` で、食い違いがあれば YAML が正。
呼び出し方の例・permissions・落とし穴は [README](../README.md) と [errors/](../errors/) を参照。

```yaml
jobs:
  test:
    uses: flipslidersand-labs/qa-workflows/.github/workflows/go-test.yml@main
    with:
      coverage-threshold: 60
```

## 共通事項

- **runner**: `runner` input は既定で空。空なら `vars.GATE_RUNNER` を reusable 側で参照する（既定値なし。未設定ならエラー。public はリポ変数が必須）。
  caller の `with:` で `vars` を参照すると workflow 解決に失敗するため、caller は `runner` を通常渡さない。
- **permissions**: reusable 側は permissions を持たない（caller の権限を上書きして
  `startup_failure` になる事故の再発防止）。lint.yml が `scripts/check-reusable-permissions.py` で機械的に検査し、
  置くと落ちる（例外は行末 `# allow-permissions: 理由`）。必要な permissions は下の表を参照し、caller で明示する。
- **timeout-minutes**: 全 reusable の job に `timeout-minutes: ${{ inputs.timeout-minutes }}` を設定済み（number、workflow ごとの既定値。
  暴走 job が共有 runner を長時間占有するのを防ぐ）。caller は通常渡さない。既定より長い job を持つ caller のみ `with: timeout-minutes: 60` のように上書きする。
  既定値: rust-test 45 / go-test・python-test・node-test・pre-deploy・e2e-playwright 30 / api-e2e 20 / gitleaks・trivy-scan・ai-review・dep-policy 15 / その他 10。
  reviewdog-go / python / rust も `timeout-minutes`（既定 15）を持つ。
- **concurrency**: reusable 側では持たない（caller と group が衝突し得るため）。必要なら caller で
  `concurrency: { group: "${{ github.workflow }}-${{ github.ref }}", cancel-in-progress: true }` 等を宣言する。
- **`token` secret**（go-test / python-test / rust-test / node-test）: 未使用・非推奨（互換のため宣言だけ残す。渡しても使われない。削除すると渡している caller が `startup_failure` になり得る）。
- **coverage artifact の流し直しと上書き**（go-test / python-test / rust-test）: `artifact-suffix` 無しで同じ run から 2 回呼んだときの上書き（各節に記載）に、警告は出さず現状のままにする(#340)。流し直しの step は同名の artifact がどの呼び出しのものかを調べないので、警告を足すと 1 回しか呼ばない caller の流し直しにも出る。避けるには `artifact-suffix` を分ける。
- **PR coverage comment**（go-test / python-test / rust-test）: composite action `flipslidersand-labs/qa-workflows/.github/actions/coverage-comment@main` が `github.token` で投稿する。
  caller の job に `pull-requests: write` が要る（無いと 403 で step が失敗する。step は `continue-on-error: true` のため job は落ちず、コメントだけ付かない）。
  - **action の変更の検証範囲**: reusable の `uses:` は式を使えず参照先を PR 側に切り替えられないため、action の変更は lint の `tests/coverage-comment/run.sh` が PR 側のファイル（`lib.js` と `action.yml` の `script:`）を、スタブの `github` / `context` で実行して検証する（本文生成・marker 検索・update/create・input→env の配線）。
  - **残る盲点**: caller からの実呼び出し（`@main` 経由の action、`github.token` の権限、実 API）は main マージ後に初めて動く。新規 action を足す PR は、同じ PR で参照すると準備段階で落ちるため、action を先にマージする。
- **コマンドを渡す input の取り扱い**: `pre-install` / `install-command`（python-test・rust-test・node-test）と `migration-command`（pre-deploy）は
  値をそのまま `run:` として実行する仕様。**caller のリテラルに限る**。信頼できない値（`github.head_ref`・PR タイトル・他 job の output など）を渡さない（スクリプトインジェクションになる）。
  それ以外の値系 input（`install-extras`・`coverage-threshold`・`compose-file`・`working-directory` など）は reusable 側で `env:` 経由にしてあり、シェル／github-script に直展開しない。
- 以下の表の「既定」は `default` 値。「必須」は `required: true`。

## テスト系

### go-test

| input | 既定 | 説明 |
|---|---|---|
| `go-version` | `""` | Go バージョン。空なら `working-directory` の `go.mod` から読む |
| `coverage-threshold` | `60` | 最低カバレッジ（%）。vet/build/test 全パッケージ総計で gate |
| `test-flags` | `-race -timeout 60s` | go test フラグ。空白区切りで分割される。引用符は解釈されない |
| `working-directory` | `.` | 実行ディレクトリ |
| `artifact-suffix` | `""` | coverage artifact 名（`go-coverage-<sha>`）の末尾に `-<値>` を付ける。同じ run で 2 回呼ぶときは別の値を渡す。artifact 名に使えない文字（`/` など）は不可 |
| `runner` | `""` | 共通事項を参照 |
| `run-vet` | `true` | `go vet ./...` |
| `run-build` | `true` | `go build ./...` |

coverage artifact の送信に失敗したら、30 秒置いて 1 回だけ流し直す。2 回続けて失敗すれば job は赤になる(#338)。流し直しは `overwrite: true` なので、`artifact-suffix` を分けずに同じ run で 2 回呼ぶと、後の呼び出しは流し直しで先の artifact を上書きして緑になる。

生成コードを除外するオプションは無い。除外していたリポは、生成コード込みの実測に閾値を合わせ直すこと。

### python-test

clean な `pip install -e ".[dev]"` の後に ruff（`check` と `format --check`）と pytest を実行する。
**pytest-cov を dev extras に宣言必須**。ruff の版は `ruff-version` 入力 > caller の `.pre-commit-config.yaml` の ruff-pre-commit `rev`（先頭の `v` を除く）> 固定の既定版(`0.17.8`)、の優先順で決まる。pre-commit と CI の版の正本は `rev` の1箇所。

| input | 既定 | 説明 |
|---|---|---|
| `python-version` | `3.12` | Python バージョン |
| `coverage-threshold` | `60` | 最低カバレッジ（%）。`--cov=.` の実測で決める |
| `working-directory` | `.` | 実行ディレクトリ |
| `artifact-suffix` | `""` | coverage artifact 名（`python-coverage-<sha>`）の末尾に `-<値>` を付ける。同じ run で 2 回呼ぶときは別の値を渡す。artifact 名に使えない文字（`/` など）は不可 |
| `test-path` | `tests/` | pytest 対象パス。空白区切りで分割される。引用符は解釈されない |
| `install-extras` | `dev` | pip extras |
| `install-command` | `""` | 依存インストールを置換（例: pyproject 無しで `requirements.txt` を使う場合） |
| `pre-install` | `""` | pip install 前に実行するコマンド（例: torch CPU index の先入れ） |
| `pytest-args` | `""` | pytest への追加引数（例: `-k "not gpu"`）。env 経由で shlex 分割する（引用符は解釈される。glob・`$` 展開・コマンド置換はされない #83） |
| `run-tests` | `true` | false で lint / format のみ実行 |
| `run-lint` | `true` | ruff を実行するか |
| `ruff-version` | `""` | 明示指定が最優先。空なら `.pre-commit-config.yaml`（リポ直下）の ruff-pre-commit rev、無ければ固定の既定版 `0.17.8` |
| `type-check` | `""` | 型検査ツール。空なら実行しない。`pyright` / `mypy` 以外はエラー。Lint の後・pytest の前に同じ job で実行する |
| `type-check-paths` | `""` | 対象パス（空白区切り）。空なら `[tool.pyright]` / `[tool.mypy]` の設定に任せる |
| `type-check-version` | `""` | 固定版。空なら依存に入っている版（log に出る）。指定すると `pip install "<tool>==<版>"`。未導入だと失敗 |
| `type-check-mode` | `block` | `block`=型エラーで失敗。`warn`=型エラー（終了コード1）だけ警告＋summary にして緑。設定ミス・クラッシュ・未導入は warn でも失敗 |
| `runner` | `""` | 共通事項を参照 |

coverage artifact の送信に失敗したら、30 秒置いて 1 回だけ流し直す。2 回続けて失敗すれば job は赤になる(#336, #338)。流し直しは `overwrite: true` なので、`artifact-suffix` を分けずに同じ run で 2 回呼ぶと、後の呼び出しは流し直しで先の artifact を上書きして緑になる。

torch(GPU) / JVM(Spark) など重いランタイム依存を pytest 前に要するリポは、標準の固定ステップに載らないため対象外。

### rust-test

fmt + clippy + test（`run-coverage` で cargo-llvm-cov による coverage gate）。

| input | 既定 | 説明 |
|---|---|---|
| `rust-version` | `stable` | toolchain（stable / 1.xx / nightly） |
| `coverage-threshold` | `60` | 最低カバレッジ（%）。`run-coverage=true` 時に gate |
| `test-args` | `--workspace` | cargo test / llvm-cov のスコープ（例 `-p foo -p bar`）。空白区切りで分割される。引用符は解釈されない |
| `clippy-args` | `--workspace --all-targets` | cargo clippy のスコープ。空白区切りで分割される。引用符は解釈されない |
| `clippy-deny` | `warnings` | clippy で `-D` する lint。空白区切りで分割される。引用符は解釈されない |
| `working-directory` | `.` | 実行ディレクトリ |
| `artifact-suffix` | `""` | coverage artifact 名（`rust-coverage-<sha>`）の末尾に `-<値>` を付ける。同じ run で 2 回呼ぶときは別の値を渡す。artifact 名に使えない文字（`/` など）は不可 |
| `runner` | `""` | 共通事項を参照 |
| `system-deps` | `""` | 事前に `apt-get install` するパッケージ（空でスキップ）。空白区切りで分割される。引用符は解釈されない |
| `rust-targets` | `""` | 追加で入れる rustup target |
| `pre-install` | `""` | ビルド前に実行するコマンド |
| `run-fmt` | `true` | `cargo fmt --check` |
| `run-clippy` | `true` | `cargo clippy` |
| `run-tests` | `true` | テスト実行 |
| `run-coverage` | `true` | `cargo-llvm-cov` で計測・gate（false なら `cargo test` のみ） |

coverage artifact の送信に失敗したら、30 秒置いて 1 回だけ流し直す。2 回続けて失敗すれば job は赤になる(#338)。流し直しは `overwrite: true` なので、`artifact-suffix` を分けずに同じ run で 2 回呼ぶと、後の呼び出しは流し直しで先の artifact を上書きして緑になる。

eBPF / Wasm component 等の特殊ビルドは `test-args` で対象から外し、専用 job で別途担保する。
`CARGO_HOME` と `RUSTUP_HOME` は job ごとの `RUNNER_TEMP` に分けるため、self-hosted でも `~/.cargo/bin` の権限エラーは起きない。`runner: ubuntu-latest` に逃がす必要は無い。

### node-test

install → lint → build → test。lint / build / test は package.json の script 有無を判定してから実行し、
**該当 script が無ければ自動 skip** する。coverage 閾値は test runner 側の設定で担保する（input は無い）。

| input | 既定 | 説明 |
|---|---|---|
| `node-version` | `20` | Node バージョン |
| `package-manager` | `npm` | `npm` / `pnpm` / `yarn`（pnpm・yarn は corepack で有効化） |
| `working-directory` | `.` | 実行ディレクトリ |
| `install-command` | `""` | 依存インストール。空なら package manager から自動導出 |
| `lint-script` | `lint` | lint の script 名 |
| `build-script` | `build` | build の script 名 |
| `test-script` | `test` | test の script 名（coverage は `test:coverage` 等を渡す） |
| `run-lint` | `true` | lint を実行するか |
| `run-build` | `true` | build を実行するか |
| `run-test` | `true` | test を実行するか |
| `runner` | `""` | 共通事項を参照 |

## レビュー・静的解析

### ai-review

PR の diff を Vertex AI（Workload Identity Federation 認証）でレビューし、PR コメントを投稿する。
`vars.WIF_PROVIDER` が未設定なら認証を skip する（ゲートはブロックしない）。secret の受け渡しは不要。
リポ変数: `WIF_PROVIDER` / `WIF_SA` / `VERTEX_PROJECT` / `VERTEX_REGION`。caller は job-level（または最上位）permissions で `pull-requests: write` / `id-token: write` / `contents: read` を必ず宣言する（reusable 側は permissions を持たない。未宣言だと WIF 認証とコメント投稿が失敗する）。

| input | 既定 | 説明 |
|---|---|---|
| `model` | `claude-haiku-4-5@20251001` | 使用モデル（Vertex 形式） |
| `max-diff-lines` | `500` | 最大 diff 行数 |
| `fail-on-high` | `false` | HIGH 指摘で失敗にするか |
| `ignore-paths` | `*.lock,*.sum,*.pb.go,*_generated.go` | 除外パターン |

WIF 未設定なら review・投稿を skip し、job は緑のまま notice を出す。Vertex AI の API 失敗や、JSON 配列として読めない応答（```json 囲みは剥がして読む）は `::error::` で job を失敗させ、「指摘なし」とは投稿しない。
`github.base_ref` が空のイベント（push・schedule 等）では差分を取れないため、`::warning::` で skip の理由を出してレビューしない（`git diff` 自体の失敗は job を失敗させる）。
`fail-on-high` は助言用のゲートで、diff 内の指示や `max-diff-lines` を超えた位置への配置ですり抜けられる（仕組み上残る）。

### reviewdog-go / reviewdog-python / reviewdog-rust

| workflow | input（既定） |
|---|---|
| `reviewdog-go` | `working-directory`(`.`) / `go-version`(`1.23`) / `fail-on-error`(`false`) / `runner`(`""`) / `timeout-minutes`(`15`) |
| `reviewdog-python` | `working-directory`(`.`) / `fail-on-error`(`false`) / `strict-ruff`(`false`) / `runner`(`""`) / `timeout-minutes`(`15`) |
| `reviewdog-rust` | `working-directory`(`.`) / `rust-version`(`stable`) / `clippy-args`(`--workspace --all-targets`) / `fail-on-error`(`false`) / `runner`(`""`) / `timeout-minutes`(`15`) |

`go-test` / `reviewdog-go` の `setup-go` cache は github-hosted のみ有効（self-hosted では無効、#88）。

キャッシュ・toolchain の置き場は job ごとの `RUNNER_TEMP` 配下に分ける（#255）。共有のホームに置くと、別 job の build.rs・proc-macro・フックなどが差し替えた実行物を後続 job が使いうるため。速度のために共有を残すものは無い。

| workflow | 分離する環境変数 |
|---|---|
| `reviewdog-rust` / `rust-test` | `CARGO_HOME` / `RUSTUP_HOME`（rustup も RUNNER_TEMP に入れる） |
| `go-test` / `reviewdog-go` | `GOCACHE` / `GOMODCACHE` |
| `pre-commit` | `PRE_COMMIT_HOME` / `PIP_CACHE_DIR` |
| `python-test` | `PIP_CACHE_DIR` |

self-hosted では毎 job で再取得するため初回は遅くなる。github-hosted の cache の key・input は変えていない。

### pre-commit

caller の `.pre-commit-config.yaml` を `pre-commit run --all-files --show-diff-on-failure` で全ファイルに実行する（言語共通）。フックの版は caller の `.pre-commit-config.yaml` が正本。pre-commit 本体の版は workflow 内で `==` 固定。reusable 側は permissions を持たない。caller は `contents: read` を宣言する。job id は `pre-commit`（推奨 caller job id も `pre-commit`）。

| input | 既定 | 説明 |
|---|---|---|
| `working-directory` | `.` | `.pre-commit-config.yaml` のあるディレクトリ |
| `python-version` | `3.12` | pre-commit を動かす Python |
| `runner` | `""` | 通常渡さない（空なら `vars.GATE_RUNNER`） |
| `timeout-minutes` | `15` | job の最大実行時間 |

`PRE_COMMIT_HOME`（`RUNNER_TEMP/pre-commit`）の GitHub cache は github-hosted のみ有効（self-hosted は NFS 共有で競合し冗長なため無効。`python-test` の pip cache と同じ扱い）。

#### pre-commit と言語別 lint の役割分担・移行（#94）

**役割分担**（Python の ruff の例）:

| job | 役割 | 合否への関与 | ruff の版の決まり方 |
|---|---|---|---|
| `pre-commit` | Lint の正本。全ファイルを `.pre-commit-config.yaml` のフックで検査する | 決める（必須チェックにする） | caller の `rev`（`pre-commit` が直接使う） |
| `python-test` の `run-lint` | 移行期間は残す。移行後に caller が `run-lint: false` にできる（下記）。pytest・型検査は残る | 移行期間は決める。移行後は `pre-commit` に任せる | `ruff-version` 入力 > caller の `rev` > 既定版 `0.17.8` |
| `reviewdog-python` | PR の差分へのインラインコメント用 | 決めない（`fail-on-error` の既定は `false`） | caller の `rev` > 既定版 `0.17.8`（#168）。入力は無い |

`reviewdog-python` は caller の `.pre-commit-config.yaml`（リポ直下。`working-directory` 入力ではなく `GITHUB_WORKSPACE` 直下を見る。`python-test` と同じ）の ruff-pre-commit `rev` を読んで ruff を入れる。ファイルが無い・ruff-pre-commit が無い・`rev` が無いときは既定版 `0.17.8`。抜き出しロジックは `python-test` と同じで、`bash tests/ruff-rev/run.sh` が両 workflow を検証する。

**移行手順**（caller が `pre-commit` を導入し、`python-test` の ruff を外すまで）:

1. caller に `.pre-commit-config.yaml` を置き、ruff-pre-commit の hook（`ruff` と `ruff-format`）を入れる。`rev` が ruff の版の正本になる。
2. caller の CI に `pre-commit` job（この reusable）を足す。この間、`python-test` の ruff と `reviewdog-python` は止めず、二重実行を許容する。
3. `pre-commit` を必須チェックにし、通る状態で 1 回以上マージする。これが二重実行の期限。
4. `pre-commit` の ruff hook と `python-test` の ruff の結果が食い違わないことを確認する（版は同じ `rev` から決まるので、食い違うなら設定の差。`pyproject.toml` の ruff 設定と hook の `args` を見比べる）。
5. caller の `python-test` 呼び出しに `run-lint: false` を渡す。`run-tests`（pytest）と `type-check` は変わらず動く。`ruff-version` を渡していたなら不要になるので外す。
6. `reviewdog-python` は、差分コメントが要る間は残す。不要なら caller の job を外す（外しても合否は変わらない）。

戻し方: 手順 5 の `run-lint: false` を消せば `python-test` の ruff が戻る。`pre-commit` job が不要になったら必須チェックから外してから job を消す。

### gitleaks

中身の道具は betterleaks(gitleaks の作者の後継、MIT)。ファイル名・job の id・job 名は、必須チェック `gitleaks / Secrets Scan (gitleaks)` のために変えない。外部への検証(`--validate`・`--analyze`)は常に無効。設定は `.betterleaks.toml`(無ければ `.gitleaks.toml`)、例外は `.betterleaksignore`(`.gitleaksignore` は読めない)。

| input | 既定 | 説明 |
|---|---|---|
| `betterleaks-version` | `2.0.3` | betterleaks CLI の版。sha256 を `gitleaks.yml` に登録した版だけ使える |
| `gitleaks-version` | `""` | 互換のために残している入力(使わない) |
| `fail-on-detect` | `true` | 検出時に失敗にするか |
| `confidence` | `medium` | 失敗にする検出の確信度の下限(`low` / `medium` / `high`)。既定の `medium` は、betterleaks で増えた汎用規則の `low`(テストの値・localhost の接続文字列など)を数えない。厳しくするなら `low` |
| `scan-mode` | `dir` | 走査の範囲。`dir`=作業ツリーのみ(従来どおり) / `git`=履歴(PR は base..head、push は before..after。新規ブランチ等で範囲が取れなければ全履歴)。`git` は履歴の途中で消えた秘密も検出する(`fetch-depth: 0` で所要時間が増える)。`dir`/`git` 以外は失敗 |
| `runner` | `""` | 共通事項を参照 |

### no-ai-artifacts

| input | 既定 | 説明 |
|---|---|---|
| `forbidden-pattern` | `^\.claude/\|(^\|/)\.mcp\.json$` | 追跡されていたら失敗にするパスの拡張正規表現 |

`CLAUDE.md` / `AGENTS.md` は既定で検査しない(公開するかはリポごとの判断)。呼び出し側で `permissions: contents: read` を宣言する。
検出時は `git rm -r --cached` と `.gitignore` 追加で直す。履歴に残った内容(ローカル絶対パス等)は別途確認が要る。

### trivy-scan

| input | 既定 | 説明 |
|---|---|---|
| `severity` | `CRITICAL,HIGH` | 対象の重大度 |
| `scan-image` | `false` | イメージもスキャンするか |
| `image-ref` | `""` | `scan-image=true` 時のイメージ参照 |
| `working-directory` | `.` | スキャン対象ディレクトリ |

SARIF を Security タブに上げるには caller で `security-events: write` を宣言する。

### dep-policy

| input | 既定 | 説明 |
|---|---|---|
| `fail-on-drift` | `false` | drift を検知したら失敗にするか(既定は警告のみ) |
| `policy-ref` | `main` | `scripts/dep-policy-check.py` と `dependency-policy/` を取る qa-workflows の ref。再現性が要るなら commit SHA |

caller のリポ直下に `dep-policy.yaml`(例: `dependency_profile: node-t2@1`)が要る。無ければ notice を出して skip する。
プロファイルは `dependency-policy/profiles/`(`node-t2.yaml`・`python-t2.yaml`)、形式は `dependency-policy/schema.yaml`。

## デプロイ系

### pre-deploy

Docker build + 脆弱性スキャン + migration dry-run。

| input | 既定 | 説明 |
|---|---|---|
| `dockerfile-path` | `Dockerfile` | Dockerfile のパス |
| `build-context` | `.` | build コンテキスト |
| `build-args` | `""` | 追加 build args（改行区切り `KEY=VALUE`） |
| `migration-command` | `""` | dry-run コマンド（空で skip） |
| `audit-type` | `none` | `trivy` / `pip-audit` / `npm-audit` / `none` |
| `audit-path` | `.` | pip-audit / npm-audit の対象 |
| `fail-on-vuln` | `true` | 脆弱性検出で失敗にするか |
| `working-directory` | `.` | 実行ディレクトリ |

### smoke-test

デプロイ後のヘルスチェック。失敗時は output `rollback=true` でロールバックをトリガーできる。
`rollback` は health 失敗・extra-checks 失敗に加え、cancelled と「extra-checks 指定時に extra が実行されなかった場合」も true になる。
output: `rollback`（true/false）、`status-code`。

| input | 既定 | 説明 |
|---|---|---|
| `service-url` | **必須** | ヘルスチェック対象のベース URL |
| `health-path` | `/health` | ヘルスエンドポイント |
| `timeout` | `60` | タイムアウト（秒） |
| `retry-interval` | `5` | リトライ間隔（秒） |
| `expected-status` | `200` | 期待する HTTP ステータス |
| `extra-checks` | `""` | 追加チェック（改行区切り `PATH:STATUS`） |

## E2E

### e2e-playwright

| input | 既定 | 説明 |
|---|---|---|
| `app-dir` | `.` | アプリのディレクトリ |
| `base-url` | `http://app:5173` | テスト対象 URL |
| `node-version` | `20` | 未使用・非推奨（Docker で動くため参照しない。互換のため入力だけ残す） |

secret: `APP_ENV`（任意）。

### api-e2e

k6 シナリオは private の qa-platform（archived）から取得するため、read 権限のある PAT が必要。

| input | 既定 | 説明 |
|---|---|---|
| `compose-file` | `docker-compose.yml` | 起動する compose ファイル |
| `base-url` | `http://app:8080` | テスト対象 URL |
| `k6-script` | `scenarios/crud.js` | k6 シナリオ |
| `duration` | `""` | 実行時間（空で既定） |

secret: `QA_PLATFORM_TOKEN`（**必須**）。

## リポジトリ運用系

### dependabot-auto-merge / dependabot-auto-merge-minor

triage（ラベルを付けるだけ。patch は `patch-pending`、minor は `minor-pending`、major・security は手動）と、
待機ラベル付き PR の昇格（cron）。マージは昇格側（`dependabot-auto-merge-minor`）が担い、
待機は patch 0h・minor 24h、条件は全チェック成功かつ MERGEABLE で、`--squash` で直接マージする。
triage だけを入れた caller では何もマージされないので、両方を入れる。
caller は `contents: write` と `pull-requests: write` を宣言する。詳細は README。

| workflow | input | secret |
|---|---|---|
| `dependabot-auto-merge` | `runner`(`""`) | `alert-token`（任意。**未指定だと security 更新も自動処理される**。Dependabot secrets に登録） |
| `dependabot-auto-merge-minor` | `runner`(`""`)、`dry-run`(`false`。`true` ならマージ・ラベル変更をせず各 PR の判定だけをログに出す。導入前の確認用) | なし |

### pre-commit フックの版の周期更新(reusable なし)

`.pre-commit-config.yaml` の `rev:` の更新は、reusable を作らず caller 側の Dependabot に任せる(#167)。
Dependabot は version updates の ecosystem として `pre-commit` を持つ(github.com。GHES は 3.21 以降)。
`pre-commit autoupdate` を回す workflow が要らない。また `GITHUB_TOKEN` で作った PR は CI が承認待ち(github.com)か起動しない(GHES)が、Dependabot の PR は workflow を起動できる(github.com。GHES は Dependabot 用に Actions の有効化が要る)。caller の CI が secrets を使うなら、Dependabot secrets にも登録する。

caller の `.github/dependabot.yml` に足す例:

```yaml
version: 2
updates:
  - package-ecosystem: pre-commit
    directory: /            # .pre-commit-config.yaml のあるディレクトリ
    schedule:
      interval: weekly
```

- `rev:` が tag の場合は新しい tag に更新する。commit SHA の場合、行末に `# frozen: <版>` コメントがあれば新しい tag の SHA に更新し、コメントも書き換える(`# frozen: v1` のような prefix なら v1.x の最新)。コメントが無ければ既定ブランチの HEAD の SHA に更新する。
- `repo: local` と `repo: meta` のフックは更新の対象外(dependabot-core の file_parser.rb が除外する)。
- security updates(脆弱性アラートからの更新)は pre-commit では使えない。version updates だけ。

出典(2026-12-15 取得): [GitHub docs の対応表(ソース)](https://github.com/github/docs/blob/main/data/reusables/dependabot/supported-package-managers.md)、[changelog 2026-03-10](https://github.blog/changelog/2026-03-10-dependabot-now-supports-pre-commit-hooks/)、Dependabot の PR と workflow は [dependabot-updates-prs-and-actions.md](https://github.com/github/docs/blob/main/data/reusables/dependabot/dependabot-updates-prs-and-actions.md)、`repo: local`/`meta` の除外は [dependabot-core の file_parser.rb](https://github.com/dependabot/dependabot-core/blob/main/pre_commit/lib/dependabot/pre_commit/file_parser.rb)。

### size-label

| input | 既定 | 説明 |
|---|---|---|
| `sizes` | `{"0":"XS","10":"S","30":"M","100":"L","500":"XL","1000":"XXL"}` | 変更行数の閾値と、対応するラベルの JSON |

caller は `pull-requests: write` を宣言する。

### stale-pr

| input | 既定 | 説明 |
|---|---|---|
| `days-before-stale` | `14` | stale 化までの日数 |
| `days-before-close` | `7` | stale 後にクローズするまでの日数 |
| `days-before-issue-stale` | `-1` | Issue を stale にするまでの日数(-1 で Issue は対象外)。stale 化した Issue には `stale` ラベルを付ける |
| `days-before-issue-close` | `-1` | Issue が stale 後にクローズされるまでの日数(-1 でクローズしない)。クローズ理由は `not_planned`。除外ラベル: `keep-open` / `epic` / `needs-human` |

caller は `pull-requests: write` と `issues: write` を宣言する。

### pr-title

PR タイトルを Conventional Commits 形式 (`<type>(<scope>)?(!)?: <subject>`) で検査する。違反時は正しい例と修正コマンド `gh pr edit <番号> --title "..."` を表示。

| input | 既定 | 説明 |
|---|---|---|
| `types` | `feat fix docs style refactor perf test chore ci build revert` | 許可 type（スペース区切り。Conventional Commits の type + `revert`） |

caller は `contents: read` を宣言し、`pull_request` の types に `edited` を含める。job 名は `pr-title-check`（check 名: `<caller job 名> / pr-title-check`）。

### Dependabot が追わない固定版

`.github/dependabot.yml` の ecosystem は `github-actions` のみで、workflow 内の env・input 既定値で版固定した道具は更新 PR が来ない。四半期ごとに最新版を確認する。次の確認日: **2027-03-16**。自動更新の仕組みは、件数が増えてから検討する。

版を足したらこの表も直す(手で管理している)。

| 道具 | ファイル | 現在の版 | 確認方法 |
|---|---|---|---|
| actionlint | `.github/workflows/lint.yml`(`ACTIONLINT_VERSION`) | 1.7.12 | https://github.com/rhysd/actionlint/releases |
| zizmor | `.github/workflows/lint.yml`(`ZIZMOR_VERSION`) | 1.31.1 | https://pypi.org/project/zizmor/ |
| jq | `.github/workflows/lint.yml`(`JQ_VERSION`) | 1.7.1 | https://github.com/jqlang/jq/releases |
| betterleaks | `.github/workflows/gitleaks.yml`(`betterleaks-version` 入力の既定値と sha256 の表) | 2.0.3 | https://github.com/betterleaks/betterleaks/releases |
| ruff(reviewdog-python の fallback) | `.github/workflows/reviewdog-python.yml`(`RUFF_SPEC`。rev が無いときだけ使う) | 0.17.8 | https://pypi.org/project/ruff/ |
| reviewdog(reviewdog-python) | `.github/workflows/reviewdog-python.yml`(reviewdog/action-setup の `reviewdog_version`) | v0.21.3 | https://github.com/reviewdog/reviewdog/releases |
| ruff(python-test の fallback) | `.github/workflows/python-test.yml`(`RUFF_SPEC`。入力も rev も無いときだけ使う) | 0.17.8 | 同上。reviewdog-python の fallback と同じ版に揃える(`bash tests/ruff-rev/run.sh` が一致を検査する) |
| pytest | `.github/workflows/reusable-smoke-self.yml`(`install-command`) | 9.2.0 | https://pypi.org/project/pytest/ |
| pytest-cov | `.github/workflows/reusable-smoke-self.yml`(`install-command`) | 7.1.0 | https://pypi.org/project/pytest-cov/ |
| pyright(lint.yml 自身のテスト用) | `.github/workflows/lint.yml`(`PYRIGHT_VERSION`) | 1.1.414 | https://pypi.org/project/pyright/ |
| pre-commit | `.github/workflows/pre-commit.yml`(Install pre-commit の `pre-commit==`。lint.yml は同じ版をここから読む) | 4.7.0 | https://pypi.org/project/pre-commit/ |
| pip-audit | `.github/workflows/pre-deploy.yml`(`pip-audit==`) | 2.10.1 | https://pypi.org/project/pip-audit/ |
| pyyaml(dep-policy) | `.github/workflows/dep-policy.yml`(`pyyaml==`) | 6.0.5 | https://pypi.org/project/PyYAML/ |
| pyyaml(lint.yml) | `.github/workflows/lint.yml`(`pyyaml==`。2 か所) | 6.0.5 | 同上。dep-policy と同じ版に揃える |

lint.yml の pyright は、このリポ自身のテストのために固定したもので、caller には影響しない。caller の型検査では、pyright・mypy は reusable の入力(`type-check-version`)、ruff は入力 `ruff-version` や caller の rev で caller が版を渡す。上の ruff は、それらが無いときの既定版だけを指す。

## caller 早見表

各 `.github/workflows/*.yml` の実装（冒頭コメント・job の `permissions`・`github-script` / コメント投稿・`id-token` 利用）から作成。YAML と食い違えば YAML が正。
「要確認」は実装から断定できなかった箇所。caller の最小 permissions は `contents: read`（private リポの checkout 用）を前提に、追加分のみ列挙する。

| workflow | caller 必須 permissions（追加分） | 必須・主要 input | 推奨 job id | 補足 |
|---|---|---|---|---|
| `go-test` | `pull-requests: write`（coverage コメント用。無くても soft-fail） | 必須 input なし。`coverage-threshold` | `test-go` | コメント step は `continue-on-error: true` |
| `python-test` | `pull-requests: write`（同上） | 必須 input なし。`coverage-threshold` / `working-directory` | `test-python` | 同上 |
| `rust-test` | `pull-requests: write`（同上） | 必須 input なし。`coverage-threshold` / `test-args` | `test-rust` | 同上 |
| `node-test` | なし | 必須 input なし。`package-manager` / `test-script` | `test-node` | PR コメント投稿なし（実装に `github-script` 無し） |
| `ai-review` | `pull-requests: write` と `id-token: write` | 必須 input なし。リポ変数 `WIF_PROVIDER` 等 | `ai-review` | reusable 側は permissions を持たない（`ai-review.yml` 冒頭コメント。#10 / #8）ため、caller が必ず宣言する。`WIF_PROVIDER` 未設定なら認証 skip |
| `reviewdog-go` / `-python` / `-rust` | `pull-requests: write` と `contents: read`（3 本とも `reporter: github-pr-review` + `GITHUB_TOKEN` でインラインコメントを付ける。reusable に permissions 記載なし。実 caller の forge-dev は `contents: read` / `pull-requests: write` / `checks: write` を宣言して動作。`checks: write` が必須かは未検証） | 必須 input なし。`fail-on-error` | `reviewdog-go` / `reviewdog-python` / `reviewdog-rust` | 言語がジョブ名に入っているため規約どおり |
| `gitleaks` | `contents: read`（冒頭コメントで明記） | 必須 input なし | `gitleaks` | 必須 check に使われる（ADR-006） |
| `no-ai-artifacts` | `contents: read`（冒頭コメントで明記） | 必須 input なし。`forbidden-pattern` | `no-ai-artifacts` | |
| `trivy-scan` | 追加なし。SARIF を Code Scanning に上げる場合のみ `security-events: write` | 必須 input なし。`scan-image` + `image-ref` | `trivy` | SARIF 手順は未宣言でも soft-fail（冒頭コメント） |
| `dep-policy` | `contents: read`（実装は checkout 2 回・pyyaml の pip install・同梱スクリプトの実行のみで、GitHub API 呼び出しなし。読んだ範囲での判断で、権限不足を再現して確かめてはいない） | 必須 input なし。`fail-on-drift` / `policy-ref` | `dep-policy` | caller 直下に `dep-policy.yaml` が無ければ skip |
| `pre-deploy` | 要確認（permissions 記載なし。checkout のみ） | 必須 input なし。`audit-type` / `migration-command` | `pre-deploy` | 内部 job は `build` / `dependency-audit` / `migration-dry-run` |
| `smoke-test` | 要確認（permissions 記載なし） | `service-url`（**必須**） | `smoke-test` | output `rollback` / `status-code` |
| `e2e-playwright` | 要確認（permissions 記載なし） | 必須 input なし。`app-dir` / `base-url` | `e2e-playwright` | secret `APP_ENV`（任意） |
| `api-e2e` | 要確認（permissions 記載なし） | 必須 input なし。`compose-file` / `base-url` / `k6-script` | `api-e2e` | secret `QA_PLATFORM_TOKEN`（**必須**） |
| `dependabot-auto-merge` | `contents: write` と `pull-requests: write`（workflow 全体で宣言。冒頭コメント） | 必須 input なし。secret `alert-token`（任意） | `triage` | `if: github.actor == 'dependabot[bot]'` を caller 側に付ける |
| `dependabot-auto-merge-minor` | `contents: write` と `pull-requests: write`（workflow 全体で宣言。冒頭コメント） | 必須 input なし | `promote` | cron + `workflow_dispatch` の caller 例が冒頭コメントにある |
| `size-label` | `pull-requests: write`（冒頭コメント） | 必須 input なし。`sizes` | `size-label` | |
| `stale-pr` | `pull-requests: write` と `issues: write`（冒頭コメント） | 必須 input なし。`days-before-stale` / `days-before-close` | `stale-pr` | |
| `pr-title` | `contents: read`（冒頭コメント） | 必須 input なし。`types` | `pr-title` | トリガーに `edited` を含める。内部 job 名は `pr-title-check` |

permissions を caller で宣言しないと、reusable 側の要求との不整合で `startup_failure` や権限不足になる（過去のインシデントの教訓）。
`runner` input は共通事項のとおり caller からは通常渡さない。

### job id 命名規約

required check 名は `<caller job id> / <reusable 内部 job id>` になる（例: `test / test`）。汎用名（`test` / `quality`）のまま
複数言語を 1 リポで呼ぶと同名 check が衝突しうる（仕様からの推論。実例は未確認）。そこで次の規約を使う。

- 形式: `<役割>-<言語>`（例: `test-go` / `test-python` / `lint-python`）。言語を持たない workflow は役割のみ（`gitleaks` / `trivy` / `pr-title`）。
- **既存 caller の job id は変更しない**（required check 名が変わり、旧名が永遠に満たされなくなる）。**新規 caller と複言語リポにのみ適用**する。
- job id を変えた場合は、branch protection の required checks 名も合わせて更新する。

## バージョン固定と参照方法

caller が reusable をどの ref で参照するかの方針（#85）。org の設計判断 ADR-035（2026-12-06、Draft）に従う。決定の要点と、#85 の移動タグ案を採らなかった理由は #85 のコメントに記録した。
**この節は方針の記述のみ**で、caller の移行は含まない。

### 方針（ADR-035）

| 対象 | 参照 | 備考 |
|------|------|------|
| gitleaks reusable | `@<40 桁 SHA>` で固定 | セキュリティ用途のため、意図しない変更を受けないようにする |
| それ以外の reusable | `@main` | 修正が自動で届く |

- タグを付ける場合は厳密タグ `vX.Y.Z` とする。**移動タグ（`v1` など）は作らない**。
- qa-workflows の reusable には、本 ADR ではタグを付けない。

### 破壊的変更の定義

`@main` の caller は変更を即時に受けるため、次のいずれかを変えるときは影響する caller を確認してから main に入れる。

- input / secret の名前の変更・削除（必須 input の追加を含む）
- job id の変更（required check 名 `呼び出しジョブ名 / 内側ジョブ名` が変わる）
- required check 名の変更
- 既定値の意味の変更（値の変更で caller の挙動が変わるもの）

### SHA 固定時の注意

- squash 前の feature ブランチの SHA を pin しない。squash merge 後にブランチを消すと、その SHA は到達不能になりうる（#77 の audit が検出）。
  pin するのは main に入ったコミットにする。
- SHA 固定は更新が自動で届かない。gitleaks reusable を変えたときは、caller の SHA を手で更新する（自動で追従する仕組みは未整備）。

## 導入手順

1. 呼び出し側の `.github/workflows/ci.yml` に `uses:` を追加する。
2. `coverage-threshold` は各リポの**実測値**に合わせて設定する（0% の生成コード・cmd が総計を押し下げる）。
3. 導入後、branch protection の required checks 名を確認する。caller の job 名が reusable 内部の job 名と異なると
   `caller / inner` 形式になり、旧名の required check が永遠に満たされない。
