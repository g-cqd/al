/// Pure `al.toml` Capability & FFI Manifest Sandboxing Verifier (`proven mod`).
///
/// Mirrors Blood's default-deny capability model (`package.blood` `caps` + `ffi.symbols`):
/// parses optional `[capabilities]` sections in `al.toml`:
/// ```toml
/// [capabilities]
/// allow = ["io", "mmap", "gpu", "dl", "unsafe"]
/// ffi_symbols = ["al_dot_f32", "al_add"]
/// ```
/// and validates any `.al` module's trust-boundary crossing counters (`BoundaryAudit`) plus
/// `@export("...")` declarations against the manifest policy with zero allocations.
proven mod compiler.verify.manifest_caps

use compiler.verify.boundary_audit

/// Stateless `al.toml` capability & FFI-symbol policy parser and fail-closed checker.
pub struct ManifestCaps {
    private static fun matchAt(_ s: Span<u8>, at idx: usize, hi: usize, _ pat: Span<u8>) -> bool {
        if idx +% pat.count > hi || idx +% pat.count > s.count {
            return false
        }
        for j in 0..pat.count {
            if s[idx +% j] != pat[j] {
                return false
            }
        }
        true
    }

    private static fun eqSlice(_ a: Span<u8>, aLo: usize, aHi: usize, _ b: Span<u8>, bLo: usize, bHi: usize) -> bool {
        if aHi -% aLo != bHi -% bLo {
            return false
        }
        for i in 0..(aHi -% aLo) {
            if a[aLo +% i] != b[bLo +% i] {
                return false
            }
        }
        true
    }

    private static fun skipHorizWs(_ s: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = pos0
        while i < hi && (s[i] == ' ' || s[i] == '\t') limit 256 {
            i +%= 1
        }
        i
    }

    private static fun findLineEnd(_ s: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = pos0
        while i < hi && s[i] != '\n' limit 4096 {
            i +%= 1
        }
        i
    }

    private static fun isIoSubName3(_ s: Span<u8>, lo: usize, hi: usize) -> bool {
        ManifestCaps.matchAt(s, at: lo, hi: hi, b"net")
            || ManifestCaps.matchAt(s, at: lo, hi: hi, b"env")
            || ManifestCaps.matchAt(s, at: lo, hi: hi, b"rng")
    }

    private static fun isLongIoSub(_ s: Span<u8>, lo: usize, hi: usize, n: usize) -> bool {
        if n == 5 {
            return ManifestCaps.matchAt(s, at: lo, hi: hi, b"stdio") || ManifestCaps.matchAt(s, at: lo, hi: hi, b"clock")
        }
        (n == 6 && ManifestCaps.matchAt(s, at: lo, hi: hi, b"window"))
            || (n == 7 && ManifestCaps.matchAt(s, at: lo, hi: hi, b"process"))
    }

    private static fun ioCapBitForSub(_ s: Span<u8>, lo: usize, hi: usize) -> u32 {
        let n: usize = hi -% lo
        if n == 4 && ManifestCaps.matchAt(s, at: lo, hi: hi, b"mmap") {
            return 2
        }
        if n == 3 && ManifestCaps.matchAt(s, at: lo, hi: hi, b"gpu") {
            return 4
        }
        if (n == 2 && ManifestCaps.matchAt(s, at: lo, hi: hi, b"fs"))
            || (n == 3 && ManifestCaps.isIoSubName3(s, lo: lo, hi: hi))
            || ManifestCaps.isLongIoSub(s, lo: lo, hi: hi, n: n) {
            return 16
        }
        0
    }

    private static fun capBitForWord(_ s: Span<u8>, lo: usize, hi: usize) -> u32 {
        let len: usize = hi -% lo
        if len > 3 && ManifestCaps.matchAt(s, at: lo, hi: hi, b"io.") {
            return ManifestCaps.ioCapBitForSub(s, lo: lo +% 3, hi: hi)
        }
        switch len {
            case 2 { return ManifestCaps.matchAt(s, at: lo, hi: hi, b"dl") ? 8 : (ManifestCaps.matchAt(s, at: lo, hi: hi, b"io") ? 16 : 0) }
            case 3 { return ManifestCaps.matchAt(s, at: lo, hi: hi, b"gpu") ? 4 : (ManifestCaps.matchAt(s, at: lo, hi: hi, b"ffi") ? 8 : (ManifestCaps.matchAt(s, at: lo, hi: hi, b"all") ? 63 : 0)) }
            case 4 { return ManifestCaps.matchAt(s, at: lo, hi: hi, b"mmap") ? 2 : 0 }
            case 5 { return ManifestCaps.matchAt(s, at: lo, hi: hi, b"other") ? 32 : 0 }
            case 6 { return ManifestCaps.matchAt(s, at: lo, hi: hi, b"unsafe") ? 1 : 0 }
            default { return 0 }
        }
    }

    private static fun parseQuotedCapMask(_ s: Span<u8>, lo: usize, hi: usize) -> u32 {
        var mask: u32 = 0
        var i: usize = lo
        while i < hi limit 1024 {
            if s[i] == '"' {
                let s0: usize = i +% 1
                var s1: usize = s0
                while s1 < hi && s[s1] != '"' limit 64 {
                    s1 +%= 1
                }
                mask |= ManifestCaps.capBitForWord(s, lo: s0, hi: s1)
                i = s1 < hi ? (s1 +% 1) : hi
            } else {
                i +%= 1
            }
        }
        mask
    }

    private static fun collectQuotedFfiSyms(
        _ s: Span<u8>, lo: usize, hi: usize, symOffs: inout Span<u32>, symLens: inout Span<u32>, cnt: inout Span<u32>
    ) {
        var i: usize = lo
        while i < hi && (cnt[0] as usize) < symOffs.count limit 1024 {
            if s[i] == '"' {
                let s0: usize = i +% 1
                var s1: usize = s0
                while s1 < hi && s[s1] != '"' limit 128 {
                    s1 +%= 1
                }
                if s1 > s0 {
                    let k = cnt[0] as usize
                    symOffs[k] = s0 as u32
                    symLens[k] = (s1 -% s0) as u32
                    cnt[0] = (k +% 1) as u32
                }
                i = s1 < hi ? (s1 +% 1) : hi
            } else {
                i +%= 1
            }
        }
    }

    private static fun parseTomlLine(
        _ tomlSrc: Span<u8>, p: usize, le: usize, inCaps: inout bool,
        policy: inout Span<u32>, symOffs: inout Span<u32>, symLens: inout Span<u32>, sCnt: inout Span<u32>
    ) {
        if p < le && tomlSrc[p] == '[' {
            inCaps = ManifestCaps.matchAt(tomlSrc, at: p, hi: le, b"[capabilities]")
            if inCaps {
                policy[0] = 1
            }
            return
        }
        if !inCaps {
            return
        }
        if ManifestCaps.matchAt(tomlSrc, at: p, hi: le, b"allow") {
            policy[1] |= ManifestCaps.parseQuotedCapMask(tomlSrc, lo: p +% 5, hi: le)
        } else if ManifestCaps.matchAt(tomlSrc, at: p, hi: le, b"caps") {
            policy[1] |= ManifestCaps.parseQuotedCapMask(tomlSrc, lo: p +% 4, hi: le)
        } else if ManifestCaps.matchAt(tomlSrc, at: p, hi: le, b"ffi_symbols") {
            policy[2] = 1
            ManifestCaps.collectQuotedFfiSyms(tomlSrc, lo: p +% 11, hi: le, &symOffs, &symLens, &sCnt)
        }
    }

    /// Parses `[capabilities]` from `al.toml` bytes `tomlSrc`:
    /// - `policy[0]`: `1` if `[capabilities]` section is present, else `0` (unrestricted legacy mode)
    /// - `policy[1]`: bitmask of allowed capabilities (`1=unsafe, 2=mmap, 4=gpu, 8=dl, 16=io, 32=other`)
    /// - `policy[2]`: `1` if `ffi_symbols = [...]` was declared
    /// - `policy[3]`: count of declared FFI symbols stored in `symOffs[0..n]` / `symLens[0..n]`.
    pub static fun parseToml(
        _ tomlSrc: Span<u8>, policy: inout Span<u32>, symOffs: inout Span<u32>, symLens: inout Span<u32>
    )
    spec { effects no_alloc, no_recursion } {
        if policy.count < 4 {
            return
        }
        policy[0] = 0
        policy[1] = 0
        policy[2] = 0
        policy[3] = 0
        var inCaps = false
        var pos: usize = 0
        var sCnt = Span<u32>(stack: 1)
        while pos < tomlSrc.count limit 16_384 {
            let le: usize = ManifestCaps.findLineEnd(tomlSrc, pos0: pos, hi: tomlSrc.count)
            let p: usize = ManifestCaps.skipHorizWs(tomlSrc, pos0: pos, hi: le)
            ManifestCaps.parseTomlLine(tomlSrc, p: p, le: le, &inCaps, &policy, &symOffs, &symLens, &sCnt)
            pos = le < tomlSrc.count ? (le +% 1) : tomlSrc.count
        }
        policy[3] = sCnt[0]
    }

    private static fun hasDeclaredFfiSym(
        _ tomlSrc: Span<u8>, _ symOffs: Span<u32>, _ symLens: Span<u32>, symCnt: usize,
        _ alSrc: Span<u8>, lo: usize, hi: usize
    ) -> bool {
        for i in 0..symCnt {
            let o = symOffs[i] as usize
            let l = symLens[i] as usize
            if ManifestCaps.eqSlice(tomlSrc, aLo: o, aHi: o +% l, alSrc, bLo: lo, bHi: hi) {
                return true
            }
        }
        false
    }

    private static fun countUndeclaredExports(
        _ alSrc: Span<u8>, _ tomlSrc: Span<u8>, _ symOffs: Span<u32>, _ symLens: Span<u32>, symCnt: usize
    ) -> u32 {
        var missing: u32 = 0
        var pos: usize = 0
        while pos < alSrc.count limit 65_536 {
            let le: usize = ManifestCaps.findLineEnd(alSrc, pos0: pos, hi: alSrc.count)
            let p: usize = ManifestCaps.skipHorizWs(alSrc, pos0: pos, hi: le)
            if ManifestCaps.matchAt(alSrc, at: p, hi: le, b"@export(\"") {
                let s0: usize = p +% 9
                var s1: usize = s0
                while s1 < le && alSrc[s1] != '"' limit 128 {
                    s1 +%= 1
                }
                let isGenericC: bool = s1 -% s0 == 1 && alSrc[s0] == 'C'
                if !isGenericC && s1 > s0 && !ManifestCaps.hasDeclaredFfiSym(tomlSrc, symOffs, symLens, symCnt: symCnt, alSrc, lo: s0, hi: s1) {
                    missing +%= 1
                }
            }
            pos = le < alSrc.count ? (le +% 1) : alSrc.count
        }
        missing
    }

    private static fun scanDeclaredIoMask(_ alSrc: Span<u8>) -> u32 {
        var mask: u32 = 0
        var i: usize = 0
        while i +% 4 < alSrc.count limit 65_536 {
            if alSrc[i] == 'i' && alSrc[i +% 1] == 'o' && alSrc[i +% 2] == '.' {
                let s0: usize = i +% 3
                var s1: usize = s0
                while s1 < alSrc.count && ((alSrc[s1] >= 'a' && alSrc[s1] <= 'z') || alSrc[s1] == '_') limit 16 {
                    s1 +%= 1
                }
                mask |= ManifestCaps.ioCapBitForSub(alSrc, lo: s0, hi: s1)
                i = s1
            } else {
                i +%= 1
            }
        }
        mask
    }

    private static fun checkCapMask(_ stats: Span<u32>, allow: u32) -> u32 {
        var viol: u32 = 0
        for idx in 0..6 {
            let bit: u32 = 1 << (idx as u32)
            if stats[5 +% idx] > 0 && (allow & bit) == 0 {
                viol |= bit
            }
        }
        viol
    }

    /// Validates `BoundaryAudit` counters `stats[0..13]`, `effects io.*` declarations, and `alSrc` exports against `policy`.
    /// Returns bitmask of violations (`0` = PASS):
    /// `1=unsafe`, `2=mmap`, `4=gpu`, `8=dl`, `16=io`, `32=other_native`, `64=undeclared_ffi_export`.
    pub static fun checkCompliance(
        _ alSrc: Span<u8>, _ stats: Span<u32>, _ tomlSrc: Span<u8>,
        _ policy: Span<u32>, _ symOffs: Span<u32>, _ symLens: Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion } {
        if policy.count < 4 || policy[0] == 0 || stats.count < 13 {
            return 0
        }
        var viol: u32 = ManifestCaps.checkCapMask(stats, allow: policy[1])
        let declIo: u32 = ManifestCaps.scanDeclaredIoMask(alSrc)
        viol |= declIo & (policy[1] ^ 0xFFFF_FFFF)
        if stats[11] > 0 {
            if policy[2] == 0 || ManifestCaps.countUndeclaredExports(alSrc, tomlSrc, symOffs, symLens, symCnt: policy[3] as usize) > 0 {
                viol |= 64
            }
        }
        viol
    }
}

test "ManifestCaps enforces default-deny capabilities and explicit ffi_symbols" {
    let denyToml: Span<u8> = b"[package]\nname = \"demo\"\n[capabilities]\nallow = []\n"
    let grantToml: Span<u8> = b"[capabilities]\nallow = [\"io\", \"mmap\", \"unsafe\"]\nffi_symbols = [\"al_kernel\"]\n"
    let badAl: Span<u8> = b"mod m\nnative fun mmap(_ a: u64) -> u64\n@export(\"al_kernel\")\npub fun k() -> u64 { unsafe { mmap(0) } }\n"
    let pureAl: Span<u8> = b"proven mod p\npub fun add(_ a: i32, _ b: i32) -> i32 { a +% b }\n"

    var pol = Span<u32>(stack: 4)
    var sOff = Span<u32>(stack: 32)
    var sLen = Span<u32>(stack: 32)
    var stBad = Span<u32>(stack: 16)
    var stPure = Span<u32>(stack: 16)
    let _b: bool = BoundaryAudit.scanModule(badAl, &stBad)
    let _p: bool = BoundaryAudit.scanModule(pureAl, &stPure)

    ManifestCaps.parseToml(denyToml, &pol, &sOff, &sLen)
    expect(pol[0] == 1 && pol[1] == 0)
    expect(ManifestCaps.checkCompliance(pureAl, stPure, denyToml, pol, sOff, sLen) == 0)
    // badAl violates unsafe(1), mmap(2), and undeclared_ffi_export(64)
    expect(ManifestCaps.checkCompliance(badAl, stBad, denyToml, pol, sOff, sLen) == 67)

    ManifestCaps.parseToml(grantToml, &pol, &sOff, &sLen)
    expect(pol[0] == 1 && pol[2] == 1 && pol[3] == 1)
    expect(ManifestCaps.checkCompliance(badAl, stBad, grantToml, pol, sOff, sLen) == 0)
}
