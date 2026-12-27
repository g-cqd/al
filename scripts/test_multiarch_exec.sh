#!/usr/bin/env bash
# Wave 33 (`t739`): Multi-Architecture Live Execution CI Gate.
#
# Builds, LINKS, and EXECUTES real `al` programs across every cross-compilation target:
#   - `x86` (`i686` 32-bit): `al build-obj --target x86` -> `gcc -m32`/`clang -m32` -> native or `qemu-i386`
#   - `riscv64`: `al build-obj --target riscv64` -> `riscv64-linux-gnu-gcc` -> `qemu-riscv64`
#   - `riscv64-rvv`: `al build-obj --target riscv64-rvv` -> `riscv64-linux-gnu-gcc` -> `qemu-riscv64 -cpu rv64,v=true,zbb=true,zbc=true,zicond=true`
#   - `wasm32`: `al build-obj --target wasm32` -> `wasm-ld --no-entry --export-all --allow-undefined` ->
#     full multi-engine JS/WASM matrix across **Node.js (V8)**, **Deno (V8)**, and **Bun (JavaScriptCore)**
#     (both locally whenever installed AND all 3 strictly enforced in CI under `--strict`)!
#
# Usage:
#   AL_BIN=build/al bash scripts/test_multiarch_exec.sh [--arch x86|riscv64|riscv64-rvv|wasm32|all] [--wasm-runtime node|deno|bun|all] [--strict]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AL_BIN="${AL_BIN:-$ROOT/build/al}"
if [[ ! -x "$AL_BIN" ]] && [[ -x "$HOME/.local/bin/al" ]]; then
    AL_BIN="$HOME/.local/bin/al"
fi
export AL_STD_DIR="$ROOT/std"

ARCH="all"
WASM_RUNTIME="all"
STRICT=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --arch)
            ARCH="${2:-all}"
            shift 2
            ;;
        --arch=*)
            ARCH="${1#--arch=}"
            shift
            ;;
        --wasm-runtime)
            WASM_RUNTIME="${2:-all}"
            shift 2
            ;;
        --wasm-runtime=*)
            WASM_RUNTIME="${1#--wasm-runtime=}"
            shift
            ;;
        --strict)
            STRICT=1
            shift
            ;;
        *)
            echo "usage: $0 [--arch x86|riscv64|riscv64-rvv|wasm32|all] [--wasm-runtime node|deno|bun|all] [--strict]" >&2
            exit 2
            ;;
    esac
done

if [[ ! -x "$AL_BIN" ]]; then
    echo "FAIL: al compiler binary not found or not executable: $AL_BIN" >&2
    exit 1
fi

TMP="$(mktemp -d "${TMPDIR:-/tmp}/al-multiarch-exec.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

PASS=0
SKIP=0
FAIL=0

record_skip() {
    local tgt="$1"
    local reason="$2"
    if [[ "$STRICT" -eq 1 ]]; then
        printf '  [FAIL] %-16s | missing required toolchain (--strict): %s\n' "$tgt" "$reason"
        FAIL=$((FAIL + 1))
    else
        printf '  [SKIP] %-16s | %s (object emission still verified)\n' "$tgt" "$reason"
        SKIP=$((SKIP + 1))
    fi
}

# Unified cross-architecture harness covering:
#   - 32-bit vs 64-bit pointer/Span arithmetic & loops
#   - 256-bit Simd8<f32> & Simd8<u32>
#   - 128-bit Simd16<u8>.tbl & Simd4<u32>.sdot/udot
#   - Bits.clmul64 / rotateLeft64 / popcount64 (Zbc/Zbb/PCLMUL/portable)
#   - FIPS 180-4 SHA-256("abc") & SHA-512("abc")
#   - RFC 8439 §2.3.2 ChaCha20 blockSimd & §2.5.2 Poly1305.mac
#   - Text/UTF-8 & JSON simdjson bitmask scanning
#   - Branchless select (Zicond czero / cmov / csel / wasm select)
cat > "$TMP/cross_harness.al" <<'EOF'
mod tmp.cross_arch_harness

use al.std.intrinsics.simd
use al.std.crypto.sha256
use al.std.crypto.sha512
use al.std.crypto.chacha20
use al.std.crypto.poly1305
use al.std.text.utf8
use al.std.text.json_simd

@export("C")
pub fun al_ma_arith_span() -> u32 {
    var xs = Span<u8>(stack: 16)
    for i in 0..16 {
        xs[i] = (i *% 3 +% 1) as u8
    }
    var s: u32 = 0
    for i in 0..16 {
        s +%= (xs[i] as u32)
    }
    s
}

@export("C")
pub fun al_ma_simd8_f32() -> i32 {
    let a: Simd8<f32> = Simd8<f32>.splat(2.5)
    let b: Simd8<f32> = Simd8<f32>.splat(1.5)
    let c: Simd8<f32> = a + b
    c.reduceAdd() as i32
}

@export("C")
pub fun al_ma_simd8_u32() -> u32 {
    let a: Simd8<u32> = Simd8<u32>.splat(3)
    let b: Simd8<u32> = Simd8<u32>.splat(4)
    let c: Simd8<u32> = (a +% b) ^ (a << 1)
    c[0] +% c[7]
}

@export("C")
pub fun al_ma_simd16_tbl() -> u32 {
    var lutBuf = Span<u8>(stack: 16)
    for i in 0..16 {
        lutBuf[i] = (0x10 +% i) as u8
    }
    var idxBuf = Span<u8>(stack: 16)
    for i in 0..16 {
        idxBuf[i] = 200
    }
    idxBuf[0] = 3
    idxBuf[1] = 15
    let res: Simd16<u8> = Simd16<u8>.load(lutBuf, at: 0).tbl(Simd16<u8>.load(idxBuf, at: 0))
    var out = Span<u8>(stack: 16)
    res.store(&out, at: 0)
    (out[0] as u32) | ((out[1] as u32) << 8) | ((out[2] as u32) << 16)
}

@export("C")
pub fun al_ma_simd4_sdot() -> i32 {
    var a = Span<u8>(stack: 16)
    var b = Span<u8>(stack: 16)
    for i in 0..16 {
        a[i] = 0
        b[i] = 0
    }
    a[0] = 0xFE
    a[1] = 0x03
    a[2] = 0xFC
    a[3] = 0x05
    b[0] = 0x0A
    b[1] = 0xEC
    b[2] = 0xE2
    b[3] = 0x28
    let r: Simd4<u32> = Simd4<u32>.zero().sdot(Simd16<u8>.load(a, at: 0), Simd16<u8>.load(b, at: 0))
    r[0] as i32
}

@export("C")
pub fun al_ma_clmul_bitops(a: u64, b: u64) -> u64 {
    let c: u64 = Bits.clmul64(a, b)
    let r: u64 = Bits.rotateLeft64(c, 7)
    r ^ (Bits.popcount64(a ^ b) as u64)
}

@export("C")
pub fun al_ma_sha256_abc() -> u32 {
    var digest = Span<u8>(stack: 32)
    SHA256.hashSimd(b"abc", &digest)
    ((digest[0] as u32) << 24) | ((digest[1] as u32) << 16) | ((digest[2] as u32) << 8) | (digest[3] as u32)
}

@export("C")
pub fun al_ma_sha512_abc() -> u32 {
    var digest = Span<u8>(stack: 64)
    SHA512.hash(b"abc", &digest)
    ((digest[0] as u32) << 24) | ((digest[1] as u32) << 16) | ((digest[2] as u32) << 8) | (digest[3] as u32)
}

@export("C")
pub fun al_ma_chacha20_rfc() -> u32 {
    var key = Span<u8>(stack: 32)
    for i in 0..32 {
        key[i] = i as u8
    }
    var nonce = Span<u8>(stack: 12)
    nonce[3] = 0x09
    nonce[7] = 0x4A
    var block = Span<u8>(stack: 64)
    ChaCha20.blockSimd(key, counter: 1, nonce, &block)
    ((block[0] as u32) << 24) | ((block[1] as u32) << 16) | ((block[2] as u32) << 8) | (block[3] as u32)
}

@export("C")
pub fun al_ma_poly1305_rfc() -> u32 {
    var key = Span<u8>(stack: 32)
    key[0] = 0x85
    key[1] = 0xD6
    key[2] = 0xBE
    key[3] = 0x78
    key[4] = 0x57
    key[5] = 0x55
    key[6] = 0x6D
    key[7] = 0x33
    key[8] = 0x7F
    key[9] = 0x44
    key[10] = 0x52
    key[11] = 0xFE
    key[12] = 0x42
    key[13] = 0xD5
    key[14] = 0x06
    key[15] = 0xA8
    key[16] = 0x01
    key[17] = 0x03
    key[18] = 0x80
    key[19] = 0x8A
    key[20] = 0xFB
    key[21] = 0x0D
    key[22] = 0xB2
    key[23] = 0xFD
    key[24] = 0x4A
    key[25] = 0xBF
    key[26] = 0xF6
    key[27] = 0xAF
    key[28] = 0x41
    key[29] = 0x49
    key[30] = 0xF5
    key[31] = 0x1B
    var tag = Span<u8>(stack: 16)
    Poly1305.mac(key, b"Cryptographic Forum Research Group", &tag)
    ((tag[0] as u32) << 24) | ((tag[1] as u32) << 16) | ((tag[2] as u32) << 8) | (tag[3] as u32)
}

@export("C")
pub fun al_ma_utf8_json() -> u32 {
    let okValid: bool = UTF8.isValid(b"hello al wasm/riscv/x86!")
    var bad = Span<u8>(stack: 4)
    bad[0] = 0xFF
    bad[1] = 0xFE
    let okBad: bool = !UTF8.isValid(bad)
    var pos = Span<u32>(stack: 32)
    let nTok: usize = JSONBitmaskCursor.indexStructurals(b"{\"k\":[1,2,3]}", &pos)
    (okValid && okBad) ? (nTok as u32) : 0
}

@export("C")
pub fun al_ma_select(cond: bool, a: u64, b: u64) -> u64 {
    cond ? a : b
}

@export("C")
pub fun al_ma_run_all() -> i32 {
    if al_ma_arith_span() != 376 { return 1 }
    if al_ma_simd8_f32() != 32 { return 2 }
    if al_ma_simd8_u32() != 2 { return 3 }
    if al_ma_simd16_tbl() != 0x0000_1F13 { return 4 }
    if al_ma_simd4_sdot() != 240 { return 5 }
    if al_ma_clmul_bitops(a: 0x13, b: 0x05) != 0x2F83 { return 6 }
    if al_ma_sha256_abc() != 0xBA78_16BF { return 7 }
    if al_ma_sha512_abc() != 0xDDAF_35A1 { return 8 }
    if al_ma_chacha20_rfc() != 0x10F1_E7E4 { return 9 }
    if al_ma_poly1305_rfc() != 0xA806_1DC1 { return 10 }
    if al_ma_utf8_json() == 0 { return 11 }
    if al_ma_select(cond: true, a: 42, b: 99) != 42 { return 12 }
    if al_ma_select(cond: false, a: 42, b: 99) != 99 { return 13 }
    0
}
EOF

# Minimal C11 driver that calls every exported `al` symbol and prints a deterministic PASS banner.
cat > "$TMP/driver.c" <<'EOF'
#include <stdint.h>
#include <stdio.h>

extern uint32_t al_ma_arith_span(void);
extern int32_t  al_ma_simd8_f32(void);
extern uint32_t al_ma_simd8_u32(void);
extern uint32_t al_ma_simd16_tbl(void);
extern int32_t  al_ma_simd4_sdot(void);
extern uint64_t al_ma_clmul_bitops(uint64_t a, uint64_t b);
extern uint32_t al_ma_sha256_abc(void);
extern uint32_t al_ma_sha512_abc(void);
extern uint32_t al_ma_chacha20_rfc(void);
extern uint32_t al_ma_poly1305_rfc(void);
extern uint32_t al_ma_utf8_json(void);
extern uint64_t al_ma_select(uint8_t cond, uint64_t a, uint64_t b);
extern int32_t  al_ma_run_all(void);

int main(void) {
    int32_t rc = al_ma_run_all();
    if (rc != 0) {
        fprintf(stderr, "al_ma_run_all failed at check %d\n", rc);
        return rc;
    }
    if (al_ma_arith_span() != 376u) return 21;
    if (al_ma_simd8_f32() != 32) return 22;
    if (al_ma_simd8_u32() != 2u) return 23;
    if (al_ma_simd16_tbl() != 0x00001F13u) return 24;
    if (al_ma_simd4_sdot() != 240) return 25;
    if (al_ma_clmul_bitops(0x13ULL, 0x05ULL) != 0x2F83ULL) return 26;
    if (al_ma_sha256_abc() != 0xBA7816BFu) return 27;
    if (al_ma_sha512_abc() != 0xDDAF35A1u) return 28;
    if (al_ma_chacha20_rfc() != 0x10F1E7E4u) return 29;
    if (al_ma_poly1305_rfc() != 0xA8061DC1u) return 30;
    if (al_ma_utf8_json() == 0u) return 31;
    if (al_ma_select(1, 42ULL, 99ULL) != 42ULL) return 32;
    if (al_ma_select(0, 42ULL, 99ULL) != 99ULL) return 33;
    printf("MULTIARCH_EXEC_PASS checks=13/13 sizeof_ptr=%zu\n", sizeof(void *));
    return 0;
}
EOF

# Universal ESM WASM runner that works identically across Node.js, Deno, and Bun!
# Verifies BOTH cross_harness.wasm (13 SIMD/crypto/UTF-8/JSON/bitops checks) AND
# t_simd8_256bit.wasm (256-bit Simd8<f32> AXPY + Simd8<u32> mix over linear memory).
cat > "$TMP/wasm_runner.mjs" <<'MJS'
const argv = typeof Deno !== "undefined" ? Deno.args : process.argv.slice(2);
const harnessWasm = argv[0];
const simd8Wasm = argv[1];

const readWasm = async (p) =>
  typeof Deno !== "undefined"
    ? await Deno.readFile(p)
    : (await import("node:fs")).readFileSync(p);

const rtLabel =
  typeof Deno !== "undefined"
    ? `deno/${Deno.version.deno} (V8 ${Deno.version.v8})`
    : typeof Bun !== "undefined"
      ? `bun/${Bun.version} (JSC)`
      : `node/${process.version} (V8 ${process.versions.v8})`;

const envImports = {
  env: {
    fmaf: (a, b, c) => Math.fround(a * b + c),
    fma: (a, b, c) => a * b + c,
  },
};

// 1. Cross-arch harness (13 exported checks: Span, Simd8, Simd16.tbl, Simd4.sdot, CLMUL, SHA-256, SHA-512, ChaCha20, Poly1305, UTF-8, JSON, select)
const hBytes = await readWasm(harnessWasm);
const { instance: hInst } = await WebAssembly.instantiate(hBytes, envImports);
const e = hInst.exports;
const rc = e.al_ma_run_all();
if (rc !== 0) throw new Error(`al_ma_run_all failed at check ${rc}`);
if ((e.al_ma_arith_span() >>> 0) !== 376) throw new Error("arith_span mismatch");
if (e.al_ma_simd8_f32() !== 32) throw new Error("simd8_f32 mismatch");
if ((e.al_ma_simd8_u32() >>> 0) !== 2) throw new Error("simd8_u32 mismatch");
if ((e.al_ma_simd16_tbl() >>> 0) !== 0x00001f13) throw new Error("simd16_tbl mismatch");
if (e.al_ma_simd4_sdot() !== 240) throw new Error("simd4_sdot mismatch");
if (e.al_ma_clmul_bitops(0x13n, 0x05n) !== 0x2f83n) throw new Error("clmul_bitops mismatch");
if ((e.al_ma_sha256_abc() >>> 0) !== 0xba7816bf) throw new Error("sha256 mismatch");
if ((e.al_ma_sha512_abc() >>> 0) !== 0xddaf35a1) throw new Error("sha512 mismatch");
if ((e.al_ma_chacha20_rfc() >>> 0) !== 0x10f1e7e4) throw new Error("chacha20 mismatch");
if ((e.al_ma_poly1305_rfc() >>> 0) !== 0xa8061dc1) throw new Error("poly1305 mismatch");
if ((e.al_ma_utf8_json() >>> 0) === 0) throw new Error("utf8_json mismatch");
if (e.al_ma_select(1, 42n, 99n) !== 42n) throw new Error("select(true) mismatch");
if (e.al_ma_select(0, 42n, 99n) !== 99n) throw new Error("select(false) mismatch");

// 2. Real compiler/tests/t_simd8_256bit.al exported kernels over WASM linear memory
const sBytes = await readWasm(simd8Wasm);
const { instance: sInst } = await WebAssembly.instantiate(sBytes, envImports);
const se = sInst.exports;
const mem = se.memory;
const base = 1024;
const f32 = new Float32Array(mem.buffer, base, 32);
for (let i = 0; i < 8; i++) {
  f32[i] = i + 1;        // a: 1..8
  f32[8 + i] = 2.0;      // b: 2
  f32[16 + i] = 1.0;     // c: 1 -> fma(a,b,c)=2a+1; (fused+a)*b=(3a+1)*2 = 6a+2
}
const axpySum = se.al_simd8_f32_axpy(base, 8, base + 32, 8, base + 64, 8, base + 96, 8);
// sum_{i=1..8} (6*i + 2) = 6*36 + 16 = 232
if (Math.abs(axpySum - 232.0) > 0.001) {
  throw new Error(`al_simd8_f32_axpy sum=${axpySum}, expected 232`);
}
const u32 = new Uint32Array(mem.buffer, base + 256, 24);
for (let i = 0; i < 8; i++) {
  u32[i] = i + 1;
  u32[8 + i] = 10;
}
const mix = se.al_simd8_u32_mix(base + 256, 8, base + 288, 8, base + 320, 8) >>> 0;
// lane0: (1+10)^(1<<1)=11^2=9; lane7: (8+10)^(8<<1)=18^16=2 -> 9+2=11
if (mix !== 11) {
  throw new Error(`al_simd8_u32_mix=${mix}, expected 11`);
}

console.log(`WASM32_EXEC_PASS runtime=${rtLabel} checks=15/15`);
MJS

run_x86() {
    local obj="$TMP/harness_x86.o"
    local hello_obj="$TMP/hello_x86.o"
    local std_obj="$TMP/std_x86.o"
    "$AL_BIN" build --emit=obj --auto -O2 --target x86 "$TMP/cross_harness.al" -o "$obj" >/dev/null
    "$AL_BIN" build --emit=obj --auto -O2 --target x86 "$ROOT/examples/hello-project/src/lib.al" -o "$hello_obj" >/dev/null
    "$AL_BIN" build --emit=obj --auto -O2 --target x86 "$ROOT/examples/stdlib_parity_demo.al" -o "$std_obj" >/dev/null

    local cc32=()
    local cross_sysroot=""
    if command -v i686-linux-gnu-gcc >/dev/null 2>&1; then
        if i686-linux-gnu-gcc -static -x c - -o "$TMP/probe32" <<<'int main(void){return 0;}' >/dev/null 2>&1; then
            cc32=(i686-linux-gnu-gcc -static)
        elif i686-linux-gnu-gcc -x c - -o "$TMP/probe32" <<<'int main(void){return 0;}' >/dev/null 2>&1; then
            cc32=(i686-linux-gnu-gcc)
            cross_sysroot="/usr/i686-linux-gnu"
        fi
    fi
    if [[ "${#cc32[@]}" -eq 0 ]]; then
        local c
        for c in gcc clang; do
            if command -v "$c" >/dev/null 2>&1 && "$c" -m32 -x c - -o "$TMP/probe32" <<<'int main(void){return 0;}' >/dev/null 2>&1; then
                cc32=("$c" -m32)
                break
            fi
        done
    fi
    if [[ "${#cc32[@]}" -eq 0 ]]; then
        record_skip "x86" "no 32-bit C cross/multilib linker (i686-linux-gnu-gcc / gcc -m32 / clang -m32)"
        return
    fi

    "${cc32[@]}" -O2 "$TMP/driver.c" "$obj" -lm -o "$TMP/harness_x86"
    "${cc32[@]}" -O2 "$hello_obj" -lm -o "$TMP/hello_x86"
    "${cc32[@]}" -O2 "$std_obj" -lm -o "$TMP/std_x86"

    local runner=()
    if ! "$TMP/probe32" >/dev/null 2>&1; then
        if command -v qemu-i386 >/dev/null 2>&1; then
            if [[ -n "$cross_sysroot" && -d "$cross_sysroot" ]]; then
                runner=(qemu-i386 -L "$cross_sysroot")
            else
                runner=(qemu-i386)
            fi
        else
            record_skip "x86" "host cannot execute 32-bit ELF and qemu-i386 not found"
            return
        fi
    fi

    local out1 out2 out3
    out1="$("${runner[@]+"${runner[@]}"}" "$TMP/harness_x86")"
    echo "$out1" | grep -q "MULTIARCH_EXEC_PASS checks=13/13 sizeof_ptr=4"
    out2="$("${runner[@]+"${runner[@]}"}" "$TMP/hello_x86")"
    echo "$out2" | grep -q "midpoint(3_000_000_000, 4_000_000_000)     = 3500000000"
    out3="$("${runner[@]+"${runner[@]}"}" "$TMP/std_x86")"
    echo "$out3" | grep -q "stdlib_parity_demo: ALL PASS"
    printf '  [PASS] %-16s | linked & executed harness + hello-project + stdlib_parity_demo (%s)\n' "x86 (i686)" "$out1"
    PASS=$((PASS + 1))
}

run_riscv() {
    local tgt="$1"
    local opt_flag="$2"
    local q_cpu="$3"
    local obj="$TMP/harness_${tgt}.o"
    local hello_obj="$TMP/hello_${tgt}.o"
    local std_obj="$TMP/std_${tgt}.o"
    "$AL_BIN" build --emit=obj --auto "$opt_flag" --target "$tgt" "$TMP/cross_harness.al" -o "$obj" >/dev/null
    "$AL_BIN" build --emit=obj --auto "$opt_flag" --target "$tgt" "$ROOT/examples/hello-project/src/lib.al" -o "$hello_obj" >/dev/null
    "$AL_BIN" build --emit=obj --auto "$opt_flag" --target "$tgt" "$ROOT/examples/stdlib_parity_demo.al" -o "$std_obj" >/dev/null

    if ! command -v riscv64-linux-gnu-gcc >/dev/null 2>&1; then
        record_skip "$tgt" "riscv64-linux-gnu-gcc not found"
        return
    fi
    if ! command -v qemu-riscv64 >/dev/null 2>&1; then
        record_skip "$tgt" "qemu-riscv64 not found"
        return
    fi

    riscv64-linux-gnu-gcc -static -O2 "$TMP/driver.c" "$obj" -lm -o "$TMP/harness_${tgt}"
    riscv64-linux-gnu-gcc -static -O2 "$hello_obj" -lm -o "$TMP/hello_${tgt}"
    riscv64-linux-gnu-gcc -static -O2 "$std_obj" -lm -o "$TMP/std_${tgt}"

    local out1 out2 out3
    out1="$(qemu-riscv64 -cpu "$q_cpu" "$TMP/harness_${tgt}")"
    echo "$out1" | grep -q "MULTIARCH_EXEC_PASS checks=13/13 sizeof_ptr=8"
    out2="$(qemu-riscv64 -cpu "$q_cpu" "$TMP/hello_${tgt}")"
    echo "$out2" | grep -q "midpoint(3_000_000_000, 4_000_000_000)     = 3500000000"
    out3="$(qemu-riscv64 -cpu "$q_cpu" "$TMP/std_${tgt}")"
    echo "$out3" | grep -q "stdlib_parity_demo: ALL PASS"
    printf '  [PASS] %-16s | linked & executed under qemu-riscv64 (%s) (%s)\n' "$tgt" "$q_cpu" "$out1"
    PASS=$((PASS + 1))
}

run_one_wasm_runtime() {
    local rt="$1"
    local h_wasm="$2"
    local s_wasm="$3"
    if ! command -v "$rt" >/dev/null 2>&1; then
        record_skip "wasm32:$rt" "$rt not found on PATH"
        return
    fi
    local out=""
    case "$rt" in
        node) out="$(node "$TMP/wasm_runner.mjs" "$h_wasm" "$s_wasm")" ;;
        deno) out="$(deno run --quiet --allow-read="$TMP" "$TMP/wasm_runner.mjs" "$h_wasm" "$s_wasm")" ;;
        bun)  out="$(bun run "$TMP/wasm_runner.mjs" "$h_wasm" "$s_wasm")" ;;
        *)
            echo "FAIL: unknown wasm runtime '$rt'" >&2
            FAIL=$((FAIL + 1))
            return
            ;;
    esac
    echo "$out" | grep -q "WASM32_EXEC_PASS .* checks=15/15"
    printf '  [PASS] %-16s | %s\n' "wasm32:$rt" "$out"
    PASS=$((PASS + 1))
}

run_wasm32() {
    local h_obj="$TMP/harness_wasm32.o"
    local s_obj="$TMP/simd8_wasm32.o"
    "$AL_BIN" build --emit=obj --auto -O3 --target wasm32 "$TMP/cross_harness.al" -o "$h_obj" >/dev/null
    "$AL_BIN" build --emit=obj --auto -O3 --target wasm32 "$ROOT/compiler/tests/t_simd8_256bit.al" -o "$s_obj" >/dev/null

    local wasm_ld=""
    for cand in /opt/homebrew/opt/llvm/bin/wasm-ld /opt/homebrew/opt/llvm@23/bin/wasm-ld /usr/bin/wasm-ld-18 "$(command -v wasm-ld || true)"; do
        if [[ -n "$cand" && -x "$cand" ]]; then
            wasm_ld="$cand"
            break
        fi
    done
    if [[ -z "$wasm_ld" ]]; then
        record_skip "wasm32" "wasm-ld not found"
        return
    fi

    "$wasm_ld" --no-entry --export-all --allow-undefined "$h_obj" -o "$TMP/harness_wasm32.wasm"
    "$wasm_ld" --no-entry --export-all --allow-undefined "$s_obj" -o "$TMP/simd8_wasm32.wasm"

    local runtimes=()
    case "$WASM_RUNTIME" in
        node|deno|bun) runtimes=("$WASM_RUNTIME") ;;
        all)           runtimes=(node deno bun) ;;
        *)
            echo "FAIL: unknown --wasm-runtime '$WASM_RUNTIME' (expected node, deno, bun, all)" >&2
            exit 2
            ;;
    esac

    local rt
    for rt in "${runtimes[@]}"; do
        run_one_wasm_runtime "$rt" "$TMP/harness_wasm32.wasm" "$TMP/simd8_wasm32.wasm"
    done
}

echo "=== al Multi-Arch Live Execution Gate (t739, arch=$ARCH, wasm=$WASM_RUNTIME, strict=$STRICT) ==="
echo "Binary : $AL_BIN"

case "$ARCH" in
    x86)         run_x86 ;;
    riscv64)     run_riscv "riscv64"     "-O2" "rv64,zbb=true,zbc=true,zicond=true" ;;
    riscv64-rvv) run_riscv "riscv64-rvv" "-O3" "rv64,v=true,zbb=true,zbc=true,zicond=true" ;;
    wasm32)      run_wasm32 ;;
    all)
        run_x86
        run_riscv "riscv64"     "-O2" "rv64,zbb=true,zbc=true,zicond=true"
        run_riscv "riscv64-rvv" "-O3" "rv64,v=true,zbb=true,zbc=true,zicond=true"
        run_wasm32
        ;;
    *)
        echo "FAIL: unknown --arch '$ARCH' (expected x86, riscv64, riscv64-rvv, wasm32, all)" >&2
        exit 2
        ;;
esac

echo "=== Multi-Arch Execution Summary: $PASS passed, $SKIP skipped, $FAIL failed ==="
[[ "$FAIL" -eq 0 ]]
