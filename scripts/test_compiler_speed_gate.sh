#!/usr/bin/env bash
# Deterministic Tier-1 CI Compiler Speed, Verification & Lint Budget Gate (`t547`).
#
# Verifies:
#   1. `al check --auto compiler/driver/al_cli.al` completes with 0 errors under budget (< 250 ms).
#   2. `al verify --auto compiler/driver/al_cli.al` completes with 0 errors & RUP-certified proofs under budget.
#   3. Warm pre-dlopen Merkle seal hit (`al build --cache --auto`) completes in < 15 ms.
#   4. Zero lint violations across `compiler/pkg/`, `compiler/tcb/`, and `compiler/semir/`.
set -euo pipefail

cd "$(dirname "$0")/.."
if [[ -n "${AL_BIN:-}" ]]; then
  AL="$AL_BIN"
elif [[ -x "$PWD/build/al" ]]; then
  AL="$PWD/build/al"
else
  AL="${HOME}/.local/bin/al"
fi

if [[ ! -x "$AL" ]]; then
  echo "FAIL: al compiler binary not found or not executable: $AL" >&2
  exit 1
fi

if [[ "${CI:-}" == "true" ]]; then
  CHECK_BUDGET_MS="${AL_CHECK_BUDGET_MS:-1000}"
  VERIFY_BUDGET_MS="${AL_VERIFY_BUDGET_MS:-1200}"
  SEAL_BUDGET_MS="${AL_SEAL_BUDGET_MS:-40}"
else
  CHECK_BUDGET_MS="${AL_CHECK_BUDGET_MS:-250}"
  VERIFY_BUDGET_MS="${AL_VERIFY_BUDGET_MS:-350}"
  SEAL_BUDGET_MS="${AL_SEAL_BUDGET_MS:-15}"
fi

TMP="$(mktemp -d "${TMPDIR:-/tmp}/al-speed-gate.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

export AL_STD_DIR="$PWD/std"

measure_ms() {
  python3 - "$@" <<'PY'
import subprocess, sys, time
out_file = sys.argv[1]
cmd = sys.argv[2:]
t0 = time.perf_counter()
proc = subprocess.run(cmd, capture_output=True, text=True)
dt_ms = (time.perf_counter() - t0) * 1000.0
with open(out_file, "w", encoding="utf-8") as fh:
    fh.write(proc.stdout)
    if proc.stderr:
        fh.write(proc.stderr)
print(f"{dt_ms:.2f}")
sys.exit(proc.returncode)
PY
}

assert_under_budget() {
  local label="$1"
  local actual_ms="$2"
  local budget_ms="$3"
  python3 - "$label" "$actual_ms" "$budget_ms" <<'PY'
import sys
label, actual, budget = sys.argv[1], float(sys.argv[2]), float(sys.argv[3])
if actual > budget:
    print(f"FAIL: {label} took {actual:.2f} ms > budget {budget:.2f} ms", file=sys.stderr)
    sys.exit(1)
print(f"  ok: {label} = {actual:.2f} ms (budget <= {budget:.0f} ms)")
PY
}

echo "[speed-gate] 1/4: al check --auto compiler/driver/al_cli.al (budget <= ${CHECK_BUDGET_MS} ms)"
# One warm-up to eliminate cold page-cache variance on CI runners
"$AL" check --auto compiler/driver/al_cli.al >/dev/null
check_ms="$(measure_ms "$TMP/check.out" "$AL" check --auto compiler/driver/al_cli.al)"
if ! grep -q "0 errors" "$TMP/check.out"; then
  echo "FAIL: al check reported errors:" >&2
  cat "$TMP/check.out" >&2
  exit 1
fi
assert_under_budget "al check --auto al_cli.al" "$check_ms" "$CHECK_BUDGET_MS"

echo "[speed-gate] 2/4: al verify --auto compiler/driver/al_cli.al (budget <= ${VERIFY_BUDGET_MS} ms)"
verify_ms="$(measure_ms "$TMP/verify.out" "$AL" verify --auto compiler/driver/al_cli.al)"
if ! grep -q "RUP-certified proofs, 0 errors" "$TMP/verify.out"; then
  echo "FAIL: al verify missing RUP-certified proofs or reported errors:" >&2
  cat "$TMP/verify.out" >&2
  exit 1
fi
assert_under_budget "al verify --auto al_cli.al" "$verify_ms" "$VERIFY_BUDGET_MS"

echo "[speed-gate] 3/4: warm pre-dlopen Merkle seal hit (budget <= ${SEAL_BUDGET_MS} ms)"
mkdir -p "$TMP/gate_seal"
cat > "$TMP/gate_seal/leaf.al" <<'EOF'
proven mod gate_seal.leaf
pub struct Leaf {
    pub static fun compute(_ x: i32) -> i32 spec { requires x >= 0 && x <= 1000 } { x * 2 + 1 }
}
EOF
cat > "$TMP/gate_seal/app.al" <<'EOF'
mod gate_seal.app
use gate_seal.leaf
pub fun main() -> i32 {
    let r: i32 = Leaf.compute(20)
    r == 41 ? 0 : 1
}
EOF
(cd "$TMP" && "$AL" build --cache "$TMP/cache" --auto gate_seal/app.al -o "$TMP/app_bin") >/dev/null
"$TMP/app_bin"
seal_ms="$(cd "$TMP" && measure_ms "$TMP/seal.out" "$AL" build --cache "$TMP/cache" --auto gate_seal/app.al -o "$TMP/app_bin")"
if ! grep -q "pre-dlopen Merkle seal hit" "$TMP/seal.out"; then
  echo "FAIL: warm --cache build did NOT hit pre-dlopen Merkle seal:" >&2
  cat "$TMP/seal.out" >&2
  exit 1
fi
assert_under_budget "warm Merkle seal hit" "$seal_ms" "$SEAL_BUDGET_MS"

echo "[speed-gate] 4/4: 0 lint violations on compiler/pkg/, compiler/tcb/, compiler/semir/"
shopt -s nullglob
LINT_FILES=(compiler/pkg/*.al compiler/tcb/*.al compiler/semir/*.al)
shopt -u nullglob
if [[ "${#LINT_FILES[@]}" -eq 0 ]]; then
  echo "FAIL: no .al files found under compiler/{pkg,tcb,semir}/" >&2
  exit 1
fi
"$AL" lint "${LINT_FILES[@]}" >"$TMP/lint.out"
if ! grep -q "| 0 violations" "$TMP/lint.out"; then
  echo "FAIL: lint violations detected:" >&2
  cat "$TMP/lint.out" >&2
  exit 1
fi
echo "  ok: $(cat "$TMP/lint.out")"

echo "[speed-gate] ALL CHECKS PASSED"
