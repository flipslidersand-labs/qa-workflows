#!/usr/bin/env bash
# smoke-test.yml の rollback 決定部(BEGIN/END smoke-rollback-decide 区間)を取り出してケース別に検証する (#89)
# あわせて health check ループ(BEGIN/END smoke-check-loop 区間)が TIMEOUT で curl 中も打ち切ることを検証する
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
YML="$ROOT/.github/workflows/smoke-test.yml"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
awk '/# END smoke-rollback-decide/{f=0} f{sub(/^          /,""); print} /# BEGIN smoke-rollback-decide/{f=1}' "$YML" > "$TMP/decide.sh"
[ -s "$TMP/decide.sh" ] || { echo "FAIL: 決定ロジックが見つからない"; exit 1; }
awk '/# END smoke-check-loop/{f=0} f{sub(/^          /,""); print} /# BEGIN smoke-check-loop/{f=1}' "$YML" > "$TMP/loop.sh"
[ -s "$TMP/loop.sh" ] || { echo "FAIL: health check ループが見つからない"; exit 1; }
fail=0
check() { # name expected CHECK_OUTCOME EXTRA_OUTCOME [EXTRA_CHECKS]
  : > "$TMP/out"
  CHECK_OUTCOME="$3" EXTRA_OUTCOME="$4" EXTRA_CHECKS="${5:-}" GITHUB_OUTPUT="$TMP/out" bash "$TMP/decide.sh" >/dev/null
  got="$(cat "$TMP/out")"
  if [ "$got" = "rollback=$2" ]; then echo "ok   $1"; else echo "FAIL $1: expected rollback=$2 got '$got'"; fail=1; fi
}
check normal-no-extra      false success skipped
check normal-with-extra    false success success
check health-fail          true  failure skipped
check extra-fail           true  success failure
check health-cancelled     true  cancelled skipped
check extra-cancelled      true  success cancelled
check extra-skipped-with-checks true success skipped "/a:200"
check extra-success-with-checks false success success "/a:200"

# extra-checks の行は最後の ':' で分ける(path に ':' を含んでよい)
awk '/# END smoke-extra-loop/{f=0} f{sub(/^          /,""); print} /# BEGIN smoke-extra-loop/{f=1}' "$YML" > "$TMP/extra.sh"
[ -s "$TMP/extra.sh" ] || { echo "FAIL: extra ループが見つからない"; exit 1; }
mkdir "$TMP/bin"
cat > "$TMP/bin/curl" <<'EOF'
#!/usr/bin/env bash
for a in "$@"; do case "$a" in http*) echo "$a" >> "$CURL_LOG" ;; esac; done
echo 200
EOF
chmod +x "$TMP/bin/curl"
: > "$TMP/curl.log"
PATH="$TMP/bin:$PATH" CURL_LOG="$TMP/curl.log" BASE_URL=http://x CHECKS='/api?t=10:00:200' \
  bash "$TMP/extra.sh" >/dev/null
rc=$?
if [ "$rc" = 0 ] && [ "$(cat "$TMP/curl.log")" = 'http://x/api?t=10:00' ]; then
  echo "ok   extra-path-with-colon"
else
  echo "FAIL extra-path-with-colon: rc=$rc url='$(cat "$TMP/curl.log")'"; fail=1
fi

# curl が --max-time を無視して 3 秒かかる偽物。TIMEOUT=2 なら 1 回で打ち切る。
cat > "$TMP/bin/curl" <<'EOF'
#!/usr/bin/env bash
while [ $# -gt 0 ]; do
  [ "$1" = "--max-time" ] && echo "$2" >> "$CURL_LOG"
  shift
done
sleep 3
echo 500
EOF
chmod +x "$TMP/bin/curl"
: > "$TMP/out"; : > "$TMP/curl.log"
t0=$SECONDS
PATH="$TMP/bin:$PATH" CURL_LOG="$TMP/curl.log" GITHUB_OUTPUT="$TMP/out" \
  SERVICE_URL=http://x HEALTH_PATH=/h TIMEOUT=2 RETRY_INTERVAL=1 EXPECTED_STATUS=200 \
  bash "$TMP/loop.sh" >/dev/null
rc=$?
dt=$((SECONDS - t0))
first="$(head -n1 "$TMP/curl.log")"
calls="$(wc -l < "$TMP/curl.log")"
if [ "$rc" = 1 ] && [ "$first" = 2 ] && [ "$calls" = 1 ] && [ "$dt" -le 7 ] && grep -qx 'status_code=500' "$TMP/out" && ! grep -q rollback "$TMP/out"; then
  echo "ok   timeout-during-curl"
else
  echo "FAIL timeout-during-curl: rc=$rc first-max-time=$first calls=$calls elapsed=${dt}s out='$(cat "$TMP/out")'"; fail=1
fi

# 200 を受信したあとに転送が失敗(終了コード 18)しても成功扱いにしない。
cat > "$TMP/bin/curl" <<'EOF'
#!/usr/bin/env bash
echo 200
exit 18
EOF
: > "$TMP/out"
PATH="$TMP/bin:$PATH" GITHUB_OUTPUT="$TMP/out" \
  SERVICE_URL=http://x HEALTH_PATH=/h TIMEOUT=1 RETRY_INTERVAL=1 EXPECTED_STATUS=200 \
  bash "$TMP/loop.sh" >/dev/null
rc=$?
if [ "$rc" = 1 ] && grep -qx 'status_code=000' "$TMP/out"; then
  echo "ok   curl-transfer-failure"
else
  echo "FAIL curl-transfer-failure: rc=$rc out='$(cat "$TMP/out")'"; fail=1
fi
exit $fail
