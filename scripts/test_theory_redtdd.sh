#!/usr/bin/env bash
# Phase-2 Theory & Logic Compiler Optimization Red-TDD Suite (Waves W15-W18).
# Targets the 4 zero-SIMD, 100% portable algebraic/Galois/number-theoretic rewrites from
# docs/architecture/theory-and-logic-optimizations.md that NO mainstream compiler performs:
#   - W15 (T4c, 4.78x): Power-of-two `requires`/`invariant` runtime `x % cap -> x & (cap - 1)`
#   - W16 (T2a, 2.95x): Galois bounded runtime `(a + b) % m -> (s >= m ? s - m : s)`
#   - W17 (U5,  1.82x): Hensel 2-adic runtime odd divisibility hoisting (`0` loop `urem`)
#   - W18 (T3,  2.02x): 128-bit information-theoretic ASCII bitset predicate synthesis
#
# Usage:
#   bash scripts/test_theory_redtdd.sh [path/to/al] [--strict]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AL_BIN="${AL_BIN:-$ROOT/build/al}"
STRICT=0
for arg in "$@"; do
    if [[ "$arg" == "--strict" ]]; then
        STRICT=1
    elif [[ -n "$arg" ]]; then
        AL_BIN="$arg"
    fi
done

if [[ ! -x "$AL_BIN" ]]; then
    echo "FAIL: pure-al binary not found at $AL_BIN" >&2
    exit 1
fi

TMP="$(mktemp -d /tmp/al-theory-redtdd.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0
OPT_GREEN=0
OPT_RED=0

pass_gate() { printf "  [PASS]       %-54s %s\n" "$1" "$2"; PASS=$((PASS + 1)); }
fail_gate() { printf "  [FAIL]       %-54s %s\n" "$1" "$2" >&2; FAIL=$((FAIL + 1)); }
opt_green() { printf "  [GREEN-DONE] %-54s %s\n" "$1" "$2"; OPT_GREEN=$((OPT_GREEN + 1)); }
opt_red()   { printf "  [RED-TODO]   %-54s %s\n" "$1" "$2"; OPT_RED=$((OPT_RED + 1)); }

extract_fn() {
    local ll="$1" fn="$2"
    awk "/^define .*@${fn}\\(/,/^}/" "$ll"
}

echo "=== al Phase-2 Theory & Logic Red-TDD Suite (Waves W15-W18) ==="
echo "Binary : $AL_BIN"
echo ""

echo "--- 1. Mandatory Soundness, Lint & Runtime Parity Gates (W15-W18) ---"
for f in \
    "$ROOT/fixtures/verify/pco/15_pow2_invariant_mod.al" \
    "$ROOT/fixtures/verify/pco/16_galois_bounded_mod.al" \
    "$ROOT/fixtures/verify/pco/17_hensel_divisible.al" \
    "$ROOT/fixtures/verify/pco/18_ascii_bitset_pred.al"; do
    name="$(basename "$f")"
    if (cd "$ROOT" && "$AL_BIN" lint "$f" >/dev/null 2>&1) \
        && (cd "$ROOT" && "$AL_BIN" verify --auto "$f" >/dev/null 2>&1) \
        && (cd "$ROOT" && "$AL_BIN" test --auto "$f" >/dev/null 2>&1); then
        pass_gate "$name (lint + verify + test)" "(0 lint, proven, PASS)"
    else
        fail_gate "$name (lint + verify + test)" "failed lint/verify/test"
    fi
done

echo ""
echo "--- 2. Phase-2 Theory & Logic Red-TDD Compiler Waves (W15-W18) ---"
(cd "$ROOT" && "$AL_BIN" emit-llvm --auto "$ROOT/fixtures/verify/pco/15_pow2_invariant_mod.al" -o "$TMP/15.ll" >/dev/null 2>&1)
(cd "$ROOT" && "$AL_BIN" emit-llvm --auto "$ROOT/fixtures/verify/pco/16_galois_bounded_mod.al" -o "$TMP/16.ll" >/dev/null 2>&1)
(cd "$ROOT" && "$AL_BIN" emit-llvm --auto "$ROOT/fixtures/verify/pco/17_hensel_divisible.al" -o "$TMP/17.ll" >/dev/null 2>&1)
(cd "$ROOT" && "$AL_BIN" emit-llvm --auto "$ROOT/fixtures/verify/pco/18_ascii_bitset_pred.al" -o "$TMP/18.ll" >/dev/null 2>&1)

# W15 (T4c): Power-of-two runtime modulo emits 0 `urem` (shipped in fd98ca77 — LOCKED GREEN!)
w15_ir="$(extract_fn "$TMP/15.ll" "pcoPow2RuntimeMod")"
if [[ -n "$w15_ir" ]] && ! printf '%s' "$w15_ir" | grep -q 'urem '; then
    pass_gate "W15 (T4c): runtime pow2 x % cap -> x & (cap - 1)" "(0 urem, locked)"
    OPT_GREEN=$((OPT_GREEN + 1))
else
    fail_gate "W15 (T4c): runtime pow2 x % cap regressed (emits urem)" "$w15_ir"
fi

# W16 (T2a): Galois-domain bounded `x % m` (`x < 2 * m`) emits 0 `urem` (shipped in fd98ca77 — LOCKED GREEN!)
w16_ir="$(extract_fn "$TMP/16.ll" "pcoGaloisMod")"
if [[ -n "$w16_ir" ]] && ! printf '%s' "$w16_ir" | grep -q 'urem '; then
    pass_gate "W16 (T2a): Galois x < 2*m -> cond sub (0 urem)" "(0 urem, locked)"
    OPT_GREEN=$((OPT_GREEN + 1))
else
    fail_gate "W16 (T2a): Galois x < 2*m regressed (emits urem)" "$w16_ir"
fi

# W17 (U5): Hensel 2-adic runtime odd divisibility loop emits 0 `urem` (shipped in 1cc1b69a — LOCKED GREEN!)
w17_ir="$(extract_fn "$TMP/17.ll" "pcoCountDivisibleOdd")"
if [[ -n "$w17_ir" ]] && ! printf '%s' "$w17_ir" | grep -q 'urem '; then
    pass_gate "W17 (U5): Hensel 2-adic odd divisibility (0 urem)" "(hoisted inverse locked)"
    OPT_GREEN=$((OPT_GREEN + 1))
else
    fail_gate "W17 (U5): Hensel 2-adic odd divisibility regressed" "$w17_ir"
fi

# W18 (T3): 128-bit ASCII bitset predicate reduces 11-way `||` to <= 3 `icmp` ops (shipped in 1cc1b69a — LOCKED GREEN!)
w18_ir="$(extract_fn "$TMP/18.ll" "pcoIsJsonDelim")"
w18_icmps="$(printf '%s\n' "$w18_ir" | grep -c 'icmp ' || true)"
if [[ -n "$w18_ir" && "$w18_icmps" -le 3 ]]; then
    pass_gate "W18 (T3): 128-bit ASCII bitset predicate" "($w18_icmps icmp ops, locked)"
    OPT_GREEN=$((OPT_GREEN + 1))
else
    fail_gate "W18 (T3): 128-bit ASCII bitset predicate regressed" "($w18_icmps icmp ops; target <= 3)"
fi

echo ""
echo "Summary: $PASS mandatory passed, $FAIL mandatory failed | Phase-2 Theory waves: $OPT_GREEN GREEN-DONE / $OPT_RED RED-TODO"
if [[ "$FAIL" -ne 0 ]]; then
    exit 1
fi
if [[ "$STRICT" -eq 1 && "$OPT_RED" -ne 0 ]]; then
    echo "FAIL (--strict): $OPT_RED Phase-2 Theory wave(s) still pending" >&2
    exit 1
fi
exit 0
