/// Pure Open-World Trust Boundary Ledger Analyzer (`proven mod`).
///
/// Classifies every module in a compilation graph into `proven mod` (0 `unsafe`) vs. boundary `mod`
/// shells, counts proven functions, `spec` contracts, `unsafe` blocks, `@export` FFI entry points,
/// `linear` resource handles, and categorizes `native fun` crossings (`os_mmap`, `gpu_objc`,
/// `ffi_dl`, `posix_io`, `other_native`) for `al audit --boundaries [--json]`.
proven mod compiler.verify.boundary_audit

/// Stateless open-world trust boundary ledger scanner.
pub struct BoundaryAudit {
    private static fun isIdentByte(_ b: u8) -> bool {
        (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '_'
    }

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

    private static fun isWordAt(_ s: Span<u8>, at idx: usize, hi: usize, _ pat: Span<u8>) -> bool {
        if !BoundaryAudit.matchAt(s, at: idx, hi: hi, pat) {
            return false
        }
        let beforeOk: bool = idx == 0 || !BoundaryAudit.isIdentByte(s[idx -% 1])
        let afterIdx: usize = idx +% pat.count
        let afterOk: bool = afterIdx >= hi || !BoundaryAudit.isIdentByte(s[afterIdx])
        beforeOk && afterOk
    }

    private static fun skipHorizWs(_ s: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = pos0
        for i < hi && (s[i] == ' ' || s[i] == '\t') limit 256 {
            i +%= 1
        }
        i
    }

    private static fun findLineEnd(_ s: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = pos0
        for i < hi && s[i] != '\n' limit 8192 {
            i +%= 1
        }
        i
    }

    private static fun isMmapNative(_ s: Span<u8>, lo: usize, hi: usize) -> bool {
        BoundaryAudit.matchAt(s, at: lo, hi: hi, b"mmap")
            || BoundaryAudit.matchAt(s, at: lo, hi: hi, b"munmap")
            || BoundaryAudit.matchAt(s, at: lo, hi: hi, b"madvise")
            || BoundaryAudit.matchAt(s, at: lo, hi: hi, b"mlock")
            || BoundaryAudit.matchAt(s, at: lo, hi: hi, b"munlock")
    }

    private static fun isPosixIoNative(_ s: Span<u8>, lo: usize, hi: usize) -> bool {
        BoundaryAudit.matchAt(s, at: lo, hi: hi, b"open")
            || BoundaryAudit.matchAt(s, at: lo, hi: hi, b"read")
            || BoundaryAudit.matchAt(s, at: lo, hi: hi, b"write")
            || BoundaryAudit.matchAt(s, at: lo, hi: hi, b"close")
            || BoundaryAudit.matchAt(s, at: lo, hi: hi, b"fcntl")
            || BoundaryAudit.matchAt(s, at: lo, hi: hi, b"fstat")
    }

    private static fun classifyNativeName(_ s: Span<u8>, lo: usize, hi: usize) -> usize {
        if BoundaryAudit.isMmapNative(s, lo: lo, hi: hi) {
            return 6
        }
        if BoundaryAudit.matchAt(s, at: lo, hi: hi, b"objc_")
            || BoundaryAudit.matchAt(s, at: lo, hi: hi, b"MTL")
            || BoundaryAudit.matchAt(s, at: lo, hi: hi, b"sel_") {
            return 7
        }
        if BoundaryAudit.matchAt(s, at: lo, hi: hi, b"dlopen")
            || BoundaryAudit.matchAt(s, at: lo, hi: hi, b"dlsym")
            || BoundaryAudit.matchAt(s, at: lo, hi: hi, b"dlclose") {
            return 8
        }
        BoundaryAudit.isPosixIoNative(s, lo: lo, hi: hi) ? 9 : 10
    }

    private static fun matchLineToken(_ src: Span<u8>, at i: usize, lineLo: usize, hi: usize, isProven: bool, stats: inout Span<u32>) -> usize {
        if i == lineLo && src[i] == '@' && BoundaryAudit.matchAt(src, at: i, hi: hi, b"@export(") {
            stats[11] +%= 1
            return 8
        }
        if BoundaryAudit.isWordAt(src, at: i, hi: hi, b"unsafe") {
            stats[5] +%= 1
            return 6
        }
        if BoundaryAudit.isWordAt(src, at: i, hi: hi, b"requires") || BoundaryAudit.isWordAt(src, at: i, hi: hi, b"ensures") {
            stats[4] +%= 1
            return 7
        }
        if BoundaryAudit.isWordAt(src, at: i, hi: hi, b"linear") {
            stats[12] +%= 1
            return 6
        }
        if BoundaryAudit.isWordAt(src, at: i, hi: hi, b"fun") {
            stats[2] +%= 1
            if isProven {
                stats[3] +%= 1
            }
            return 3
        }
        1
    }

    private static fun scanLineTokens(_ src: Span<u8>, lo: usize, hi: usize, isProven: bool, stats: inout Span<u32>) {
        var i: usize = lo
        for i < hi limit 4096 {
            if i +% 1 < hi && src[i] == '/' && src[i +% 1] == '/' {
                break
            }
            i +%= BoundaryAudit.matchLineToken(src, at: i, lineLo: lo, hi: hi, isProven: isProven, &stats)
        }
    }

    private static fun matchNativeDeclOffset(_ src: Span<u8>, at p: usize, hi: usize) -> usize {
        if BoundaryAudit.matchAt(src, at: p, hi: hi, b"native fun ") { return p +% 11 }
        if BoundaryAudit.matchAt(src, at: p, hi: hi, b"pub native fun ") { return p +% 15 }
        if BoundaryAudit.matchAt(src, at: p, hi: hi, b"private native fun ") { return p +% 19 }
        0
    }

    private static fun skipBlockCommentLine(_ src: Span<u8>, pos0: usize, hi: usize, depth: inout Span<u32>) -> usize {
        var p: usize = pos0
        for p +% 1 < hi limit 4096 {
            if src[p] == '/' && src[p +% 1] == '*' {
                depth[0] +%= 1
                p +%= 2
            } else if src[p] == '*' && src[p +% 1] == '/' {
                depth[0] = depth[0] > 0 ? (depth[0] -% 1) : 0
                p +%= 2
                if depth[0] == 0 { return BoundaryAudit.skipHorizWs(src, pos0: p, hi: hi) }
            } else {
                p +%= 1
            }
        }
        hi
    }

    private static fun scanHeaderProven(_ src: Span<u8>, stats: inout Span<u32>) -> bool {
        var pos: usize = 0
        var cDepth = Span<u32>(stack: 1)
        for pos < src.count limit 65_536 {
            let le: usize = BoundaryAudit.findLineEnd(src, pos0: pos, hi: src.count)
            var p: usize = BoundaryAudit.skipHorizWs(src, pos0: pos, hi: le)
            if cDepth[0] > 0 || (p +% 1 < le && src[p] == '/' && src[p +% 1] == '*') {
                p = BoundaryAudit.skipBlockCommentLine(src, pos0: p, hi: le, &cDepth)
            }
            if cDepth[0] == 0 && p < le {
                if BoundaryAudit.matchAt(src, at: p, hi: le, b"proven mod ") || BoundaryAudit.matchAt(src, at: p, hi: le, b"sealed mod ") {
                    stats[1] +%= 1
                    return true
                }
                if BoundaryAudit.matchAt(src, at: p, hi: le, b"mod ") { return false }
            }
            pos = le < src.count ? (le +% 1) : src.count
        }
        false
    }

    /// Scans one `.al` module and accumulates Open-World Trust Boundary counters into `stats[0..13]`:
    /// `[0]=totalMods, [1]=provenMods, [2]=totalFuns, [3]=provenFuns, [4]=specClauses, [5]=unsafeBlocks,`
    /// `[6]=nativeMmap, [7]=nativeGpuObjc, [8]=nativeDlFfi, [9]=nativePosixIo, [10]=nativeOther,`
    /// `[11]=exportC, [12]=linearTypes`. Returns `true` iff the module is `proven mod` or `sealed mod`.
    pub static fun scanModule(_ src: Span<u8>, stats: inout Span<u32>) -> bool {
        if stats.count < 13 { return false }
        stats[0] +%= 1
        let isProven: bool = BoundaryAudit.scanHeaderProven(src, &stats)
        var pos: usize = 0
        var cDepth = Span<u32>(stack: 1)
        for pos < src.count limit 65_536 {
            let le: usize = BoundaryAudit.findLineEnd(src, pos0: pos, hi: src.count)
            var p: usize = BoundaryAudit.skipHorizWs(src, pos0: pos, hi: le)
            if cDepth[0] > 0 || (p +% 1 < le && src[p] == '/' && src[p +% 1] == '*') {
                p = BoundaryAudit.skipBlockCommentLine(src, pos0: p, hi: le, &cDepth)
            }
            if cDepth[0] == 0 && p < le {
                let natOff: usize = BoundaryAudit.matchNativeDeclOffset(src, at: p, hi: le)
                if natOff > 0 {
                    let ns: usize = BoundaryAudit.skipHorizWs(src, pos0: natOff, hi: le)
                    stats[BoundaryAudit.classifyNativeName(src, lo: ns, hi: le)] +%= 1
                } else {
                    BoundaryAudit.scanLineTokens(src, lo: p, hi: le, isProven: isProven, &stats)
                }
            }
            pos = le < src.count ? (le +% 1) : src.count
        }
        isProven
    }

    /// Deterministic 64-bit FNV-1a hash of a boundary symbol name or signature span (`no_alloc`).
    pub static fun hashBoundaryBytes(_ s: Span<u8>, from lo: usize, to hi: usize) -> u64
    spec { effects no_alloc, no_recursion } {
        if lo >= hi || hi > s.count { return 0 }
        var h: u64 = 0xCBF2_9CE4_8422_2325
        for i in lo..hi {
            h = (h ^ (s[i] as u64)) *% 0x0000_0100_0000_01B3
        }
        h != 0 ? h : 1
    }

    /// Locates the byte offset immediately after `[security.trusted_boundaries]` in `tomlSrc`, or `tomlSrc.count` if absent.
    private static fun findTrustedSectionStart(_ tomlSrc: Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var pos: usize = 0
        for pos < tomlSrc.count limit 65_536 {
            let le: usize = BoundaryAudit.findLineEnd(tomlSrc, pos0: pos, hi: tomlSrc.count)
            let p: usize = BoundaryAudit.skipHorizWs(tomlSrc, pos0: pos, hi: le)
            if BoundaryAudit.matchAt(tomlSrc, at: p, hi: le, b"[security.trusted_boundaries]") {
                return le < tomlSrc.count ? (le +% 1) : tomlSrc.count
            }
            pos = le < tomlSrc.count ? (le +% 1) : tomlSrc.count
        }
        tomlSrc.count
    }

    private static fun hexNibble(_ b: u8) -> u64
    spec { effects no_alloc, no_recursion } {
        if b >= '0' && b <= '9' { return (b -% '0') as u64 }
        if b >= 'a' && b <= 'f' { return (10 +% (b -% 'a')) as u64 }
        if b >= 'A' && b <= 'F' { return (10 +% (b -% 'A')) as u64 }
        16
    }

    private static fun parseHexU64(_ s: Span<u8>, from lo: usize, to hi: usize) -> u64
    spec { effects no_alloc, no_recursion } {
        if lo >= hi || hi > s.count { return 0 }
        var start: usize = lo
        if start +% 2 <= hi && s[start] == '0' && (s[start +% 1] == 'x' || s[start +% 1] == 'X') { start +%= 2 }
        var val: u64 = 0
        var digits: usize = 0
        for i in start..hi {
            let d: u64 = BoundaryAudit.hexNibble(s[i])
            if d >= 16 { return 0 }
            val = (val << 4) | d
            digits +%= 1
        }
        digits > 0 ? val : 0
    }

    private static fun checkAllowValue(_ tomlSrc: Span<u8>, lo: usize, hi: usize, expectedHash: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        var p: usize = BoundaryAudit.skipHorizWs(tomlSrc, pos0: lo, hi: hi)
        if p >= hi || tomlSrc[p] != '"' { return false }
        p +%= 1
        var e: usize = p
        for e < hi && tomlSrc[e] != '"' limit 128 { e +%= 1 }
        if e >= hi || tomlSrc[e] != '"' { return false }
        if BoundaryAudit.matchAt(tomlSrc, at: p, hi: e, b"allow") && e -% p == 5 { return true }
        let parsed: u64 = BoundaryAudit.parseHexU64(tomlSrc, from: p, to: e)
        parsed != 0 && parsed == expectedHash
    }

    private static fun lineAllowsBoundary(
        _ tomlSrc: Span<u8>, lo: usize, hi: usize, _ name: Span<u8>, expectedHash: u64
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if !BoundaryAudit.matchAt(tomlSrc, at: lo, hi: hi, name) { return false }
        let after: usize = BoundaryAudit.skipHorizWs(tomlSrc, pos0: lo +% name.count, hi: hi)
        if after >= hi || tomlSrc[after] != '=' { return false }
        BoundaryAudit.checkAllowValue(tomlSrc, lo: after +% 1, hi: hi, expectedHash: expectedHash)
    }

    /// Returns `true` iff `name` is explicitly approved in `tomlSrc`'s `[security.trusted_boundaries]`
    /// section with either `"allow"` or a hex FNV-1a digest matching `expectedHash`.
    pub static fun isBoundaryAllowed(_ tomlSrc: Span<u8>, _ name: Span<u8>, expectedHash: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        let secStart: usize = BoundaryAudit.findTrustedSectionStart(tomlSrc)
        if secStart >= tomlSrc.count { return false }
        var pos: usize = secStart
        for pos < tomlSrc.count limit 1024 {
            let le: usize = BoundaryAudit.findLineEnd(tomlSrc, pos0: pos, hi: tomlSrc.count)
            let p: usize = BoundaryAudit.skipHorizWs(tomlSrc, pos0: pos, hi: le)
            if p < le && tomlSrc[p] == '[' { break }
            if p < le && tomlSrc[p] != '#' && BoundaryAudit.lineAllowsBoundary(tomlSrc, lo: p, hi: le, name, expectedHash: expectedHash) {
                return true
            }
            pos = le < tomlSrc.count ? (le +% 1) : tomlSrc.count
        }
        false
    }

    private static fun findFunNameRange(_ src: Span<u8>, from pos0: usize, outRange: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires outRange.count >= 2 } {
        var pos: usize = pos0
        for _ln in 0..4 {
            if pos >= src.count { return false }
            let le: usize = BoundaryAudit.findLineEnd(src, pos0: pos, hi: src.count)
            var p: usize = BoundaryAudit.skipHorizWs(src, pos0: pos, hi: le)
            for p < le limit 256 {
                if p +% 1 < le && src[p] == '/' && src[p +% 1] == '/' { break }
                if BoundaryAudit.isWordAt(src, at: p, hi: le, b"fun") {
                    let ns: usize = BoundaryAudit.skipHorizWs(src, pos0: p +% 3, hi: le)
                    var ne: usize = ns
                    for ne < le && BoundaryAudit.isIdentByte(src[ne]) limit 128 { ne +%= 1 }
                    if ne > ns {
                        outRange[0] = ns
                        outRange[1] = ne
                        return true
                    }
                }
                p +%= 1
            }
            pos = le < src.count ? (le +% 1) : src.count
        }
        false
    }

    private static fun checkOneTrustedBoundary(
        _ alSrc: Span<u8>, _ tomlSrc: Span<u8>, from pos: usize, outCounts: inout Span<u32>
    )
    spec { effects no_alloc, no_recursion; requires outCounts.count >= 3 } {
        outCounts[0] +%= 1
        var nr = Span<usize>(stack: 2)
        if BoundaryAudit.findFunNameRange(alSrc, from: pos, &nr) {
            let h: u64 = BoundaryAudit.hashBoundaryBytes(alSrc, from: nr[0], to: nr[1])
            if BoundaryAudit.isBoundaryAllowed(tomlSrc, alSrc[nr[0]..nr[1]], expectedHash: h) {
                outCounts[1] +%= 1
                return
            }
        }
        outCounts[2] +%= 1
    }

    /// Verifies every `@trusted_boundary` declaration in `alSrc` against `[security.trusted_boundaries]` in `tomlSrc`.
    /// Records `outCounts[0] = total`, `outCounts[1] = approved`, `outCounts[2] = unapproved`.
    /// Returns `true` iff all boundaries are approved (or `strict == false` and `[security.trusted_boundaries]` is absent).
    pub static fun verifyTrustedBoundaries(
        _ alSrc: Span<u8>, _ tomlSrc: Span<u8>, strict: bool, outCounts: inout Span<u32>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires outCounts.count >= 3 } {
        outCounts[0] = 0
        outCounts[1] = 0
        outCounts[2] = 0
        let hasSection: bool = BoundaryAudit.findTrustedSectionStart(tomlSrc) < tomlSrc.count
        var pos: usize = 0
        var cDepth = Span<u32>(stack: 1)
        for pos < alSrc.count limit 65_536 {
            let le: usize = BoundaryAudit.findLineEnd(alSrc, pos0: pos, hi: alSrc.count)
            var p: usize = BoundaryAudit.skipHorizWs(alSrc, pos0: pos, hi: le)
            if cDepth[0] > 0 || (p +% 1 < le && alSrc[p] == '/' && alSrc[p +% 1] == '*') {
                p = BoundaryAudit.skipBlockCommentLine(alSrc, pos0: p, hi: le, &cDepth)
            }
            if cDepth[0] == 0 && p < le && BoundaryAudit.matchAt(alSrc, at: p, hi: le, b"@trusted_boundary") {
                BoundaryAudit.checkOneTrustedBoundary(alSrc, tomlSrc, from: pos, &outCounts)
            }
            pos = le < alSrc.count ? (le +% 1) : alSrc.count
        }
        (!strict && !hasSection) ? true : (outCounts[2] == 0)
    }
}

test "BoundaryAudit classifies proven mod vs OS mmap/GPU/FFI boundary shell accurately" {
    let pureSrc: Span<u8> = b"proven mod ml.pure\npub fun dot(_ a: f32) -> f32 spec { requires a >= 0.0\n ensures result >= 0.0 } { a }\n"
    let shellSrc: Span<u8> = b"mod io.shell\nnative fun mmap(_ a: u64) -> u64\nnative fun objc_msgSend(_ o: u64) -> u64\npub linear struct Handle { let fd: i32 }\n@export(\"C\")\npub fun run() { unsafe { let _x: u64 = mmap(0) } }\n"
    var stats = Span<u32>(stack: 16)
    expect(BoundaryAudit.scanModule(pureSrc, &stats))
    expect(!BoundaryAudit.scanModule(shellSrc, &stats))
    expect(stats[0] == 2 && stats[1] == 1)
    expect(stats[2] == 2 && stats[3] == 1 && stats[4] == 2)
    expect(stats[5] == 1 && stats[6] == 1 && stats[7] == 1 && stats[11] == 1 && stats[12] == 1)

    // @trusted_boundary al.toml allowlist verification (strict allowlist + fail-closed unlisted rejection)
    let tbOk: Span<u8> = b"mod ffi.bridge\n// @trusted_boundary ignored in comment\n@trusted_boundary\npub fun openDevice() -> i32 { 0 }\n@trusted_boundary(\"posix\")\npub fun mmapRegion() -> u64 { 0 }\n"
    let tomlOk: Span<u8> = b"[package]\nname = \"demo\"\n[security.trusted_boundaries]\nopenDevice = \"allow\"\nmmapRegion = \"allow\"\n"
    var cnt = Span<u32>(stack: 3)
    expect(BoundaryAudit.verifyTrustedBoundaries(tbOk, tomlOk, strict: true, &cnt))
    expect(cnt[0] == 2 && cnt[1] == 2 && cnt[2] == 0)

    // Unlisted @trusted_boundary MUST fail closed under strict mode!
    let tomlMiss: Span<u8> = b"[security.trusted_boundaries]\nopenDevice = \"allow\"\n"
    expect(!BoundaryAudit.verifyTrustedBoundaries(tbOk, tomlMiss, strict: true, &cnt))
    expect(cnt[0] == 2 && cnt[1] == 1 && cnt[2] == 1)

    // Bad hash digest MUST fail closed!
    let tomlBadHash: Span<u8> = b"[security.trusted_boundaries]\nopenDevice = \"0xdeadbeef\"\nmmapRegion = \"allow\"\n"
    expect(!BoundaryAudit.verifyTrustedBoundaries(tbOk, tomlBadHash, strict: true, &cnt))
    expect(cnt[1] == 1 && cnt[2] == 1)
}
