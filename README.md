# qa-workflows

Release type: `workflow`

## Status / 現状

- Updated: 2026-12-27 / 更新日: 2026-12-27
- Stage: 22 reusable workflows are provided, and fixes are ongoing. The latest change (#326) corrects the labels on updated Dependabot PRs. No version tags yet. / 段階: 再利用 workflow を 22 本配っていて、直しを続けている。直近の変更(#326)は、更新された Dependabot の PR のラベルの付け直し。版のタグはまだ無い。
- Next: Close the remaining gaps in Dependabot auto-merge (#328, #327), then decide what to do with the four workflows that have no known callers (#286). / 次にやること: Dependabot の自動マージに残る判定の穴(#328・#327)を直す。次に、呼び出し元が見つかっていない 4 本の扱い(#286)を決める。

## Analysis / 分析

- [Analysis](docs/analysis.md) (Japanese): guidelines for changes, assessment, and improvements / 改修の指針・観点別の評価・改善点
- [Metrics](docs/metrics.csv): weekly commits, pull requests, and issues / 週ごとのコミット・PR・Issue など

## English

### Overview

Shared **reusable GitHub Actions workflows** for flipslidersand-labs (public source).

The private [qa-platform](https://github.com/flipslidersand-labs/qa-platform) repo contains eval datasets and stays private. A public repo cannot call a reusable workflow that lives in a private repo (a GitHub restriction), so the workflow YAML is split out into this public repo. Both public and private repos can call it.

### Quick start

```yaml
jobs:
  test:
    uses: flipslidersand-labs/qa-workflows/.github/workflows/go-test.yml@main
    with:
      go-version: "1.25"
      coverage-threshold: 60
```

Inputs, required caller permissions, and recommended job ids for every workflow are in [docs/reusable-workflows.md](docs/reusable-workflows.md). Per-workflow usage notes are in the Japanese section below. gitleaks is pinned to a 40-character commit SHA (ADR-035); other reusables use `@main`.

### Provided workflows

| File | Purpose |
|------|---------|
| `go-test.yml` | Go test + vet + build + coverage |
| `python-test.yml` | pytest + coverage |
| `rust-test.yml` | Rust tests (cargo-llvm-cov coverage gate when `run-coverage=true`) |
| `node-test.yml` | install, lint, build, test (skipped when package.json has no matching script) |
| `e2e-playwright.yml` | Playwright E2E |
| `api-e2e.yml` | API E2E |
| `ai-review.yml` | Claude AI review |
| `pre-deploy.yml` | Docker build + vulnerability scan + migration dry-run |
| `smoke-test.yml` | Post-deploy health check |
| `gitleaks.yml` | Secret scan (betterleaks CLI; file and job names stay `gitleaks` for required checks) |
| `no-ai-artifacts.yml` | Fails if AI work artifacts (`.claude/`, `.mcp.json`) are tracked |
| `trivy-scan.yml` | Vulnerability / misconfiguration scan (trivy) with Code Scanning SARIF upload |
| `dep-policy.yml` | Detects drift from the dependency baseline (warn-only by default) |
| `pre-commit.yml` | Runs the caller's `.pre-commit-config.yaml` on all files |
| `reviewdog-go.yml` | Go lint via reviewdog |
| `reviewdog-python.yml` | Python lint via reviewdog |
| `reviewdog-rust.yml` | Rust lint (clippy) via reviewdog |
| `size-label.yml` | Size label by changed lines on a PR |
| `stale-pr.yml` | Marks inactive PRs stale, then closes them |
| `dependabot-auto-merge.yml` | Dependabot PR triage (labels by patch / minor / major / security) |
| `dependabot-auto-merge-minor.yml` | Promotes labeled PRs to merge after the wait period (cron) |
| `pr-title.yml` | Conventional Commits check for PR titles |

Composite action: `.github/actions/coverage-comment` posts (or updates) a coverage comment on a PR. It is used by `go-test.yml`, `python-test.yml` and `rust-test.yml`.

This repo's own CI: lint.yml, gitleaks-self.yml, no-ai-artifacts-self.yml, pr-title-self.yml, reusable-smoke-self.yml.

### Documentation

- [CHANGELOG.md](CHANGELOG.md): change history
- [docs/reusable-workflows.md](docs/reusable-workflows.md): input reference, caller cheat sheet, version pinning policy
- [errors/](errors/): records of incidents and fixes (pitfalls)
- [dependency-policy/](dependency-policy/): profiles and schema for dep-policy

Layout: `.github/workflows/` (reusables and this repo's own CI), `.github/actions/` (composite action), `scripts/` (audit and check scripts), `tests/` (checks run from lint), `dependency-policy/` (dependency baselines), `errors/` (incident records). See the diagram in the Japanese section.

### Runner

Reusables read only `vars.GATE_RUNNER` unless a runner input is given, and have no default (ADR-010). If it is unset, `runs-on` is empty and the run fails. Private repos receive the org variable `GATE_RUNNER=linux-general`. Public repos do not receive org variables, so **a repo variable `GATE_RUNNER` is required** (currently `ubuntu-latest`, GitHub-hosted).

---

## 日本語

flipslidersand-labs 共通の **reusable GitHub Actions workflows**（public source）。

private の [qa-platform](https://github.com/flipslidersand-labs/qa-platform) は eval データセット等を含むため private のまま。
**public リポからは private リポの reusable workflow を呼び出せない**（GitHub 制約）ため、
workflow YAML のみを本 public リポに分離し、public / private 双方から呼び出せるようにする。

### 使い方

```yaml
jobs:
  test:
    uses: flipslidersand-labs/qa-workflows/.github/workflows/go-test.yml@main
    with:
      go-version: "1.25"
      coverage-threshold: 60
```

各 workflow の input 仕様は [docs/reusable-workflows.md](docs/reusable-workflows.md) を参照。

### 提供 workflow

| ファイル | 内容 |
|----------|------|
| `go-test.yml` | Go test + vet + build + coverage |
| `python-test.yml` | pytest + coverage |
| `e2e-playwright.yml` | Playwright E2E |
| `api-e2e.yml` | API E2E |
| `ai-review.yml` | Claude AI レビュー |
| `pre-deploy.yml` | Docker build + 脆弱性スキャン + migration dry-run |
| `smoke-test.yml` | デプロイ後ヘルスチェック |
| `gitleaks.yml` | シークレット静的スキャン(betterleaks CLI。必須チェックのため、ファイル名・job 名は gitleaks のまま) |
| `no-ai-artifacts.yml` | AI 作業副産物(`.claude/` 配下・`.mcp.json`)の追跡を検出して失敗にする |
| `trivy-scan.yml` | 脆弱性/設定ミススキャン(trivy) + Code Scanning SARIF連携 |
| `dependabot-auto-merge.yml` | Dependabot PRのtriage(ラベルを付けるだけ。patch/minorは待機ラベル、major・security手動レビュー) |
| `dependabot-auto-merge-minor.yml` | 待機ラベルのPRを昇格してマージ(cron。patchは待機0h、minorは24h。全チェック成功とMERGEABLEが条件) |
| `pr-title.yml` | PRタイトルのConventional Commits検査(違反時は正しい例と`gh pr edit`コマンドを表示) |
| `dep-policy.yml` | 依存ベースラインからの drift 検知（既定は警告のみの助言） |
| `node-test.yml` | install → lint → build → test（package.json に該当 script が無ければ skip） |
| `rust-test.yml` | Rust のテスト（`run-coverage=true` で cargo-llvm-cov のカバレッジ gate） |
| `pre-commit.yml` | caller の `.pre-commit-config.yaml` を全ファイルに実行 |
| `reviewdog-go.yml` | reviewdog による Go の lint |
| `reviewdog-python.yml` | reviewdog による Python の lint |
| `reviewdog-rust.yml` | reviewdog による Rust の lint（clippy） |
| `size-label.yml` | PR の変更行数に応じたサイズラベル付与 |
| `stale-pr.yml` | 一定期間更新のない PR を stale 化し、さらに経過後にクローズ |

このリポ自身の CI: lint.yml・gitleaks-self.yml・no-ai-artifacts-self.yml・pr-title-self.yml・reusable-smoke-self.yml

提供 composite action:

| パス | 内容 |
|------|------|
| `.github/actions/coverage-comment` | PR に coverage コメントを投稿（既存コメントがあれば更新）。`go-test.yml`・`python-test.yml`・`rust-test.yml` が使用 |

各 workflow の caller 必須 permissions・主要 input・推奨 job id は [早見表](docs/reusable-workflows.md#caller-早見表) に集約している。

### api-e2e の使い方

`qa-platform`（k6 シナリオの取得元）は private リポのため、caller のデフォルト
`GITHUB_TOKEN` ではチェックアウトできない。qa-platform への read アクセス権を持つ
PAT を `QA_PLATFORM_TOKEN` として渡す。

```yaml
jobs:
  api-e2e:
    uses: flipslidersand-labs/qa-workflows/.github/workflows/api-e2e.yml@main
    secrets:
      QA_PLATFORM_TOKEN: ${{ secrets.QA_PLATFORM_TOKEN }}
```

### gitleaks の使い方

呼び出し側で `permissions: contents: read` を明記する（reusable workflow 側に
job-level permissions を持たせて呼び出し元の permissions を上書きし、
startup_failure を招いた過去の事故を避けるため）。

```yaml
jobs:
  gitleaks:
    permissions:
      contents: read
    uses: flipslidersand-labs/qa-workflows/.github/workflows/gitleaks.yml@<40 桁の commit SHA>
```

gitleaks は SHA で固定する（ADR-035）。他の reusable は `@main`。

### ai-review の使い方

呼び出し側で `pull-requests: write` / `id-token: write` / `contents: read` を必ず明記する
（reusable 側は permissions を持たない。未宣言だと WIF 認証とコメント投稿が失敗する）。
input とリポ変数は [docs/reusable-workflows.md](docs/reusable-workflows.md#ai-review) を参照。

```yaml
jobs:
  ai-review:
    permissions:
      contents: read
      pull-requests: write
      id-token: write
    uses: flipslidersand-labs/qa-workflows/.github/workflows/ai-review.yml@main
```

### pr-title の使い方

呼び出し側で `permissions: contents: read` を明記し、トリガーに `edited` を含める
（タイトル修正で再検査させるため）。job 名は固有名 `pr-title-check`。
呼び出し側の check 名は `<caller job 名> / pr-title-check`（下記例なら `pr-title / pr-title-check`）。

```yaml
on:
  pull_request:
    types: [opened, edited, synchronize, reopened]

jobs:
  pr-title:
    permissions:
      contents: read
    uses: flipslidersand-labs/qa-workflows/.github/workflows/pr-title.yml@main
```

### trivy-scan の使い方

`pre-deploy.yml` の `audit-type: trivy` は build 済みイメージの軽量な fs スキャン（table出力のみ）。
`trivy-scan.yml` はそれとは別に、misconfig 検出と GitHub Security タブへの SARIF 連携、
および任意のイメージスキャンを行う独立ワークフロー。secret はスキャンしない（`gitleaks.yml` に一任）。

SARIF アップロード（Code Scanning 連携）を機能させたい場合、呼び出し側で
`permissions: security-events: write` を明示する（未宣言でも fs/misconfig ゲート自体は動作し、
SARIF アップロードのみ soft-fail する）。

```yaml
jobs:
  trivy:
    permissions:
      security-events: write
    uses: flipslidersand-labs/qa-workflows/.github/workflows/trivy-scan.yml@main
    with:
      severity: "CRITICAL,HIGH"
      scan-image: true
      image-ref: "myapp:${{ github.sha }}"
```

### dependabot-auto-merge の使い方

PRをマージするため `contents: write` + `pull-requests: write` が必須。gitleaksと同様の理由で
reusable workflow 側に job-level permissions を持たせていないため、**caller が明示的に
両方の permissions を宣言すること**（未宣言のまま呼ぶと権限不足でマージ操作が失敗する）。

```yaml
# .github/workflows/dependabot-auto-merge.yml (caller)
name: Dependabot Auto-merge
on:
  pull_request:
    types: [opened, synchronize, reopened]
permissions:
  contents: write
  pull-requests: write
jobs:
  triage:
    if: github.actor == 'dependabot[bot]'
    uses: flipslidersand-labs/qa-workflows/.github/workflows/dependabot-auto-merge.yml@main
```

```yaml
# .github/workflows/dependabot-auto-merge-minor.yml (caller)
name: Dependabot Auto-merge (minor, 24h wait)
on:
  schedule:
    - cron: "0 * * * *"
  workflow_dispatch: {}
permissions:
  contents: write
  pull-requests: write
jobs:
  promote:
    uses: flipslidersand-labs/qa-workflows/.github/workflows/dependabot-auto-merge-minor.yml@main
```

各リポの `.github/dependabot.yml` 自体(package-ecosystem設定)はこれまで通り個別管理。

前提と注意:

- triage はラベルを付けるだけで、マージは promoter（`dependabot-auto-merge-minor.yml`）が担う
  （patch は待機 0h、minor は 24h。全チェック成功と MERGEABLE が条件）。両方の caller が要る。
- **セキュリティ更新の除外には `alert-token` secret が必要**。fetch-metadata の `alert-lookup` は
  `github.token` では動かないため、`Dependabot alerts: Read only` 権限の fine-grained PAT か
  App トークンを渡す。未指定の場合、セキュリティ更新も通常の patch/minor と同じく自動処理される
  （dependency-group 名に `security` を含むものだけは除外される）。
  Dependabot が起動した run からは **Dependabot secrets** しか参照できないので、
  Actions secrets ではなく Dependabot secrets に登録すること。

  ```yaml
  jobs:
    triage:
      if: github.actor == 'dependabot[bot]'
      uses: flipslidersand-labs/qa-workflows/.github/workflows/dependabot-auto-merge.yml@main
      secrets:
        alert-token: ${{ secrets.DEPENDABOT_ALERT_TOKEN }}
  ```

### 文書

- [CHANGELOG.md](CHANGELOG.md): 変更履歴
- [docs/reusable-workflows.md](docs/reusable-workflows.md): reusable の input 仕様・caller 早見表・バージョン固定の方針
- [errors/](errors/): 事故と対処の記録（落とし穴）
- [dependency-policy/](dependency-policy/): dep-policy のプロファイルとスキーマ

### 構成

| ディレクトリ | 責務 |
|--------------|------|
| `.github/workflows/` | reusable workflow と、このリポ自身の CI |
| `.github/actions/` | composite action |
| `scripts/` | 監査・検査スクリプト |
| `tests/` | lint から呼ぶ検査 |
| `dependency-policy/` | 依存ベースライン |
| `errors/` | 事故と対処の記録 |

```mermaid
flowchart LR
  caller["caller の workflow"] --> reusable["reusable workflow<br/>(go-test.yml / python-test.yml / rust-test.yml ほか)"]
  reusable --> action["composite action<br/>coverage-comment"]
```

### runner 選択

reusable は runner input 未指定なら `vars.GATE_RUNNER` のみを参照し、既定値を持たない（ADR-010）。変数が未設定なら `runs-on` が空になりエラーで止まる。
private リポは org 変数 `GATE_RUNNER=linux-general` が届く。public リポは org 変数が届かないため、**リポ変数 `GATE_RUNNER` の設定が必須**（現状は GitHub-hosted を使う `ubuntu-latest`）。

### 展開状況の監査（`scripts/qa-workflows-audit.mjs`）

org（`flipslidersand` / `flipslidersand-labs`）の全リポで、本リポの reusable workflow が導入済みかを監査する。
追跡 issue は [#37](https://github.com/flipslidersand-labs/qa-workflows/issues/37)。要 Node.js と、実行者の `gh` 認証。

```bash
node scripts/qa-workflows-audit.mjs                          # レポートのみ（dry-run）。全リポで約4〜5分
node scripts/qa-workflows-audit.mjs --repo=owner/name        # 1リポのみ
node scripts/qa-workflows-audit.mjs --apply                  # issue を実際に close / create
```

- **GitHub 上の default branch を見る**: ローカルチェックアウトは見ない。ローカル未 fetch による大量の偽陰性が出たため（2026-09-13）。
- 自動化は機械的に判定できる範囲のみ: 導入済みなのに open の追跡 issue が残っている → close、未導入・CI あり・言語判定可・追跡 issue 無し → issue 作成。独自 CI の方が高機能、lint 修正が大規模、といった質的判断は `needs-review` としてレポートに出すだけ。
- dependabot 自動マージ caller の検査（#107）: `dependabot-auto-merge*.yml` が triage（`dependabot-auto-merge.yml`）と promoter（`-minor.yml`）の**両方**を reusable で持つか（reusable を1つも使わない独自実装は対象外）、判定集約を含む版（#108 のマージコミット `2ca417c` 以降。`@main` は新版扱い）を指しているかを報告する。レポートのみで issue は作らない。到達不能 SHA は上記 pin チェックの結果を使う。
- **`--apply` は org 内の他リポに issue を作る/閉じる**。認証は実行者の `gh` に依存する。まず dry-run で内容を確認してから実行すること。CI 化はスコープ外。
