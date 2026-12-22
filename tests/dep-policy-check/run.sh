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

# 4. 異常終了は drift(1) と区別して 2 (#251)
fresh; pkg . 5.9.3 3.6.2 9.31.0
printf 'dependency_profile: node-t2@1\n' > "$TMP/r/dep-policy.yaml"
got=0
python3 "$SCRIPT" --repo-root "$TMP/r" --policy-dir "$TMP/no-such-dir" > "$TMP/out.txt" 2>&1 || got=$?
if [ "$got" = 2 ]; then echo "ok   policy-dir-missing"; else echo "FAIL policy-dir-missing: expected exit 2 got $got"; fail=1; fi

fresh; pkg . 5.9.3 3.6.2 9.31.0
printf 'dependency_profile: no-such-profile@1\n' > "$TMP/r/dep-policy.yaml"
run_case profile-missing 2

fresh; pkg . 5.9.3 3.6.2 9.31.0
printf 'dependency_profile: [unclosed\n  x: : :\n' > "$TMP/r/dep-policy.yaml"
run_case invalid-yaml 2

# 5. 不正な expires は異常終了(2)
fresh; pkg . 5.9.3 3.6.2 9.30.0
printf 'dependency_profile: node-t2@1\noverrides:\n  eslint:\n    version: "9.30.0"\n    reason: x\n    expires: not-a-date\n' > "$TMP/r/dep-policy.yaml"
run_case invalid-expires 2

# 5b. 期限切れ override は drift(1)
fresh; pkg . 5.9.3 3.6.2 9.30.0
printf 'dependency_profile: node-t2@1\noverrides:\n  eslint:\n    version: "9.30.0"\n    reason: x\n    expires: "2000-01-01"\n' > "$TMP/r/dep-policy.yaml"
run_case expired-override 1

# 6. 範囲指定: < は基準値と一致扱いにしない。^ ~ >= は従来どおり剥がす
fresh; pkg . "<5.9.3" 3.6.2 9.31.0
printf 'dependency_profile: node-t2@1\n' > "$TMP/r/dep-policy.yaml"
run_case range-lt-not-match 1

fresh; pkg . "<=5.9.3" 3.6.2 9.31.0
printf 'dependency_profile: node-t2@1\n' > "$TMP/r/dep-policy.yaml"
run_case range-le-not-match 1

fresh; pkg . "^5.9.3" "~3.6.2" ">=9.31.0"
printf 'dependency_profile: node-t2@1\n' > "$TMP/r/dep-policy.yaml"
run_case range-caret-tilde-ge-match 0

# 7. python: 空白・extras 付きの依存を読む
fresh
printf '[project]\nname = "x"\ndependencies = ["ruff >= 0.11.13", "black==24.12.0"]\n[project.optional-dependencies]\ndev = ["pytest[cov]>=8.4.1"]\n' > "$TMP/r/pyproject.toml"
printf 'dependency_profile: python-t2@1\n' > "$TMP/r/dep-policy.yaml"
run_case python-spaces-extras 0

fresh
printf '[project]\nname = "x"\ndependencies = ["ruff >= 0.11.13", "black==24.12.0", "pytest[cov]>=8.0.0"]\n' > "$TMP/r/pyproject.toml"
printf 'dependency_profile: python-t2@1\n' > "$TMP/r/dep-policy.yaml"
run_case python-extras-drift 1

# 8. #271: > は基準値を含まないので一致扱いにしない
fresh; pkg . 5.9.3 3.6.2 ">9.31.0"
printf 'dependency_profile: node-t2@1\n' > "$TMP/r/dep-policy.yaml"
run_case range-gt-not-match 1

# 9. #271: python の pre-release / local 接尾辞・複合指定は一致扱いにしない
fresh
printf '[project]\nname = "x"\ndependencies = ["ruff==0.11.13rc1", "black==24.12.0", "pytest>=8.4.1"]\n' > "$TMP/r/pyproject.toml"
printf 'dependency_profile: python-t2@1\n' > "$TMP/r/dep-policy.yaml"
run_case python-prerelease-not-match 1

fresh
printf '[project]\nname = "x"\ndependencies = ["ruff==0.11.13+local1", "black==24.12.0", "pytest>=8.4.1"]\n' > "$TMP/r/pyproject.toml"
printf 'dependency_profile: python-t2@1\n' > "$TMP/r/dep-policy.yaml"
run_case python-local-not-match 1

fresh
printf '[project]\nname = "x"\ndependencies = ["ruff>=0.11.13", "black==24.12.0", "pytest>=8.4.1,!=8.4.1"]\n' > "$TMP/r/pyproject.toml"
printf 'dependency_profile: python-t2@1\n' > "$TMP/r/dep-policy.yaml"
run_case python-compound-not-match 1

# 9b. 環境マーカー付きの単純指定は従来どおり一致
fresh
printf '[project]\nname = "x"\ndependencies = ["ruff>=0.11.13 ; python_version >= \\"3.9\\"", "black==24.12.0", "pytest>=8.4.1"]\n' > "$TMP/r/pyproject.toml"
printf 'dependency_profile: python-t2@1\n' > "$TMP/r/dep-policy.yaml"
run_case python-marker-match 0

# 10. #271: 壊れた package.json は黙って飛ばさず異常終了(2)
fresh; pkg . 5.9.3 3.6.2 9.31.0
mkdir -p "$TMP/r/sub"; printf '{broken' > "$TMP/r/sub/package.json"
printf 'dependency_profile: node-t2@1\n' > "$TMP/r/dep-policy.yaml"
run_case broken-package-json 2

# 11. #285: profile の tools に無い名前の override も expires を検査する
fresh; pkg . 5.9.3 3.6.2 9.31.0
printf 'dependency_profile: node-t2@1\noverrides:\n  esslint:\n    version: "9.30.0"\n    reason: x\n    expires: "2026-13-40"\n' > "$TMP/r/dep-policy.yaml"
run_case unknown-override-invalid-expires 2

fresh; pkg . 5.9.3 3.6.2 9.31.0
printf 'dependency_profile: node-t2@1\noverrides:\n  esslint:\n    version: "9.30.0"\n    reason: x\n    expires: "2000-01-01"\n' > "$TMP/r/dep-policy.yaml"
run_case unknown-override-expired 1

fresh; pkg . 5.9.3 3.6.2 9.31.0
printf 'dependency_profile: node-t2@1\noverrides:\n  esslint:\n    version: "9.30.0"\n    reason: x\n    expires: "2999-01-01"\n' > "$TMP/r/dep-policy.yaml"
run_case unknown-override-future 0

exit $fail
