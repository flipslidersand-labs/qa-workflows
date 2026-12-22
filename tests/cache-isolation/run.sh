#!/usr/bin/env bash
# reusable workflow が CARGO_HOME・RUSTUP_HOME・PRE_COMMIT_HOME・PIP_CACHE_DIR・GOCACHE・GOMODCACHE を
# job ごとの RUNNER_TEMP 配下に分けていることを grep で確かめる (#255)。
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WF="$ROOT/.github/workflows"
fail=0

need() { # file pattern label
  if grep -qE -- "$2" "$WF/$1"; then
    echo "ok: $1 $3"
  else
    echo "FAIL: $1 に $3 が無い"
    fail=1
  fi
}

for f in reviewdog-rust.yml rust-test.yml; do
  need "$f" 'CARGO_HOME=\$RUNNER_TEMP|base="\$RUNNER_TEMP/rust-home"' 'CARGO_HOME の RUNNER_TEMP 分離'
  need "$f" 'RUSTUP_HOME="\$base/rustup"' 'RUSTUP_HOME の RUNNER_TEMP 分離'
  need "$f" 'echo "CARGO_HOME=\$CARGO_HOME" >> "\$GITHUB_ENV"' 'CARGO_HOME の GITHUB_ENV 出力'
  need "$f" 'echo "RUSTUP_HOME=\$RUSTUP_HOME" >> "\$GITHUB_ENV"' 'RUSTUP_HOME の GITHUB_ENV 出力'
  need "$f" 'echo "\$CARGO_HOME/bin" >> "\$GITHUB_PATH"' 'CARGO_HOME/bin の PATH 追加'
done
need pre-commit.yml 'PRE_COMMIT_HOME=\$RUNNER_TEMP/' 'PRE_COMMIT_HOME の RUNNER_TEMP 分離'
need pre-commit.yml 'PIP_CACHE_DIR=\$RUNNER_TEMP/' 'PIP_CACHE_DIR の RUNNER_TEMP 分離'
need python-test.yml 'PIP_CACHE_DIR=\$RUNNER_TEMP/' 'PIP_CACHE_DIR の RUNNER_TEMP 分離'
for f in dep-policy.yml pre-deploy.yml reviewdog-python.yml; do
  need "$f" 'PIP_CACHE_DIR=\$RUNNER_TEMP/' 'PIP_CACHE_DIR の RUNNER_TEMP 分離'
done
for f in go-test.yml reviewdog-go.yml; do
  need "$f" 'GOCACHE=\$RUNNER_TEMP/' 'GOCACHE の RUNNER_TEMP 分離'
  need "$f" 'GOMODCACHE=\$RUNNER_TEMP/' 'GOMODCACHE の RUNNER_TEMP 分離'
done

# 分離の step は、キャッシュを使う step(setup-*)より前になければ効かない
before() { # file isolate-pattern setup-pattern
  a="$(grep -nE -- "$2" "$WF/$1" | head -1 | cut -d: -f1)"
  b="$(grep -nE -- "$3" "$WF/$1" | head -1 | cut -d: -f1)"
  if [ -n "$a" ] && [ -n "$b" ] && [ "$a" -lt "$b" ]; then
    echo "ok: $1 の分離は $3 より前"
  else
    echo "FAIL: $1 の分離 step が $3 より前に無い"
    fail=1
  fi
}
before reviewdog-rust.yml 'Isolate CARGO_HOME' 'dtolnay/rust-toolchain@'
before pre-commit.yml 'Isolate PRE_COMMIT_HOME' 'actions/setup-python@'
before python-test.yml 'Isolate PIP_CACHE_DIR' 'actions/setup-python@'
for f in dep-policy.yml pre-deploy.yml reviewdog-python.yml; do
  before "$f" 'Isolate PIP_CACHE_DIR' '^ +(run: +)?(python -m )?pip install'
done
before go-test.yml 'Isolate GOCACHE' 'actions/setup-go@'
before reviewdog-go.yml 'Isolate GOCACHE' 'actions/setup-go@'

# reviewdog-rust の rustup-init の版と sha256 が rust-test.yml とずれていないこと
for key in 'rustup_ver=' 'x86_64\) triple=' 'aarch64\) triple='; do
  a="$(grep -E -- "$key" "$WF/reviewdog-rust.yml" | sed 's/^ *//')"
  b="$(grep -E -- "$key" "$WF/rust-test.yml" | sed 's/^ *//')"
  if [ -n "$a" ] && [ "$a" = "$b" ]; then
    echo "ok: rustup-init の $key が rust-test.yml と一致"
  else
    echo "FAIL: rustup-init の $key が rust-test.yml とずれている"
    fail=1
  fi
done

[ "$fail" = 0 ] && echo "PASS" || { echo "NG"; exit 1; }
