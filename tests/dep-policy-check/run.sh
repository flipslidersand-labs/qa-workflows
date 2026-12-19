#!/usr/bin/env bash
# scripts/dep-policy-check.py の誤合格回帰テスト (#197)
# DEP_POLICY_SCRIPT で検査対象のスクリプトを差し替えられる(修正前コードでの再現確認用)。
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="${DEP_POLICY_SCRIPT:-$ROOT/scripts/dep-policy-check.py}"
POLICY="$ROOT/dependency-policy"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
fail=0
n=0
# run_case name expected-exit  (dep-policy.yaml は $TMP/r/ に用意済みの前提)
run_case() {
  got=0
  python3 "$SCRIPT" --repo-root "$TMP/r" --policy-dir "$POLICY" > "$TMP/out.txt" 2>&1 || got=$?
  if [ "$got" = "$2" ]; then echo "ok   $1"; else echo "FAIL $1: expected exit $2 got $got"; sed 's/^/    /' "$TMP/out.txt"; fail=1; fi
}
fresh() { rm -rf "$TMP/r"; mkdir -p "$TMP/r"; }
pkg() { # dir ts prettier eslint
  mkdir -p "$TMP/r/$1"
  printf '{"devDependencies":{"typescript":"%s","prettier":"%s","eslint":"%s"}}' "$2" "$3" "$4" > "$TMP/r/$1/package.json"
}

# 基準: 全部一致で合格
fresh; pkg . 5.9.3 3.6.2 9.31.0
printf 'dependency_profile: node-t2@1\n' > "$TMP/r/dep-policy.yaml"
run_case baseline-ok 0

# 1. override があっても依存が欠けていれば不合格
fresh; pkg . 5.9.3 3.6.2 9.31.0
rm "$TMP/r/package.json"
printf '{"devDependencies":{"typescript":"5.9.3","prettier":"3.6.2"}}' > "$TMP/r/package.json"
printf 'dependency_profile: node-t2@1\noverrides:\n  eslint:\n    version: "9.30.0"\n    reason: x\n' > "$TMP/r/dep-policy.yaml"
run_case override-missing 1

# 1b. override の版と実際の版が違えば不合格
fresh; pkg . 5.9.3 3.6.2 9.29.0
printf 'dependency_profile: node-t2@1\noverrides:\n  eslint:\n    version: "9.30.0"\n    reason: x\n' > "$TMP/r/dep-policy.yaml"
run_case override-mismatch 1

# 1c. override の版と実際の版が一致すれば合格
fresh; pkg . 5.9.3 3.6.2 9.30.0
printf 'dependency_profile: node-t2@1\noverrides:\n  eslint:\n    version: "9.30.0"\n    reason: x\n' > "$TMP/r/dep-policy.yaml"
run_case override-match 0

# 2. profile の @版 が profile ファイルの version と違えば不合格
fresh; pkg . 5.9.3 3.6.2 9.31.0
printf 'dependency_profile: node-t2@999\n' > "$TMP/r/dep-policy.yaml"
run_case profile-version-mismatch 1

# 3. 複数 package.json: 2 つ目だけ版が違っても不合格
fresh; pkg . 5.9.3 3.6.2 9.31.0; pkg sub 5.9.3 3.6.2 9.0.0
printf 'dependency_profile: node-t2@1\n' > "$TMP/r/dep-policy.yaml"
run_case multi-package-json 1

exit $fail
