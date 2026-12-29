/// Capability-anchored `linear struct Dir` (`openat(O_NOFOLLOW)` / Linux `openat2(RESOLVE_BENEATH)`),
/// cycle-safe directory listing/walking (`FS.listDir`, `FS.walk`), and zero-copy `FS.copyFile`
/// (`clonefile(2)` on macOS APFS / `copy_file_range(2)` on Linux, with safe buffered fallback).
///
/// ```al
/// let tmp: Dir = try Dir.open("/tmp")
/// expect(tmp.rawFileDescriptor >= 0)
/// ```
proven mod al.std.io.dir

use al.std.collections.array
use al.std.core.protocols
use al.std.io.bulk_scan
use al.std.io.file
use al.std.io.path
use al.std.io.posix
use al.std.text.glob
use al.std.text.string
@target(posix)
extern "C" {
    fun open(_ path: Str, _ flags: i32, _ mode: u32) -> i32
    fun openat(_ dirfd: i32, _ path: Str, _ flags: i32, _ mode: u32) -> i32
    fun mkdirat(_ dirfd: i32, _ path: Str, _ mode: u32) -> i32
    fun unlinkat(_ dirfd: i32, _ path: Str, _ flags: i32) -> i32
    fun renameat(_ oldfd: i32, _ oldPath: Str, _ newfd: i32, _ newPath: Str) -> i32
    fun mkdir(_ path: Str, _ mode: u32) -> i32
    fun rmdir(_ path: Str) -> i32
    fun unlink(_ path: Str) -> i32
    fun rename(_ from: Str, _ to: Str) -> i32
    fun read(_ fd: i32, buf: inout Span<u8>, _ len: usize) -> i64
    fun write(_ fd: i32, _ buf: Span<u8>, _ len: usize) -> i64
    fun close(_ fd: i32) -> i32
    fun fstat(_ fd: i32, buf: inout Span<u8>) -> i32
    fun fstatat(_ dirfd: i32, _ path: Str, buf: inout Span<u8>, _ flags: i32) -> i32
    fun lstat(_ path: Str, buf: inout Span<u8>) -> i32
    fun fdopendir(_ fd: i32) -> u64
    fun readdir(_ dirp: u64) -> u64
    fun closedir(_ dirp: u64) -> i32
}
@target(macos)
extern "C" { fun clonefile(_ src: Str, _ dst: Str, _ flags: u32) -> i32 }
@target(linux)
extern "C" {
    fun copy_file_range(_ fdIn: i32, _ offIn: u64, _ fdOut: i32, _ offOut: u64, _ len: usize, _ flags: u32) -> i64
}
/// Capability-anchored linear POSIX directory handle — every relative operation is confined strictly
/// beneath `self.fd` (rejects `..`, absolute paths, NUL bytes, and symlinks via `openat2`/`openat(O_NOFOLLOW)`).
pub linear struct Dir: Releasable {
    let fd: i32
    /// Underlying open POSIX directory file descriptor (`>= 0`).
    pub var rawFileDescriptor: i32 spec { ensures result == self.fd } { self.fd }
    private static fun rawOpenat(_ dirfd: i32, _ path: Str, _ flags: i32, _ mode: u32) -> i32 spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { openat(dirfd, path, flags, mode) } default { -1 } }
    }
    private static fun rawOpenat2Linux(_ dirfd: i32, _ rel: Str, flags: i32, mode: u32) -> i32 spec { effects io.fs, no_alloc, no_recursion } {
        if Target.os != .linux { return -2 }
        var how = Span<u64>(stack: 3)
        how[0] = (flags | Posix.oCloexec()) as u64
        how[1] = mode as u64
        how[2] = 0x0E
        Posix.linuxSyscall(437, a1: dirfd as i64, a2: (rel as u64) as i64, a3: (how.rawPtr as u64) as i64, a4: 24) as i32
    }
    private static fun copySegmentNul(_ src: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>) -> bool spec { effects no_alloc, no_recursion } {
        let n: usize = hi -% lo
        if n == 0 || n >= out.count { return false }
        for i in 0..n { if src[lo +% i] == 0 { return false }
            out[i] = src[lo +% i] }
        out[n] = 0
        true
    }
    private static fun trimTrailingSlashes(_ rel: Span<u8>, lim: usize) -> usize spec { effects no_alloc, no_recursion } {
        var end: usize = lim <= rel.count ? lim : rel.count
        while end > 0 && rel[end -% 1] == '/' limit 4096 { end -%= 1 }
        end
    }
    private static fun openStepFd(curFd: i32, _ rel: Span<u8>, lo: usize, hi: usize, isLast: bool, dirF: i32, leafF: i32, mode: u32) -> i32 spec { effects io.fs, no_alloc, no_recursion } {
        var segBuf = Span<u8>(stack: 256)
        Dir.copySegmentNul(rel, lo: lo, hi: hi, &segBuf) ? Dir.rawOpenat(curFd, segBuf.ptr, isLast ? leafF : dirF, isLast ? mode : 0) : -1
    }
    private fun openBeneathWalk(_ rel: Span<u8>, flags: i32, mode: u32) -> i32 spec { effects io.fs, no_alloc, no_recursion } {
        let end: usize = Dir.trimTrailingSlashes(rel, lim: rel.count)
        if end == 0 { return -1 }
        var curFd: i32 = self.fd
        var ownCur = false
        var segLo: usize = 0
        let dirF: i32 = Posix.oRdonly() | Posix.oDirectory() | Posix.oNoFollow() | Posix.oCloexec()
        let leafF: i32 = flags | Posix.oNoFollow() | Posix.oCloexec()
        for i in 0..(end +% 1) {
            if i < end && rel[i] != '/' { continue }
            if i == segLo { segLo = i +% 1
                continue }
            let isLast: bool = i == end
            let nextFd: i32 = Dir.openStepFd(curFd: curFd, rel, lo: segLo, hi: i, isLast: isLast, dirF: dirF, leafF: leafF, mode: mode)
            if ownCur { let _c: i32 = FS.rawClose(curFd) }
            if nextFd < 0 || isLast { return nextFd }
            curFd = nextFd
            ownCur = true
            segLo = i +% 1
        }
        if ownCur { let _c: i32 = FS.rawClose(curFd) }
        -1
    }
    private fun openBeneathFd(_ rel: Span<u8>, flags: i32, mode: u32) -> i32 spec { effects io.fs, no_alloc, no_recursion } {
        let end: usize = Dir.trimTrailingSlashes(rel, lim: rel.count)
        if end == 0 || end >= 4095 || !Path.isSafeRelative(rel, len: end) { return -1 }
        if Target.os == .linux {
            var fullBuf = Span<u8>(stack: 4096)
            if !Dir.copySegmentNul(rel, lo: 0, hi: end, &fullBuf) { return -1 }
            let r2: i32 = Dir.rawOpenat2Linux(self.fd, fullBuf.ptr, flags: flags, mode: mode)
            if r2 >= 0 || Posix.lastErrno() != 38 { return r2 }
        }
        self.openBeneathWalk(rel[0..end], flags: flags, mode: mode)
    }
    private fun resolveParentAndLeaf(_ rel: Span<u8>, leafOut: inout Span<u8>, ownFdOut: inout Span<u8>) throws(IOError) -> i32 spec { effects io.fs, no_alloc, no_recursion; requires ownFdOut.count >= 1 } {
        let end: usize = Dir.trimTrailingSlashes(rel, lim: rel.count)
        if end == 0 || end >= 4095 || !Path.isSafeRelative(rel, len: end) { throw .openFailed }
        var lastSlash: usize = end
        for i in 0..end { if rel[i] == '/' { lastSlash = i } }
        if lastSlash == end { if !Dir.copySegmentNul(rel, lo: 0, hi: end, &leafOut) { throw .openFailed }
            ownFdOut[0] = 0
            return self.fd }
        let pfd: i32 = Dir.copySegmentNul(rel, lo: lastSlash +% 1, hi: end, &leafOut) ? self.openBeneathFd(rel[0..Dir.trimTrailingSlashes(rel, lim: lastSlash)], flags: Posix.oRdonly() | Posix.oDirectory(), mode: 0) : -1
        if pfd < 0 { throw .openFailed }
        ownFdOut[0] = 1
        pfd
    }
    /// Opens `path` as a capability-anchored directory (`O_RDONLY | O_DIRECTORY | O_CLOEXEC`).
    /// Every subsequent relative operation beneath `self` strictly enforces `O_NOFOLLOW` / `openat2(RESOLVE_BENEATH)`.
    pub static fun open(path: Str) throws(IOError) -> Dir spec { effects io.fs } {
        let fd: i32 = FS.rawOpen(path, Posix.oRdonly() | Posix.oDirectory() | Posix.oCloexec(), 0)
        if fd < 0 { throw .openFailed }
        Dir(fd: fd)
    }
    /// Opens `path` strictly rejecting top-level symlinks (`O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC`).
    pub static fun openNoFollow(path: Str) throws(IOError) -> Dir spec { effects io.fs } {
        let fd: i32 = FS.rawOpen(path, Posix.oRdonly() | Posix.oDirectory() | Posix.oNoFollow() | Posix.oCloexec(), 0)
        if fd < 0 { throw .openFailed }
        Dir(fd: fd)
    }
    /// Runs `fstatat(self.fd, name, &out, AT_SYMLINK_NOFOLLOW)` on a confined relative path without following symlinks.
    pub fun fstatAt(_ name: Span<u8>, out: inout Span<u8>) -> i32 spec { effects io.fs, no_alloc, no_recursion } {
        var leaf = Span<u8>(stack: 256)
        var own = Span<u8>(stack: 1)
        let pfd: i32 = do { try self.resolveParentAndLeaf(name, &leaf, &own) } catch _ { return -1 }
        defer { if own[0] != 0 { let _c: i32 = FS.rawClose(pfd) } }
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { fstatat(pfd, leaf.ptr, &out, Posix.atSymlinkNoFollow()) } default { -1 } }
    }
    /// Clears BSD `UF_IMMUTABLE` (`0x0002`) on an already-verified file descriptor via `fchflags(2)` (macOS; `-1` on Linux/WASM).
    pub static fun clearUserImmutable(fd: i32) -> i32 spec { effects io.fs, no_alloc, no_recursion } {
        if fd < 0 || Target.arch == .wasm32 || Target.os == .linux { return -1 }
        var stBuf = Span<u8>(stack: 192)
        if FS.rawFstat(fd, &stBuf) != 0 { return -1 }
        let fl: u32 = Posix.statFlags(stBuf)
        (fl & Posix.ufImmutable()) == 0 ? 0 : Posix.fchflags(fd: fd, flags: fl & (~Posix.ufImmutable()))
    }
    /// Iterative, stack-bounded descriptor-relative recursive deletion beneath `self` (CWE-59 safe: NEVER follows symlinks, skips SIP `SF_RESTRICTED`).
    pub fun removeTree(_ rel: Span<u8>, maxDepth: u32 = 64) throws(IOError) -> CleanStats spec { effects io.fs } {
        var leaf = Span<u8>(stack: 256)
        var own = Span<u8>(stack: 1)
        let pfd: i32 = try self.resolveParentAndLeaf(rel, &leaf, &own)
        defer { if own[0] != 0 { let _c0: i32 = FS.rawClose(pfd) } }
        try BulkScan.removeTreeBeneath(parentFd: pfd, leaf, maxDepth: maxDepth)
    }
    /// Consumes this linear `Dir` handle and closes its POSIX directory descriptor.
    pub consuming fun release() spec { effects io.fs } { let _c: i32 = FS.rawClose(self.fd) }
    /// Confined read-only file open beneath `self` (blocks `..`, absolute paths, and symlink escapes).
    pub fun openFile(_ rel: Span<u8>) throws(IOError) -> File spec { effects io.fs } {
        try File.fromRawDescriptor(self.openBeneathFd(rel, flags: Posix.oRdonly(), mode: 0))
    }
    /// Confined write/create file open beneath `self` (`O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW | O_CLOEXEC`).
    pub fun createFile(_ rel: Span<u8>) throws(IOError) -> File spec { effects io.fs } {
        try File.fromRawDescriptor(self.openBeneathFd(rel, flags: Posix.oWronly() | Posix.oCreat() | Posix.oTrunc(), mode: File.defaultMode()))
    }
    /// Confined subdirectory open beneath `self` (`O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC`).
    pub fun openSubdir(_ rel: Span<u8>) throws(IOError) -> Dir spec { effects io.fs } {
        let fd: i32 = self.openBeneathFd(rel, flags: Posix.oRdonly() | Posix.oDirectory(), mode: 0)
        if fd < 0 { throw .openFailed }
        Dir(fd: fd)
    }
    /// Confined one-liner reading a relative file beneath `self` into a RAII `String`.
    pub fun readText(_ rel: Span<u8>, maxBytes: usize = 16_777_216) throws(IOError) -> String spec { effects io.fs } {
        let f: File = try self.openFile(rel)
        try File.readAllFromFd(f.rawFileDescriptor, maxBytes: maxBytes)
    }
    /// Creates a confined directory `name` beneath `self` (walks parent components with `O_NOFOLLOW`/`RESOLVE_BENEATH`).
    pub fun mkdir(_ name: Span<u8>, mode: u32 = 493) throws(IOError) spec { effects io.fs } {
        var leaf = Span<u8>(stack: 256)
        var own = Span<u8>(stack: 1)
        let pfd: i32 = try self.resolveParentAndLeaf(name, &leaf, &own)
        defer { if own[0] != 0 { let _c: i32 = FS.rawClose(pfd) } }
        let rc: i32 = switch Target.os { case .macOS, .iOS, .linux { mkdirat(pfd, leaf.ptr, mode) } default { -1 } }
        if rc != 0 { throw .writeFailed }
    }
    /// Removes a confined file/symlink `name` beneath `self` (blocks intermediate symlink escapes CWE-59!).
    pub fun removeFile(_ name: Span<u8>) throws(IOError) spec { effects io.fs } {
        var leaf = Span<u8>(stack: 256)
        var own = Span<u8>(stack: 1)
        let pfd: i32 = try self.resolveParentAndLeaf(name, &leaf, &own)
        defer { if own[0] != 0 { let _c: i32 = FS.rawClose(pfd) } }
        let rc: i32 = switch Target.os { case .macOS, .iOS, .linux { unlinkat(pfd, leaf.ptr, 0) } default { -1 } }
        if rc != 0 { throw .writeFailed }
    }
    /// Removes a confined empty directory `name` beneath `self` (blocks intermediate symlink escapes CWE-59!).
    pub fun removeDir(_ name: Span<u8>) throws(IOError) spec { effects io.fs } {
        var leaf = Span<u8>(stack: 256)
        var own = Span<u8>(stack: 1)
        let pfd: i32 = try self.resolveParentAndLeaf(name, &leaf, &own)
        defer { if own[0] != 0 { let _c: i32 = FS.rawClose(pfd) } }
        let rc: i32 = switch Target.os { case .macOS, .iOS, .linux { unlinkat(pfd, leaf.ptr, Posix.atRemoveDir()) } default { -1 } }
        if rc != 0 { throw .writeFailed }
    }
    /// Atomically renames confined `from` to confined `to` within `self` (walks both parent chains with `O_NOFOLLOW`).
    pub fun rename(from: Span<u8>, to: Span<u8>) throws(IOError) spec { effects io.fs } {
        var aLeaf = Span<u8>(stack: 256)
        var bLeaf = Span<u8>(stack: 256)
        var ownA = Span<u8>(stack: 1)
        var ownB = Span<u8>(stack: 1)
        let pfdA: i32 = try self.resolveParentAndLeaf(from, &aLeaf, &ownA)
        defer { if ownA[0] != 0 { let _cA: i32 = FS.rawClose(pfdA) } }
        let pfdB: i32 = try self.resolveParentAndLeaf(to, &bLeaf, &ownB)
        defer { if ownB[0] != 0 { let _cB: i32 = FS.rawClose(pfdB) } }
        let rc: i32 = switch Target.os { case .macOS, .iOS, .linux { renameat(pfdA, aLeaf.ptr, pfdB, bLeaf.ptr) } default { -1 } }
        if rc != 0 { throw .writeFailed }
    }
    /// Buffer-free directory listing returning `\n`-delimited entry names (`0` leaks on error).
    pub static fun listNames(path: Str, maxEntries: usize = 65_536) throws(IOError) -> String spec { effects io.fs } {
        var out = String(capacity: 256)
        let ok: bool = do { _ = try FS.listDir(path: path, &out, maxEntries: maxEntries)
            true } catch _ { false }
        guard ok else { out.release()
            throw .openFailed }
        out
    }
    /// Buffer-free recursive directory walk returning `\n`-delimited relative paths matching `pattern` (`0` leaks on error).
    pub static fun walkPaths(root: Str, pattern: Span<u8>, maxDepth: usize = 64, maxEntries: usize = 65_536) throws(IOError) -> String spec { effects io.fs } {
        var out = String(capacity: 256)
        let ok: bool = do { _ = try FS.walk(root: root, pattern: pattern, &out, maxDepth: maxDepth, maxEntries: maxEntries)
            true } catch _ { false }
        guard ok else { out.release()
            throw .openFailed }
        out
    }
}
/// Ergonomic hardened filesystem helpers: `listDir`, cycle-safe `walk`, `mkdirAll`, `remove`, `rename`,
/// and zero-copy `copyFile` (`clonefile(2)` on macOS APFS / `copy_file_range(2)` on Linux).
pub struct FS: Sendable {
    pub static fun rawOpen(_ path: Str, _ flags: i32, _ mode: u32) -> i32 spec { effects io.fs, no_alloc, no_recursion } { switch Target.os { case .macOS, .iOS, .linux { open(path, flags, mode) } default { -1 } } }
    pub static fun rawClose(_ fd: i32) -> i32 spec { effects io.fs, no_alloc, no_recursion } { switch Target.os { case .macOS, .iOS, .linux { close(fd) } default { -1 } } }
    private static fun rawFstat(_ fd: i32, buf: inout Span<u8>) -> i32 spec { effects io.fs, no_alloc, no_recursion } { switch Target.os { case .macOS, .iOS, .linux { fstat(fd, &buf) } default { -1 } } }
    private static fun rawLstat(_ path: Str, buf: inout Span<u8>) -> i32 spec { effects io.fs, no_alloc, no_recursion } { switch Target.os { case .macOS, .iOS, .linux { lstat(path, &buf) } default { -1 } } }
    private static fun rawFdopendir(_ fd: i32) -> u64 spec { effects io.fs, no_alloc, no_recursion } { switch Target.os { case .macOS, .iOS, .linux { fdopendir(fd) } default { 0 } } }
    private static fun rawReaddir(_ dirp: u64) -> u64 spec { effects io.fs, no_alloc, no_recursion } { switch Target.os { case .macOS, .iOS, .linux { readdir(dirp) } default { 0 } } }
    private static fun rawClosedir(_ dirp: u64) -> i32 spec { effects io.fs, no_alloc, no_recursion } { switch Target.os { case .macOS, .iOS, .linux { closedir(dirp) } default { -1 } } }
    private static fun rawClonefile(_ src: Str, _ dst: Str) -> i32 spec { effects io.fs, no_alloc, no_recursion } { switch Target.os { case .macOS { clonefile(src, dst, 1) } default { -1 } } }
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
    private static fun isDotName(_ name: Span<u8>, len: usize) -> bool spec { effects no_alloc, no_recursion } {
        (len == 1 && name[0] == '.') || (len == 2 && name[0] == '.' && name[1] == '.')
    }
    /// Lists entry names in `path` (excluding `.` and `..`) into `\n`-delimited `outNames`, returning count.
    pub static fun listDir(path: Str, outNames: inout String, maxEntries: usize = 65_536) throws(IOError) -> usize spec { effects io.fs } {
        let fd: i32 = FS.rawOpen(path, Posix.oRdonly() | Posix.oDirectory() | Posix.oNoFollow() | Posix.oCloexec(), 0)
        if fd < 0 { throw .openFailed }
        let dirp: u64 = FS.rawFdopendir(fd)
        if dirp == 0 { let _c: i32 = FS.rawClose(fd)
            throw .openFailed }
        var count: usize = 0
        var nameBuf = Span<u8>(stack: 512)
        while count < maxEntries limit 65_536 {
            let ent: u64 = FS.rawReaddir(dirp)
            if ent == 0 { break }
            let nLen: usize = FS.readDirentName(ent, &nameBuf)
            if nLen == 0 || FS.isDotName(nameBuf, len: nLen) { continue }
            if outNames.count > 0 { outNames.appendBytes(b"\n") }
            outNames.appendBytes(nameBuf[0..nLen])
            count +%= 1
        }
        let _cd: i32 = FS.rawClosedir(dirp)
        count
    }
    private static fun markVisited(seen: inout Array<u64>, dev: u64, ino: u64) -> bool {
        for i in 0..(seen.count / 2) { if seen.get(i *% 2) == dev && seen.get(i *% 2 +% 1) == ino { return false } }
        seen.append(dev)
        seen.append(ino)
        true
    }
    private static fun joinWalkChild(_ root: Str, _ rel: Span<u8>, _ name: Span<u8>, nameLen: usize, fullOut: inout Span<u8>, relOut: inout Span<u8>) -> usize spec { effects no_alloc, no_recursion } {
        var rPos: usize = 0
        if rel.count > 0 {
            if rel.count +% 1 +% nameLen >= relOut.count { return 0 }
            for i in 0..rel.count { relOut[i] = rel[i] }
            relOut[rel.count] = '/'
            rPos = rel.count +% 1
        }
        if rPos +% nameLen >= relOut.count { return 0 }
        for i in 0..nameLen { relOut[rPos +% i] = name[i] }
        let rTot: usize = rPos +% nameLen
        relOut[rTot] = 0
        let rp = root as *u8
        var rl: usize = 0
        while rl < 2048 && unsafe { rp[rl] } != 0 limit 2048 { rl +%= 1 }
        if rl +% 1 +% rTot >= fullOut.count { return 0 }
        for i in 0..rl { fullOut[i] = unsafe { rp[i] } }
        var fp: usize = rl
        if fp > 0 && fullOut[fp -% 1] != '/' { fullOut[fp] = '/'
            fp +%= 1 }
        for i in 0..rTot { fullOut[fp +% i] = relOut[i] }
        fullOut[fp +% rTot] = 0
        rTot
    }
    private static fun isEntryRealDir(_ entPtr: u64, _ fullPath: Str) -> bool spec { effects io.fs, no_alloc, no_recursion } {
        let dt: u8 = unsafe { (entPtr as *u8)[Target.os == .linux ? 18 : 20] }
        if dt == 4 { return true }
        if dt != 0 { return false }
        var stBuf = Span<u8>(stack: 192)
        FS.rawLstat(fullPath, &stBuf) == 0 && Posix.statIsDir(stBuf) && !Posix.statIsSymlink(stBuf)
    }
    private static fun walkScanDir(root: Str, _ relSlice: Span<u8>, dirp: u64, _ cfg: Span<usize>, _ pattern: Span<u8>, outPaths: inout String, qText: inout String, qMeta: inout Array<usize>, st: inout Span<usize>) spec { effects io.fs } {
        var nameBuf = Span<u8>(stack: 512)
        var fullChild = Span<u8>(stack: 4096)
        var relChild = Span<u8>(stack: 4096)
        while st[3] < cfg[2] limit 65_536 {
            let ent: u64 = FS.rawReaddir(dirp)
            if ent == 0 { break }
            let nLen: usize = FS.readDirentName(ent, &nameBuf)
            if nLen == 0 || FS.isDotName(nameBuf, len: nLen) { continue }
            let rLen: usize = FS.joinWalkChild(root, relSlice, nameBuf, nameLen: nLen, &fullChild, &relChild)
            if rLen == 0 { continue }
            if FS.isEntryRealDir(ent, fullChild.ptr) && cfg[0] < cfg[1] {
                let qStart: usize = qText.count
                qText.appendBytes(relChild[0..rLen])
                qMeta.append(qStart)
                qMeta.append(rLen)
                qMeta.append(cfg[0] +% 1)
                st[1] +%= 1
            }
            if pattern.count == 0 || (pattern.count <= 256 && GlobMatcher.matches(pattern, patLen: pattern.count, relChild, textLen: rLen)) {
                if outPaths.count > 0 { outPaths.appendBytes(b"\n") }
                outPaths.appendBytes(relChild[0..rLen])
                st[3] +%= 1
            }
        }
    }
    private static fun openWalkDirIfUnvisited(root: Str, _ relSlice: Span<u8>, seen: inout Array<u64>) -> u64 spec { effects io.fs } {
        var dirPath = Span<u8>(stack: 4096)
        var tmpRel = Span<u8>(stack: 4096)
        let _ign: usize = relSlice.count > 0 ? FS.joinWalkChild(root, relSlice[0..0], relSlice, nameLen: relSlice.count, &dirPath, &tmpRel) : 0
        let flags: i32 = Posix.oRdonly() | Posix.oDirectory() | Posix.oCloexec() | (relSlice.count > 0 ? Posix.oNoFollow() : 0)
        let fd: i32 = FS.rawOpen(relSlice.count > 0 ? dirPath.ptr : root, flags, 0)
        if fd < 0 { return 0 }
        var stBuf = Span<u8>(stack: 192)
        if FS.rawFstat(fd, &stBuf) != 0 || !FS.markVisited(&seen, dev: Posix.statDev(stBuf), ino: Posix.statIno(stBuf)) { _ = FS.rawClose(fd)
            return 0 }
        let dirp: u64 = FS.rawFdopendir(fd)
        if dirp == 0 { let _c1: i32 = FS.rawClose(fd) }
        dirp
    }
    /// Iterative, zero-recursion, symlink-cycle-safe directory walker with unbounded dynamic `Array` queue + `(dev, ino)`
    /// cycle guard, symlink-safe root resolution (supports macOS `/tmp`), and unified `GlobMatcher` filtering.
    pub static fun walk(root: Str, pattern: Span<u8>, outPaths: inout String, maxDepth: usize = 64, maxEntries: usize = 65_536) throws(IOError) -> usize spec { effects io.fs } {
        let rootProbe: i32 = FS.rawOpen(root, Posix.oRdonly() | Posix.oDirectory() | Posix.oCloexec(), 0)
        if rootProbe < 0 { throw .openFailed }
        _ = FS.rawClose(rootProbe)
        var qText = String(capacity: 256)
        var qMeta = Array<usize>()
        var seen = Array<u64>()
        defer { qText.release()
            qMeta.release()
            seen.release() }
        for _ in 0..3 { qMeta.append(0) }
        var st = Span<usize>(stack: 4)
        var cfg = Span<usize>(stack: 3)
        cfg[1] = maxDepth
        cfg[2] = maxEntries
        st[1] = 1
        while st[0] < st[1] && st[3] < maxEntries limit 1_048_576 {
            let idx: usize = st[0]
            st[0] +%= 1
            let off: usize = qMeta.get(idx *% 3)
            let len: usize = qMeta.get(idx *% 3 +% 1)
            cfg[0] = qMeta.get(idx *% 3 +% 2)
            let allBytes: Span<u8> = qText.asSpan()
            let relSlice: Span<u8> = len > 0 ? allBytes[off..(off +% len)] : allBytes[0..0]
            let dirp: u64 = FS.openWalkDirIfUnvisited(root: root, relSlice, &seen)
            if dirp != 0 { FS.walkScanDir(root: root, relSlice, dirp: dirp, cfg, pattern, &outPaths, &qText, &qMeta, &st)
                _ = FS.rawClosedir(dirp) }
        }
        st[3]
    }
    /// Creates `path` and all missing parent directories (`0755` default).
    pub static fun mkdirAll(path: Str, mode: u32 = 493) throws(IOError) spec { effects io.fs } {
        let p = path as *u8
        var len: usize = 0
        while len < 4095 && unsafe { p[len] } != 0 limit 4095 { len +%= 1 }
        if len == 0 { throw .openFailed }
        var buf = Span<u8>(stack: 4096)
        for i in 0..len { buf[i] = unsafe { p[i] } }
        buf[len] = 0
        for i in 1..(len +% 1) { if i == len || buf[i] == '/' {
                let saved: u8 = buf[i]
                buf[i] = 0
                let rc: i32 = switch Target.os { case .macOS, .iOS, .linux { mkdir(buf.ptr, mode) } default { -1 } }
                buf[i] = saved
                if rc != 0 && Posix.lastErrno() != 17 { throw .writeFailed } } }
    }
    /// Removes a file, symlink, or empty directory (`unlink`, falling back to `rmdir`).
    pub static fun remove(path: Str) throws(IOError) spec { effects io.fs } {
        let uRc: i32 = switch Target.os { case .macOS, .iOS, .linux { unlink(path) } default { -1 } }
        if uRc == 0 { return }
        let rRc: i32 = switch Target.os { case .macOS, .iOS, .linux { rmdir(path) } default { -1 } }
        if rRc != 0 { throw .writeFailed }
    }
    /// Atomically renames `from` to `to` via `rename(2)`.
    pub static fun rename(from: Str, to: Str) throws(IOError) spec { effects io.fs } {
        let rc: i32 = switch Target.os { case .macOS, .iOS, .linux { rename(from, to) } default { -1 } }
        if rc != 0 { throw .writeFailed }
    }
    private static fun copyFdLinuxKernel(_ srcFd: i32, _ dstFd: i32) -> bool spec { effects io.fs, no_alloc, no_recursion } {
        if Target.os != .linux { return false }
        while true limit 1_048_576 {
            let nc: i64 = switch Target.os { case .linux { copy_file_range(srcFd, 0, dstFd, 0, 1_048_576, 0) } default { -1 } }
            if nc == 0 { return true }
            if nc < 0 { return false }
        }
        false
    }
    private static fun writeChunkAll(_ dstFd: i32, _ buf: Span<u8>, count: usize) throws(IOError) spec { effects io.fs, no_alloc, no_recursion } {
        var sent: usize = 0
        while sent < count limit 65_536 {
            let chunk: Span<u8> = buf[sent..count]
            let nw: i64 = switch Target.os { case .macOS, .iOS, .linux { write(dstFd, chunk, chunk.count) } default { -1 } }
            if nw > 0 { sent = sent +% (nw as usize) }
            else if nw < 0 && Posix.lastErrno() == Posix.eintrCode() { continue }
            else { throw .writeFailed }
        }
    }
    private static fun copyFdBuffered(_ srcFd: i32, _ dstFd: i32) throws(IOError) spec { effects io.fs } {
        var buf = Span<u8>(stack: 16_384)
        while true limit 16_777_216 {
            let nr: i64 = switch Target.os { case .macOS, .iOS, .linux { read(srcFd, &buf, buf.count) } default { -1 } }
            if nr < 0 { if Posix.lastErrno() == Posix.eintrCode() { continue }
                throw .readFailed }
            if nr == 0 { break }
            try FS.writeChunkAll(dstFd, buf, count: nr as usize)
        }
    }
    /// Zero-copy file copy: macOS APFS `clonefile(2)` (`CLONE_NOFOLLOW`), Linux `copy_file_range(2)`,
    /// with symlink-safe (`O_NOFOLLOW`) `S_ISREG`-verified buffered fallback.
    pub static fun copyFile(from: Str, to: Str) throws(IOError) spec { effects io.fs } {
        if Target.os == .macOS && FS.rawClonefile(from, to) == 0 { return }
        let srcFd: i32 = FS.rawOpen(from, Posix.oRdonly() | Posix.oNoFollow() | Posix.oCloexec(), 0)
        if srcFd < 0 { throw .openFailed }
        var stBuf = Span<u8>(stack: 192)
        if FS.rawFstat(srcFd, &stBuf) != 0 || !Posix.statIsRegular(stBuf) { _ = FS.rawClose(srcFd)
            throw .readFailed }
        let dstFd: i32 = FS.rawOpen(to, File.writeNoFollowFlags(), File.defaultMode())
        if dstFd < 0 { _ = FS.rawClose(srcFd)
            throw .openFailed }
        defer { let _c2: i32 = FS.rawClose(srcFd)
            let _c3: i32 = FS.rawClose(dstFd) }
        if !FS.copyFdLinuxKernel(srcFd, dstFd) { try FS.copyFdBuffered(srcFd, dstFd) }
    }
}
suite "std.io.dir — Capability Dir & Zero-Copy FS" {
    serialized throws test "Dir confines relative paths, FS.listDir/walk/copyFile work cleanly" {
        let base: Str = "/tmp/al-dir-self-test"
        try FS.mkdirAll("/tmp/al-dir-self-test/sub")
        try File.writeText(path: "/tmp/al-dir-self-test/sub/hello.txt", "world-copy")
        let root: Dir = try Dir.open(base)
        expect((try root.readText("sub/hello.txt")).asSubstring() == "world-copy")
        let escaped: bool = do { let _bad: File = try root.openFile("../etc/hosts")
            false } catch _ { true }
        expect(escaped)
        try FS.copyFile(from: "/tmp/al-dir-self-test/sub/hello.txt", to: "/tmp/al-dir-self-test/copied.txt")
        expect((try root.readText("copied.txt")).asSubstring() == "world-copy")
        var names = String(capacity: 64)
        var walked = String(capacity: 128)
        defer { names.release()
            walked.release() }
        expect((try FS.listDir(base, &names)) >= 2 && (try FS.walk(base, pattern: "**/*.txt", &walked)) == 2)
        try root.removeFile("copied.txt")
        try FS.remove("/tmp/al-dir-self-test/sub/hello.txt")
        try root.removeDir("sub")
        root.release()
        try FS.remove(base)
    }
}
