#!/usr/bin/env bash
# Fingerprints what the compiler produces for the whole corpus, so a source migration can be proven to change nothing.
#
#   scripts/migrate/fingerprint.sh <out.tsv>            fingerprint the current tree
#   scripts/migrate/fingerprint.sh --diff <a> <b>       compare two fingerprints (exit 1 on any difference)
#
# One line per source: `<path>\t<sha256 of the LLVM IR>` (or CHECK_FAILED / BUILD_FAILED, so a file that fails the same
# way on both sides still compares equal). Env: AL_BIN (default: al on PATH), JOBS (default 8).
# Temporary: removed together with `al migrate` (task t46).
set -euo pipefail

if [[ "${1:-}" == "--diff" ]]; then
  if diff <(sort "$2") <(sort "$3") > /tmp/al-fingerprint.diff; then
    echo "fingerprints identical: $(wc -l < "$2" | tr -d ' ') sources"
    exit 0
  fi
  echo "fingerprints DIFFER ($(grep -c '^<' /tmp/al-fingerprint.diff) changed lines); see /tmp/al-fingerprint.diff" >&2
  head -n 20 /tmp/al-fingerprint.diff >&2
  exit 1
fi

OUT="${1:?usage: fingerprint.sh <out.tsv> | --diff <a> <b>}"
AL_BIN="${AL_BIN:-al}"
JOBS="${JOBS:-8}"
cd "$(dirname "$0")/../.."
export AL_BIN

one() {
  local src="$1" ir
  ir="$(mktemp "${TMPDIR:-/tmp}/al-fp.XXXXXX")"
  if "$AL_BIN" build "$src" --target llvm -o "$ir" > /dev/null 2>&1; then
    printf '%s\t%s\n' "$src" "$(shasum -a 256 "$ir" | awk '{print $1}')"
  elif "$AL_BIN" check "$src" > /dev/null 2>&1; then
    printf '%s\tBUILD_FAILED\n' "$src"
  else
    printf '%s\tCHECK_FAILED\n' "$src"
  fi
  rm -f "$ir"
}
export -f one

{
  find std examples Benchmarks bootstrap -name '*.al' -not -path '*/.build/*' | sort
} | xargs -P "$JOBS" -I{} bash -c 'one {}' | sort > "$OUT"
echo "fingerprinted $(wc -l < "$OUT" | tr -d ' ') sources -> $OUT"
