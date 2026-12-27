/// Zero-OS, zero-allocation virtual stdlib source table for the browser WASM playground (`al_vfs`, `BSOTA-46 W61-3`).
///
/// Maps canonical `al.std.*` (and short `std.*`) module paths to pure-`al`, zero-OS browser-safe
/// module source slices so `use al.std.*` imports in browser programs resolve identically to CLI `al`
/// with zero POSIX filesystem dependencies.
proven mod al_vfs

/// Read-only virtual filesystem lookup for browser-safe `al.std.*` stdlib modules (`no_alloc`, `wasm32`-clean).
pub struct AlVfs: Sendable {
    private static fun eqBytes(_ a: Span<u8>, _ b: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if a.count != b.count { return false }
        for i in 0..a.count { if a[i] != b[i] { return false } }
        true
    }

    private static fun stripAlPrefix(_ modPath: Span<u8>) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        if modPath.count > 3 && modPath[0] == 'a' && modPath[1] == 'l' && modPath[2] == '.' {
            return modPath[3..modPath.count]
        }
        modPath
    }

    private static fun srcStdio() -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        b"proven mod al.std.io.stdio\npub struct IO {\n    pub static fun println(_ s: Str) {}\n    pub static fun print(_ s: Str) {}\n}\n"
    }

    private static fun srcResult() -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        b"proven mod al.std.core.result\npub enum ResultTag: u8 {\n    case ok = 0\n    case err = 1\n}\npub struct OutcomeI64 {\n    pub let tag: u8\n    pub let value: i64\n    pub let errorCode: i32\n    pub static fun ok(_ v: i64) -> OutcomeI64 { OutcomeI64(tag: 0, value: v, errorCode: 0) }\n    pub static fun err(_ code: i32) -> OutcomeI64 { OutcomeI64(tag: 1, value: 0, errorCode: code) }\n    pub fun isOk() -> bool { self.tag == 0 }\n    pub fun unwrapOr(_ fallback: i64) -> i64 { self.tag == 0 ? self.value : fallback }\n}\n"
    }

    private static fun srcError() -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        b"proven mod al.std.core.error\npub enum MathError: u32 {\n    case divisionByZero = 1\n    case domainError = 2\n    case shapeMismatch = 3\n    case dimensionOverflow = 4\n    case nonFiniteValue = 5\n}\npub enum ParseError: u32 {\n    case empty = 1\n    case invalidSyntax = 2\n    case overflow = 3\n}\n"
    }

    private static fun srcOps() -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        b"proven mod al.std.core.ops\npub enum Ordering: i8 {\n    case less = -1\n    case equal = 0\n    case greater = 1\n}\npub struct Ops {\n    pub static fun minI64(_ a: i64, _ b: i64) -> i64 { a < b ? a : b }\n    pub static fun maxI64(_ a: i64, _ b: i64) -> i64 { a > b ? a : b }\n    pub static fun clampI64(_ x: i64, lo: i64, hi: i64) -> i64 { x < lo ? lo : (x > hi ? hi : x) }\n}\n"
    }

    private static fun srcIter() -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        b"proven mod al.std.collections.iter\npub struct SpanIter {\n    pub static fun sumI64(_ xs: Span<i64>) -> i64 {\n        var acc: i64 = 0\n        for i in 0..xs.count { acc +%= xs[i] }\n        acc\n    }\n    pub static fun mapSumI64(_ xs: Span<i64>, fn: (i64) -> i64) -> i64 {\n        var acc: i64 = 0\n        for i in 0..xs.count { acc +%= fn(xs[i]) }\n        acc\n    }\n    pub static fun countPositive(_ xs: Span<i64>) -> i64 {\n        var n: i64 = 0\n        for i in 0..xs.count { if xs[i] > 0 { n +%= 1 } }\n        n\n    }\n}\n"
    }

    private static fun srcRandom() -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        b"proven mod al.std.math.random\npub struct SplitMix64 {\n    pub var state: u64\n    pub init(seed: u64) { SplitMix64(state: seed == 0 ? 0x9E3779B97F4A7C15 : seed) }\n    pub mutating fun nextU64() -> u64 {\n        self.state +%= 0x9E3779B97F4A7C15\n        let z1: u64 = (self.state ^ (self.state >> 30)) *% 0xBF58476D1CE4E5B9\n        let z2: u64 = (z1 ^ (z1 >> 27)) *% 0x94D049BB133111EB\n        z2 ^ (z2 >> 31)\n    }\n}\n"
    }

    private static fun srcStats() -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        b"proven mod al.std.math.stats\npub struct WelfordState {\n    pub let count: i64\n    pub let mean: f64\n    pub let m2: f64\n    pub fun variance() -> f64 { self.count > 1 ? (self.m2 / ((self.count -% 1) as f64)) : 0.0 }\n    pub fun stddev() -> f64 { self.count > 1 && self.m2 > 0.0 ? Math.sqrt64(self.variance()) : 0.0 }\n    pub fun updated(_ x: f64) -> WelfordState {\n        let n: i64 = self.count +% 1\n        let d1: f64 = x - self.mean\n        let nm: f64 = self.mean + d1 / (n as f64)\n        WelfordState(count: n, mean: nm, m2: self.m2 + d1 * (x - nm))\n    }\n}\npub struct Stats {\n    pub static fun isFinite(_ x: f64) -> bool { (x - x) == 0.0 }\n    pub static fun mean(_ xs: Span<f64>) -> f64 {\n        var w = WelfordState(count: 0, mean: 0.0, m2: 0.0)\n        for i in 0..xs.count { if Stats.isFinite(xs[i]) { w = w.updated(xs[i]) } }\n        w.mean\n    }\n}\n"
    }

    /// Number of embedded virtual stdlib modules.
    pub static fun moduleCount() -> usize
    spec { effects no_alloc, no_recursion; ensures result == 7 } { 7 }

    /// Returns the canonical `al.std.*` module path at `index` (empty span if out of range).
    pub static fun modulePath(at index: usize) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch index {
            case 0 { b"al.std.io.stdio" }
            case 1 { b"al.std.core.result" }
            case 2 { b"al.std.core.error" }
            case 3 { b"al.std.core.ops" }
            case 4 { b"al.std.collections.iter" }
            case 5 { b"al.std.math.random" }
            case 6 { b"al.std.math.stats" }
            default { b"" }
        }
    }

    /// Looks up embedded pure-`al` source for `modPath` (accepts both `al.std.*` and `std.*`).
    /// Returns an empty `Span<u8>` when `modPath` is not in the browser VFS.
    pub static fun lookup(_ modPath: Span<u8>) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        let key: Span<u8> = AlVfs.stripAlPrefix(modPath)
        if AlVfs.eqBytes(key, b"std.io.stdio") { return AlVfs.srcStdio() }
        if AlVfs.eqBytes(key, b"std.core.result") { return AlVfs.srcResult() }
        if AlVfs.eqBytes(key, b"std.core.error") { return AlVfs.srcError() }
        if AlVfs.eqBytes(key, b"std.core.ops") { return AlVfs.srcOps() }
        if AlVfs.eqBytes(key, b"std.collections.iter") { return AlVfs.srcIter() }
        if AlVfs.eqBytes(key, b"std.math.random") { return AlVfs.srcRandom() }
        if AlVfs.eqBytes(key, b"std.math.stats") { return AlVfs.srcStats() }
        b""
    }

    /// Returns `true` iff `modPath` is present in the embedded browser virtual filesystem.
    pub static fun contains(_ modPath: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        AlVfs.lookup(modPath).count > 0
    }
}

suite "al_vfs — Zero-OS Browser Playground Virtual Stdlib FS" {
    test "resolves all 7 canonical al.std.* and short std.* modules and rejects unknown paths" {
        expect(AlVfs.moduleCount() == 7)
        for i in 0..AlVfs.moduleCount() {
            let p: Span<u8> = AlVfs.modulePath(at: i)
            let s: Span<u8> = AlVfs.lookup(p)
            expect(p.count > 6 && s.count > 40 && s[0] == 'p' && s[1] == 'r' && s[2] == 'o')
            expect(AlVfs.contains(p))
        }
        expect(AlVfs.contains(b"std.io.stdio") && AlVfs.contains(b"std.math.stats") && AlVfs.contains(b"std.collections.iter"))
        expect(AlVfs.lookup(b"al.std.io.stdio").count == AlVfs.lookup(b"std.io.stdio").count)
        expect(!AlVfs.contains(b"al.std.io.file") && AlVfs.lookup(b"al.std.nonexistent").count == 0)
    }
}
