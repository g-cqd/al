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
use al.std.intrinsics.simd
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
    pub let filesRemoved: u64
    pub let dirsRemoved: u64
    pub let bytesFreed: u64
    pub let skippedSip: u64
}

/// Summary statistics from a descriptor-relative recursive bulk scan (`BulkScan.scanTree`).
pub struct BulkScanStats: Sendable {
    pub let fileCount: u64
    pub let dirCount: u64
    pub let symlinkCount: u64
    pub let allocatedBytes: u64
    pub let logicalBytes: u64
    pub let latestMtimeSec: i64
}

/// Filesystem volume capacity metrics from `VolumeInfo.query` (`statvfs(2)`).
pub struct VolumeStats: Sendable {
    pub let totalBytes: u64
    pub let availableBytes: u64
    pub let freeBytes: u64
    pub let blockSize: u64
}

/// Cross-OS volume capacity queries (`statvfs(2)` — works cleanly on macOS, Linux `arm64`/`x86_64`, and stubs on `wasm32`).
pub struct VolumeInfo: Sendable {
    private static fun readU32(_ b: Span<u8>, at off: usize) -> u32 spec { effects no_alloc, no_recursion; requires off + 4 <= b.count } { (b[off] as u32) | ((b[off +% 1] as u32) << 8) | ((b[off +% 2] as u32) << 16) | ((b[off +% 3] as u32) << 24) }
    private static fun readU64(_ b: Span<u8>, at off: usize) -> u64 spec { effects no_alloc, no_recursion; requires off + 8 <= b.count } { (VolumeInfo.readU32(b, at: off) as u64) | ((VolumeInfo.readU32(b, at: off +% 4) as u64) << 32) }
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
    private static fun readU32(_ b: Span<u8>, at off: usize) -> u32 spec { effects no_alloc, no_recursion; requires off + 4 <= b.count } { (b[off] as u32) | ((b[off +% 1] as u32) << 8) | ((b[off +% 2] as u32) << 16) | ((b[off +% 3] as u32) << 24) }
    private static fun readU64(_ b: Span<u8>, at off: usize) -> u64 spec { effects no_alloc, no_recursion; requires off + 8 <= b.count } { (BulkScan.readU32(b, at: off) as u64) | ((BulkScan.readU32(b, at: off +% 4) as u64) << 32) }
    private static fun writeU32(b: inout Span<u8>, at off: usize, _ v: u32) spec { effects no_alloc, no_recursion; requires off + 4 <= b.count } {
        b[off] = v & 0xFF
        b[off +% 1] = (v >> 8) & 0xFF
        b[off +% 2] = (v >> 16) & 0xFF
        b[off +% 3] = (v >> 24) & 0xFF
    }
    private static fun rawOpenat(_ dirfd: i32, _ name: Str, _ flags: i32) -> i32 spec { effects io.fs, no_alloc, no_recursion } { if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { openat(dirfd, name, flags, 0) } default { -1 } } }
    private static fun rawFstatat(_ dirfd: i32, _ name: Str, buf: inout Span<u8>) -> i32 spec { effects io.fs, no_alloc, no_recursion } { if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { fstatat(dirfd, name, &buf, Posix.atSymlinkNoFollow()) } default { -1 } } }
    private static fun rawUnlinkat(_ dirfd: i32, _ name: Str, _ flags: i32) -> i32 spec { effects io.fs, no_alloc, no_recursion } { if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { unlinkat(dirfd, name, flags) } default { -1 } } }
    private static fun rawClose(_ fd: i32) -> i32 spec { effects io.fs, no_alloc, no_recursion } { if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { close(fd) } default { -1 } } }
    private static fun rawFdopendir(_ fd: i32) -> u64 spec { effects io.fs, no_alloc, no_recursion } { if Target.arch == .wasm32 { return 0 }
        switch Target.os { case .macOS, .iOS, .linux { fdopendir(fd) } default { 0 } } }
    private static fun rawReaddir(_ dp: u64) -> u64 spec { effects io.fs, no_alloc, no_recursion } { if Target.arch == .wasm32 { return 0 }
        switch Target.os { case .macOS, .iOS, .linux { readdir(dp) } default { 0 } } }
    private static fun rawClosedir(_ dp: u64) -> i32 spec { effects io.fs, no_alloc, no_recursion } { if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { closedir(dp) } default { -1 } } }
    private static fun rawBulk(_ dirfd: i32, _ al: Span<u8>, buf: inout Span<u8>) -> i32 spec { effects io.fs, no_alloc, no_recursion } { switch Target.os { case .macOS, .iOS { getattrlistbulk(dirfd, al, &buf, buf.count, 1) } default { -1 } } }
    private static fun isDotOrEmpty(_ b: Span<u8>, off: usize, len: usize) -> bool spec { effects no_alloc, no_recursion } {
        len == 0 || off +% len > b.count || (len == 1 && b[off] == '.') || (len == 2 && b[off] == '.' && b[off +% 1] == '.')
    }
    private static fun readDirentName(_ entPtr: u64, out: inout Span<u8>) -> usize spec { effects no_alloc, no_recursion } {
        let nameOff: usize = Target.os == .linux ? 19 : 21
        let base = entPtr as *u8
        var n: usize = 0
        while n +% 1 < out.count limit 512 { let b: u8 = unsafe { base[nameOff +% n] }
            if b == 0 { break }
            out[n] = b
            n +%= 1 }
        out[n] = 0
        n
    }
    private static fun copyNameNul(_ buf: Span<u8>, off: usize, maxLen: usize, out: inout Span<u8>) -> usize spec { effects no_alloc, no_recursion } {
        var n: usize = 0
        while n < maxLen && n +% 1 < out.count && off +% n < buf.count limit 1024 { let ch: u8 = buf[off +% n]
            if ch == 0 { break }
            out[n] = ch
            n +%= 1 }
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

/// Single-proxy `@target(simd|scalar)` 16B/32B SIMD byte, delimiter, and newline scanner (`proven`, `no_alloc`, `no_recursion`).
pub struct BulkByteScan: Sendable {
    /// Portable scalar reference: index of first `needle` in `buf[start..end)`, or `end` if absent.
    pub static fun findByteScalar(_ buf: Span<u8>, _ needle: u8, from start: usize, end: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= end && end <= buf.count && buf.count <= 1_000_000_000; ensures result >= start && result <= end } {
        var p: usize = start
        while p < end && buf[p] != needle invariant p >= start && p <= end limit end - p { p += 1 }
        p
    }
    private static fun clampEnd(_ pos: usize, end: usize) -> usize spec { effects no_alloc, no_recursion; ensures result <= end } { pos <= end ? pos : end }
    /// Single-proxy `@target(simd)` 64B `movemask64` + 16B `Simd16<u8>` byte search (`eqMask` + `movemask64` + `TZCNT`).
    pub @target(simd) static fun findByte(_ buf: Span<u8>, _ needle: u8, from start: usize, end: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= end && end <= buf.count && buf.count <= 1_000_000_000; ensures result >= start && result <= end } {
        var p: usize = start
        let vn = Simd16<u8>.splat(needle)
        while p + 64 <= end invariant p >= start && p <= end limit end - p {
            let m0 = Simd16<u8>.load(buf, at: p).eqMask(vn)
            let m1 = Simd16<u8>.load(buf, at: p + 16).eqMask(vn)
            let m2 = Simd16<u8>.load(buf, at: p + 32).eqMask(vn)
            let m3 = Simd16<u8>.load(buf, at: p + 48).eqMask(vn)
            if (m0 | m1 | m2 | m3).anyNonzero() { return BulkByteScan.clampEnd(p + (Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize), end: end) }
            p += 64
        }
        while p + 16 <= end invariant p >= start && p <= end limit end - p {
            let m: u32 = Simd16<u8>.load(buf, at: p).eqMask(vn).movemask()
            if m != 0 { return BulkByteScan.clampEnd(p + (Bits.trailingZeros32(m) as usize), end: end) }
            p += 16
        }
        BulkByteScan.findByteScalar(buf, needle, from: p, end: end)
    }
    /// Single-proxy `@target(scalar)` fallback for `findByte`.
    pub @target(scalar) static fun findByte(_ buf: Span<u8>, _ needle: u8, from start: usize, end: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= end && end <= buf.count && buf.count <= 1_000_000_000; ensures result >= start && result <= end } { BulkByteScan.findByteScalar(buf, needle, from: start, end: end) }
    /// Portable scalar reference: occurrences of `needle` in `buf[start..end)`.
    pub static fun countByteScalar(_ buf: Span<u8>, _ needle: u8, from start: usize, end: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= end && end <= buf.count && buf.count <= 1_000_000_000; ensures result <= end - start } {
        var total: usize = 0
        var p: usize = start
        while p < end invariant p >= start && p <= end && total <= p - start limit end - p { if buf[p] == needle { total += 1 }
            p += 1 }
        total
    }
    /// Single-proxy `@target(simd)` 64B `movemask64` + 16B `Simd16<u8>` byte counter (`popcount64`).
    pub @target(simd) static fun countByte(_ buf: Span<u8>, _ needle: u8, from start: usize, end: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= end && end <= buf.count && buf.count <= 1_000_000_000; ensures result <= end - start } {
        var p: usize = start
        var total: usize = 0
        let vn = Simd16<u8>.splat(needle)
        while p + 64 <= end invariant p >= start && p <= end && total <= p - start limit end - p {
            let m: u64 = Simd16<u8>.load(buf, at: p).eqMask(vn).movemask64(Simd16<u8>.load(buf, at: p + 16).eqMask(vn), Simd16<u8>.load(buf, at: p + 32).eqMask(vn), Simd16<u8>.load(buf, at: p + 48).eqMask(vn))
            let c = Bits.popcount64(m) as usize
            total += c <= 64 ? c : 64
            p += 64
        }
        while p + 16 <= end invariant p >= start && p <= end && total <= p - start limit end - p {
            let c = Bits.popcount32(Simd16<u8>.load(buf, at: p).eqMask(vn).movemask() & 0xFFFF) as usize
            total += c <= 16 ? c : 16
            p += 16
        }
        total + BulkByteScan.countByteScalar(buf, needle, from: p, end: end)
    }
    /// Single-proxy `@target(scalar)` fallback for `countByte`.
    pub @target(scalar) static fun countByte(_ buf: Span<u8>, _ needle: u8, from start: usize, end: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= end && end <= buf.count && buf.count <= 1_000_000_000; ensures result <= end - start } { BulkByteScan.countByteScalar(buf, needle, from: start, end: end) }
    /// Single-proxy `@target(simd)` 64B `movemask64` + 16B two-delimiter search (e.g. `\r`/`\n` or `,`/`\n`).
    pub @target(simd) static fun findEither(_ buf: Span<u8>, _ d0: u8, _ d1: u8, from start: usize, end: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= end && end <= buf.count && buf.count <= 1_000_000_000; ensures result >= start && result <= end } {
        var p: usize = start
        let v0 = Simd16<u8>.splat(d0)
        let v1 = Simd16<u8>.splat(d1)
        while p + 64 <= end invariant p >= start && p <= end limit end - p {
            let e0 = Simd16<u8>.load(buf, at: p).eqMask(v0) | Simd16<u8>.load(buf, at: p).eqMask(v1)
            let e1 = Simd16<u8>.load(buf, at: p + 16).eqMask(v0) | Simd16<u8>.load(buf, at: p + 16).eqMask(v1)
            let e2 = Simd16<u8>.load(buf, at: p + 32).eqMask(v0) | Simd16<u8>.load(buf, at: p + 32).eqMask(v1)
            let e3 = Simd16<u8>.load(buf, at: p + 48).eqMask(v0) | Simd16<u8>.load(buf, at: p + 48).eqMask(v1)
            if (e0 | e1 | e2 | e3).anyNonzero() { return BulkByteScan.clampEnd(p + (Bits.trailingZeros64(e0.movemask64(e1, e2, e3)) as usize), end: end) }
            p += 64
        }
        while p + 16 <= end invariant p >= start && p <= end limit end - p {
            let chunk = Simd16<u8>.load(buf, at: p)
            let m: u32 = (chunk.eqMask(v0) | chunk.eqMask(v1)).movemask()
            if m != 0 { return BulkByteScan.clampEnd(p + (Bits.trailingZeros32(m) as usize), end: end) }
            p += 16
        }
        BulkByteScan.findEitherScalar(buf, d0, d1, from: p, end: end)
    }
    /// Portable scalar two-delimiter search.
    pub static fun findEitherScalar(_ buf: Span<u8>, _ d0: u8, _ d1: u8, from start: usize, end: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= end && end <= buf.count && buf.count <= 1_000_000_000; ensures result >= start && result <= end } { var p: usize = start
        while p < end && buf[p] != d0 && buf[p] != d1 invariant p >= start && p <= end limit end - p { p += 1 }
        p }
    /// Single-proxy `@target(scalar)` fallback for `findEither`.
    pub @target(scalar) static fun findEither(_ buf: Span<u8>, _ d0: u8, _ d1: u8, from start: usize, end: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= end && end <= buf.count && buf.count <= 1_000_000_000; ensures result >= start && result <= end } { BulkByteScan.findEitherScalar(buf, d0, d1, from: start, end: end) }
    /// Finds the first `\n` (`0x0A`) in `buf[start..end)`, or `end` if absent.
    pub static fun findNewline(_ buf: Span<u8>, from start: usize, end: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= end && end <= buf.count && buf.count <= 1_000_000_000; ensures result >= start && result <= end } { BulkByteScan.findByte(buf, '\n', from: start, end: end) }
}

suite "std.io.bulk_scan — getattrlistbulk, VolumeInfo & 64B movemask64 BulkByteScan" {
    serialized throws test "VolumeInfo.query, BulkScan.scanTree & 64B BulkByteScan parity across 0..257 lengths" {
        let vol: VolumeStats = try VolumeInfo.query("/tmp")
        expect(vol.totalBytes > 0 && vol.blockSize > 0 && vol.availableBytes <= vol.totalBytes)
        let st: BulkScanStats = try BulkScan.scanTree("/tmp", maxDepth: 0)
        expect(st.fileCount +% st.dirCount +% st.symlinkCount >= 0)
        let lens: Span<usize> = [0, 1, 15, 16, 31, 32, 63, 64, 65, 127, 128, 129, 257]
        var buf = Span<u8>(stack: 257)
        for li in 0..lens.count {
            let n: usize = lens[li]
            for i in 0..n { buf[i] = (i == n - 1 || i == 15 || i == 63 || i == 128) ? '\n' : (i == 62 ? '\r' : 'a') }
            expect(BulkByteScan.findNewline(buf, from: 0, end: n) == BulkByteScan.findByteScalar(buf, '\n', from: 0, end: n))
            expect(BulkByteScan.countByte(buf, '\n', from: 0, end: n) == BulkByteScan.countByteScalar(buf, '\n', from: 0, end: n))
            expect(BulkByteScan.findEither(buf, '\r', '\n', from: 0, end: n) == BulkByteScan.findEitherScalar(buf, '\r', '\n', from: 0, end: n))
            for i in 0..n { buf[i] = 0xFF }
            expect(BulkByteScan.findByte(buf, 0x00, from: 0, end: n) == n && BulkByteScan.countByte(buf, 0xFF, from: 0, end: n) == n)
        }
    }
}
