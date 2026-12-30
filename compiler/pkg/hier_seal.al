/// POSIX/APFS-Sound Hierarchical Multi-Package `.alseal` v1 Engine
/// (`compiler/pkg/hier_seal.al`, `proven mod`, `no_alloc`, `no_recursion`, C11-seed-safe).
///
/// Enforces `SC-C2` (NEVER trusts `dir_mtime` — empirically unsound on POSIX/APFS/ext4 for in-place
/// `O_WRONLY|O_TRUNC` edits!):
/// - **Immutable Fetched CAS Packages (`kind == 0`, `src/<tree_sha256>`):** `O(1)` lock-pin verification
///   comparing `(treeSha256Lo, treeSha256Hi, lockPinDigest)` with ZERO per-file `stat`s.
/// - **Mutable Local / `[patch]` Packages (`kind == 1 | 2`):** exact per-file 4-tuple verification
///   `(mtimeNs, size, inode, ctimeNs)` catching in-place edits, same-size edits, `mtime` rollbacks, and renames.
/// - **Header Integrity:** binds `(al.toml, al.lock, CLI flags, toolchainHash)` + 64-bit whole-seal digest.
proven mod compiler.pkg.hier_seal

/// Hierarchical multi-package `.alseal` v1 serializer & single-pass verifier (`HierSeal`).
pub struct HierSeal {
    pub static fun magic() -> u32 spec { effects no_alloc, no_recursion } { 0x414C_5331 }
    pub static fun formatVersion() -> u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static fun headerBytes() -> usize spec { effects no_alloc, no_recursion } { 96 }
    pub static fun pkgEntryBytes() -> usize spec { effects no_alloc, no_recursion } { 48 }
    pub static fun fileEntryBytes() -> usize spec { effects no_alloc, no_recursion } { 40 }
    pub static fun maxPackages() -> usize spec { effects no_alloc, no_recursion } { 4_096 }
    pub static fun maxFiles() -> usize spec { effects no_alloc, no_recursion } { 262_144 }

    // Package mutability kinds
    pub static fun pkgImmutableCas() -> u32 spec { effects no_alloc, no_recursion } { 0 }
    pub static fun pkgMutableLocal() -> u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static fun pkgMutablePatch() -> u32 spec { effects no_alloc, no_recursion } { 2 }

    // Verification verdicts (`0` = warm cache HIT, non-zero = specific invalidation reason)
    pub static fun hit() -> u32 spec { effects no_alloc, no_recursion } { 0 }
    pub static fun missFormat() -> u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static fun missManifest() -> u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static fun missLock() -> u32 spec { effects no_alloc, no_recursion } { 3 }
    pub static fun missCliFlags() -> u32 spec { effects no_alloc, no_recursion } { 4 }
    pub static fun missToolchain() -> u32 spec { effects no_alloc, no_recursion } { 5 }
    pub static fun missCasPin() -> u32 spec { effects no_alloc, no_recursion } { 6 }
    pub static fun missLocalFile() -> u32 spec { effects no_alloc, no_recursion } { 7 }
    pub static fun missTampered() -> u32 spec { effects no_alloc, no_recursion } { 8 }

    private static fun putU32(buf: inout Span<u8>, at off: usize, _ v: u32)
    spec { effects no_alloc, no_recursion } {
        if off +% 3 >= buf.count { return }
        buf[off] = (v & 0xFF) as u8
        buf[off +% 1] = ((v >> 8) & 0xFF) as u8
        buf[off +% 2] = ((v >> 16) & 0xFF) as u8
        buf[off +% 3] = ((v >> 24) & 0xFF) as u8
    }

    private static fun getU32(_ buf: Span<u8>, at off: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        if off +% 3 >= buf.count { return 0 }
        (buf[off] as u32) | ((buf[off +% 1] as u32) << 8)
            | ((buf[off +% 2] as u32) << 16) | ((buf[off +% 3] as u32) << 24)
    }

    private static fun putU64(buf: inout Span<u8>, at off: usize, _ v: u64)
    spec { effects no_alloc, no_recursion } {
        HierSeal.putU32(&buf, at: off, (v & 0xFFFF_FFFF) as u32)
        HierSeal.putU32(&buf, at: off +% 4, ((v >> 32) & 0xFFFF_FFFF) as u32)
    }

    private static fun getU64(_ buf: Span<u8>, at off: usize) -> u64
    spec { effects no_alloc, no_recursion } {
        (HierSeal.getU32(buf, at: off) as u64) | ((HierSeal.getU32(buf, at: off +% 4) as u64) << 32)
    }

    private static fun computeSealDigest(_ buf: Span<u8>, totalLen: usize) -> u64
    spec { effects no_alloc, no_recursion } {
        var h: u64 = 0xCBF2_9CE4_8422_2325
        for i in 0..totalLen {
            if i >= 56 && i < 64 { continue }
            if i >= buf.count { break }
            h = (h ^ (buf[i] as u64)) *% 0x1000_0000_1B3
        }
        let z: u64 = (h ^ (h >> 30)) *% 0xBF58_476D_1CE4_E5B9
        z ^ (z >> 31)
    }

    /// Computes exact byte size of a `.alseal` v1 image.
    pub static fun sealSize(pkgCount: usize, fileCount: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        HierSeal.headerBytes() +% (pkgCount *% HierSeal.pkgEntryBytes()) +% (fileCount *% HierSeal.fileEntryBytes())
    }

    /// Serializes a hierarchical `.alseal` v1 buffer into `outBuf` and returns total bytes written (`0` on error).
    /// - `hdrHashes[0..4)`: `[manifestHash, lockHash, cliFlagsHash, toolchainHash]`
    /// - `pkgWords[p*6 .. p*6+6)`: `[pkgIdHash, (pkgKind | (fileStart<<32)), (fileCount), treeLo, treeHi, lockPin]`
    /// - `fileWords[f*5 .. f*5+5)`: `[pathHash, mtimeNs, size, inode, ctimeNs]`
    pub static fun emitSeal(
        _ hdrHashes: Span<u64>,
        _ pkgWords: Span<u64>, pkgCount: usize,
        _ fileWords: Span<u64>, fileCount: usize,
        outBuf: inout Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        if hdrHashes.count < 4 || pkgCount > HierSeal.maxPackages() || fileCount > HierSeal.maxFiles() { return 0 }
        if pkgCount *% 6 > pkgWords.count || fileCount *% 5 > fileWords.count { return 0 }
        let total: usize = HierSeal.sealSize(pkgCount: pkgCount, fileCount: fileCount)
        if total > outBuf.count { return 0 }

        HierSeal.putU32(&outBuf, at: 0, HierSeal.magic())
        HierSeal.putU32(&outBuf, at: 4, HierSeal.formatVersion())
        HierSeal.putU32(&outBuf, at: 8, pkgCount as u32)
        HierSeal.putU32(&outBuf, at: 12, fileCount as u32)
        HierSeal.putU64(&outBuf, at: 16, total as u64)
        HierSeal.putU64(&outBuf, at: 24, hdrHashes[0])
        HierSeal.putU64(&outBuf, at: 32, hdrHashes[1])
        HierSeal.putU64(&outBuf, at: 40, hdrHashes[2])
        HierSeal.putU64(&outBuf, at: 48, hdrHashes[3])
        HierSeal.putU64(&outBuf, at: 56, 0)
        for i in 64..96 { outBuf[i] = 0 }

        let pkgBase: usize = HierSeal.headerBytes()
        for p in 0..pkgCount {
            let po: usize = pkgBase +% (p *% HierSeal.pkgEntryBytes())
            for w in 0..6 { HierSeal.putU64(&outBuf, at: po +% (w *% 8), pkgWords[p *% 6 +% w]) }
        }
        let fileBase: usize = pkgBase +% (pkgCount *% HierSeal.pkgEntryBytes())
        for f in 0..fileCount {
            let fo: usize = fileBase +% (f *% HierSeal.fileEntryBytes())
            for w in 0..5 { HierSeal.putU64(&outBuf, at: fo +% (w *% 8), fileWords[f *% 5 +% w]) }
        }
        HierSeal.putU64(&outBuf, at: 56, HierSeal.computeSealDigest(outBuf, totalLen: total))
        total
    }

    private static fun isValidSealFraming(_ seal: Span<u8>, sealLen: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if sealLen < HierSeal.headerBytes() || sealLen > seal.count { return false }
        if HierSeal.getU32(seal, at: 0) != HierSeal.magic()
            || HierSeal.getU32(seal, at: 4) != HierSeal.formatVersion() { return false }
        let pkgCnt = HierSeal.getU32(seal, at: 8) as usize
        let fileCnt = HierSeal.getU32(seal, at: 12) as usize
        pkgCnt <= HierSeal.maxPackages() && fileCnt <= HierSeal.maxFiles()
            && HierSeal.sealSize(pkgCount: pkgCnt, fileCount: fileCnt) == sealLen
            && HierSeal.getU64(seal, at: 16) == (sealLen as u64)
    }

    private static fun verifyHeader(_ seal: Span<u8>, sealLen: usize, _ curHdrHashes: Span<u64>) -> u32
    spec { effects no_alloc, no_recursion } {
        if curHdrHashes.count < 4 || !HierSeal.isValidSealFraming(seal, sealLen: sealLen) {
            return HierSeal.missFormat()
        }
        if HierSeal.getU64(seal, at: 56) != HierSeal.computeSealDigest(seal, totalLen: sealLen) {
            return HierSeal.missTampered()
        }
        if HierSeal.getU64(seal, at: 24) != curHdrHashes[0] { return HierSeal.missManifest() }
        if HierSeal.getU64(seal, at: 32) != curHdrHashes[1] { return HierSeal.missLock() }
        if HierSeal.getU64(seal, at: 40) != curHdrHashes[2] { return HierSeal.missCliFlags() }
        if HierSeal.getU64(seal, at: 48) != curHdrHashes[3] { return HierSeal.missToolchain() }
        HierSeal.hit()
    }

    private static fun verifyOnePkgFiles(
        _ seal: Span<u8>, fileBase: usize, startIdx: usize, fCnt: usize,
        _ curFileWords: Span<u64>, curFileCount: usize, outStatsChecked: inout Span<u32>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires outStatsChecked.count >= 1 } {
        if startIdx > curFileCount || fCnt > curFileCount -% startIdx || (startIdx +% fCnt) *% 5 > curFileWords.count {
            return false
        }
        for i in 0..fCnt {
            let fi: usize = startIdx +% i
            let fo: usize = fileBase +% (fi *% HierSeal.fileEntryBytes())
            let cw: usize = fi *% 5
            outStatsChecked[0] +%= 1
            // Exact 4-tuple check: pathHash, mtimeNs, size, inode, ctimeNs (NEVER dir_mtime!)
            if HierSeal.getU64(seal, at: fo) != curFileWords[cw]
                || HierSeal.getU64(seal, at: fo +% 8) != curFileWords[cw +% 1]
                || HierSeal.getU64(seal, at: fo +% 16) != curFileWords[cw +% 2]
                || HierSeal.getU64(seal, at: fo +% 24) != curFileWords[cw +% 3]
                || HierSeal.getU64(seal, at: fo +% 32) != curFileWords[cw +% 4] {
                return false
            }
        }
        true
    }

    private static fun verifyOneCasPkg(_ seal: Span<u8>, po: usize, _ curPkgWords: Span<u64>, p: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        let base: usize = p *% 6
        HierSeal.getU64(seal, at: po) == curPkgWords[base]
            && HierSeal.getU64(seal, at: po +% 24) == curPkgWords[base +% 3]
            && HierSeal.getU64(seal, at: po +% 32) == curPkgWords[base +% 4]
            && HierSeal.getU64(seal, at: po +% 40) == curPkgWords[base +% 5]
    }

    /// Single-pass POSIX-sound hierarchical seal verification:
    /// - Immutable CAS packages (`kind == 0`) verified in `O(1)` (`0` file stats counted in `outStatsChecked[0]`).
    /// - Mutable local / `[patch]` packages verified by exact `(pathHash, mtimeNs, size, inode, ctimeNs)` per file.
    pub static fun verifySeal(
        _ seal: Span<u8>, sealLen: usize,
        _ curHdrHashes: Span<u64>,
        _ curPkgWords: Span<u64>, curPkgCount: usize,
        _ curFileWords: Span<u64>, curFileCount: usize,
        outStatsChecked: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires outStatsChecked.count >= 1 } {
        outStatsChecked[0] = 0
        let hErr: u32 = HierSeal.verifyHeader(seal, sealLen: sealLen, curHdrHashes)
        if hErr != 0 { return hErr }
        let pkgCnt = HierSeal.getU32(seal, at: 8) as usize
        let fileCnt = HierSeal.getU32(seal, at: 12) as usize
        if pkgCnt != curPkgCount || fileCnt != curFileCount || pkgCnt *% 6 > curPkgWords.count {
            return HierSeal.missFormat()
        }
        let pkgBase: usize = HierSeal.headerBytes()
        let fileBase: usize = pkgBase +% (pkgCnt *% HierSeal.pkgEntryBytes())
        for p in 0..pkgCnt {
            let po: usize = pkgBase +% (p *% HierSeal.pkgEntryBytes())
            let meta: u64 = HierSeal.getU64(seal, at: po +% 8)
            let kind = (meta & 0xFFFF_FFFF) as u32
            if kind == HierSeal.pkgImmutableCas() {
                if !HierSeal.verifyOneCasPkg(seal, po: po, curPkgWords, p: p) { return HierSeal.missCasPin() }
            } else {
                let fStart = (meta >> 32) as usize
                let fCnt = HierSeal.getU64(seal, at: po +% 16) as usize
                if !HierSeal.verifyOnePkgFiles(seal, fileBase: fileBase, startIdx: fStart, fCnt: fCnt, curFileWords, curFileCount: curFileCount, &outStatsChecked) {
                    return HierSeal.missLocalFile()
                }
            }
        }
        HierSeal.hit()
    }
}

suite "compiler.pkg.hier_seal — POSIX-Sound Hierarchical Multi-Package Seal" {
    test "O(1) CAS hit with 0 CAS file stats, catches in-place local edits, mtime rollbacks, lock & flag busts" {
        var hdr = Span<u64>(stack: 4)
        hdr[0] = 0x1111_2222
        hdr[1] = 0x3333_4444
        hdr[2] = 0x5555_6666
        hdr[3] = 0x7777_8888

        // Pkg 0: Immutable fetched CAS dep (kind=0, 0 tracked local files -> O(1) pin check!)
        // Pkg 1: Mutable local workspace pkg (kind=1, 2 tracked local files at [0..2))
        var pkgs = Span<u64>(stack: 12)
        pkgs[0] = 0xCAFE_0001
        pkgs[1] = HierSeal.pkgImmutableCas() as u64
        pkgs[2] = 0
        pkgs[3] = 0xAAAA_BBBB
        pkgs[4] = 0xCCCC_DDDD
        pkgs[5] = 0xEEEE_FFFF

        pkgs[6] = 0xCAFE_0002
        pkgs[7] = (HierSeal.pkgMutableLocal() as u64) | (0 << 32)
        pkgs[8] = 2
        pkgs[9] = 0
        pkgs[10] = 0
        pkgs[11] = 0

        // 2 local files: [pathHash, mtimeNs, size, inode, ctimeNs]
        var files = Span<u64>(stack: 10)
        files[0] = 101
        files[1] = 1_700_000_001
        files[2] = 4096
        files[3] = 5001
        files[4] = 1_700_000_001
        files[5] = 102
        files[6] = 1_700_000_002
        files[7] = 2048
        files[8] = 5002
        files[9] = 1_700_000_002

        var seal = Span<u8>(stack: 512)
        let n: usize = HierSeal.emitSeal(hdr, pkgs, pkgCount: 2, files, fileCount: 2, &seal)
        expect(n == HierSeal.sealSize(pkgCount: 2, fileCount: 2))

        // 1. Warm HIT: 0 stats for CAS pkg 0, exactly 2 file stats for local pkg 1!
        var statsChecked = Span<u32>(stack: 1)
        expect(HierSeal.verifySeal(seal, sealLen: n, hdr, pkgs, curPkgCount: 2, files, curFileCount: 2, &statsChecked) == HierSeal.hit())
        expect(statsChecked[0] == 2)

        // 2. In-place O_WRONLY|O_TRUNC local edit (same inode, same dir_mtime, mtimeNs+1) -> missLocalFile!
        files[1] = 1_700_000_099
        expect(HierSeal.verifySeal(seal, sealLen: n, hdr, pkgs, curPkgCount: 2, files, curFileCount: 2, &statsChecked) == HierSeal.missLocalFile())
        files[1] = 1_700_000_001

        // 3. mtime rollback / touch -t (same mtimeNs & size, ctimeNs changed) -> missLocalFile!
        files[9] = 1_700_000_123
        expect(HierSeal.verifySeal(seal, sealLen: n, hdr, pkgs, curPkgCount: 2, files, curFileCount: 2, &statsChecked) == HierSeal.missLocalFile())
        files[9] = 1_700_000_002

        // 4. Immutable CAS pin changed -> missCasPin!
        pkgs[3] = pkgs[3] ^ 1
        expect(HierSeal.verifySeal(seal, sealLen: n, hdr, pkgs, curPkgCount: 2, files, curFileCount: 2, &statsChecked) == HierSeal.missCasPin())
        pkgs[3] = pkgs[3] ^ 1

        // 5. al.lock change -> missLock; CLI flag change -> missCliFlags; 1-bit payload tamper -> missTampered; pkgCnt corrupt -> missFormat!
        hdr[1] = hdr[1] ^ 1
        expect(HierSeal.verifySeal(seal, sealLen: n, hdr, pkgs, curPkgCount: 2, files, curFileCount: 2, &statsChecked) == HierSeal.missLock())
        hdr[1] = hdr[1] ^ 1
        hdr[2] = hdr[2] ^ 1
        expect(HierSeal.verifySeal(seal, sealLen: n, hdr, pkgs, curPkgCount: 2, files, curFileCount: 2, &statsChecked) == HierSeal.missCliFlags())
        hdr[2] = hdr[2] ^ 1
        seal[100] = seal[100] ^ 1
        expect(HierSeal.verifySeal(seal, sealLen: n, hdr, pkgs, curPkgCount: 2, files, curFileCount: 2, &statsChecked) == HierSeal.missTampered())
        seal[100] = seal[100] ^ 1
        seal[10] = seal[10] ^ 1
        expect(HierSeal.verifySeal(seal, sealLen: n, hdr, pkgs, curPkgCount: 2, files, curFileCount: 2, &statsChecked) == HierSeal.missFormat())
    }
}
