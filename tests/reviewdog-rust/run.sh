#!/usr/bin/env bash
# reviewdog-rust.yml が giraffate/clippy-action を使わず、cargo clippy の出力を reviewdog に直接渡して
# いること、およびその形式(-efm)で clippy の診断が reviewdog に届くことを確かめる (#305)。
# reviewdog と cargo が PATH に無いときは診断の疎通だけ SKIP する(静的な検査は常に行う)。
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WF="$ROOT/.github/workflows/reviewdog-rust.yml"
FIX="$ROOT/tests/reviewdog-rust/fixture"
fail=0

if grep -qE '^\s*-?\s*uses:\s*giraffate/clippy-action' "$WF"; then
  echo "FAIL: reviewdog-rust.yml がまだ giraffate/clippy-action を使っている"
  fail=1
else
  echo "ok: giraffate/clippy-action を使っていない"
fi

want_setup="$(grep -E 'uses:\s*reviewdog/action-setup@' "$ROOT/.github/workflows/reviewdog-python.yml" | sed -E 's/^.*uses:\s*//')"
if [ -n "$want_setup" ] && grep -qF -- "$want_setup" "$WF"; then
  echo "ok: reviewdog/action-setup が reviewdog-python.yml と同じ SHA・版"
else
  echo "FAIL: reviewdog/action-setup が reviewdog-python.yml とそろっていない"
  fail=1
fi

want_ver="$(grep -E 'reviewdog_version:' "$ROOT/.github/workflows/reviewdog-python.yml" | sed -E 's/^.*reviewdog_version:\s*//')"
if [ -n "$want_ver" ] && grep -qE "reviewdog_version:\s*$want_ver\s*$" "$WF"; then
  echo "ok: reviewdog_version が reviewdog-python.yml と同じ ($want_ver)"
else
  echo "FAIL: reviewdog_version が reviewdog-python.yml とずれている"
  fail=1
fi

# workflow の -efm をそのまま取り出して使う(workflow と test がずれないように)
efm="$(grep -oE "\-efm='[^']*'" "$WF" | head -1 | sed -E "s/^-efm='(.*)'$/\1/")"
if [ -z "$efm" ]; then
  echo "FAIL: reviewdog-rust.yml に -efm='…' が無い"
  fail=1
fi

if [ -n "$efm" ] && command -v reviewdog >/dev/null && command -v cargo >/dev/null; then
  out="$(cd "$FIX" && cargo clippy --message-format=short --workspace --all-targets 2>&1 >/dev/null \
    | reviewdog -efm="$efm" -name=clippy -reporter=local -filter-mode=nofilter -fail-level=none 2>&1)"
  if printf '%s\n' "$out" | grep -qE 'src/lib\.rs:3:5: .*unneeded `return`'; then
    echo "ok: clippy の診断が reviewdog 経由で出る"
  else
    echo "FAIL: clippy の診断が reviewdog に届かない: $out"
    fail=1
  fi
else
  echo "SKIP: reviewdog か cargo が無いため診断の疎通は未確認"
fi

[ "$fail" = 0 ] && echo "PASS" || { echo "NG"; exit 1; }
