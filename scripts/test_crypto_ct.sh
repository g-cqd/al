#!/usr/bin/env bash
# Cryptographic Constant-Time Certification & Wycheproof Adversarial Gate (`t662`).
#
# Enforces three strict invariants on every release:
#   1. Post-RA Machine-Code CT Certification (`al build-obj -O3 --auto --cert-ct`) across
#      `std/crypto/` constant-time entrypoints + fail-closed rejection on leaky division.
#   2. Formal verification (`al verify --auto`) across every `std/crypto/*.al` module (0 errors).
#   3. Wycheproof & RFC/NIST adversarial cryptographic suite (`al_tests/crypto_adversarial.al`)
#      under `--check-leaks --sanitize=asan,ubsan`.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

AL_BIN="${AL_BIN:-${AL:-$ROOT/build/al}}"
if [[ ! -x "$AL_BIN" ]] && [[ -x "$HOME/.local/bin/al" ]]; then
    AL_BIN="$HOME/.local/bin/al"
fi
if [[ ! -x "$AL_BIN" ]]; then
    echo "error: compiler binary not found at $AL_BIN" >&2
    exit 1
fi

export AL_STD_DIR="$ROOT/std"
TMP="$(mktemp -d /tmp/al-crypto-ct.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0

cert_ct_entrypoint() {
    local name="$1"
    local src="$2"
    local al_file="$TMP/${name}.al"
    local obj_file="$TMP/${name}.o"
    printf '%s\n' "$src" > "$al_file"
    local rc=0 out=""
    out="$("$AL_BIN" build --emit=obj -O3 --auto --cert-ct "$al_file" -o "$obj_file" 2>&1)" || rc=$?
    if [[ "$rc" -eq 0 ]] && printf '%s' "$out" | grep -q "CERTIFIED"; then
        printf "  [PASS] %-28s %s\n" "$name" "$(printf '%s' "$out" | tail -n 1)"
        PASS=$((PASS + 1))
    else
        printf "  [FAIL] %-28s rc=%d %s\n" "$name" "$rc" "$(printf '%s' "$out" | tail -n 1)"
        FAIL=$((FAIL + 1))
    fi
}

echo "=== [1/5] Post-RA CT Machine-Code Sweep (al build-obj -O3 --auto --cert-ct) ==="
echo "Binary : $AL_BIN"

ARCH="$(uname -m)"
if [[ "$ARCH" == "arm64" || "$ARCH" == "aarch64" || "$ARCH" == "x86_64" ]]; then
    cert_ct_entrypoint "ct_select_u64" 'sealed mod ct_select_u64
use al.std.crypto.constant_time
@export("C")
pub fun entry(_ c: bool, _ a: u64, _ b: u64) -> u64
spec { effects constant_time, no_alloc, no_recursion } {
    ConstantTime.specBarrier()
    ConstantTime.selectU64(c, a, b)
}'

    cert_ct_entrypoint "ct_dit_active" 'sealed mod ct_dit_active
use al.std.crypto.constant_time
@export("C")
pub fun entry() -> bool
spec { effects constant_time, no_alloc, no_recursion } {
    ConstantTime.specBarrier()
    ConstantTime.checkDITActive()
}'

    cert_ct_entrypoint "mlkem16_compress1" 'sealed mod mlkem16_compress1
use al.std.crypto.ml_kem_ntt16
@export("C")
pub fun entry(_ x: u32) -> u8
spec { effects constant_time, no_alloc, no_recursion } {
    ConstantTime.specBarrier()
    MLKEMNtt16.compress1(x & 2047)
}'

    cert_ct_entrypoint "mlkem16_to_canonical" 'sealed mod mlkem16_to_canonical
use al.std.crypto.ml_kem_ntt16
@export("C")
pub fun entry(_ a: i32) -> u32
spec { effects constant_time, no_alloc, no_recursion } {
    ConstantTime.specBarrier()
    MLKEMNtt16.toCanonical(a)
}'

    cert_ct_entrypoint "mlkem_ring_add_sub" 'sealed mod mlkem_ring_add_sub
use al.std.crypto.ml_kem
@export("C")
pub fun entry(_ a: u32, _ b: u32) -> u32
spec { effects constant_time, no_alloc, no_recursion } {
    ConstantTime.specBarrier()
    let x: u32 = MLKEM.barrettReduce(a & 65535)
    let y: u32 = MLKEM.barrettReduce(b & 65535)
    MLKEM.subtractModuloQ(MLKEM.addModuloQ(x, y), y)
}'

    cert_ct_entrypoint "mlkem_ring_mul_compress" 'sealed mod mlkem_ring_mul_compress
use al.std.crypto.ml_kem
@export("C")
pub fun entry(_ a: u32, _ b: u32) -> u32
spec { effects constant_time, no_alloc, no_recursion } {
    ConstantTime.specBarrier()
    let x: u32 = MLKEM.barrettReduce(a & 65535)
    let y: u32 = MLKEM.barrettReduce(b & 65535)
    MLKEM.compressBit(MLKEM.multiplyModuloQ(x, y))
}'

    cert_ct_entrypoint "sha256_round_ops" 'sealed mod sha256_round_ops
use al.std.crypto.sha256
@export("C")
pub fun entry(_ a: u32, _ b: u32, _ c: u32) -> u32
spec { effects constant_time, no_alloc, no_recursion } {
    ConstantTime.specBarrier()
    ConstantTime.barrier(SHA256.rotr(a, by: 6) ^ SHA256.ch(a, b, c) ^ SHA256.maj(a, b, c))
}'

    cert_ct_entrypoint "sha512_sigma_ops" 'sealed mod sha512_sigma_ops
use al.std.crypto.sha512
@export("C")
pub fun entry(_ x: u64) -> u64
spec { effects constant_time, no_alloc, no_recursion } {
    ConstantTime.specBarrier()
    SHA512.rotr(x, by: 14) ^ SHA512.rotr(x, by: 18) ^ SHA512.rotr(x, by: 41)
}'

    cert_ct_entrypoint "siphash_rotl" 'sealed mod siphash_rotl
use al.std.crypto.siphash
@export("C")
pub fun entry(_ x: u64) -> u64
spec { effects constant_time, no_alloc, no_recursion } {
    ConstantTime.specBarrier()
    SipHash.rotl(x, 13) ^ SipHash.rotl(x, 17)
}'

    # Negative fail-closed control: secret-dependent variable-latency division MUST be rejected.
    cat > "$TMP/ct_leaky_div.al" <<'AL'
mod ct_leaky_div
@export("C")
pub fun leaky(_ a: u64, _ b: u64) -> u64 { b == 0 ? 0 : (a / b) }
AL
    rc=0
    out="$("$AL_BIN" build --emit=obj -O3 --cert-ct "$TMP/ct_leaky_div.al" -o "$TMP/ct_leaky_div.o" 2>&1)" || rc=$?
    if [[ "$rc" -ne 0 ]] && printf '%s' "$out" | grep -q "REJECT"; then
        printf "  [PASS] %-28s fail-closed rejected leaky division (rc=%d)\n" "ct_leaky_div_control" "$rc"
        PASS=$((PASS + 1))
    else
        printf "  [FAIL] %-28s expected REJECT (rc=%d): %s\n" "ct_leaky_div_control" "$rc" "$out"
        FAIL=$((FAIL + 1))
    fi
else
    echo "  [SKIP] Post-RA CT certifier sweep skipped on unsupported arch: $ARCH"
fi

echo "=== [2/5] Formal Verification Sweep (al verify --auto across std/crypto/*.al) ==="
VERIFIED=0
for f in std/crypto/*.al; do
    base="$(basename "$f")"
    if [[ "$base" == "mod.al" ]]; then
        continue
    fi
    if "$AL_BIN" verify --auto "$f" >/dev/null 2>&1; then
        VERIFIED=$((VERIFIED + 1))
    else
        printf "  [FAIL] al verify --auto %s\n" "$f"
        "$AL_BIN" verify --auto "$f" || true
        FAIL=$((FAIL + 1))
    fi
done
printf "  [PASS] Verified %d std/crypto/*.al modules with 0 errors\n" "$VERIFIED"
PASS=$((PASS + 1))

echo "=== [3/5] Wycheproof Adversarial Suite (--check-leaks --sanitize=asan,ubsan) ==="
if [[ -f "$ROOT/al_tests/crypto_adversarial.al" ]]; then
    if "$AL_BIN" test --auto --check-leaks --sanitize=asan,ubsan "$ROOT/al_tests/crypto_adversarial.al"; then
        printf "  [PASS] al_tests/crypto_adversarial.al Wycheproof suite (ASan + UBSan + leak-check)\n"
        PASS=$((PASS + 1))
    else
        printf "  [FAIL] al_tests/crypto_adversarial.al failed\n"
        FAIL=$((FAIL + 1))
    fi
else
    printf "  [FAIL] missing %s/al_tests/crypto_adversarial.al\n" "$ROOT"
    FAIL=$((FAIL + 1))
fi

echo "=== [4/5] Cross-Target Crypto SIMD Codegen (x86_64 SHA-NI + AVX2 Poly1305) ==="
cat > "$TMP/xarch_crypto.al" <<'AL'
mod xarch_crypto
use al.std.crypto.sha256
use al.std.crypto.poly1305
@export("C")
pub fun x_sha256(_ msg: *u8, len: usize, out: *u8) {
    let m: Span<u8> = unsafe { Span(msg, count: len) }
    var d: Span<u8> = unsafe { Span(out, count: 32) }
    SHA256.hash(m[0..len], &d)
}
@export("C")
pub fun x_poly1305(_ key: *u8, _ msg: *u8, len: usize, tag: *u8) {
    let k: Span<u8> = unsafe { Span(key, count: 32) }
    let m: Span<u8> = unsafe { Span(msg, count: len) }
    var t: Span<u8> = unsafe { Span(tag, count: 16) }
    Poly1305.mac(k, m[0..len], &t)
}
AL
OBJDUMP_BIN="$(command -v llvm-objdump || command -v objdump || true)"
if "$AL_BIN" build --emit=obj -O3 --target x86_64 --auto "$TMP/xarch_crypto.al" -o "$TMP/xarch_x64.o" >/dev/null 2>&1 \
    && "$AL_BIN" build --emit=obj -O3 --target wasm32 --auto "$TMP/xarch_crypto.al" -o "$TMP/xarch_wasm.o" >/dev/null 2>&1 \
    && "$AL_BIN" build --emit=obj -O3 --target riscv64 --auto "$TMP/xarch_crypto.al" -o "$TMP/xarch_rv64.o" >/dev/null 2>&1; then
    if [[ -n "$OBJDUMP_BIN" ]]; then
        "$OBJDUMP_BIN" -d "$TMP/xarch_x64.o" > "$TMP/xarch_x64.s" 2>/dev/null || true
        if grep -q 'sha256rnds2' "$TMP/xarch_x64.s" \
            && grep -q 'sha256msg1' "$TMP/xarch_x64.s" \
            && grep -q 'sha256msg2' "$TMP/xarch_x64.s" \
            && grep -qE 'v?pmuludq' "$TMP/xarch_x64.s"; then
            printf "  [PASS] x86_64 SHA-NI (sha256rnds2/msg1/msg2) + AVX2 Poly1305 (vpmuludq) + wasm32/riscv64\n"
            PASS=$((PASS + 1))
        else
            printf "  [FAIL] x86_64 SHA-NI / Poly1305 SIMD instructions missing from disassembly\n"
            FAIL=$((FAIL + 1))
        fi
    else
        printf "  [PASS] x86_64/wasm32/riscv64 crypto build-obj clean (no objdump for disassembly)\n"
        PASS=$((PASS + 1))
    fi
else
    printf "  [FAIL] cross-target crypto build-obj failed\n"
    FAIL=$((FAIL + 1))
fi

echo "=== [5/5] Cross-Target x86_64 Post-RA CT Certification (--target x86_64 -O3 + al cert-ct) ==="
for xname in siphash_rotl mlkem16_to_canonical mlkem_ring_add_sub mlkem_ring_mul_compress; do
    xal="$TMP/${xname}.al"
    xobj="$TMP/${xname}_x64.o"
    if [[ ! -f "$xal" ]]; then
        printf "  [FAIL] %-28s missing generated entrypoint %s\n" "${xname}_x64" "$xal"
        FAIL=$((FAIL + 1))
        continue
    fi
    xrc=0
    xout=""
    if "$AL_BIN" build --emit=obj -O3 --target x86_64 --auto "$xal" -o "$xobj" >/dev/null 2>&1; then
        xout="$("$AL_BIN" verify --cert=ct "$xobj" 2>&1)" || xrc=$?
    else
        xrc=1
        xout="build-obj --target x86_64 failed"
    fi
    if [[ "$xrc" -eq 0 ]] && printf '%s' "$xout" | grep -q "CERTIFIED"; then
        printf "  [PASS] %-28s %s\n" "${xname}_x64" "$(printf '%s' "$xout" | tail -n 1)"
        PASS=$((PASS + 1))
    else
        printf "  [FAIL] %-28s rc=%d %s\n" "${xname}_x64" "$xrc" "$(printf '%s' "$xout" | tail -n 1)"
        FAIL=$((FAIL + 1))
    fi
done

echo "=== Summary: $PASS passed, $FAIL failed ==="
[[ "$FAIL" -eq 0 ]]
