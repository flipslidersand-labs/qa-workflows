#!/usr/bin/env bash
# pre-deploy.yml の npm audit step が、fail-on-vuln=false でも「脆弱性検出」以外の失敗
# (ENOLOCK・通信失敗・JSON でない出力)を失敗にし、脆弱性検出だけを許容することを確かめる。
# 偽の npm を PATH に置く。実際の node は使う(JSON 判定に必要)。
# WF 環境変数で検査対象の workflow を差し替えられる。
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
wf="${WF:-$root/.github/workflows/pre-deploy.yml}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

if ! command -v node > /dev/null 2>&1; then
  echo "FAIL: node が無い" >&2
  exit 1
fi

awk '
  /^      - name: npm audit$/ { in_step = 1; next }
  in_step && /^        run: \|$/ { in_run = 1; next }
  in_run && /^          / { sub(/^          /, ""); print; next }
  in_run && /^$/ { print; next }
  in_run { exit }
' "$wf" > "$tmp/step.sh"

if [ ! -s "$tmp/step.sh" ]; then
  echo "FAIL: npm audit step が見つからない" >&2
  exit 1
fi

mkdir "$tmp/bin"
cat > "$tmp/bin/npm" <<'EOF'
#!/usr/bin/env bash
# FAKE_RC と FAKE_OUT(ファイル)で npm audit の結果を模す
if [ -n "${FAKE_OUT:-}" ]; then cat "$FAKE_OUT"; fi
exit "${FAKE_RC:-0}"
EOF
chmod +x "$tmp/bin/npm"

printf '%s' '{"metadata":{"vulnerabilities":{"high":2,"total":2}}}' > "$tmp/vuln.json"
printf '%s' '{"metadata":{"vulnerabilities":{"high":0,"total":0}}}' > "$tmp/clean.json"
printf '%s' '{"error":{"code":"ENOLOCK","summary":"audit requires a lockfile"}}' > "$tmp/enolock.json"
printf '%s' '{"error":{"code":"ENOTFOUND","summary":"request failed"}}' > "$tmp/net.json"
printf '%s' 'npm ERR! network' > "$tmp/garbage.txt"
: > "$tmp/empty.txt"

fail=0
# run <名前> <fail-on-vuln> <rc> <出力ファイル or ""> <期待: ok|ng>
run() {
  local name="$1" fov="$2" rc="$3" outf="$4" want="$5" got=ok
  if ! (cd "$tmp" && PATH="$tmp/bin:$PATH" FAIL_ON_VULN="$fov" FAKE_RC="$rc" FAKE_OUT="$outf" \
    bash "$tmp/step.sh" > "$tmp/log" 2>&1); then
    got=ng
  fi
  if [ "$got" != "$want" ]; then
    echo "FAIL: $name (fail-on-vuln=$fov rc=$rc): 期待 $want, 実際 $got" >&2
    fail=1
  fi
}

run "clean" false 0 "$tmp/clean.json" ok
run "vuln allowed" false 1 "$tmp/vuln.json" ok
run "vuln blocks when fail-on-vuln=true" true 1 "$tmp/vuln.json" ng
run "ENOLOCK" false 1 "$tmp/enolock.json" ng
run "network" false 1 "$tmp/net.json" ng
run "non-JSON output" false 1 "$tmp/garbage.txt" ng
run "empty output" false 1 "$tmp/empty.txt" ng
run "other rc" false 2 "$tmp/vuln.json" ng

if [ "$fail" -ne 0 ]; then
  exit 1
fi
echo "OK: pre-deploy npm audit"
