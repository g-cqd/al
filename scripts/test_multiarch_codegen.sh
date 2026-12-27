#!/usr/bin/env bash
# Wave 26 (`t706`): Multi-Arch Codegen Verification Gate across ALL targets:
#   arm64, x86_64, x86_64-avx512, x86_64-zen4, x86_64-zen5, x86 (i686), riscv64, riscv64-rvv, wasm32
# Compiles a SINGLE unified `al` SIMD / crypto / bitops / vector-add kernel module to `.o` across
# every target and verifies native hardware ISA instructions via `llvm-objdump -d`!
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AL_BIN="${AL_BIN:-$HOME/.local/bin/al}"
export AL_STD_DIR="$ROOT/std"

OBJDUMP=""
for cand in /opt/homebrew/opt/llvm/bin/llvm-objdump /opt/homebrew/opt/llvm@23/bin/llvm-objdump /usr/local/opt/llvm/bin/llvm-objdump "$(command -v llvm-objdump || true)"; do
    if [[ -n "$cand" && -x "$cand" ]]; then
        OBJDUMP="$cand"
        break
    fi
done
if [[ -z "$OBJDUMP" ]]; then
    echo "FAIL: llvm-objdump not found" >&2
    exit 1
fi

TMP="$(mktemp -d /tmp/al_multiarch_XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/kernels.al" <<'EOF'
mod tmp.multiarch_kernels

@export("C")
pub fun al_bitops64(x: u64, y: u64) -> u64 {
    let r1: u64 = Bits.rotateLeft64(x, 13)
    let r2: u64 = Bits.byteSwap64(r1)
    let r3: u64 = Bits.popcount64(y)
    r2 ^ r3
}

@export("C")
pub fun al_simd4_add(a: Simd4<u32>, b: Simd4<u32>) -> Simd4<u32> {
    a +% b
}

@export("C")
pub fun al_simd16_tbl(t: Simd16<u8>, idx: Simd16<u8>) -> Simd16<u8> {
    t.tbl(idx)
}

@export("C")
pub fun al_aes_clmul(state: Simd16<u8>, key: Simd16<u8>, a: u64, b: u64) -> u64 {
    let cl: u64 = Bits.clmul64(a, b)
    if Target.arch == .arm64 || Target.arch == .x86_64 {
        let enc: Simd16<u8> = state.aese(key)
        let v4: Simd4<u32> = enc.asSimd4()
        return cl ^ (v4[0] as u64)
    }
    cl
}

@export("C")
pub fun al_vadd_slice(dst: inout Span<f32>, a: Span<f32>, b: Span<f32>, n: usize) {
    if n > dst.count || n > a.count || n > b.count { return }
    for i in 0..n {
        dst[i] = a[i] + b[i]
    }
}

@export("C")
pub fun al_branchless_select(cond: bool, a: u64, b: u64) -> u64 {
    cond ? a : b
}
EOF

PASS=0
FAIL=0

check_target() {
    local tgt="$1"
    local regex="$2"
    local desc="$3"
    local obj="$TMP/out_${tgt}.o"
    local dis="$TMP/out_${tgt}.s"

    if ! "$AL_BIN" build --emit=obj -O3 --target "$tgt" "$TMP/kernels.al" -o "$obj" > "$TMP/build_${tgt}.log" 2>&1; then
        echo "  [FAIL] $tgt: al build --emit=obj failed"
        cat "$TMP/build_${tgt}.log"
        FAIL=$((FAIL + 1))
        return
    fi
    if ! "$OBJDUMP" -d "$obj" > "$dis" 2>&1; then
        echo "  [FAIL] $tgt: llvm-objdump -d failed"
        cat "$dis"
        FAIL=$((FAIL + 1))
        return
    fi
    if grep -E -q "$regex" "$dis"; then
        local sample
        sample="$(grep -E "$regex" "$dis" | head -n 1 | tr '\t' ' ' | xargs)"
        printf '  [PASS] %-14s | %-36s | %s\n' "$tgt" "$desc" "$sample"
        PASS=$((PASS + 1))
    else
        echo "  [FAIL] $tgt: expected ISA pattern '$regex' not found in disassembly"
        head -n 60 "$dis"
        FAIL=$((FAIL + 1))
    fi
}

echo "=== al Multi-Arch Codegen Gate (t706) ==="
echo "Binary  : $AL_BIN"
echo "Objdump : $OBJDUMP"

check_target "arm64"         "add\.4s|fadd\.4s|f?add[[:space:]]+v[0-9]+\.4s" "ARM64 NEON (add.4s/fadd.4s)"
check_target "x86_64"        "vpshufb"                                     "x86_64-v3 AVX2 (vpshufb/vaddps ymm)"
check_target "x86_64-avx512" "vaddps.*%zmm"                                "x86_64-v4 AVX-512 (vaddps zmm)"
check_target "x86_64-zen4"   "vaddps.*%zmm"                                "AMD Zen 4 (znver4 vaddps zmm)"
check_target "x86_64-zen5"   "vaddps.*%zmm"                                "AMD Zen 5 (znver5 vaddps zmm)"
check_target "x86"           "paddd.*%xmm"                                 "32-bit x86 i686 SSE2 (paddd xmm)"
check_target "riscv64"       "rev8|cpop"                                   "RV64GC+Zbb (rev8/cpop)"
check_target "riscv64"       "clmul[[:space:]]"                            "RV64GC+Zbc (clmul)"
check_target "riscv64"       "czero\.(eqz|nez)"                            "RV64GC+Zicond (czero.eqz/czero.nez)"
check_target "riscv64-rvv"   "vadd\.vv|vsetvli"                            "RV64GC+RVV 1.0 (vsetvli/vadd.vv)"
check_target "riscv64-rvv"   "clmul[[:space:]]"                            "RV64GC+RVV+Zbc (clmul)"
check_target "riscv64-rvv"   "czero\.(eqz|nez)"                            "RV64GC+RVV+Zicond (czero.eqz/nez)"
check_target "wasm32"        "i8x16\.swizzle"                              "WASM32 SIMD128 (i8x16.swizzle)"

cat > "$TMP/tpde_fast.al" <<'EOF'
mod tmp.tpde_fast_kernel
pub fun al_tpde_mix(a: u64, b: u64) -> u64 {
    let p: u64 = (a *% b) +% 10
    (p ^ (a +% b)) & 0xFFFF
}
EOF

check_tpde_fast() {
    local tgt="$1"
    local banner_re="$2"
    local isa_re="$3"
    local objdump_extra="$4"
    local obj="$TMP/tpde_${tgt}.o"
    local log="$TMP/tpde_${tgt}.log"
    local dis="$TMP/tpde_${tgt}.s"
    if ! "$AL_BIN" build --emit=obj --fast --target "$tgt" "$TMP/tpde_fast.al" -o "$obj" > "$log" 2>&1; then
        echo "  [FAIL] tpde --fast $tgt: al build --emit=obj --fast failed"
        cat "$log"
        FAIL=$((FAIL + 1))
        return
    fi
    if ! grep -E -q "$banner_re" "$log"; then
        echo "  [FAIL] tpde --fast $tgt: fell back to libLLVM instead of zero-LLVM TPDE!"
        cat "$log"
        FAIL=$((FAIL + 1))
        return
    fi
    if [[ -n "$objdump_extra" ]]; then
        "$OBJDUMP" -d "$objdump_extra" "$obj" > "$dis" 2>&1
    else
        "$OBJDUMP" -d "$obj" > "$dis" 2>&1
    fi
    if grep -E -q "$isa_re" "$dis"; then
        local sample
        sample="$(grep -E "$isa_re" "$dis" | head -n 1 | tr '\t' ' ' | xargs)"
        printf '  [PASS] %-14s | %-36s | %s\n' "tpde:$tgt" "Zero-LLVM TPDE --fast ELF64" "$sample"
        PASS=$((PASS + 1))
    else
        echo "  [FAIL] tpde --fast $tgt: expected '$isa_re' not found"
        cat "$dis"
        FAIL=$((FAIL + 1))
    fi
}

check_tpde_fast "x86_64"  "TPDE --fast zero-LLVM x86_64"    "imulq|xorq"         ""
check_tpde_fast "riscv64" "TPDE --fast zero-LLVM RISC-V 64" "mul[[:space:]]|xor" "--mattr=+m,+zbb"

check_simd8_256() {
    local tgt="$1"
    local re1="$2"
    local re2="$3"
    local desc="$4"
    local obj="$TMP/simd8_${tgt}.o"
    local dis="$TMP/simd8_${tgt}.s"
    if ! "$AL_BIN" build --emit=obj -O3 --target "$tgt" "$ROOT/compiler/tests/t_simd8_256bit.al" -o "$obj" > "$TMP/simd8_${tgt}.log" 2>&1; then
        echo "  [FAIL] simd8 $tgt: al build --emit=obj failed"
        cat "$TMP/simd8_${tgt}.log"
        FAIL=$((FAIL + 1))
        return
    fi
    if ! "$OBJDUMP" -d "$obj" > "$dis" 2>&1; then
        echo "  [FAIL] simd8 $tgt: llvm-objdump -d failed"
        cat "$dis"
        FAIL=$((FAIL + 1))
        return
    fi
    if grep -E -q "$re1" "$dis" && grep -E -q "$re2" "$dis"; then
        local s1 s2
        s1="$(grep -E "$re1" "$dis" | head -n 1 | tr '\t' ' ' | xargs)"
        s2="$(grep -E "$re2" "$dis" | head -n 1 | tr '\t' ' ' | xargs)"
        printf '  [PASS] %-14s | %-36s | %s ; %s\n' "simd8:$tgt" "$desc" "$s1" "$s2"
        PASS=$((PASS + 1))
    else
        echo "  [FAIL] simd8 $tgt: expected '$re1' AND '$re2' not found"
        head -n 60 "$dis"
        FAIL=$((FAIL + 1))
    fi
}

check_simd8_256 "x86_64"      "vaddps.*%ymm" "vpaddd.*%ymm" "Simd8 AVX2 256-bit (vaddps+vpaddd ymm)"
check_simd8_256 "riscv64-rvv" "vfadd\.vv"    "vadd\.vv"     "Simd8 RVV 1.0 (vfadd.vv+vadd.vv)"

echo "=== Multi-Arch Gate Summary: $PASS passed, $FAIL failed ==="
[[ "$FAIL" -eq 0 ]]
