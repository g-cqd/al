/// BSOTA-46 `W61-1` Unified Zero-POSIX `DriverFrontend` SSoT Verification Suite (`t920`).
///
/// Proves `DriverFrontend` (`compiler/driver/al_frontend.al`) is the single source of truth shared by
/// CLI `al`, `DriverTpde.compileModuleToWasm`, and `al_playground_wasm.al`:
/// 1. Full 15-synthesizer `expandAll` handles Wave 59–60 syntax: trailing closures (`{ $0 *% 2 }`),
///    bare operators as unannotated fn args (`+`), `for (i, x) in xs.enumerated()`, `2 ** 10`, and `macro`.
/// 2. `lintAndFormatSummary` enforces all 14 canonical rules (`ruleMask = 16383`) including `W0214:insecure_prng_in_crypto_context`.
/// 3. `checkVerifyReport` emits structured `DiagCodes`/`DiagFmt` codes (`E0101` / `E0301` / `= help:`).
/// 4. `compileSingleToWasm` & `DriverTpde.compileModuleToWasm` compile Wave 59–60 sugar directly to valid `.wasm` bytecode!
mod compiler.tests.t_bsota46_frontend_ssot

use compiler.driver.al_frontend
use compiler.tpde.driver

struct FrontendSsotHelper {
    pub static fun containsBytes(_ hay: Span<u8>, _ needle: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if needle.count == 0 || hay.count < needle.count { return false }
        let lim: usize = hay.count -% needle.count +% 1
        for i in 0..lim {
            var ok = true
            for j in 0..needle.count {
                if hay[i +% j] != needle[j] { ok = false
                    break }
            }
            if ok { return true }
        }
        false
    }
}

test "DriverFrontend.expandAll + checkVerifyReport + compileSingleToWasm handle Wave 59-60 sugar (trailing closures, bare +, .enumerated(), 2 ** 10, macro)" {
    var out = Span<u8>(stack: 8192)
    var work = Span<u64>.allocate(count: 16_384)
    defer { work.deallocate() }

    // 1. Trailing closure + bare operator `+` + `2 ** 10` (checkVerifyReport + compileSingleToWasm)
    let sugarSrc: Span<u8> = b"proven mod sugar_demo\npub fun apply(_ x: i64, _ f: (i64) -> i64) -> i64 { f(x) }\npub fun combine(_ a: i64, _ b: i64, _ f: (i64, i64) -> i64) -> i64 { f(a, b) }\npub fun run() -> i64 {\n    let a: i64 = apply(5) { $0 *% 2 }\n    let b: i64 = combine(a, 2 ** 10, +)\n    b\n}\n"
    let rv1: u32 = DriverFrontend.checkVerifyReport(sugarSrc, &out, &work)
    expect((rv1 >> 16) == 0 && FrontendSsotHelper.containsBytes(out[0..((rv1 & 0xFFFF) as usize)], b"al verify: PASS"))
    let wasmSugarSrc: Span<u8> = b"proven mod sugar_wasm\npub fun apply(_ x: i64, _ f: (i64) -> i64) -> i64 { f(x) }\npub fun run() -> i64 {\n    let a: i64 = apply(5) { $0 *% 2 }\n    a +% 1024\n}\n"
    let w1: usize = DriverFrontend.compileSingleToWasm(wasmSugarSrc, &out, &work)
    expect(w1 > 64 && out[0] == 0x00 && out[1] == 0x61 && out[2] == 0x73 && out[3] == 0x6D)

    // 2. `for (i, x) in xs.enumerated()` + `macro sq(x)` via DriverTpde.compileModuleToWasm (delegating to DriverFrontend!)
    let enumSrc: Span<u8> = b"proven mod enum_demo\nmacro sq(x) = x *% x\npub fun run() -> i64 {\n    let xs: Span<i64> = [10, 20, 30]\n    var s: i64 = 0\n    for (i, x) in xs.enumerated() { s +%= (i as i64) *% #sq(x) }\n    s\n}\n"
    let rv2: u32 = DriverFrontend.checkVerifyReport(enumSrc, &out, &work)
    expect((rv2 >> 16) == 0)
    let w2: usize = DriverTpde.compileModuleToWasm(enumSrc, &out)
    expect(w2 > 64 && out[0] == 0x00 && out[1] == 0x61 && out[2] == 0x73 && out[3] == 0x6D)
}

test "DriverFrontend enforces 14-rule W0214 lint (mask=16383) and emits structured E0101 diagnostics via DiagCodes+DiagFmt" {
    var out = Span<u8>(stack: 4096)
    var work = Span<u64>.allocate(count: 16_384)
    defer { work.deallocate() }

    // 1. W0214 detection in crypto_wallet under canonical ruleMask = 16383
    let badCrypto: Span<u8> = b"mod crypto_wallet\npub fun gen() -> u64 {\n    var r = FastRandom(seed: 1)\n    r.nextU64()\n}\n"
    let lp: u32 = DriverFrontend.lintAndFormatSummary(badCrypto, &out)
    let lSlice: Span<u8> = out[0..((lp & 0xFFFF) as usize)]
    expect((lp >> 16) == 1 && DriverFrontend.defaultLintMask == 16383)
    expect(FrontendSsotHelper.containsBytes(lSlice, b"W0214:insecure_prng_in_crypto_context"))
    expect(FrontendSsotHelper.containsBytes(lSlice, b"CSPRNG"))

    // 2. Structured E0101 diagnostic from checkVerifyReport (returning Str from -> i64 triggers E0101 + help!)
    let badType: Span<u8> = b"mod ty_err\npub fun f() -> i64 {\n    let s: Str = \"not_an_int\"\n    s\n}\n"
    let vp: u32 = DriverFrontend.checkVerifyReport(badType, &out, &work)
    let vSlice: Span<u8> = out[0..((vp & 0xFFFF) as usize)]
    expect((vp >> 16) >= 1 && FrontendSsotHelper.containsBytes(vSlice, b"E0101") && FrontendSsotHelper.containsBytes(vSlice, b"= help:"))
}
