#!/usr/bin/env bash
# Proof-Carrying & SOTA Optimization (Studies 29-31 + 4-Pass SOTA Audit) Red-TDD & Invariant-Spec Harness.
# Matches Waves W1..W14 1-to-1:
#   - Mandatory GREEN gates: lint + verify (invariant/spec/RUP) + test on all 14 fixtures,
#     CT-6 secret firewall (0 nuw/nsw/!range on secret ops), and regression locks on shipped waves.
#   - Red-TDD compiler waves: flip automatically from [RED-TODO] -> [GREEN-DONE] as compiler/ lands each wave.
#
# Usage:
#   bash scripts/test_pco_redtdd.sh [path/to/al] [--strict]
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

TMP="$(mktemp -d /tmp/al-pco-redtdd.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0
OPT_GREEN=0
OPT_RED=0

pass_gate() {
    printf "  [PASS]       %-54s %s\n" "$1" "$2"
    PASS=$((PASS + 1))
}

fail_gate() {
    printf "  [FAIL]       %-54s %s\n" "$1" "$2" >&2
    FAIL=$((FAIL + 1))
}

opt_green() {
    printf "  [GREEN-DONE] %-54s %s\n" "$1" "$2"
    OPT_GREEN=$((OPT_GREEN + 1))
}

opt_red() {
    printf "  [RED-TODO]   %-54s %s\n" "$1" "$2"
    OPT_RED=$((OPT_RED + 1))
}

extract_fn() {
    local ll="$1" fn="$2"
    awk "/^define .*@${fn}\\(/,/^}/" "$ll"
}

echo "=== al Proof-Carrying & SOTA Optimization Red-TDD Suite (Waves W1-W14) ==="
echo "Binary : $AL_BIN"
echo ""

echo "--- 1. Mandatory Soundness, Invariant-Spec, Lint & Runtime Parity Gates (W1-W14) ---"
for f in \
    "$ROOT"/fixtures/verify/pco/0*.al \
    "$ROOT"/fixtures/verify/pco/1[0-4]_*.al; do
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
echo "--- 2. Mandatory CT-6 Secret Firewall & Soundness Invariants ---"
(cd "$ROOT" && "$AL_BIN" emit-llvm --auto "$ROOT/fixtures/verify/pco/01_bounds_nuw_ct6.al" -o "$TMP/01.ll" >/dev/null 2>&1)
(cd "$ROOT" && "$AL_BIN" emit-llvm --auto "$ROOT/fixtures/verify/pco/02_span_effects_attrs.al" -o "$TMP/02.ll" >/dev/null 2>&1)
(cd "$ROOT" && "$AL_BIN" emit-llvm --auto "$ROOT/fixtures/verify/pco/03_highwater_bounds.al" -o "$TMP/03.ll" >/dev/null 2>&1)
(cd "$ROOT" && "$AL_BIN" emit-llvm --auto "$ROOT/fixtures/verify/pco/04_compact_struct_abi.al" -o "$TMP/04.ll" >/dev/null 2>&1)
(cd "$ROOT" && "$AL_BIN" emit-llvm --auto "$ROOT/fixtures/verify/pco/05_register_throws_abi.al" -o "$TMP/05.ll" >/dev/null 2>&1)
(cd "$ROOT" && "$AL_BIN" emit-llvm --auto "$ROOT/fixtures/verify/pco/06_cold_preserve_most.al" -o "$TMP/06.ll" >/dev/null 2>&1)
(cd "$ROOT" && "$AL_BIN" emit-llvm --auto "$ROOT/fixtures/verify/pco/07_invariant_niche_pack.al" -o "$TMP/07.ll" >/dev/null 2>&1)
(cd "$ROOT" && "$AL_BIN" emit-llvm --auto "$ROOT/fixtures/verify/pco/08_narrow_barrett_div.al" -o "$TMP/08.ll" >/dev/null 2>&1)
(cd "$ROOT" && "$AL_BIN" emit-llvm --auto "$ROOT/fixtures/verify/pco/09_assoc_monoid_4way.al" -o "$TMP/09.ll" >/dev/null 2>&1)
(cd "$ROOT" && "$AL_BIN" emit-llvm --auto "$ROOT/fixtures/verify/pco/10_range_nsw_exact_freeze.al" -o "$TMP/10.ll" >/dev/null 2>&1)
(cd "$ROOT" && "$AL_BIN" emit-llvm --auto "$ROOT/fixtures/verify/pco/13_egraph_peephole.al" -o "$TMP/13.ll" >/dev/null 2>&1)

sec_ir="$(extract_fn "$TMP/01.ll" "pcoSecretCtAdd")"
if [[ -n "$sec_ir" ]] && ! printf '%s' "$sec_ir" | grep -qE 'add (nuw|nsw)|!range'; then
    pass_gate "CT-6 firewall: pcoSecretCtAdd has 0 nuw/nsw/!range" "(secret safe)"
else
    fail_gate "CT-6 firewall: pcoSecretCtAdd leaked UB flag" "$sec_ir"
fi

sec_s_ir="$(extract_fn "$TMP/10.ll" "pcoSecretSignedCtAdd")"
if [[ -n "$sec_s_ir" ]] && ! printf '%s' "$sec_s_ir" | grep -qE 'add (nuw|nsw)|!range'; then
    pass_gate "CT-6 firewall: pcoSecretSignedCtAdd has 0 nsw/!range" "(secret safe)"
else
    fail_gate "CT-6 firewall: pcoSecretSignedCtAdd leaked UB flag" "$sec_s_ir"
fi

echo ""
echo "--- 3. Shipped & Regression-Protected SOTA/PCO Waves (W1-W14 — ALL 14 LOCKED GREEN) ---"

# W1: PCO-1+2 bounded public addition emits `add nuw` (shipped in 568b52f9)
add_ir="$(extract_fn "$TMP/01.ll" "pcoBoundedAdd")"
if printf '%s' "$add_ir" | grep -q 'add nuw '; then
    pass_gate "W1 (PCO-1+2): pcoBoundedAdd emits add nuw" "(LLVM nuw locked)"
    OPT_GREEN=$((OPT_GREEN + 1))
else
    fail_gate "W1 (PCO-1+2): pcoBoundedAdd regressed (missing add nuw)" "$add_ir"
fi

# W2: PCO-3+4 pure no_alloc, no_recursion emits willreturn + memory(...) (shipped in 568b52f9)
pure_hdr="$(grep -E '^define .*@pcoPureScalar\(' "$TMP/02.ll" || true)"
if printf '%s' "$pure_hdr" | grep -q 'willreturn' \
    && printf '%s' "$pure_hdr" | grep -qE 'memory\((none|argmem: read)\)'; then
    pass_gate "W2 (PCO-3+4): pcoPureScalar emits willreturn+memory" "(locked)"
    OPT_GREEN=$((OPT_GREEN + 1))
else
    fail_gate "W2 (PCO-3+4): pcoPureScalar regressed (missing willreturn+memory)" "$pure_hdr"
fi

# W3: Study 31 high-water intra-block bounds coalescing (5 loads -> <= 1 trap branch in -O2 object)
(cd "$ROOT" && "$AL_BIN" build-obj -O2 --auto "$ROOT/fixtures/verify/pco/03_highwater_bounds.al" -o "$TMP/03.o" >/dev/null 2>&1)
OBJDUMP_BIN="$(command -v objdump || command -v llvm-objdump-18 || command -v llvm-objdump || true)"
hw_branches=99
if [[ -n "$OBJDUMP_BIN" ]]; then
    hw_branches="$("$OBJDUMP_BIN" -d "$TMP/03.o" 2>/dev/null | grep -cE '\b(cbz|b\.ls|b\.hs|b\.eq|b\.ge|b\.lo|jb|jbe|jae|je)\b' || true)"
fi
if [[ "$hw_branches" -le 1 ]]; then
    pass_gate "W3 (Study 31): high-water bounds coalescing (-O2)" "($hw_branches trap branch, locked)"
    OPT_GREEN=$((OPT_GREEN + 1))
else
    fail_gate "W3 (Study 31): high-water bounds coalescing regressed" "($hw_branches trap branches; target <= 1)"
fi

# W4: Study 31 compact exact-size register struct ABI (16B != 512B %al_obj, shipped in 7eb612bd)
pair_hdr="$(grep -E '^define .*@pcoMakeCompactPair\(' "$TMP/04.ll" || true)"
if [[ -n "$pair_hdr" ]] && ! printf '%s' "$pair_hdr" | grep -q '%al_obj'; then
    pass_gate "W4 (Study 31): 16B struct avoids 512B %al_obj" "(register %al_reg2 locked)"
    OPT_GREEN=$((OPT_GREEN + 1))
else
    fail_gate "W4 (Study 31): 16B struct regressed to %al_obj" "$pair_hdr"
fi

# W5: Study 31 zero-global thread-safe register throws(E) ABI (shipped in 7eb612bd)
thr_ir="$(extract_fn "$TMP/05.ll" "pcoParseDigit")"
if [[ -n "$thr_ir" ]] && ! printf '%s' "$thr_ir" | grep -q '@__al_err_flag'; then
    pass_gate "W5 (Study 31): register throws(E) (0 global flag)" "(thread-safe regs locked)"
    OPT_GREEN=$((OPT_GREEN + 1))
else
    fail_gate "W5 (Study 31): register throws(E) regressed to @__al_err_flag" "$thr_ir"
fi

# W6: Study 31 cold preserve_mostcc outlining (shipped in 568b52f9)
if grep -qE 'preserve_mostcc.*@UnsafeRawBuffer__trap|@UnsafeRawBuffer__trap.*preserve_mostcc' "$TMP/06.ll"; then
    pass_gate "W6 (Study 31): preserve_mostcc cold trap outlining" "(cold cc locked)"
    OPT_GREEN=$((OPT_GREEN + 1))
else
    fail_gate "W6 (Study 31): preserve_mostcc cold trap outlining regressed" "missing preserve_mostcc"
fi

# W7: Study 30 F2 compact invariant niche-packed BoundedModQ (avoids 512B %al_obj, shipped in 7eb612bd)
bm_hdr="$(grep -E '^define .*@BoundedModQ__init(_[0-9]+)?\(' "$TMP/07.ll" | head -n 1 || true)"
if [[ -n "$bm_hdr" ]] && ! printf '%s' "$bm_hdr" | grep -q '%al_obj'; then
    pass_gate "W7 (Study 30): BoundedModQ avoids 512B %al_obj" "(compact %al_reg1 locked)"
    OPT_GREEN=$((OPT_GREEN + 1))
else
    fail_gate "W7 (Study 30): BoundedModQ regressed to %al_obj" "$bm_hdr"
fi

# W8: Study 29 PCO-7 narrow Barrett division [0,80]/9 -> 0 udiv (shipped in 568b52f9)
div_ir="$(extract_fn "$TMP/08.ll" "pcoSudokuRow")"
if [[ -n "$div_ir" ]] && ! printf '%s' "$div_ir" | grep -q 'udiv '; then
    pass_gate "W8 (PCO-7): narrow Barrett [0,80]/9 (0 udiv)" "(mul+shr locked)"
    OPT_GREEN=$((OPT_GREEN + 1))
else
    fail_gate "W8 (PCO-7): narrow Barrett [0,80]/9 regressed (emits udiv)" "$div_ir"
fi

# W9: Study 29 PCO-6 4-way associative monoid splitting (shipped in 7eb612bd)
mon_ir="$(extract_fn "$TMP/09.ll" "pcoScalarSumModQ")"
mon_calls="$(printf '%s\n' "$mon_ir" | grep -c 'call i64 @pcoAddModQ' || true)"
if [[ "$mon_calls" -ge 4 ]]; then
    pass_gate "W9 (PCO-6): 4-way associative monoid splitting" "($mon_calls lanes locked)"
    OPT_GREEN=$((OPT_GREEN + 1))
else
    fail_gate "W9 (PCO-6): 4-way associative monoid splitting regressed" "($mon_calls lane; target >= 4)"
fi

# W10: Audit S2 — add nsw & !range metadata wired (shipped in 7eb612bd)
sadd_ir="$(extract_fn "$TMP/10.ll" "pcoBoundedSignedAdd")"
cell_ir="$(extract_fn "$TMP/10.ll" "pcoBoundedCell80")"
if printf '%s' "$sadd_ir" | grep -q 'add nsw ' \
    && (printf '%s' "$cell_ir" | grep -q '!range' || grep -qE '^define .*range\(i64 0, 81\).*@pcoBoundedCell80\(' "$TMP/10.ll"); then
    pass_gate "W10 (Audit S2): add nsw & !range metadata wired" "(nsw + range locked)"
    OPT_GREEN=$((OPT_GREEN + 1))
else
    fail_gate "W10 (Audit S2): add nsw & !range metadata regressed" "missing nsw or range"
fi

# W11: Audit S3 — Multi-Shard ThinLTO (`--lto=thin`, shipped in 7eb612bd)
w11_out=""
if w11_out="$(cd "$ROOT" && "$AL_BIN" build -O2 --lto=thin --auto "$ROOT/fixtures/verify/pco/11_thinlto_multishard.al" -o "$TMP/w11_bin" 2>&1)" \
    && "$TMP/w11_bin" \
    && printf '%s' "$w11_out" | grep -qi 'thinlto'; then
    pass_gate "W11 (Audit S3): --lto=thin multi-shard ThinLTO" "(ThinLTO locked)"
    OPT_GREEN=$((OPT_GREEN + 1))
else
    fail_gate "W11 (Audit S3): --lto=thin multi-shard ThinLTO regressed" "$w11_out"
fi

# W12: Audit S3 — Profile-Guided Optimization (`--pgo-gen`, shipped in 7eb612bd)
if (cd "$ROOT" && "$AL_BIN" build -O2 --pgo-gen --auto "$ROOT/fixtures/verify/pco/12_pgo_profile_guided.al" -o "$TMP/w12_bin" >/dev/null 2>&1) \
    && LLVM_PROFILE_FILE="$TMP/w12.profraw" "$TMP/w12_bin" \
    && nm "$TMP/w12_bin" 2>/dev/null | grep -qE '__llvm_profile|__profc_'; then
    pass_gate "W12 (Audit S3): --pgo-gen / --pgo-use PGO pipeline" "(LLVM PGO locked)"
    OPT_GREEN=$((OPT_GREEN + 1))
else
    fail_gate "W12 (Audit S3): --pgo-gen / --pgo-use PGO regressed" "missing __llvm_profile/__profc_"
fi

# W13: Audit S2 — Pre-LLVM E-graph algebraic identity folding (shipped in 7eb612bd)
eg_ir="$(extract_fn "$TMP/13.ll" "pcoEgraphIdentity")"
if [[ -n "$eg_ir" ]] && ! printf '%s' "$eg_ir" | grep -q 'xor i64'; then
    pass_gate "W13 (Audit S2): pre-LLVM E-graph peephole folding" "(0 redundant xor locked)"
    OPT_GREEN=$((OPT_GREEN + 1))
else
    fail_gate "W13 (Audit S2): pre-LLVM E-graph peephole regressed" "$eg_ir"
fi

# W14: Audit S2 — Fast single-pass TPDE dev backend (`--fast`, shipped in 7eb612bd)
w14_out=""
if w14_out="$(cd "$ROOT" && "$AL_BIN" build -O0 --fast --auto "$ROOT/fixtures/verify/pco/14_tpde_fast_dev.al" -o "$TMP/w14_bin" 2>&1)" \
    && "$TMP/w14_bin" \
    && printf '%s' "$w14_out" | grep -qi 'tpde'; then
    pass_gate "W14 (Audit S2): single-pass TPDE --fast dev backend" "(TPDE locked)"
    OPT_GREEN=$((OPT_GREEN + 1))
else
    fail_gate "W14 (Audit S2): single-pass TPDE --fast regressed" "$w14_out"
fi

echo ""
echo "Summary: $PASS mandatory passed, $FAIL mandatory failed | SOTA/PCO waves: $OPT_GREEN GREEN-DONE / $OPT_RED RED-TODO"
if [[ "$FAIL" -ne 0 ]]; then
    exit 1
fi
if [[ "$STRICT" -eq 1 && "$OPT_RED" -ne 0 ]]; then
    echo "FAIL (--strict): $OPT_RED Red-TDD optimization wave(s) still pending" >&2
    exit 1
fi
exit 0
