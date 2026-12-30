/// Pure Token/AST-Aware Open-World Trust Boundary Ledger Analyzer (`proven mod`, W124 `CRT-P2-2`).
///
/// Uses `lexTokenize` (`compiler.lexer.lexer`) so comments (`//`, `/* */`), string literals
/// (`"unsafe"`, `"extern"`, `"@trustedBoundary"`), and raw strings NEVER cause false positives!
/// Classifies every module into `proven mod` vs boundary `mod`, counts proven functions, `spec`
/// clauses, `unsafe` blocks, `@export` FFI entry points, `linear` handles, and BOTH legacy
/// `native fun` AND canonical `extern "C" fun` / `extern "C" { fun ... }` crossings (`os_mmap`,
/// `gpu_objc`, `ffi_dl`, `posix_io`, `other_native`), plus `[security.trusted_boundaries]` allowlists.
proven mod compiler.verify.boundary_audit

use compiler.ast.arena
use compiler.ast.tok_hash
use compiler.lexer.lexer
use compiler.lexer.token

/// Stateless token/AST-aware open-world trust boundary ledger scanner.
pub struct BoundaryAudit {
    private static fun matchAt(_ s: Span<u8>, at idx: usize, hi: usize, _ pat: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if idx +% pat.count > hi || idx +% pat.count > s.count { return false }
        for j in 0..pat.count { if s[idx +% j] != pat[j] { return false } }
        true
    }

    private static fun skipHorizWs(_ s: Span<u8>, pos0: usize, hi: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var i: usize = pos0
        while i < hi && (s[i] == ' ' || s[i] == '\t') limit 256 { i +%= 1 }
        i
    }

    private static fun findLineEnd(_ s: Span<u8>, pos0: usize, hi: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var i: usize = pos0
        while i < hi && s[i] != '\n' limit 8192 { i +%= 1 }
        i
    }

    private static fun isMmapNative(_ s: Span<u8>, lo: usize, hi: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        BoundaryAudit.matchAt(s, at: lo, hi: hi, b"mmap")
            || BoundaryAudit.matchAt(s, at: lo, hi: hi, b"munmap")
            || BoundaryAudit.matchAt(s, at: lo, hi: hi, b"madvise")
            || BoundaryAudit.matchAt(s, at: lo, hi: hi, b"mlock")
            || BoundaryAudit.matchAt(s, at: lo, hi: hi, b"munlock")
    }

    private static fun isPosixIoNative(_ s: Span<u8>, lo: usize, hi: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        BoundaryAudit.matchAt(s, at: lo, hi: hi, b"open")
            || BoundaryAudit.matchAt(s, at: lo, hi: hi, b"read")
            || BoundaryAudit.matchAt(s, at: lo, hi: hi, b"write")
            || BoundaryAudit.matchAt(s, at: lo, hi: hi, b"close")
            || BoundaryAudit.matchAt(s, at: lo, hi: hi, b"fcntl")
            || BoundaryAudit.matchAt(s, at: lo, hi: hi, b"fstat")
    }

    private static fun classifyNativeName(_ s: Span<u8>, lo: usize, hi: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        if BoundaryAudit.isMmapNative(s, lo: lo, hi: hi) { return 6 }
        if BoundaryAudit.matchAt(s, at: lo, hi: hi, b"objc_")
            || BoundaryAudit.matchAt(s, at: lo, hi: hi, b"MTL")
            || BoundaryAudit.matchAt(s, at: lo, hi: hi, b"sel_") { return 7 }
        if BoundaryAudit.matchAt(s, at: lo, hi: hi, b"dlopen")
            || BoundaryAudit.matchAt(s, at: lo, hi: hi, b"dlsym")
            || BoundaryAudit.matchAt(s, at: lo, hi: hi, b"dlclose") { return 8 }
        BoundaryAudit.isPosixIoNative(s, lo: lo, hi: hi) ? 9 : 10
    }

    private static fun classifyTokName(_ src: Span<u8>, tok: u64) -> usize
    spec { effects no_alloc, no_recursion } {
        let lo: usize = tokenOffset(tok)
        let hi: usize = lo +% tokenLength(tok)
        hi <= src.count ? BoundaryAudit.classifyNativeName(src, lo: lo, hi: hi) : 10
    }

    /// Scans an `extern "C" { fun ... }` block starting at `{` (`openIdx`), classifying every extern `fun`.
    private static fun scanExternBlock(_ src: Span<u8>, _ toks: Span<u64>, openIdx: usize, stats: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion } {
        var depth: u32 = 1
        var i: usize = openIdx +% 1
        while i < toks.count && depth > 0 limit 4096 {
            let k: u8 = tokenKind(toks[i])
            if k == 33 { depth +%= 1 }
            else if k == 34 { depth -%= 1 }
            else if k == 4 && depth == 1 && i +% 1 < toks.count && tokenKind(toks[i +% 1]) == 25 {
                stats[BoundaryAudit.classifyTokName(src, toks[i +% 1])] +%= 1
            }
            i +%= 1
        }
        i
    }

    private static fun handleExternOrNative(_ src: Span<u8>, _ toks: Span<u64>, at i: usize, stats: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion } {
        var j: usize = i +% 1
        if j < toks.count && tokenKind(toks[j]) == 29 { j +%= 1 }
        if j < toks.count && tokenKind(toks[j]) == 33 {
            return BoundaryAudit.scanExternBlock(src, toks, openIdx: j, &stats)
        }
        if j < toks.count && tokenKind(toks[j]) == 4 && j +% 1 < toks.count && tokenKind(toks[j +% 1]) == 25 {
            stats[BoundaryAudit.classifyTokName(src, toks[j +% 1])] +%= 1
            return j +% 2
        }
        i +% 1
    }

    private static fun detectProvenHeader(_ src: Span<u8>, _ toks: Span<u64>) -> bool
    spec { effects no_alloc, no_recursion } {
        for i in 0..toks.count {
            let k: u8 = tokenKind(toks[i])
            if k == 0 { break }
            if k == 1 {
                if i > 0 && tokenKind(toks[i -% 1]) == 25
                    && (AstArena.tokenMatches(src, toks[i -% 1], b"proven") || AstArena.tokenMatches(src, toks[i -% 1], b"sealed")) {
                    return true
                }
                return false
            }
        }
        false
    }

    private static fun isAtAttr(_ src: Span<u8>, _ toks: Span<u64>, at i: usize, _ name: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        tokenKind(toks[i]) == 32 && AstArena.tokenMatches(src, toks[i], name)
    }

    private static fun tallyIdentToken(_ src: Span<u8>, t: u64, stats: inout Span<u32>)
    spec { effects no_alloc, no_recursion } {
        if AstArena.tokenMatches(src, t, b"unsafe") { stats[5] +%= 1 }
        else if AstArena.tokenMatches(src, t, b"requires") || AstArena.tokenMatches(src, t, b"ensures") { stats[4] +%= 1 }
        else if AstArena.tokenMatches(src, t, b"linear") { stats[12] +%= 1 }
    }

    /// Token/AST-aware scan over pre-lexed `toks` (zero comment/string-literal false positives, `no_alloc`).
    pub static fun scanModuleTokens(_ src: Span<u8>, _ toks: Span<u64>, stats: inout Span<u32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if stats.count < 13 { return false }
        stats[0] +%= 1
        let isProven: bool = BoundaryAudit.detectProvenHeader(src, toks)
        if isProven { stats[1] +%= 1 }
        var i: usize = 0
        while i < toks.count limit 65_536 {
            let t: u64 = toks[i]
            let k: u8 = tokenKind(t)
            if k == 0 { break }
            if BoundaryAudit.isAtAttr(src, toks, at: i, b"@export") {
                stats[11] +%= 1
                i +%= 1
                continue
            }
            if k == 25 && (AstArena.tokenMatches(src, t, b"extern") || AstArena.tokenMatches(src, t, b"native")) {
                i = BoundaryAudit.handleExternOrNative(src, toks, at: i, &stats)
                continue
            }
            if k == 25 { BoundaryAudit.tallyIdentToken(src, t, &stats) }
            else if k == 4 {
                stats[2] +%= 1
                if isProven { stats[3] +%= 1 }
            }
            i +%= 1
        }
        isProven
    }

    /// Scans one `.al` module using `lexTokenize` (immune to string/comment decoys) and accumulates counters into `stats[0..13]`:
    /// `[0]=totalMods, [1]=provenMods, [2]=totalFuns, [3]=provenFuns, [4]=specClauses, [5]=unsafeBlocks,`
    /// `[6]=nativeMmap, [7]=nativeGpuObjc, [8]=nativeDlFfi, [9]=nativePosixIo, [10]=nativeOther,`
    /// `[11]=exportC, [12]=linearTypes`. Returns `true` iff the module is `proven mod` or `sealed mod`.
    pub static fun scanModule(_ src: Span<u8>, stats: inout Span<u32>) -> bool {
        if stats.count < 13 { return false }
        let cap: usize = src.count > 1024 ? (src.count +% 64) : 1024
        var toks = Span<u64>.allocate(count: cap)
        defer { toks.deallocate() }
        var scratch = Span<u8>(stack: 16)
        let tn: usize = lexTokenize(src, &toks, &scratch)
        BoundaryAudit.scanModuleTokens(src, toks[0..tn], &stats)
    }

    /// Deterministic 64-bit FNV-1a hash of a boundary symbol name or signature span (`no_alloc`).
    pub static fun hashBoundaryBytes(_ s: Span<u8>, from lo: usize, to hi: usize) -> u64
    spec { effects no_alloc, no_recursion } {
        if lo >= hi || hi > s.count { return 0 }
        let h: u64 = TokHash.fnv64Slice(s, off: lo, len: hi -% lo)
        h != 0 ? h : 1
    }

    private static fun findTrustedSectionStart(_ tomlSrc: Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var pos: usize = 0
        while pos < tomlSrc.count limit 65_536 {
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
        while e < hi && tomlSrc[e] != '"' limit 128 { e +%= 1 }
        if e >= hi || tomlSrc[e] != '"' { return false }
        if BoundaryAudit.matchAt(tomlSrc, at: p, hi: e, b"allow") && e -% p == 5 { return true }
        let parsed: u64 = BoundaryAudit.parseHexU64(tomlSrc, from: p, to: e)
        parsed != 0 && parsed == expectedHash
    }

    private static fun lineAllowsBoundary(_ tomlSrc: Span<u8>, lo: usize, hi: usize, _ name: Span<u8>, expectedHash: u64) -> bool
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
        while pos < tomlSrc.count limit 1024 {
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

    private static fun findNextFunNameTok(_ toks: Span<u64>, from idx0: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        let lim: usize = idx0 +% 16 < toks.count ? (idx0 +% 16) : toks.count
        for j in (idx0 +% 1)..lim {
            let k: u8 = tokenKind(toks[j])
            if k == 33 || k == 34 { break }
            if k == 4 && j +% 1 < toks.count && tokenKind(toks[j +% 1]) == 25 { return j +% 1 }
        }
        toks.count
    }

    /// Token-aware verification of every `@trustedBoundary` declaration in `alSrc` (ignores comments & string literals!).
    /// Records `outCounts[0] = total`, `outCounts[1] = approved`, `outCounts[2] = unapproved`.
    pub static fun verifyTrustedBoundariesTokens(
        _ alSrc: Span<u8>, _ toks: Span<u64>, _ tomlSrc: Span<u8>, strict: bool, outCounts: inout Span<u32>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires outCounts.count >= 3 } {
        outCounts[0] = 0
        outCounts[1] = 0
        outCounts[2] = 0
        let hasSection: bool = BoundaryAudit.findTrustedSectionStart(tomlSrc) < tomlSrc.count
        for i in 0..toks.count {
            let t: u64 = toks[i]
            if tokenKind(t) == 0 { break }
            if BoundaryAudit.isAtAttr(alSrc, toks, at: i, b"@trustedBoundary") {
                outCounts[0] +%= 1
                let nameIdx: usize = BoundaryAudit.findNextFunNameTok(toks, from: i)
                if nameIdx < toks.count {
                    let lo: usize = tokenOffset(toks[nameIdx])
                    let hi: usize = lo +% tokenLength(toks[nameIdx])
                    if hi <= alSrc.count && BoundaryAudit.isBoundaryAllowed(tomlSrc, alSrc[lo..hi], expectedHash: BoundaryAudit.hashBoundaryBytes(alSrc, from: lo, to: hi)) {
                        outCounts[1] +%= 1
                        continue
                    }
                }
                outCounts[2] +%= 1
            }
        }
        (!strict && !hasSection) ? true : (outCounts[2] == 0)
    }

    /// Verifies every `@trustedBoundary` declaration in `alSrc` against `[security.trusted_boundaries]` in `tomlSrc`.
    /// Uses `lexTokenize` so `"@trustedBoundary"` inside string literals or comments is never miscounted!
    pub static fun verifyTrustedBoundaries(
        _ alSrc: Span<u8>, _ tomlSrc: Span<u8>, strict: bool, outCounts: inout Span<u32>
    ) -> bool
    spec { requires outCounts.count >= 3 } {
        let cap: usize = alSrc.count > 1024 ? (alSrc.count +% 64) : 1024
        var toks = Span<u64>.allocate(count: cap)
        defer { toks.deallocate() }
        var scratch = Span<u8>(stack: 16)
        let tn: usize = lexTokenize(alSrc, &toks, &scratch)
        BoundaryAudit.verifyTrustedBoundariesTokens(alSrc, toks[0..tn], tomlSrc, strict: strict, &outCounts)
    }
}

test "BoundaryAudit classifies proven mod vs FFI boundary shell via lexer tokens (immune to string/comment decoys)" {
    let pureSrc: Span<u8> = b"proven mod ml.pure\n// unsafe extern \"C\" fun mmap()\npub fun dot(_ a: f32) -> f32 spec { requires a >= 0.0\n ensures result >= 0.0 } { let _s: Str = \"unsafe extern @export linear\"\n a }\n"
    let shellSrc: Span<u8> = b"mod io.shell\nextern \"C\" {\n    fun mmap(_ a: u64) -> u64\n    fun objc_msgSend(_ o: u64) -> u64\n}\npub linear struct Handle { let fd: i32 }\n@export(\"C\")\npub fun run() { unsafe { let _x: u64 = mmap(0) } }\n"
    var stats = Span<u32>(stack: 16)
    expect(BoundaryAudit.scanModule(pureSrc, &stats))
    expect(stats[0] == 1 && stats[1] == 1 && stats[5] == 0 && stats[6] == 0 && stats[11] == 0 && stats[12] == 0)
    expect(!BoundaryAudit.scanModule(shellSrc, &stats))
    expect(stats[0] == 2 && stats[1] == 1)
    expect(stats[2] == 2 && stats[3] == 1 && stats[4] == 2)
    expect(stats[5] == 1 && stats[6] == 1 && stats[7] == 1 && stats[11] == 1 && stats[12] == 1)

    let tbOk: Span<u8> = b"mod ffi.bridge\n// @trustedBoundary ignored in comment\npub fun decoy() -> Str { \"@trustedBoundary pub fun fake() {}\" }\n@trustedBoundary\npub fun openDevice() -> i32 { 0 }\n@trustedBoundary(\"posix\")\npub fun mmapRegion() -> u64 { 0 }\n"
    let tomlOk: Span<u8> = b"[package]\nname = \"demo\"\n[security.trusted_boundaries]\nopenDevice = \"allow\"\nmmapRegion = \"allow\"\n"
    var cnt = Span<u32>(stack: 3)
    expect(BoundaryAudit.verifyTrustedBoundaries(tbOk, tomlOk, strict: true, &cnt))
    expect(cnt[0] == 2 && cnt[1] == 2 && cnt[2] == 0)
    let tomlMiss: Span<u8> = b"[security.trusted_boundaries]\nopenDevice = \"allow\"\n"
    expect(!BoundaryAudit.verifyTrustedBoundaries(tbOk, tomlMiss, strict: true, &cnt))
    expect(cnt[0] == 2 && cnt[1] == 1 && cnt[2] == 1)
    let tomlBadHash: Span<u8> = b"[security.trusted_boundaries]\nopenDevice = \"0xdeadbeef\"\nmmapRegion = \"allow\"\n"
    expect(!BoundaryAudit.verifyTrustedBoundaries(tbOk, tomlBadHash, strict: true, &cnt))
    expect(cnt[1] == 1 && cnt[2] == 1)
}
