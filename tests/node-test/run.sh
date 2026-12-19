#!/usr/bin/env bash
# node-test.yml の Lint/Build/Test step の run: を取り出し、偽の package manager で実行して挙動を検査する。
# - script がある: pm run が呼ばれる / 無い: skip(成功)
# - package.json が無い・JSON 不正: step が失敗する(skip にしない)
# - script 名に引用符を含んでも JS が壊れない
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WF="${NODE_TEST_WF:-$ROOT/.github/workflows/node-test.yml}"
command -v node >/dev/null || { echo "FAIL: node が無い"; exit 1; }
TMPD="$(mktemp -d)"; trap 'rm -rf "$TMPD"' EXIT
fail=0

# 偽 pm: 受け取った引数を記録する
cat > "$TMPD/fakepm" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$FAKE_LOG"
EOF
chmod +x "$TMPD/fakepm"

# step 名から run: ブロックを取り出す(yaml ライブラリ不要)
extract() { # step-name -> stdout
  awk -v n="      - name: $1" '
    $0 == n { on = 1; next }
    on && /^      - / { exit }
    on && /^        run: \|$/ { r = 1; next }
    on && r { sub(/^          /, ""); print }
  ' "$WF"
}

run_step() { # step-name dir script-name -> exit code (FAKE_LOG に pm 呼び出しを記録)
  extract "$1" > "$TMPD/step.sh"
  [ -s "$TMPD/step.sh" ] || { echo "FAIL: step $1 の run: が取れない"; return 99; }
  : > "$TMPD/log"
  (cd "$2" && FAKE_LOG="$TMPD/log" PM="$TMPD/fakepm" SCRIPT="$3" bash -e -o pipefail "$TMPD/step.sh" >"$TMPD/out" 2>&1)
}

expect() { # label expected-rc expected-log step dir script
  run_step "$4" "$5" "$6"; rc=$?
  log="$(cat "$TMPD/log")"
  if { [ "$2" = ok ] && [ "$rc" = 0 ]; } || { [ "$2" = fail ] && [ "$rc" != 0 ] && [ "$rc" != 99 ]; }; then
    if [ "$log" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: pm 呼び出し='$log' (期待='$3')"; fail=1; fi
  else
    echo "FAIL $1: rc=$rc (期待=$2)"; cat "$TMPD/out"; fail=1
  fi
}

mkdir "$TMPD/good" "$TMPD/none" "$TMPD/broken" "$TMPD/noscripts"
echo '{"scripts":{"lint":"x","build":"x","test":"x","a'"'"'b\"c":"x"}}' > "$TMPD/good/package.json"
echo '{}' > "$TMPD/noscripts/package.json"
echo '{ not json' > "$TMPD/broken/package.json"

for s in Lint Build Test; do
  case "$s" in Lint) sc=lint ;; Build) sc=build ;; Test) sc=test ;; esac
  expect "$s: script あり → pm run" ok "run $sc" "$s" "$TMPD/good" "$sc"
  expect "$s: script 無し → skip" ok "" "$s" "$TMPD/good" "nope"
  expect "$s: scripts キー無し → skip" ok "" "$s" "$TMPD/noscripts" "$sc"
  expect "$s: package.json 無し → 失敗" fail "" "$s" "$TMPD/none" "$sc"
  expect "$s: package.json 不正 → 失敗" fail "" "$s" "$TMPD/broken" "$sc"
  expect "$s: 引用符入り script 名でも実行される" ok "run a'b\"c" "$s" "$TMPD/good" "a'b\"c"
done
exit $fail
