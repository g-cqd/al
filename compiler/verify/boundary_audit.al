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
}
