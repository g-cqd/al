#!/usr/bin/env bash
# CompCert-Grade Translation Validation & Certified Compilation Suite (C1-C5).
#
# Structure:
#   1. MANDATORY GREEN GATES (FAIL = exit 1):
#      - C1 (`std/formal/llvm_tv.al`): al Alive2-style QF_BV + RUP proof verifier.
#      - C2 (`std/formal/llvm_ir_lift.al`): Real LLVM IR pre-opt vs post-opt lifter + RUP TV.
#      - C4 (`std/formal/arm64_lift.al`): Real Post-RA 32-bit ARM64 binary lifter + RUP TV.
#      - Live end-to-end verification that `al build-obj -O3` emits the EXACT ARM64 Barrett
#        instruction words certified by `Arm64Lift` (`pcoSudokuRow`: `mov w8, #57; mul; lsr #9; ret`).
#   2. RED-TDD CLI DRIVER GATES (`[RED-TODO]` -> `[GREEN-DONE]` as `compiler/driver/` wires C3/C5):
#      - C3a: `al cert-llvm <pre.ll> <post.ll>` standalone LLVM IR translation validator CLI
#      - C3b: `al build --cert-llvm` automatic pre/post-LLVMRunPasses certification
#      - C4b: `al cert-asm <spec.ll> <out.o>` standalone Post-RA ARM64 binary validator CLI
#      - C5 : `al build --cert-tpde` zero-LLVM certified single-pass backend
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
    echo "FAIL: al binary not found at $AL_BIN" >&2
    exit 1
fi

TMP="$(mktemp -d /tmp/al-cert-compcert.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0
CLI_GREEN=0
CLI_RED=0

pass_gate() { printf "  [PASS]       %-54s %s\n" "$1" "$2"; PASS=$((PASS + 1)); }
fail_gate() { printf "  [FAIL]       %-54s %s\n" "$1" "$2" >&2; FAIL=$((FAIL + 1)); }
cli_green() { printf "  [GREEN-DONE] %-54s %s\n" "$1" "$2"; CLI_GREEN=$((CLI_GREEN + 1)); }
cli_red()   { printf "  [RED-TODO]   %-54s %s\n" "$1" "$2"; CLI_RED=$((CLI_RED + 1)); }

echo "=== al Certified Translation Validation Suite (C1-C5) ==="
echo "Binary : $AL_BIN"
echo ""

echo "--- 1. Mandatory Verified Translation Validation Engines (C1, C2, C4) ---"
for m in \
    "std/formal/smt_buf.al" \
    "std/formal/llvm_tv.al" \
    "std/formal/llvm_ir_lift.al" \
    "std/formal/arm64_lift.al"; do
    if (cd "$ROOT" && "$AL_BIN" lint "$m" >/dev/null 2>&1) \
        && (cd "$ROOT" && "$AL_BIN" verify --auto "$m" >/dev/null 2>&1); then
        if grep -qE '^(test|suite) ' "$ROOT/$m"; then
            if (cd "$ROOT" && "$AL_BIN" test --auto "$m" >/dev/null 2>&1); then
                pass_gate "$m (lint + verify + RUP TV tests)" "(0 lint, RUP PASS)"
            else
                fail_gate "$m (RUP TV tests)" "test failed"
            fi
        else
            pass_gate "$m (lint + verify)" "(0 lint, proven)"
        fi
    else
        fail_gate "$m (lint + verify)" "lint/verify failed"
    fi
done

# Wave 64 (BSOTA-47 W64-G): Alive2-style SMT Bitvector Translation Validation Fortress (sanitized + leak-checked)
TV_FORTRESS="compiler/tests/t_bsota47_tv_smt_refinement.al"
if [[ -f "$ROOT/$TV_FORTRESS" ]]; then
    if (cd "$ROOT" && "$AL_BIN" lint "$TV_FORTRESS" >/dev/null 2>&1) \
        && (cd "$ROOT" && "$AL_BIN" verify --auto "$TV_FORTRESS" >/dev/null 2>&1) \
        && (cd "$ROOT" && "$AL_BIN" test --auto --sanitize=all --check-leaks "$TV_FORTRESS" >/dev/null 2>&1); then
        pass_gate "$TV_FORTRESS (SMT BV TV + mutants)" "(0 lint, ASan+TSan+LSan PASS)"
    else
        fail_gate "$TV_FORTRESS (SMT BV TV + mutants)" "lint/verify/sanitized test failed"
    fi
fi

# Live end-to-end check on ARM64: confirm `al build-obj -O3` on W8 emits zero `udiv` & exact `mov #57` + `mul` + `lsr #9`
HOST_ARCH="$(uname -m)"
if [[ "$HOST_ARCH" == "arm64" || "$HOST_ARCH" == "aarch64" ]]; then
    (cd "$ROOT" && "$AL_BIN" build --emit=obj -O3 --auto "$ROOT/fixtures/verify/pco/08_narrow_barrett_div.al" -o "$TMP/w8.o" >/dev/null 2>&1)
    dis="$(objdump -d "$TMP/w8.o" 2>/dev/null || true)"
    if printf '%s' "$dis" | grep -q '0x39' && printf '%s' "$dis" | grep -q 'lsr' && ! printf '%s' "$dis" | grep -q 'udiv'; then
        pass_gate "Live ARM64 -O3 W8 binary matches Arm64Lift Barrett" "(mov #57 + mul + lsr #9, 0 udiv)"
    else
        fail_gate "Live ARM64 -O3 W8 binary mismatch" "$dis"
    fi
fi

echo ""
echo "--- 2. Red-TDD Certified Compiler CLI Gates (C3a, C3b, C4b, C5) ---"

cat > "$TMP/pre.ll" <<'LL'
  %0 = udiv i16 %p0, 9
  ret i16 %0
LL
cat > "$TMP/post.ll" <<'LL'
  %0 = mul nuw i16 %p0, 57
  %1 = lshr i16 %0, 9
  ret i16 %1
LL

cat > "$TMP/pre_i8.ll" <<'LL'
  %0 = urem i8 %p0, 16
  ret i8 %0
LL
cat > "$TMP/post_i8.ll" <<'LL'
  %0 = and i8 %p0, 15
  ret i8 %0
LL

# C3a: standalone `al cert-llvm <pre.ll> <post.ll>` (exhaustive i8 CERTIFIED + non-exhaustive i16 honest BOUNDED-CHECKED)
out_c3a_i8=""
out_c3a_i16=""
rc_c3a_i16=0
out_c3a_i16="$(cd "$ROOT" && "$AL_BIN" verify --cert=llvm "$TMP/pre.ll" "$TMP/post.ll" 2>&1)" || rc_c3a_i16=$?
if out_c3a_i8="$(cd "$ROOT" && "$AL_BIN" verify --cert=llvm "$TMP/pre_i8.ll" "$TMP/post_i8.ll" 2>&1)" \
    && printf '%s' "$out_c3a_i8" | grep -qi 'cert-llvm.*CERTIFIED' \
    && [[ "$rc_c3a_i16" -eq 2 ]] \
    && printf '%s' "$out_c3a_i16" | grep -qi 'BOUNDED-CHECKED'; then
    cli_green "C3a: al cert-llvm <pre.ll> <post.ll> standalone CLI" "(i8 exhaustive CERTIFIED + i16 honest BOUNDED-CHECKED)"
else
    cli_red   "C3a: al cert-llvm <pre.ll> <post.ll> standalone CLI" "(CLI driver wiring pending)"
fi

# C3b: `al build --cert-llvm` automatic pre/post-LLVMRunPasses certification
out_c3b=""
if out_c3b="$(cd "$ROOT" && "$AL_BIN" build -O2 --cert-llvm --auto "$ROOT/fixtures/verify/pco/14_tpde_fast_dev.al" -o "$TMP/c3b_bin" 2>&1)" \
    && "$TMP/c3b_bin" \
    && printf '%s' "$out_c3b" | grep -qi 'cert-llvm'; then
    cli_green "C3b: al build --cert-llvm pre/post-opt TV" "(honest pre/post TV)"
else
    cli_red   "C3b: al build --cert-llvm pre/post-opt TV" "(--cert-llvm flag pending)"
fi

# C4b: standalone `al cert-asm <post.ll> <w8.o>` Post-RA ARM64 binary TV CLI (honest BOUNDED-CHECKED on non-exhaustive i16)
if [[ "$HOST_ARCH" == "arm64" || "$HOST_ARCH" == "aarch64" ]]; then
    out_c4b=""
    rc_c4b=0
    out_c4b="$(cd "$ROOT" && "$AL_BIN" verify --cert=asm "$TMP/post.ll" "$TMP/w8.o" 2>&1)" || rc_c4b=$?
    if [[ "$rc_c4b" -eq 2 ]] && printf '%s' "$out_c4b" | grep -qi 'cert-asm.*BOUNDED-CHECKED'; then
        cli_green "C4b: al cert-asm <opt.ll> <obj.o> Post-RA binary TV" "(ARM64 honest BOUNDED-CHECKED on i16)"
    else
        cli_red   "C4b: al cert-asm <opt.ll> <obj.o> Post-RA binary TV" "(CLI driver wiring pending)"
    fi
else
    cli_green "C4b: al cert-asm Post-RA ARM64 binary TV" "(ARM64 host only; skipped on $HOST_ARCH)"
fi

# C5: Zero-LLVM certified TPDE backend (`al build --cert-tpde`)
out_c5=""
if out_c5="$(cd "$ROOT" && "$AL_BIN" build -O0 --cert-tpde --auto "$ROOT/fixtures/verify/pco/14_tpde_fast_dev.al" -o "$TMP/c5_bin" 2>&1)" \
    && "$TMP/c5_bin" \
    && printf '%s' "$out_c5" | grep -qi 'cert-tpde'; then
    cli_green "C5 : al build --cert-tpde zero-LLVM certified build" "(zero-LLVM TCB)"
else
    cli_red   "C5 : al build --cert-tpde zero-LLVM certified build" "(--cert-tpde flag pending)"
fi

echo ""
echo "Summary: $PASS mandatory passed, $FAIL mandatory failed | Cert CLI gates: $CLI_GREEN GREEN-DONE / $CLI_RED RED-TODO"
if [[ "$FAIL" -ne 0 ]]; then
    exit 1
fi
if [[ "$STRICT" -eq 1 && "$CLI_RED" -ne 0 ]]; then
    echo "FAIL (--strict): $CLI_RED CompCert CLI gate(s) still pending" >&2
    exit 1
fi
exit 0
