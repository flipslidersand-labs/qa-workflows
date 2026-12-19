# CLAUDE.md

flipslidersand-labs の reusable GitHub Actions workflows(public)。input 仕様の正本は `docs/reusable-workflows.md`、YAML と食い違えば YAML が正。

## 検査(CI の lint.yml と同じ。手元で実行可)

```bash
actionlint -color                                              # 要 actionlint + shellcheck
bash scripts/check-or-true.sh                                  # `|| true` の握りつぶし(許容は行末 `# allow-true: 理由`)
python3 scripts/check-reusable-permissions.py .github/workflows/*.yml   # reusable に permissions を置かない
bash tests/smoke-inputs/run.sh                                 # smoke-test.yml の inputs 二重定義のずれ
```

ほかの検査は `tests/<名前>/run*.sh`。追加のツールが要らない `run*.sh` は、置くだけで lint が走らせる。ツールが要る検査は `tests/<名前>/NEEDS_TOOLS`(lint は有無だけを見る)を置き、`.github/workflows/lint.yml` に専用の step を足す(#213)。`*.test.mjs` は NEEDS_TOOLS の有無に関係なく、専用の step が無いと lint が赤になる。

## 触るときの注意

- reusable に `permissions:` を置かない(caller の権限を上書きし、呼び出し元が startup_failure になる)。
- caller の多くは `@main` を参照する。input・secret の名前、job id、既定値の意味を変えるのは破壊的変更(`docs/reusable-workflows.md` の「破壊的変更の定義」)。
- gitleaks reusable だけは caller が SHA で固定する。変えたら caller の SHA 更新が要る。
- composite action(`.github/actions/`)は、追加する PR では参照できない。action を先にマージする。
- 公開リポなので、ローカルのパス・内部 IP・ホスト名・個人情報・非公開リポの名前を書かない(実際に checkout する qa-platform は除く)。
