/// Hardened Archive/Tarball Entry Validator, APFS/NTFS Case-Collision Detector & CAS Path Normalizer (`proven`, C11-seed-safe).
///
/// Single unified security gate (`t554` / BSOTA Study 6 `SC-C8`, `SC-C9`, `SC-C10`) shared by both
/// HTTP tarball and hardened `git archive --format=tar` extraction before atomic `rename(2)` into
/// `~/.cache/al/cas/v1/{src,obj}/<sha256>/`.
///
/// Zero heap allocation (`no_alloc`, `no_recursion`, strict ISO C11 seed subset).
proven mod compiler.pkg.cas_validate

/// Pure zero-allocation archive entry, case-collision, canonical sort, and CAS path validator.
pub struct CasValidate {
    pub static fun errOk() -> u32 spec { effects no_alloc, no_recursion } { 0 }
    pub static fun errEmptyPath() -> u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static fun errAbsPath() -> u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static fun errBackslash() -> u32 spec { effects no_alloc, no_recursion } { 3 }
    pub static fun errCtrlOrUtf8() -> u32 spec { effects no_alloc, no_recursion } { 4 }
    pub static fun errTraversal() -> u32 spec { effects no_alloc, no_recursion } { 5 }
    pub static fun errUnsafeType() -> u32 spec { effects no_alloc, no_recursion } { 6 }
    pub static fun errFileBomb() -> u32 spec { effects no_alloc, no_recursion } { 7 }
    pub static fun errTotalBomb() -> u32 spec { effects no_alloc, no_recursion } { 8 }
    pub static fun errCaseCollision() -> u32 spec { effects no_alloc, no_recursion } { 9 }
    pub static fun errBadHexDigest() -> u32 spec { effects no_alloc, no_recursion } { 10 }

    pub static fun defaultMaxFileBytes() -> u64 spec { effects no_alloc, no_recursion } { 16_777_216 }
    pub static fun defaultMaxTotalBytes() -> u64 spec { effects no_alloc, no_recursion } { 67_108_864 }
    pub static fun defaultMaxFileCount() -> u64 spec { effects no_alloc, no_recursion } { 4096 }

    private static fun foldAsciiLower(_ b: u8) -> u8
    spec { effects no_alloc, no_recursion } {
        (b >= 65 && b <= 90) ? (b +% 32) : b
    }

    private static fun utf8SeqLen(_ lead: u8) -> usize
    spec { effects no_alloc, no_recursion } {
        if lead < 0x80 { return 1 }
        if lead >= 0xC2 && lead <= 0xDF { return 2 }
        if lead >= 0xE0 && lead <= 0xEF { return 3 }
        if lead >= 0xF0 && lead <= 0xF4 { return 4 }
        0
    }

    private static fun isValidUtf8Tail(_ b0: u8, _ b1: u8, _ b2: u8, _ buf: Span<u8>, at i: usize, seqLen: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires seqLen >= 3 && i <= buf.count && seqLen <= buf.count - i
    } {
        if (b2 & 0xC0) != 0x80 { return false }
        if seqLen == 3 {
            if b0 == 0xE0 && b1 < 0xA0 { return false }
            return !(b0 == 0xED && b1 >= 0xA0)
        }
        let b3: u8 = buf[i +% 3]
        if (b3 & 0xC0) != 0x80 || (b0 == 0xF0 && b1 < 0x90) { return false }
        !(b0 == 0xF4 && b1 >= 0x90)
    }

    private static fun isValidUtf8Seq(_ buf: Span<u8>, at i: usize, seqLen: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if seqLen == 0 || i > buf.count || seqLen > buf.count - i { return false }
        let b0: u8 = buf[i]
        if seqLen == 1 { return b0 >= 32 && b0 != 127 }
        let b1: u8 = buf[i +% 1]
        if (b1 & 0xC0) != 0x80 { return false }
        if seqLen == 2 { return true }
        CasValidate.isValidUtf8Tail(b0, b1, buf[i +% 2], buf, at: i, seqLen: seqLen)
    }

    private static fun validateUtf8AndBytes(_ path: Span<u8>) -> u32
    spec { effects no_alloc, no_recursion } {
        var i: usize = 0
        for i < path.count limit 1024 {
            let b: u8 = path[i]
            if b == 92 { return CasValidate.errBackslash() }
            if b < 32 || b == 127 { return CasValidate.errCtrlOrUtf8() }
            let slen: usize = CasValidate.utf8SeqLen(b)
            if !CasValidate.isValidUtf8Seq(path, at: i, seqLen: slen) {
                return CasValidate.errCtrlOrUtf8()
            }
            i +%= slen
        }
        CasValidate.errOk()
    }

    private static fun hasTraversalComponent(_ path: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        var segStart: usize = 0
        let n: usize = path.count
        for i in 0..(n +% 1) {
            let isEnd: bool = i == n || path[i] == 47
            if isEnd {
                let segLen: usize = i -% segStart
                if segLen == 2 && path[segStart] == 46 && path[segStart +% 1] == 46 {
                    return true
                }
                segStart = i +% 1
            }
        }
        false
    }

    /// Validates an archive entry path against empty/overlong, absolute/drive, backslash, control/invalid-UTF-8, and `..` traversal.
    pub static fun validatePath(_ path: Span<u8>) -> u32
    spec { effects no_alloc, no_recursion } {
        if path.count == 0 || path.count > 1024 { return CasValidate.errEmptyPath() }
        if path[0] == 47 { return CasValidate.errAbsPath() }
        if path.count >= 2 && path[1] == 58 { return CasValidate.errAbsPath() }
        let byteErr: u32 = CasValidate.validateUtf8AndBytes(path)
        if byteErr != 0 { return byteErr }
        if CasValidate.hasTraversalComponent(path) { return CasValidate.errTraversal() }
        CasValidate.errOk()
    }

    /// Validates one archive entry `(path, typeFlag, size)` and updates `totals[0]` (bytes) & `totals[1]` (files).
    /// Accepts ONLY regular files (`'0'`/`0`) and zero-byte directories (`'5'`); rejects symlinks (`'2'`),
    /// hardlinks (`'1'`), devices/FIFOs (`'3'..'6'`), path traversal, and decompression bombs.
    pub static fun validateEntry(
        _ path: Span<u8>, typeFlag: u8, size: u64,
        maxFileBytes: u64, maxTotalBytes: u64, maxFileCount: u64,
        totals: inout Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires totals.count >= 2
    } {
        let isReg: bool = typeFlag == 0 || typeFlag == 48
        let isDir: bool = typeFlag == 53
        if !isReg && !isDir { return CasValidate.errUnsafeType() }
        if isDir && size != 0 { return CasValidate.errUnsafeType() }
        let pathErr: u32 = CasValidate.validatePath(path)
        if pathErr != 0 { return pathErr }
        if size > maxFileBytes { return CasValidate.errFileBomb() }
        if totals[1] >= maxFileCount { return CasValidate.errTotalBomb() }
        if size > maxTotalBytes || totals[0] > maxTotalBytes -% size { return CasValidate.errTotalBomb() }
        totals[0] +%= size
        totals[1] +%= 1
        CasValidate.errOk()
    }

    private static fun skipLeadingDotSlash(_ path: Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var start: usize = 0
        for start +% 1 < path.count && path[start] == 46 && path[start +% 1] == 47 limit 16 {
            start +%= 2
            for start < path.count && path[start] == 47 limit 16 { start +%= 1 }
        }
        start
    }

    /// Writes canonical normalized relative path (strips leading `./`, collapses `//`, strips trailing `/`).
    /// Returns normalized byte count, or `0` when `path` is invalid or `out` is too small.
    pub static fun normalizeRelPath(_ path: Span<u8>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        if CasValidate.validatePath(path) != 0 { return 0 }
        let start: usize = CasValidate.skipLeadingDotSlash(path)
        var end: usize = path.count
        for end > start && path[end -% 1] == 47 limit 16 { end -%= 1 }
        if end <= start { return 0 }
        var w: usize = 0
        var prevSlash = false
        for i in start..end {
            let b: u8 = path[i]
            if b == 47 && prevSlash { continue }
            if w >= out.count { return 0 }
            out[w] = b
            w +%= 1
            prevSlash = b == 47
        }
        w
    }

    /// Computes a case-folded, slash-normalized 64-bit FNV-1a hash of `path` for APFS/NTFS collision detection.
    pub static fun foldedPathHash(_ path: Span<u8>) -> u64
    spec { effects no_alloc, no_recursion } {
        var norm = Span<u8>(stack: 1024)
        let n: usize = CasValidate.normalizeRelPath(path, &norm)
        if n == 0 { return 0 }
        var h: u64 = 0xCBF2_9CE4_8422_2325
        for i in 0..n {
            h = (h ^ (CasValidate.foldAsciiLower(norm[i]) as u64)) *% 0x0000_0100_0000_01B3
        }
        h != 0 ? h : 1
    }

    /// Returns `true` iff `a` and `b` collide after normalization and ASCII case-folding (`Util.al` vs `util.al`, `a//b` vs `a/b`).
    pub static fun pathsCaseFoldEqual(_ a: Span<u8>, _ b: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        var na = Span<u8>(stack: 1024)
        var nb = Span<u8>(stack: 1024)
        let la: usize = CasValidate.normalizeRelPath(a, &na)
        let lb: usize = CasValidate.normalizeRelPath(b, &nb)
        if la == 0 || la != lb { return false }
        for i in 0..la {
            if CasValidate.foldAsciiLower(na[i]) != CasValidate.foldAsciiLower(nb[i]) { return false }
        }
        true
    }

    /// Streaming zero-alloc APFS/NTFS case-folded duplicate detector: inserts `path`'s folded hash into `seenHashes[0..seenCount[0])`.
    /// Returns `errCaseCollision()` on collision, `errTotalBomb()` if `seenHashes` is full, else `errOk()`.
    pub static fun recordCheckedPath(_ path: Span<u8>, seenHashes: inout Span<u64>, seenCount: inout Span<usize>) -> u32
    spec {
        effects no_alloc, no_recursion
        requires seenCount.count >= 1
    } {
        let h: u64 = CasValidate.foldedPathHash(path)
        if h == 0 { return CasValidate.errEmptyPath() }
        let cnt: usize = seenCount[0]
        if cnt > seenHashes.count { return CasValidate.errTotalBomb() }
        for i in 0..cnt {
            if seenHashes[i] == h { return CasValidate.errCaseCollision() }
        }
        if cnt >= seenHashes.count { return CasValidate.errTotalBomb() }
        seenHashes[cnt] = h
        seenCount[0] = cnt +% 1
        CasValidate.errOk()
    }

    /// Exact batch APFS/NTFS case-folded & slash-normalized collision check over packed path table `(pool, offs, lens, count)`.
    pub static fun checkCaseFoldedCollision(_ pool: Span<u8>, _ offs: Span<u32>, _ lens: Span<u32>, count: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires count <= offs.count && count <= lens.count && count <= 4096
    } {
        for i in 0..count {
            let oI = offs[i] as usize
            let lI = lens[i] as usize
            if oI > pool.count || lI > pool.count - oI { return CasValidate.errEmptyPath() }
            let pI: Span<u8> = pool[oI..(oI +% lI)]
            let hI: u64 = CasValidate.foldedPathHash(pI)
            if hI == 0 { return CasValidate.errEmptyPath() }
            for j in (i +% 1)..count {
                let oJ = offs[j] as usize
                let lJ = lens[j] as usize
                if oJ > pool.count || lJ > pool.count - oJ { return CasValidate.errEmptyPath() }
                let pJ: Span<u8> = pool[oJ..(oJ +% lJ)]
                if CasValidate.foldedPathHash(pJ) == hI && CasValidate.pathsCaseFoldEqual(pI, pJ) {
                    return CasValidate.errCaseCollision()
                }
            }
        }
        CasValidate.errOk()
    }

    /// Lexicographical byte comparison over normalized paths (`<0` if `a < b`, `0` if equal, `>0` if `a > b`).
    pub static fun compareNormalizedPaths(_ a: Span<u8>, _ b: Span<u8>) -> i32
    spec { effects no_alloc, no_recursion } {
        var na = Span<u8>(stack: 1024)
        var nb = Span<u8>(stack: 1024)
        let la: usize = CasValidate.normalizeRelPath(a, &na)
        let lb: usize = CasValidate.normalizeRelPath(b, &nb)
        let minL: usize = la < lb ? la : lb
        for i in 0..minL {
            if na[i] < nb[i] { return -1 }
            if na[i] > nb[i] { return 1 }
        }
        la < lb ? -1 : (la > lb ? 1 : 0)
    }

    private static fun compareIndexed(_ pool: Span<u8>, _ offs: Span<u32>, _ lens: Span<u32>, idxA: usize, idxB: usize) -> i32
    spec {
        effects no_alloc, no_recursion
        requires idxA < offs.count && idxA < lens.count && idxB < offs.count && idxB < lens.count
    } {
        let oA = offs[idxA] as usize
        let lA = lens[idxA] as usize
        let oB = offs[idxB] as usize
        let lB = lens[idxB] as usize
        if oA > pool.count || lA > pool.count - oA || oB > pool.count || lB > pool.count - oB { return 0 }
        CasValidate.compareNormalizedPaths(pool[oA..(oA +% lA)], pool[oB..(oB +% lB)])
    }

    /// Produces canonical lexicographical index permutation `order[0..count)` for deterministic `tree_sha256` hashing.
    pub static fun sortEntryIndices(_ pool: Span<u8>, _ offs: Span<u32>, _ lens: Span<u32>, count: usize, order: inout Span<u32>)
    spec {
        effects no_alloc, no_recursion
        requires count <= offs.count && count <= lens.count && count <= order.count && count <= 4096
    } {
        for i in 0..count { order[i] = i as u32 }
        for i in 1..count {
            let key: u32 = order[i]
            var j: usize = i
            for j > 0 limit 4096 {
                if CasValidate.compareIndexed(pool, offs, lens, idxA: order[j -% 1] as usize, idxB: key as usize) <= 0 {
                    break
                }
                order[j] = order[j -% 1]
                j -%= 1
            }
            order[j] = key
        }
    }

    private static fun normalizeHexNibble(_ b: u8) -> u8
    spec { effects no_alloc, no_recursion } {
        if b >= 48 && b <= 57 { return b }
        if b >= 97 && b <= 102 { return b }
        if b >= 65 && b <= 70 { return b +% 32 }
        0
    }

    private static fun buildCasRelPath(_ p0: u8, _ p1: u8, _ p2: u8, _ sha256Hex: Span<u8>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        if sha256Hex.count != 64 || out.count < 68 { return 0 }
        out[0] = p0
        out[1] = p1
        out[2] = p2
        out[3] = 47
        for i in 0..64 {
            let h: u8 = CasValidate.normalizeHexNibble(sha256Hex[i])
            if h == 0 { return 0 }
            out[4 +% i] = h
        }
        68
    }

    /// Validates a 64-hex SHA-256 digest and writes canonical lowercase `"obj/<64hex>"` into `out` (`68` bytes, `0` on invalid hex).
    pub static fun casObjRelPath(_ sha256Hex: Span<u8>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        CasValidate.buildCasRelPath(111, 98, 106, sha256Hex, &out)
    }

    /// Validates a 64-hex SHA-256 digest and writes canonical lowercase `"src/<64hex>"` into `out` (`68` bytes, `0` on invalid hex).
    pub static fun casSrcRelPath(_ sha256Hex: Span<u8>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        CasValidate.buildCasRelPath(115, 114, 99, sha256Hex, &out)
    }
}

test "CasValidate rejects all 6 adversarial archive attack classes and passes clean normalized CAS trees" {
    var tot = Span<u64>(stack: 2)
    let mf: u64 = CasValidate.defaultMaxFileBytes()
    let mt: u64 = CasValidate.defaultMaxTotalBytes()
    let mc: u64 = CasValidate.defaultMaxFileCount()

    // 1. Zip-slip (`..`), absolute path, Windows drive, backslash, and NUL/control bytes
    expect(CasValidate.validateEntry(b"../../etc/passwd", typeFlag: 48, size: 10, maxFileBytes: mf, maxTotalBytes: mt, maxFileCount: mc, &tot) == CasValidate.errTraversal())
    expect(CasValidate.validateEntry(b"pkg/src/../evil.al", typeFlag: 48, size: 10, maxFileBytes: mf, maxTotalBytes: mt, maxFileCount: mc, &tot) == CasValidate.errTraversal())
    expect(CasValidate.validateEntry(b"/etc/passwd", typeFlag: 48, size: 10, maxFileBytes: mf, maxTotalBytes: mt, maxFileCount: mc, &tot) == CasValidate.errAbsPath())
    expect(CasValidate.validateEntry(b"C:evil.al", typeFlag: 48, size: 10, maxFileBytes: mf, maxTotalBytes: mt, maxFileCount: mc, &tot) == CasValidate.errAbsPath())
    expect(CasValidate.validateEntry(b"pkg\\src\\a.al", typeFlag: 48, size: 10, maxFileBytes: mf, maxTotalBytes: mt, maxFileCount: mc, &tot) == CasValidate.errBackslash())
    var badCtrl = Span<u8>(stack: 6)
    badCtrl[0] = 97
    badCtrl[1] = 47
    badCtrl[2] = 7
    badCtrl[3] = 46
    badCtrl[4] = 97
    badCtrl[5] = 108
    expect(CasValidate.validateEntry(badCtrl, typeFlag: 48, size: 10, maxFileBytes: mf, maxTotalBytes: mt, maxFileCount: mc, &tot) == CasValidate.errCtrlOrUtf8())
    badCtrl[2] = 0
    expect(CasValidate.validateEntry(badCtrl, typeFlag: 48, size: 10, maxFileBytes: mf, maxTotalBytes: mt, maxFileCount: mc, &tot) == CasValidate.errCtrlOrUtf8())
    badCtrl[2] = 0xFE
    expect(CasValidate.validateEntry(badCtrl, typeFlag: 48, size: 10, maxFileBytes: mf, maxTotalBytes: mt, maxFileCount: mc, &tot) == CasValidate.errCtrlOrUtf8())

    // 2. Symlinks (`'2'`), hardlinks (`'1'`), char/block/FIFO (`'3'..'6'`), and non-empty directory (`'5'`)
    expect(CasValidate.validateEntry(b"pkg/link.al", typeFlag: 50, size: 0, maxFileBytes: mf, maxTotalBytes: mt, maxFileCount: mc, &tot) == CasValidate.errUnsafeType())
    expect(CasValidate.validateEntry(b"pkg/hard.al", typeFlag: 49, size: 0, maxFileBytes: mf, maxTotalBytes: mt, maxFileCount: mc, &tot) == CasValidate.errUnsafeType())
    expect(CasValidate.validateEntry(b"pkg/fifo", typeFlag: 54, size: 0, maxFileBytes: mf, maxTotalBytes: mt, maxFileCount: mc, &tot) == CasValidate.errUnsafeType())
    expect(CasValidate.validateEntry(b"pkg/dir", typeFlag: 53, size: 12, maxFileBytes: mf, maxTotalBytes: mt, maxFileCount: mc, &tot) == CasValidate.errUnsafeType())

    // 3. Decompression bombs (single file, cumulative bytes, file count)
    expect(CasValidate.validateEntry(b"pkg/huge.al", typeFlag: 48, size: mf +% 1, maxFileBytes: mf, maxTotalBytes: mt, maxFileCount: mc, &tot) == CasValidate.errFileBomb())
    expect(CasValidate.validateEntry(b"pkg/a.al", typeFlag: 48, size: 500, maxFileBytes: 1000, maxTotalBytes: 400, maxFileCount: 10, &tot) == CasValidate.errTotalBomb())
    expect(tot[0] == 0 && tot[1] == 0)

    // 4. Clean regular file & directory pass and update totals
    expect(CasValidate.validateEntry(b"pkg/src", typeFlag: 53, size: 0, maxFileBytes: mf, maxTotalBytes: mt, maxFileCount: mc, &tot) == 0)
    expect(CasValidate.validateEntry(b"pkg/src/lib.al", typeFlag: 48, size: 512, maxFileBytes: mf, maxTotalBytes: mt, maxFileCount: mc, &tot) == 0)
    expect(tot[0] == 512 && tot[1] == 2)

    // 5. APFS/NTFS case-folded & slash-normalization collisions (`Util.al` vs `util.al`, `a//b` vs `./a/b`)
    expect(CasValidate.pathsCaseFoldEqual(b"pkg/src/Util.al", b"pkg/src/util.al"))
    expect(CasValidate.pathsCaseFoldEqual(b"./pkg/src//lib.al", b"pkg/src/lib.al"))
    let badPool: Span<u8> = b"pkg/src/Util.alpkg/src/util.al"
    var badOffs = Span<u32>(stack: 2)
    var badLens = Span<u32>(stack: 2)
    badOffs[0] = 0
    badLens[0] = 15
    badOffs[1] = 15
    badLens[1] = 15
    expect(CasValidate.checkCaseFoldedCollision(badPool, badOffs, badLens, count: 2) == CasValidate.errCaseCollision())

    // 6. Clean batch passes collision check & canonical sort orders lexicographically (`al.toml` < `src/a.al` < `src/z.al`)
    let okPool: Span<u8> = b"src/z.alal.tomlsrc/a.al"
    var okOffs = Span<u32>(stack: 3)
    var okLens = Span<u32>(stack: 3)
    var ord = Span<u32>(stack: 3)
    okOffs[0] = 0
    okLens[0] = 7
    okOffs[1] = 7
    okLens[1] = 7
    okOffs[2] = 14
    okLens[2] = 7
    expect(CasValidate.checkCaseFoldedCollision(okPool, okOffs, okLens, count: 3) == 0)
    CasValidate.sortEntryIndices(okPool, okOffs, okLens, count: 3, &ord)
    expect(ord[0] == 1 && ord[1] == 2 && ord[2] == 0)

    // 7. CAS object & source relative path builder (rejects short/non-hex, lowercases valid 64-hex)
    var casOut = Span<u8>(stack: 72)
    let hex64: Span<u8> = b"E3B0C44298FC1C149AFBF4C8996FB92427AE41E4649B934CA495991B7852B855"
    expect(CasValidate.casObjRelPath(hex64, &casOut) == 68 && casOut[0] == 111 && casOut[3] == 47 && casOut[4] == 101)
    expect(CasValidate.casSrcRelPath(hex64, &casOut) == 68 && casOut[0] == 115 && casOut[4] == 101)
    expect(CasValidate.casObjRelPath(b"not_hex_64", &casOut) == 0)
    expect(CasValidate.casObjRelPath(b"g3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", &casOut) == 0)
}
