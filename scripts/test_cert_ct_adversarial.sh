#!/usr/bin/env bash
# Adversarial ARM64 Post-RA Constant-Time Certifier (`al cert-ct v2`) Gate Suite (`t531`).
# Assembles 16 adversarial ARM64 Mach-O/ELF64 gadgets (14 core + 2 CFG fixpoint) + 2 clean
# PAC / stack-canary positive controls and verifies `al cert-ct` rejects 16/16 and accepts 2/2.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AL_BIN="${AL_BIN:-$ROOT/build/al}"
TMP="$(mktemp -d /tmp/al-cert-ct-adv.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

if [[ ! -x "$AL_BIN" ]]; then
    echo "error: compiler binary not found at $AL_BIN" >&2
    exit 1
fi

ARCH="$(uname -m)"
if [[ "$ARCH" != "arm64" && "$ARCH" != "aarch64" ]]; then
    echo "=== al cert-ct v2 Adversarial Suite (skipped on non-ARM64 host: $ARCH) ==="
    exit 0
fi

if ! command -v clang >/dev/null 2>&1; then
    echo "error: clang assembler required for ARM64 gadget assembly" >&2
    exit 1
fi

PASS=0
FAIL=0

assemble_gadget() {
    local name="$1"
    local asm_body="$2"
    local sfile="$TMP/${name}.s"
    local ofile="$TMP/${name}.o"
    {
        echo ".text"
        echo ".p2align 2"
        echo ".globl _${name}"
        echo "_${name}:"
        printf "%s\n" "$asm_body"
    } > "$sfile"
    clang -c -arch arm64 -march=armv8.5-a "$sfile" -o "$ofile"
    printf "%s" "$ofile"
}

check_reject() {
    local name="$1"
    local expect_label="$2"
    local asm_body="$3"
    local obj rc=0 out=""
    obj="$(assemble_gadget "$name" "$asm_body")"
    out="$("$AL_BIN" verify --cert=ct "$obj" 2>&1)" || rc=$?
    if [[ "$rc" -ne 0 ]] && [[ "$out" != *"cannot read"* ]]; then
        printf "  [PASS] %-28s rejected (rc=%d, %s)\n" "$name" "$rc" "$expect_label"
        PASS=$((PASS + 1))
    else
        printf "  [FAIL] %-28s UNEXPECTED PASS/ERR (rc=%d, exp=%s): %s\n" "$name" "$rc" "$expect_label" "$out"
        FAIL=$((FAIL + 1))
    fi
}

check_accept() {
    local name="$1"
    local asm_body="$2"
    local obj rc=0 out=""
    obj="$(assemble_gadget "$name" "$asm_body")"
    out="$("$AL_BIN" verify --cert=ct "$obj" 2>&1)" || rc=$?
    if [[ "$rc" -eq 0 ]]; then
        printf "  [PASS] %-28s certified clean (rc=0)\n" "$name"
        PASS=$((PASS + 1))
    else
        printf "  [FAIL] %-28s FALSE POSITIVE (rc=%d): %s\n" "$name" "$rc" "$out"
        FAIL=$((FAIL + 1))
    fi
}

echo "=== al cert-ct v2 Adversarial ARM64 CT Corpus (16 Gadgets + 2 Clean Controls) ==="
echo "Binary : $AL_BIN"

# 14 Core Adversarial Gadgets (all include MSR DIT #1 + SB unless testing missing DIT)
check_reject "01_b_cond" "SECRET_BRANCH" \
"    msr dit, #1
    cmp x0, x1
    b.eq 1f
    eor x0, x0, x1
1:  sb
    ret"

check_reject "02_cbz" "SECRET_BRANCH" \
"    msr dit, #1
    cbz x0, 1f
    eor x0, x0, x1
1:  sb
    ret"

check_reject "03_tbz" "SECRET_BRANCH" \
"    msr dit, #1
    tbz x0, #0, 1f
    eor x0, x0, x1
1:  sb
    ret"

check_reject "04_br" "SECRET_BRANCH" \
"    msr dit, #1
    sb
    br x0"

check_reject "05_blr" "SECRET_BRANCH" \
"    msr dit, #1
    blr x0
    sb
    ret"

check_reject "06_udiv" "SECRET_VAR_LATENCY" \
"    msr dit, #1
    udiv x0, x0, x1
    sb
    ret"

check_reject "07_sdiv" "SECRET_VAR_LATENCY" \
"    msr dit, #1
    sdiv x0, x0, x1
    sb
    ret"

check_reject "08_ldr_reg_offset" "SECRET_MEM_INDEX" \
"    msr dit, #1
    ldr x2, [x8, x0]
    sb
    ret"

check_reject "09_ldr_imm_tainted_base" "SECRET_MEM_INDEX" \
"    msr dit, #1
    ldr x2, [x0, #8]
    sb
    ret"

check_reject "10_ldp_tainted_base" "SECRET_MEM_INDEX" \
"    msr dit, #1
    ldp x2, x3, [x0]
    sb
    ret"

check_reject "11_ldr_post_index" "SECRET_MEM_INDEX" \
"    msr dit, #1
    ldr x2, [x0], #8
    sb
    ret"

check_reject "12_ldar_atomic" "SECRET_MEM_INDEX" \
"    msr dit, #1
    ldar x2, [x0]
    sb
    ret"

check_reject "13_fp_spill_x29" "SECRET_DMP_SPILL" \
"    msr dit, #1
    stur x0, [x29, #-8]
    sb
    ret"

check_reject "14_missing_dit" "MISSING_DIT" \
"    eor x0, x0, x1
    sb
    ret"

# 2 Intra-Procedural CFG Fixpoint Gadgets (defeat naive 2-pass linear scan!)
check_reject "15_cfg_diamond_merge" "SECRET_BRANCH(CFG)" \
"    msr dit, #1
    cbz x9, 1f
    mov x0, #0
1:  cbz x0, 2f
    eor x2, x2, x3
2:  sb
    ret"

check_reject "16_cfg_4hop_backward_loop" "SECRET_BRANCH(LOOP)" \
"    msr dit, #1
    mov x9, #0
    mov x10, #0
    mov x11, #0
    mov x12, #0
1:  cbz x12, 2f
    b 3f
2:  mov x12, x11
    mov x11, x10
    mov x10, x9
    mov x9, x0
    subs x13, x13, #1
    b.ne 1b
3:  sb
    ret"

# 2 Clean Positive Controls (PAC + DIT + SB + stack canary must pass with 0 false positives!)
check_accept "17_clean_pac_dit_sb" \
"    paciasp
    msr dit, #1
    eor x2, x0, x1
    csel x0, x2, x1, eq
    sb
    msr dit, #0
    autiasp
    retaa"

check_accept "18_clean_stack_canary" \
"    paciasp
    stp x29, x30, [sp, #-32]!
    mov x29, sp
    msr dit, #1
    adrp x8, ___stack_chk_guard@GOTPAGE
    ldr x8, [x8, ___stack_chk_guard@GOTPAGEOFF]
    ldr x8, [x8]
    stur x8, [x29, #-8]
    eor x0, x0, x1
    sb
    ldur x9, [x29, #-8]
    subs x8, x8, x9
    b.ne 1f
    msr dit, #0
    ldp x29, x30, [sp], #32
    autiasp
    retaa
1:  sb
    ret"

echo ""
echo "Adversarial CT v2 summary: $PASS passed, $FAIL failed (16 gadgets rejected + 2 clean controls)"
[[ "$FAIL" -eq 0 && "$PASS" -eq 18 ]]
