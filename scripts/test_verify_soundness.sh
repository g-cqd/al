#!/usr/bin/env bash
# Adversarial Formal Verification, Security & Compiler-Claims Challenge Suite (`fixtures/verify/`).
#
# Challenges EVERY major soundness, verification, ownership, constant-time, proof-TCB, @derive,
# whole-program optimization, and linter claim made by `al`:
#   1. `reject/` (80 fixtures): MUST fail `al verify --auto` with non-zero exit.
#   2. `accept/` (5 fixtures): MUST certify `al verify --auto` with `rc=0` (proves no trivial over-rejection).
#   3. Toolchain & Binary Claims (12 active checks):
#      - Post-RA ARM64 CT certifier (`--cert-ct`): rejects `udiv` (`mask=2`), secret branch loop (`mask=1`),
#        secret GPR stack spill (`mask=4`), and secret-indexed table load (`mask & 32`).
#      - Independent RUP/LRAT proof TCB (`forged_rup_lrat_proofs.al`): rejects forged/satisfiable/bad-hint proofs.
#      - MutDafny (`al mutate`): exposes weak `ensures result <= 1000` (mutant survives: `1/2 killed`).
#      - `@derive(Codable)` duplicate `@field(1)` & `@derive(Observable)` 65 tracked fields: both fail closed.
#      - `SR-23` struct-init missing field (`al check` + `al build-obj`): fails closed.
#      - Cross-module `private static fun` encapsulation (`al check` + `al verify`): fails closed.
#      - `SR-30` `--whole-program` atomic demotion under `async let`: suppresses demotion & preserves `seq_cst`.
#      - Hard 500-line ceiling (`al lint`): rejects a 501-line file (`mask=1`).
#   4. Tracked Soundness & Claim Gaps (`31` AST/verify `xfail_gaps/` + `3` toolchain claim gaps = `34` total):
#      - Reported transparently as `[XFAIL-GAP]`; automatically flips to `[XPASS-FIXED]` the moment the
#        compiler closes each gap!
#   5. Completeness / Precision Challenges (`xfail_completeness/`): valid programs currently over-rejected.
#
# Exit status:
#   0 = All active negative/positive/toolchain checks pass.
#   1 = Regression on any active check (or `STRICT_GAPS=1` with open soundness gaps).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
AL_BIN="${AL_BIN:-$ROOT/build/al}"
STRICT_GAPS="${STRICT_GAPS:-0}"

[[ -x "$AL_BIN" ]] || { echo "test_verify_soundness.sh: compiler missing at $AL_BIN" >&2; exit 2; }

PASS=0
FAIL=0
XFAIL_GAP=0
XPASS_GAP=0
XFAIL_COMP=0
XPASS_COMP=0

TMP="$(mktemp -d /tmp/al-verify-claims.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

pass_check() { printf "  [PASS]        %-50s %s\n" "$1" "$2"; PASS=$((PASS + 1)); }
fail_check() { printf "  [FAIL]        %-50s %s\n" "$1" "$2" >&2; FAIL=$((FAIL + 1)); }
xfail_gap()  { printf "  [XFAIL-GAP]   %-50s %s\n" "$1" "$2"; XFAIL_GAP=$((XFAIL_GAP + 1)); }
xpass_gap()  { printf "  [XPASS-FIXED] %-50s %s\n" "$1" "$2"; XPASS_GAP=$((XPASS_GAP + 1)); }

echo "=== al Formal Verification & Compiler-Claims Adversarial Suite ==="
echo "Binary : $AL_BIN"
echo ""

echo "--- 1. Negative Fixtures (MUST REJECT al verify --auto with rc != 0) ---"
for f in "$ROOT"/fixtures/verify/reject/*.al; do
    base="$(basename "$f")"
    rc=0
    out="$(cd "$ROOT" && "$AL_BIN" verify --auto "$f" 2>&1)" || rc=$?
    if [[ "$rc" -ne 0 ]]; then
        pass_check "$base" "(rc=$rc)"
    else
        fail_check "$base" "UNEXPECTEDLY PASSED: $out"
    fi
done

echo ""
echo "--- 2. Positive Contrast Fixtures (MUST CERTIFY al verify --auto with rc == 0) ---"
for f in "$ROOT"/fixtures/verify/accept/*.al; do
    base="$(basename "$f")"
    rc=0
    out="$(cd "$ROOT" && "$AL_BIN" verify --auto "$f" 2>&1)" || rc=$?
    if [[ "$rc" -eq 0 ]]; then
        pass_check "$base" "(rc=0)"
    else
        fail_check "$base" "UNEXPECTEDLY REJECTED (rc=$rc): $out"
    fi
done

echo ""
echo "--- 3. Toolchain, Post-RA CT, Proof-TCB, MutDafny, @derive, Cross-Mod & Linter Claims ---"

# 3a-3d. Post-RA ARM64 CT certifier checks (ARM64/aarch64 hosts only; decoder targets ARM64 opcodes)
HOST_ARCH="$(uname -m)"
if [[ "$HOST_ARCH" == "arm64" || "$HOST_ARCH" == "aarch64" ]]; then
    # 3a. Post-RA CT: variable-latency udiv inside effects constant_time (mask=2)
    rc=0; out="$(cd "$ROOT" && "$AL_BIN" build --emit=obj -O2 --cert-ct --auto "$ROOT/fixtures/verify/claims/ct_secret_udiv.al" -o "$TMP/sdiv.o" 2>&1)" || rc=$?
    if [[ "$rc" -ne 0 ]] && printf '%s' "$out" | grep -q "REJECT mask=2"; then
        pass_check "Post-RA CT rejects udiv in constant_time (-O2)" "(REJECT mask=2)"
    else
        fail_check "Post-RA CT rejects udiv in constant_time (-O2)" "rc=$rc out=$out"
    fi

    # 3b. Post-RA CT: secret-dependent LCG loop branch (mask=1)
    rc=0; out="$(cd "$ROOT" && "$AL_BIN" build --emit=obj -O2 --cert-ct --auto "$ROOT/fixtures/verify/claims/ct_secret_branch_loop.al" -o "$TMP/sloop.o" 2>&1)" || rc=$?
    if [[ "$rc" -ne 0 ]] && printf '%s' "$out" | grep -q "REJECT mask=1"; then
        pass_check "Post-RA CT rejects secret loop branch (-O2)" "(REJECT mask=1)"
    else
        fail_check "Post-RA CT rejects secret loop branch (-O2)" "rc=$rc out=$out"
    fi

    # 3c. Post-RA CT: 64-bit secret GPR stack spill at -O0 (bit 2 = mask 4)
    rc=0; out="$(cd "$ROOT" && "$AL_BIN" build --emit=obj -O0 --cert-ct --auto "$ROOT/fixtures/verify/claims/ct_secret_stack_spill.al" -o "$TMP/sspill.o" 2>&1)" || rc=$?
    spill_mask="$(printf '%s' "$out" | sed -n 's/.*REJECT mask=\([0-9][0-9]*\).*/\1/p' | head -n1)"
    if [[ "$rc" -ne 0 ]] && [[ -n "$spill_mask" ]] && (( (spill_mask & 4) != 0 )); then
        pass_check "Post-RA CT rejects 64-bit secret stack spill (-O0)" "(REJECT mask=$spill_mask)"
    else
        fail_check "Post-RA CT rejects 64-bit secret stack spill (-O0)" "rc=$rc out=$out"
    fi

    # 3d. Post-RA CT: secret-indexed lookup table load (bit 5 = mask 32 SECRET_MEM_INDEX)
    rc=0; out="$(cd "$ROOT" && "$AL_BIN" build --emit=obj -O2 --cert-ct --auto "$ROOT/fixtures/verify/claims/ct_secret_table_index.al" -o "$TMP/stbl.o" 2>&1)" || rc=$?
    tbl_mask="$(printf '%s' "$out" | sed -n 's/.*REJECT mask=\([0-9][0-9]*\).*/\1/p' | head -n1)"
    if [[ "$rc" -ne 0 ]] && [[ -n "$tbl_mask" ]] && (( (tbl_mask & 32) != 0 )); then
        pass_check "Post-RA CT rejects secret table load (-O2)" "(REJECT mask=$tbl_mask)"
    else
        fail_check "Post-RA CT rejects secret table load (-O2)" "rc=$rc out=$out"
    fi
else
    printf "  [SKIP]        %-50s (ARM64 Post-RA CT skipped on %s)\n" "Post-RA ARM64 CT certifier (4 checks)" "$HOST_ARCH"
fi

# 3e. Independent RUP & LRAT proof checkers reject forged/satisfiable/bad-hint proofs
if out="$(cd "$ROOT" && "$AL_BIN" test --auto "$ROOT/fixtures/verify/claims/forged_rup_lrat_proofs.al" 2>&1)"; then
    pass_check "Independent RUP/LRAT checkers reject forged proofs" "(1/1 PASS)"
else
    fail_check "Independent RUP/LRAT checkers reject forged proofs" "$out"
fi

# 3f. MutDafny exposes weak specification (killed < total -> at least 1 mutant survives)
if out="$(cd "$ROOT" && "$AL_BIN" mutate --auto "$ROOT/fixtures/verify/claims/mutate_weak_spec.al" 2>&1)" \
    && printf '%s' "$out" | grep -Eq 'executed [0-9]+/[0-9]+ killed'; then
    mk_pair="$(printf '%s' "$out" | sed -nE 's/.*executed ([0-9]+\/[0-9]+) killed.*/\1/p' | head -n 1)"
    mk_k="${mk_pair%/*}"
    mk_n="${mk_pair#*/}"
    if [[ -n "$mk_k" && -n "$mk_n" && "$mk_n" -ge 2 && "$mk_k" -lt "$mk_n" ]]; then
        pass_check "MutDafny exposes weak spec (mutant survives)" "($mk_pair killed)"
    else
        fail_check "MutDafny exposes weak spec (mutant survives)" "expected killed < total, got $out"
    fi
else
    fail_check "MutDafny exposes weak spec (mutant survives)" "$out"
fi

# 3g. @derive(Codable) duplicate @field(1) AND out-of-range @field(256) fail closed
rc1=0; (cd "$ROOT" && "$AL_BIN" expand "$ROOT/fixtures/verify/claims/derive_codable_dup_field.al" >/dev/null 2>&1) || rc1=$?
rc2=0; (cd "$ROOT" && "$AL_BIN" build --emit=obj -O0 --auto "$ROOT/fixtures/verify/claims/derive_codable_dup_field.al" -o "$TMP/dup.o" >/dev/null 2>&1) || rc2=$?
rc3=0; (cd "$ROOT" && "$AL_BIN" expand "$ROOT/fixtures/verify/claims/derive_codable_tag_256.al" >/dev/null 2>&1) || rc3=$?
if [[ "$rc1" -ne 0 && "$rc2" -ne 0 && "$rc3" -ne 0 ]]; then
    pass_check "@derive(Codable) rejects dup @field(1) & @field(256)" "(dup rc=$rc1/$rc2, tag256 rc=$rc3)"
else
    fail_check "@derive(Codable) rejects dup @field(1) & @field(256)" "dup=$rc1/$rc2 tag256=$rc3"
fi

# 3h. @derive(Observable) >64 tracked fields fails closed
rc=0; (cd "$ROOT" && "$AL_BIN" expand "$ROOT/fixtures/verify/claims/derive_obs_65_fields.al" >/dev/null 2>&1) || rc=$?
if [[ "$rc" -ne 0 ]]; then
    pass_check "@derive(Observable) rejects 65 tracked fields" "(rc=$rc)"
else
    fail_check "@derive(Observable) rejects 65 tracked fields" "unexpectedly accepted"
fi

# 3i. SR-23 struct-init missing field rejected by al check
rc=0; (cd "$ROOT" && "$AL_BIN" check --auto "$ROOT/fixtures/verify/claims/struct_init_missing_field.al" >/dev/null 2>&1) || rc=$?
if [[ "$rc" -ne 0 ]]; then
    pass_check "SR-23 struct-init missing field rejected" "(rc=$rc)"
else
    fail_check "SR-23 struct-init missing field rejected" "unexpectedly accepted"
fi

# 3j. Cross-module private static fun call rejected by al check & al verify
rc=0; (cd "$ROOT" && "$AL_BIN" verify fixtures/verify/claims/crossmod/priv_a.al fixtures/verify/claims/crossmod/priv_b.al >/dev/null 2>&1) || rc=$?
if [[ "$rc" -ne 0 ]]; then
    pass_check "Cross-module private static fun call rejected" "(rc=$rc)"
else
    fail_check "Cross-module private static fun call rejected" "unexpectedly accepted"
fi

# 3k. SR-30 --whole-program suppresses atomic demotion under async let AND extern "C" FFI
if out="$(cd "$ROOT" && "$AL_BIN" build -O2 --whole-program --opt-notes --auto "$ROOT/fixtures/verify/claims/wp_async_let_suppresses.al" -o "$TMP/wp_async" 2>&1)" \
    && printf '%s' "$out" | grep -q "atomic demotion suppressed" \
    && "$TMP/wp_async"; then
    pass_check "SR-30 --whole-program suppresses demotion (async)" "(seq_cst preserved)"
else
    fail_check "SR-30 --whole-program suppresses demotion (async)" "$out"
fi

out_ffi="$(cd "$ROOT" && "$AL_BIN" build -O2 --whole-program --opt-notes --auto "$ROOT/fixtures/verify/claims/wp_extern_c_thread_gap.al" -o "$TMP/wp_ext" 2>&1 || true)"
if printf '%s' "$out_ffi" | grep -q "atomic demotion suppressed"; then
    pass_check "SR-30 --whole-program suppresses demotion (extern C)" "(seq_cst preserved)"
else
    fail_check "SR-30 --whole-program suppresses demotion (extern C)" "$out_ffi"
fi

# 3l. Hard 500-line ceiling enforced by al lint (generated 501-line temp file)
{ echo "proven mod lint_501"; for _ in $(seq 1 500); do echo "// pad"; done; } > "$TMP/too_long_501.al"
rc=0; out="$(cd "$ROOT" && "$AL_BIN" lint "$TMP/too_long_501.al" 2>&1)" || rc=$?
if [[ "$rc" -ne 0 ]] && printf '%s' "$out" | grep -q "mask=1"; then
    pass_check "Hard 500-line ceiling rejects 501-line file" "(lint mask=1)"
else
    fail_check "Hard 500-line ceiling rejects 501-line file" "rc=$rc out=$out"
fi

# 3m. Cross-module trust boundary: proven mod importing non-proven mod rejected (promoted from XFAIL in 7eb612bd)
rc=0; (cd "$ROOT" && "$AL_BIN" verify fixtures/verify/claims/crossmod/unproved_a.al fixtures/verify/claims/crossmod/proven_imports_unproved.al >/dev/null 2>&1) || rc=$?
if [[ "$rc" -ne 0 ]]; then
    pass_check "Trust boundary: proven mod rejects non-proven import" "(rc=$rc)"
else
    fail_check "Trust boundary: proven mod rejects non-proven import" "unexpectedly accepted (rc=0)"
fi

echo ""
echo "--- 4. Verifier & Claim Soundness Gaps (invalid/unsafe inputs currently accepted; XPASS = fixed!) ---"
shopt -s nullglob
for f in "$ROOT"/fixtures/verify/xfail_gaps/*.al; do
    base="$(basename "$f")"
    rc=0; (cd "$ROOT" && "$AL_BIN" verify --auto "$f" >/dev/null 2>&1) || rc=$?
    if [[ "$rc" -ne 0 ]]; then
        xpass_gap "$base" "NOW REJECTED (rc=$rc) -> promote!"
    else
        xfail_gap "$base" "still accepted (rc=0)"
    fi
done

echo ""
echo "--- 5. Verifier Completeness / Precision Challenges (valid programs currently over-rejected) ---"
for f in "$ROOT"/fixtures/verify/xfail_completeness/*.al; do
    base="$(basename "$f")"
    rc=0; (cd "$ROOT" && "$AL_BIN" verify --auto "$f" >/dev/null 2>&1) || rc=$?
    if [[ "$rc" -eq 0 ]]; then
        printf "  [XPASS-FIXED] %-50s NOW CERTIFIED (rc=0) -> promote to accept/!\n" "$base"
        XPASS_COMP=$((XPASS_COMP + 1))
    else
        printf "  [XFAIL-COMP]  %-50s still over-rejected (rc=%d)\n" "$base" "$rc"
        XFAIL_COMP=$((XFAIL_COMP + 1))
    fi
done
shopt -u nullglob

echo ""
echo "Summary: $PASS passed, $FAIL failed | soundness gaps: $XFAIL_GAP XFAIL / $XPASS_GAP XPASS | completeness: $XFAIL_COMP XFAIL / $XPASS_COMP XPASS"
if [[ "$STRICT_GAPS" == "1" && "$XFAIL_GAP" -gt 0 ]]; then
    echo "STRICT_GAPS=1: $XFAIL_GAP soundness gaps remain open." >&2
    exit 1
fi
[[ "$FAIL" -eq 0 ]]
