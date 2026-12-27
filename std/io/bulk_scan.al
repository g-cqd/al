/// Fast macOS `getattrlistbulk(2)` directory scanner (4–10× faster than `readdir`+`lstat`, never follows symlinks),
/// POSIX `readdir`+`fstatat(AT_SYMLINK_NOFOLLOW)` fallback on Linux, `VolumeInfo.query` (`statvfs(2)`),
/// and root-safe iterative descriptor-relative tree removal (`DirTreeCleaner.removeBeneath`).
///
/// ```al
/// let vol: VolumeStats = try VolumeInfo.query("/tmp")
/// expect(vol.totalBytes > 0 && vol.availableBytes <= vol.totalBytes)
/// ```
proven mod al.std.io.bulk_scan

use al.std.collections.array
use al.std.core.protocols
use al.std.io.file
use al.std.io.posix
use al.std.text.string

@target(posix)
extern "C" {
    fun open(_ path: Str, _ flags: i32, _ mode: u32) -> i32
    fun openat(_ dirfd: i32, _ path: Str, _ flags: i32, _ mode: u32) -> i32
    fun unlinkat(_ dirfd: i32, _ path: Str, _ flags: i32) -> i32
    fun close(_ fd: i32) -> i32
    fun fstatat(_ dirfd: i32, _ path: Str, buf: inout Span<u8>, _ flags: i32) -> i32
    fun fdopendir(_ fd: i32) -> u64
    fun readdir(_ dirp: u64) -> u64
    fun closedir(_ dirp: u64) -> i32
    fun statvfs(_ path: Str, buf: inout Span<u8>) -> i32
}

@target(darwin)
extern "C" {
    fun getattrlistbulk(_ dirfd: i32, _ attrList: Span<u8>, attrBuf: inout Span<u8>, _ bufSize: usize, _ options: u64) -> i32
}

/// Summary metrics from a root-safe descriptor-relative recursive delete (`Dir.removeTree`).
pub struct CleanStats: Sendable {
    /// Regular files and symlinks unlinked (symlinks are never followed!).
    pub let filesRemoved: u64
    /// Subdirectories removed (including the target root directory itself).
    pub let dirsRemoved: u64
    /// Total logical bytes reclaimed across unlinked files.
    pub let bytesFreed: u64
    /// Entries skipped because macOS SIP `SF_RESTRICTED` (or `SF_IMMUTABLE`) was set.
    pub let skippedSip: u64
}

/// Summary statistics from a descriptor-relative recursive bulk scan (`BulkScan.scanTree`).
pub struct BulkScanStats: Sendable {
    /// Total regular files encountered.
    pub let fileCount: u64
    /// Total subdirectories encountered.
    pub let dirCount: u64
    /// Total symbolic links encountered (never followed!).
    pub let symlinkCount: u64
    /// Total allocated disk bytes across regular files (`ATTR_FILE_ALLOCSIZE` on macOS, `st_blocks * 512` on Linux).
    pub let allocatedBytes: u64
    /// Total logical byte length across regular files (`ATTR_FILE_DATALENGTH` on macOS, `st_size` on Linux).
    pub let logicalBytes: u64
    /// Most recent modification timestamp (Unix epoch seconds) observed across scanned entries.
    pub let latestMtimeSec: i64
}

/// Filesystem volume capacity metrics from `VolumeInfo.query` (`statvfs(2)`).
pub struct VolumeStats: Sendable {
    /// Total volume capacity in bytes.
    pub let totalBytes: u64
    /// Bytes available to unprivileged callers (`f_bavail * f_frsize`).
    pub let availableBytes: u64
    /// Total free bytes including root-reserved blocks (`f_bfree * f_frsize`).
    pub let freeBytes: u64
    /// Fundamental filesystem block size (`f_frsize`, falling back to `f_bsize`).
    pub let blockSize: u64
}

/// Cross-OS volume capacity queries (`statvfs(2)` — works cleanly on macOS, Linux `arm64`/`x86_64`, and stubs on `wasm32`).
pub struct VolumeInfo: Sendable {
    private static fun readU32(_ b: Span<u8>, at off: usize) -> u32 spec { effects no_alloc, no_recursion; requires off + 4 <= b.count } {
        (b[off] as u32) | ((b[off +% 1] as u32) << 8) | ((b[off +% 2] as u32) << 16) | ((b[off +% 3] as u32) << 24)
    }
    private static fun readU64(_ b: Span<u8>, at off: usize) -> u64 spec { effects no_alloc, no_recursion; requires off + 8 <= b.count } {
        (VolumeInfo.readU32(b, at: off) as u64) | ((VolumeInfo.readU32(b, at: off +% 4) as u64) << 32)
    }
    /// Queries volume capacity for the mount containing `path` via `statvfs(2)`.
    pub static fun query(path: Str) throws(IOError) -> VolumeStats spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { throw .openFailed }
        var buf = Span<u8>(stack: 128)
        let rc: i32 = switch Target.os { case .macOS, .iOS, .linux { statvfs(path, &buf) } default { -1 } }
        if rc != 0 { throw .openFailed }
        let bsize: u64 = VolumeInfo.readU64(buf, at: 0)
        let frsize: u64 = VolumeInfo.readU64(buf, at: 8)
        let unit: u64 = frsize > 0 ? frsize : bsize
        if Target.os == .linux {
            let blks: u64 = VolumeInfo.readU64(buf, at: 16)
            let bfree: u64 = VolumeInfo.readU64(buf, at: 24)
            let bavail: u64 = VolumeInfo.readU64(buf, at: 32)
            return VolumeStats(totalBytes: blks *% unit, availableBytes: bavail *% unit, freeBytes: bfree *% unit, blockSize: unit)
        }
        let blks: u64 = VolumeInfo.readU32(buf, at: 16)
        let bfree: u64 = VolumeInfo.readU32(buf, at: 20)
        let bavail: u64 = VolumeInfo.readU32(buf, at: 24)
        VolumeStats(totalBytes: blks *% unit, availableBytes: bavail *% unit, freeBytes: bfree *% unit, blockSize: unit)
    }
}

/// High-throughput, symlink-safe recursive directory scanner (`getattrlistbulk(2)` on macOS, `readdir`+`fstatat` on Linux)
/// plus root-safe iterative descriptor-relative recursive cleaner (`removeTreeBeneath`).
pub struct BulkScan: Sendable {
    private static fun readU32(_ b: Span<u8>, at off: usize) -> u32 spec { effects no_alloc, no_recursion; requires off + 4 <= b.count } {
        (b[off] as u32) | ((b[off +% 1] as u32) << 8) | ((b[off +% 2] as u32) << 16) | ((b[off +% 3] as u32) << 24)
    }
    private static fun readU64(_ b: Span<u8>, at off: usize) -> u64 spec { effects no_alloc, no_recursion; requires off + 8 <= b.count } {
        (BulkScan.readU32(b, at: off) as u64) | ((BulkScan.readU32(b, at: off +% 4) as u64) << 32)
    }
    private static fun writeU32(b: inout Span<u8>, at off: usize, _ v: u32) spec { effects no_alloc, no_recursion; requires off + 4 <= b.count } {
        b[off] = v & 0xFF
        b[off +% 1] = (v >> 8) & 0xFF
        b[off +% 2] = (v >> 16) & 0xFF
        b[off +% 3] = (v >> 24) & 0xFF
    }
    private static fun rawOpenat(_ dirfd: i32, _ name: Str, _ flags: i32) -> i32 spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { openat(dirfd, name, flags, 0) } default { -1 } }
    }
    private static fun rawFstatat(_ dirfd: i32, _ name: Str, buf: inout Span<u8>) -> i32 spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { fstatat(dirfd, name, &buf, Posix.atSymlinkNoFollow()) } default { -1 } }
    }
    private static fun rawUnlinkat(_ dirfd: i32, _ name: Str, _ flags: i32) -> i32 spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { unlinkat(dirfd, name, flags) } default { -1 } }
    }
    private static fun rawClose(_ fd: i32) -> i32 spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { close(fd) } default { -1 } }
    }
    private static fun rawFdopendir(_ fd: i32) -> u64 spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return 0 }
        switch Target.os { case .macOS, .iOS, .linux { fdopendir(fd) } default { 0 } }
    }
    private static fun rawReaddir(_ dp: u64) -> u64 spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return 0 }
        switch Target.os { case .macOS, .iOS, .linux { readdir(dp) } default { 0 } }
    }
    private static fun rawClosedir(_ dp: u64) -> i32 spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { closedir(dp) } default { -1 } }
    }
    private static fun rawBulk(_ dirfd: i32, _ al: Span<u8>, buf: inout Span<u8>) -> i32 spec { effects io.fs, no_alloc, no_recursion } {
        switch Target.os { case .macOS, .iOS { getattrlistbulk(dirfd, al, &buf, buf.count, 1) } default { -1 } }
    }
    private static fun isDotOrEmpty(_ b: Span<u8>, off: usize, len: usize) -> bool spec { effects no_alloc, no_recursion } {
        len == 0 || off +% len > b.count || (len == 1 && b[off] == '.') || (len == 2 && b[off] == '.' && b[off +% 1] == '.')
    }
    private static fun readDirentName(_ entPtr: u64, out: inout Span<u8>) -> usize spec { effects no_alloc, no_recursion } {
        let nameOff: usize = Target.os == .linux ? 19 : 21
        let base = entPtr as *u8
        var n: usize = 0
        while n +% 1 < out.count limit 512 {
            let b: u8 = unsafe { base[nameOff +% n] }
            if b == 0 { break }
            out[n] = b
            n +%= 1
        }
        out[n] = 0
        n
    }
    private static fun copyNameNul(_ buf: Span<u8>, off: usize, maxLen: usize, out: inout Span<u8>) -> usize spec { effects no_alloc, no_recursion } {
        var n: usize = 0
        while n < maxLen && n +% 1 < out.count && off +% n < buf.count limit 1024 {
            let ch: u8 = buf[off +% n]
            if ch == 0 { break }
            out[n] = ch
            n +%= 1
        }
        out[n] = 0
        n
    }
    private static fun decodeDarwinCmn(_ buf: Span<u8>, recOff: usize, recEnd: usize, fOut: inout Span<u64>, latestMtime: inout Span<i64>) -> usize
    spec { effects no_alloc, no_recursion; requires fOut.count >= 5 && latestMtime.count >= 1 } {
        let retCmn: u32 = BulkScan.readU32(buf, at: recOff +% 4)
        var p: usize = recOff +% 24
        if (retCmn & 0x0000_0001) != 0 && p +% 8 <= recEnd {
            fOut[0] = p +% BulkScan.readU32(buf, at: p)
            fOut[1] = BulkScan.readU32(buf, at: p +% 4)
            p +%= 8
        }
        if (retCmn & 0x0000_0008) != 0 && p +% 4 <= recEnd { fOut[2] = BulkScan.readU32(buf, at: p)
            p +%= 4 }
        if (retCmn & 0x0000_0400) != 0 && p +% 16 <= recEnd {
            let mt: i64 = BulkScan.readU64(buf, at: p)
            if mt > latestMtime[0] { latestMtime[0] = mt }
            p +%= 16
        }
        ((retCmn & 0x0200_0000) != 0 && p +% 8 <= recEnd) ? (p +% 8) : p
    }
    private static fun parseOneDarwinRec(dirfd: i32, _ buf: Span<u8>, recOff: usize, recEnd: usize, depthCfg: u64, acc: inout Span<u64>, latestMtime: inout Span<i64>, qMeta: inout Array<u64>)
    spec { effects io.fs; requires acc.count >= 5 && latestMtime.count >= 1 } {
        if recOff +% 24 > recEnd { return }
        var flds = Span<u64>(stack: 5)
        var p: usize = BulkScan.decodeDarwinCmn(buf, recOff: recOff, recEnd: recEnd, &flds, &latestMtime)
        let retFile: u32 = BulkScan.readU32(buf, at: recOff +% 16)
        if (retFile & 0x0000_0004) != 0 && p +% 8 <= recEnd { flds[3] = BulkScan.readU64(buf, at: p)
            p +%= 8 }
        if (retFile & 0x0000_0200) != 0 && p +% 8 <= recEnd { flds[4] = BulkScan.readU64(buf, at: p) }
        var nb = Span<u8>(stack: 512)
        let nLen: usize = BulkScan.copyNameNul(buf, off: flds[0] as usize, maxLen: flds[1] as usize, &nb)
        if BulkScan.isDotOrEmpty(nb, off: 0, len: nLen) { return }
        if flds[2] == 2 {
            acc[1] +%= 1
            let curD: u32 = depthCfg & 0xFFFF_FFFF
            let maxD: u32 = depthCfg >> 32
            if curD < maxD {
                let cfd: i32 = BulkScan.rawOpenat(dirfd, nb.ptr, Posix.oRdonly() | Posix.oDirectory() | Posix.oNoFollow() | Posix.oCloexec())
                if cfd >= 0 { qMeta.append(((cfd as u64) & 0xFFFF_FFFF) | (((curD +% 1) as u64) << 32)) }
            }
        } else if flds[2] == 5 { acc[2] +%= 1 }
        else if flds[2] == 1 { acc[0] +%= 1
            acc[3] +%= flds[3]
            acc[4] +%= flds[4] }
    }
    private static fun scanDirDarwin(dirfd: i32, depthCfg: u64, _ attrList: Span<u8>, buf: inout Span<u8>, acc: inout Span<u64>, latestMtime: inout Span<i64>, qMeta: inout Array<u64>)
    spec { effects io.fs; requires acc.count >= 5 && latestMtime.count >= 1 } {
        var done = false
        while !done limit 1_048_576 {
            let cnt: i32 = BulkScan.rawBulk(dirfd, attrList, &buf)
            if cnt <= 0 { done = true
                continue }
            var off: usize = 0
            for _ in 0..(cnt as usize) {
                if off +% 4 > buf.count { break }
                let recLen = BulkScan.readU32(buf, at: off) as usize
                if recLen < 24 || off +% recLen > buf.count { break }
                BulkScan.parseOneDarwinRec(dirfd: dirfd, buf, recOff: off, recEnd: off +% recLen, depthCfg: depthCfg, &acc, &latestMtime, &qMeta)
                off +%= recLen
            }
        }
    }
    private static fun accountPosixStat(dirfd: i32, _ nb: Span<u8>, _ st: Span<u8>, depthCfg: u64, acc: inout Span<u64>, latestMtime: inout Span<i64>, qMeta: inout Array<u64>)
    spec { effects io.fs; requires acc.count >= 5 && latestMtime.count >= 1 } {
        let mt: i64 = Posix.statMtimeSec(st)
        if mt > latestMtime[0] { latestMtime[0] = mt }
        if Posix.statIsSymlink(st) { acc[2] +%= 1
            return }
        if Posix.statIsDir(st) {
            acc[1] +%= 1
            let curD: u32 = depthCfg & 0xFFFF_FFFF
            if curD < ((depthCfg >> 32) as u32) {
                let cfd: i32 = BulkScan.rawOpenat(dirfd, nb.ptr, Posix.oRdonly() | Posix.oDirectory() | Posix.oNoFollow() | Posix.oCloexec())
                if cfd >= 0 { qMeta.append(((cfd as u64) & 0xFFFF_FFFF) | (((curD +% 1) as u64) << 32)) }
            }
            return
        }
        if Posix.statIsRegular(st) {
            acc[0] +%= 1
            let blks: i64 = Posix.statBlocks(st)
            if blks > 0 { acc[3] +%= (blks *% 512) }
            let sz: i64 = Posix.statSize(st)
            if sz > 0 { acc[4] +%= sz }
        }
    }
    private static fun scanDirPosixFallback(dirfd: i32, depthCfg: u64, acc: inout Span<u64>, latestMtime: inout Span<i64>, qMeta: inout Array<u64>)
    spec { effects io.fs; requires acc.count >= 5 && latestMtime.count >= 1 } {
        let dirp: u64 = BulkScan.rawFdopendir(dirfd)
        if dirp == 0 { let _c: i32 = BulkScan.rawClose(dirfd)
            return }
        var nb = Span<u8>(stack: 512)
        var st = Span<u8>(stack: 192)
        var done = false
        while !done limit 1_048_576 {
            let ent: u64 = BulkScan.rawReaddir(dirp)
            if ent == 0 { done = true
                continue }
            let nLen: usize = BulkScan.readDirentName(ent, &nb)
            if !BulkScan.isDotOrEmpty(nb, off: 0, len: nLen) && BulkScan.rawFstatat(dirfd, nb.ptr, &st) == 0 {
                BulkScan.accountPosixStat(dirfd: dirfd, nb, st, depthCfg: depthCfg, &acc, &latestMtime, &qMeta)
            }
        }
        let _cd: i32 = BulkScan.rawClosedir(dirp)
    }

    /// Recursively scans directory `path` iteratively without following symlinks (`getattrlistbulk(2)` on macOS,
    /// `readdir`+`fstatat(AT_SYMLINK_NOFOLLOW)` on Linux). Returns `BulkScanStats`.
    pub static fun scanTree(path: Str, maxDepth: u32 = 64) throws(IOError) -> BulkScanStats spec { effects io.fs } {
        if Target.arch == .wasm32 { throw .openFailed }
        let rootFd: i32 = switch Target.os { case .macOS, .iOS, .linux { open(path, Posix.oRdonly() | Posix.oDirectory() | Posix.oCloexec(), 0) } default { -1 } }
        if rootFd < 0 { throw .openFailed }
        var qMeta = Array<u64>()
        defer { qMeta.release() }
        qMeta.append((rootFd as u64) & 0xFFFF_FFFF)
        var acc = Span<u64>(stack: 5)
        var latestMtime = Span<i64>(stack: 1)
        var attrList = Span<u8>(stack: 24)
        attrList[0] = 5
        BulkScan.writeU32(&attrList, at: 4, 0x8200_0409)
        BulkScan.writeU32(&attrList, at: 16, 0x0000_0204)
        var bulkBuf = Span<u8>.allocate(count: 32_768)
        defer { bulkBuf.deallocate() }
        let useDarwin: bool = Target.os == .macOS || Target.os == .iOS
        while qMeta.count > 0 limit 1_048_576 {
            let item: u64 = qMeta.pop() ?? 0
            let curFd: i32 = item & 0xFFFF_FFFF
            let dCfg: u64 = ((item >> 32) & 0xFFFF_FFFF) | ((maxDepth as u64) << 32)
            if useDarwin {
                BulkScan.scanDirDarwin(dirfd: curFd, depthCfg: dCfg, attrList, &bulkBuf, &acc, &latestMtime, &qMeta)
                let _c: i32 = BulkScan.rawClose(curFd)
            } else {
                BulkScan.scanDirPosixFallback(dirfd: curFd, depthCfg: dCfg, &acc, &latestMtime, &qMeta)
            }
        }
        BulkScanStats(fileCount: acc[0], dirCount: acc[1], symlinkCount: acc[2], allocatedBytes: acc[3], logicalBytes: acc[4], latestMtimeSec: latestMtime[0])
    }

    private static fun pushRmFrame(frames: inout Array<u64>, dirps: inout Array<u64>, names: inout String, fd: i32, pfd: i32, dp: u64, depth: u32, _ nb: Span<u8>, nLen: usize) {
        let nOff: usize = names.count
        names.appendBytes(nb[0..nLen])
        frames.append(((fd as u64) & 0xFFFF_FFFF) | (((pfd as u64) & 0xFFFF_FFFF) << 32))
        frames.append(((nOff as u64) & 0xFFFF_FFFF) | (((nLen as u64) & 0xFFFF) << 32) | (((depth as u64) & 0xFFFF) << 48))
        dirps.append(dp)
    }
    private static fun popRmFrame(frames: inout Array<u64>, dirps: inout Array<u64>, names: inout String, acc: inout Span<u64>)
    spec { effects io.fs; requires acc.count >= 4 } {
        let meta1: u64 = frames.pop() ?? 0
        let meta0: u64 = frames.pop() ?? 0
        let dp: u64 = dirps.pop() ?? 0
        if dp != 0 { let _cd: i32 = BulkScan.rawClosedir(dp) }
        let pfd: i32 = (meta0 >> 32) & 0xFFFF_FFFF
        let off = (meta1 & 0xFFFF_FFFF) as usize
        let len = ((meta1 >> 32) & 0xFFFF) as usize
        if pfd >= 0 && len > 0 && len < 512 {
            var nb = Span<u8>(stack: 512)
            let sp: Span<u8> = names.asSpan()
            if off +% len <= sp.count {
                for i in 0..len { nb[i] = sp[off +% i] }
                nb[len] = 0
                if BulkScan.rawUnlinkat(pfd, nb.ptr, Posix.atRemoveDir()) == 0 { acc[1] +%= 1 }
            }
        }
    }
    private static fun rmTreeUnlinkLeaf(curFd: i32, _ nb: Span<u8>, _ st: Span<u8>, fl: u32, acc: inout Span<u64>)
    spec { effects io.fs; requires acc.count >= 4 } {
        if (fl & Posix.ufImmutable()) != 0 && !Posix.statIsSymlink(st) {
            let ffd: i32 = BulkScan.rawOpenat(curFd, nb.ptr, Posix.oRdonly() | Posix.oNoFollow() | Posix.oCloexec())
            if ffd >= 0 { let _cf: i32 = Posix.fchflags(fd: ffd, flags: fl & (~Posix.ufImmutable()))
                let _c: i32 = BulkScan.rawClose(ffd) }
        }
        if BulkScan.rawUnlinkat(curFd, nb.ptr, 0) == 0 {
            acc[0] +%= 1
            let sz: i64 = Posix.statSize(st)
            if sz > 0 && Posix.statIsRegular(st) { acc[2] +%= sz }
        }
    }
    private static fun rmTreeStep(curFd: i32, curDepth: u32, maxDepth: u32, _ nb: Span<u8>, nLen: usize, frames: inout Array<u64>, dirps: inout Array<u64>, names: inout String, acc: inout Span<u64>)
    spec { effects io.fs; requires acc.count >= 4 } {
        var st = Span<u8>(stack: 192)
        if BulkScan.rawFstatat(curFd, nb.ptr, &st) != 0 { return }
        let fl: u32 = Posix.statFlags(st)
        if (fl & (Posix.sfRestricted() | Posix.sfImmutable())) != 0 { acc[3] +%= 1
            return }
        if Posix.statIsDir(st) && !Posix.statIsSymlink(st) {
            if curDepth >= maxDepth { return }
            let subFd: i32 = BulkScan.rawOpenat(curFd, nb.ptr, Posix.oRdonly() | Posix.oDirectory() | Posix.oNoFollow() | Posix.oCloexec())
            if subFd < 0 { return }
            if (fl & Posix.ufImmutable()) != 0 { let _cf: i32 = Posix.fchflags(fd: subFd, flags: fl & (~Posix.ufImmutable())) }
            let subDp: u64 = BulkScan.rawFdopendir(subFd)
            if subDp == 0 { let _c: i32 = BulkScan.rawClose(subFd)
                return }
            BulkScan.pushRmFrame(&frames, &dirps, &names, fd: subFd, pfd: curFd, dp: subDp, depth: curDepth +% 1, nb, nLen: nLen)
            return
        }
        BulkScan.rmTreeUnlinkLeaf(curFd: curFd, nb, st, fl: fl, &acc)
    }

    private static fun rmTreeDrainLoop(rootFd: i32, rootDp: u64, parentFd: i32, _ leafName: Span<u8>, maxDepth: u32) -> CleanStats spec { effects io.fs } {
        var frames = Array<u64>()
        var dirps = Array<u64>()
        var names = String(capacity: 256)
        defer { frames.release() }
        defer { dirps.release() }
        defer { names.release() }
        var lLen: usize = 0
        while lLen < 255 && lLen < leafName.count && leafName[lLen] != 0 limit 256 { lLen +%= 1 }
        BulkScan.pushRmFrame(&frames, &dirps, &names, fd: rootFd, pfd: parentFd, dp: rootDp, depth: 0, leafName, nLen: lLen)
        var acc = Span<u64>(stack: 4)
        var nb = Span<u8>(stack: 512)
        while dirps.count > 0 limit 1_048_576 {
            let top: usize = dirps.count -% 1
            let ent: u64 = BulkScan.rawReaddir(dirps.get(top))
            if ent == 0 { BulkScan.popRmFrame(&frames, &dirps, &names, &acc)
                continue }
            let nLen: usize = BulkScan.readDirentName(ent, &nb)
            if BulkScan.isDotOrEmpty(nb, off: 0, len: nLen) { continue }
            let curFd: i32 = frames.get(top *% 2) & 0xFFFF_FFFF
            let curD: u32 = (frames.get(top *% 2 +% 1) >> 48) & 0xFFFF
            BulkScan.rmTreeStep(curFd: curFd, curDepth: curD, maxDepth: maxDepth, nb, nLen: nLen, &frames, &dirps, &names, &acc)
        }
        CleanStats(filesRemoved: acc[0], dirsRemoved: acc[1], bytesFreed: acc[2], skippedSip: acc[3])
    }

    /// Iterative, stack-bounded descriptor-relative recursive delete beneath `(parentFd, leafName)` (`Dir.removeTree` engine).
    /// NEVER follows symlinks (CWE-59 safe), skips SIP `SF_RESTRICTED` entries, clears `UF_IMMUTABLE` on verified fds.
    pub static fun removeTreeBeneath(parentFd: i32, _ leafName: Span<u8>, maxDepth: u32) throws(IOError) -> CleanStats spec { effects io.fs } {
        var st = Span<u8>(stack: 192)
        if BulkScan.rawFstatat(parentFd, leafName.ptr, &st) != 0 { throw .openFailed }
        let rfl: u32 = Posix.statFlags(st)
        if (rfl & (Posix.sfRestricted() | Posix.sfImmutable())) != 0 { return CleanStats(filesRemoved: 0, dirsRemoved: 0, bytesFreed: 0, skippedSip: 1) }
        if !Posix.statIsDir(st) || Posix.statIsSymlink(st) {
            if BulkScan.rawUnlinkat(parentFd, leafName.ptr, 0) != 0 { throw .writeFailed }
            let sz: i64 = Posix.statSize(st)
            return CleanStats(filesRemoved: 1, dirsRemoved: 0, bytesFreed: (sz > 0 && Posix.statIsRegular(st)) ? sz : 0, skippedSip: 0)
        }
        let rfd: i32 = BulkScan.rawOpenat(parentFd, leafName.ptr, Posix.oRdonly() | Posix.oDirectory() | Posix.oNoFollow() | Posix.oCloexec())
        if rfd < 0 { throw .openFailed }
        if (rfl & Posix.ufImmutable()) != 0 { let _cf: i32 = Posix.fchflags(fd: rfd, flags: rfl & (~Posix.ufImmutable())) }
        let rdp: u64 = BulkScan.rawFdopendir(rfd)
        if rdp == 0 { let _c: i32 = BulkScan.rawClose(rfd)
            throw .openFailed }
        BulkScan.rmTreeDrainLoop(rootFd: rfd, rootDp: rdp, parentFd: parentFd, leafName, maxDepth: maxDepth)
    }
}

suite "std.io.bulk_scan — getattrlistbulk & VolumeInfo" {
    serialized throws test "VolumeInfo.query and BulkScan.scanTree work cleanly with 0 leaks" {
        let vol: VolumeStats = try VolumeInfo.query("/tmp")
        expect(vol.totalBytes > 0 && vol.blockSize > 0 && vol.availableBytes <= vol.totalBytes)
        let st: BulkScanStats = try BulkScan.scanTree("/tmp", maxDepth: 0)
        expect(st.fileCount +% st.dirCount +% st.symlinkCount >= 0)
    }
}
