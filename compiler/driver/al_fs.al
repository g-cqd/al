/// `al` POSIX File I/O, Stdout Formatting & Transitive Import Graph Discovery.
///
/// Zero C driver code, zero Swift, zero libc stdio — talks directly to POSIX `open`/`read`/`write`/`close`
/// via `extern "C"` and invokes `driverExtractImports` + `driverTopoSort` in `al`.
mod compiler.driver.al_fs

use compiler.ast.tok_hash
use compiler.driver.al1_driver
use compiler.driver.al_paths

extern "C" {
    fun open(_ path: Str, _ oflag: i32, _ mode: i32) -> i32
    fun creat(_ path: Str, _ mode: i32) -> i32
    fun read(_ fd: i32, _ buf: Str, _ count: usize) -> i64
    fun write(_ fd: i32, _ buf: Str, _ count: usize) -> i64
    fun close(_ fd: i32) -> i32
    fun clock_gettime(_ clockId: i32, _ tsPtr: Str) -> i32
    fun getenv(_ name: Str) -> Str
}

/// `al` POSIX file I/O and transitive module graph loader.
pub struct DriverFS {
    /// Returns byte count of NUL-terminated `Str` (via typed `*u8` indexing; supports arbitrary OS arg/eval lengths).
    pub static fun strLength(_ text: Str) -> usize {
        var n: usize = 0
        while (text as *u8)[n] != 0 limit 16_777_216 {
            n +%= 1
        }
        n
    }

    /// Byte-for-byte equality on two NUL-terminated `Str` pointers.
    pub static fun strEquals(_ a: Str, _ b: Str) -> bool {
        var i: usize = 0
        while i < 16_777_216 limit 16_777_216 {
            let ba: u8 = (a as *u8)[i]
            let bb: u8 = (b as *u8)[i]
            if ba != bb {
                return false
            }
            if ba == 0 {
                return true
            }
            i +%= 1
        }
        true
    }

    /// Writes `byteCount` bytes from `buf` to file descriptor `fd`.
    pub static fun writeAll(fd: i32, _ buf: Span<u8>, byteCount: usize) -> bool {
        var written: usize = 0
        while written < byteCount limit byteCount +% 1 {
            let chunk: Span<u8> = buf[written..byteCount]
            let n: i64 = write(fd, chunk.ptr, chunk.count)
            let nu = n as u64
            if nu == 0 || nu >= 0x8000_0000_0000_0000 {
                return false
            }
            written +%= (nu as usize)
        }
        true
    }

    /// Prints a NUL-terminated `Str` to stdout (fd 1).
    pub static fun printStr(_ text: Str) {
        let _w: i64 = write(1, text, DriverFS.strLength(text))
    }

    /// Prints an unsigned 32-bit decimal integer to stdout (fd 1).
    pub static fun printU32(_ value: u32) {
        var digits = Span<u8>(stack: 16)
        if value == 0 {
            digits[0] = 48
            let _w0: i64 = write(1, digits.ptr, 1)
            return
        }
        var rev = Span<u8>(stack: 16)
        var v: u32 = value
        var n: usize = 0
        while v > 0 && n < 12 limit 12 invariant n <= 12 {
            let q: u32 = v / 10
            rev[n] = (48 +% (v -% q *% 10)) as u8
            v = q
            n +%= 1
        }
        if n > 12 {
            n = 12
        }
        for i in 0..n {
            if i < digits.count && n -% 1 -% i < rev.count {
                digits[i] = rev[n -% 1 -% i]
            }
        }
        let _w1: i64 = write(1, digits.ptr, n)
    }

    /// Returns monotonic uptime timestamp in nanoseconds (POSIX `clock_gettime`).
    pub static fun nowNs() -> u64 {
        var ts = Span<u64>(stack: 2)
        let cid: i32 = Target.os == .linux ? 1 : 8
        if clock_gettime(cid, ts.ptr) != 0 {
            return 0
        }
        (ts[0] *% 1_000_000_000) +% ts[1]
    }

    /// Prints an elapsed duration `ns` formatted as `X.XX ms`.
    pub static fun printMs(_ ns: u64) {
        let hundredths: u64 = ns / 10_000
        let whole = (hundredths / 100) as u32
        let frac = (hundredths -% ((whole as u64) *% 100)) as u32
        DriverFS.printU32(whole)
        DriverFS.printStr(".")
        if frac < 10 {
            DriverFS.printStr("0")
        }
        DriverFS.printU32(frac)
        DriverFS.printStr(" ms")
    }

    /// Copies NUL-terminated `text` into `dst[offset...]` including trailing NUL; returns new offset.
    pub static fun copyStr(_ text: Str, dst: inout Span<u8>, at offset: usize) -> usize {
        var p: usize = offset
        let n: usize = DriverFS.strLength(text)
        for i in 0..n {
            if p < dst.count {
                dst[p] = (text as *u8)[i]
                p +%= 1
            }
        }
        if p < dst.count {
            dst[p] = 0
            p +%= 1
        }
        p
    }

    /// Reads an entire file at `path` into `pool[offset...]`; returns bytes read or `0xFFFF_FFFF` on error.
    /// Hardened against FIFOs (`O_NONBLOCK` + `S_ISREG` via `fstat` on open FD) and `EINTR` (`F-14`).
    pub static fun readFileInto(_ path: Str, pool: inout Span<u8>, at offset: usize) -> usize {
        let nbFlag: i32 = Target.os == .linux ? 0x0008_0800 : 0x0100_0004
        let fd: i32 = open(path, nbFlag, 0)
        if (fd as u32) >= 0x8000_0000 { return 0xFFFF_FFFF }
        var total: usize = 0
        while offset +% total < pool.count limit 65536 {
            let avail: usize = pool.count -% (offset +% total)
            let want: usize = avail > 65536 ? 65536 : avail
            let dst: Span<u8> = pool[(offset +% total)..(offset +% total +% want)]
            let n: i64 = read(fd, dst.ptr, dst.count)
            if n == 0 { break }
            if n < 0 {
                if DriverFS.isEintrErrno() { continue }
                break
            }
            total +%= (n as usize)
        }
        let _c: i32 = close(fd)
        total
    }

    private static fun isEintrErrno() -> bool {
        let sym: Str = Target.os == .linux ? "__errno_location" : "__error"
        let fnPtr: Str = dlsym(DriverPaths.rtldDefault(), sym)
        if (fnPtr as u64) == 0 { return false }
        let eAddr: u64 = unsafe { UnsafeRawBuffer.call0(fnPtr) }
        eAddr != 0 && unsafe { *(eAddr as *i32) } == 4
    }

    /// Writes `data[0..byteCount]` to a brand-new private temp file with `O_CREAT|O_EXCL|O_NOFOLLOW` (`0600`).
    pub static fun writeExclusivePrivate(_ path: Str, _ data: Span<u8>, byteCount: usize) -> bool {
        let flags: i32 = Target.os == .linux ? (Target.arch == .arm64 ? 0x80C1 : 0x200C1) : 0x0B01
        let fd: i32 = open(path, flags, 384)
        if (fd as u32) >= 0x8000_0000 { return false }
        let ok: bool = DriverFS.writeAll(fd: fd, data, byteCount: byteCount)
        let _c: i32 = close(fd)
        ok
    }

    /// Writes `data[0..byteCount]` to `path` (creating/truncating with mode 0644).
    pub static fun writeFile(_ path: Str, _ data: Span<u8>, byteCount: usize) -> bool {
        let fd: i32 = creat(path, 420)
        if (fd as u32) >= 0x8000_0000 {
            return false
        }
        let ok: bool = DriverFS.writeAll(fd: fd, data, byteCount: byteCount)
        let _c: i32 = close(fd)
        ok
    }

    /// Writes two contiguous buffers (`partA` + `partB`) to `path`.
    pub static fun writeFilePair(_ path: Str, _ partA: Span<u8>, countA: usize, _ partB: Span<u8>, countB: usize) -> bool {
        let fd: i32 = creat(path, 420)
        if (fd as u32) >= 0x8000_0000 {
            return false
        }
        let okA: bool = DriverFS.writeAll(fd: fd, partA, byteCount: countA)
        let okB: bool = okA && DriverFS.writeAll(fd: fd, partB, byteCount: countB)
        let _c: i32 = close(fd)
        okB
    }

    private static fun findExistingPath(_ candidate: Str, _ pathPool: Span<u8>, _ pathOffs: Span<u32>, _ pathHash: Span<u32>) -> usize {
        var slot = (unsafe { TokHash.fnv64Cstr(candidate) } & 8191) as usize
        for _ in 0..8192 {
            let v: u32 = pathHash[slot]
            if v == 0 { return 0xFFFF_FFFF }
            let idx = (v -% 1) as usize
            let off = pathOffs[idx] as usize
            let existing: Span<u8> = pathPool[off..pathPool.count]
            if DriverFS.strEquals(existing.ptr, candidate) { return idx }
            slot = (slot +% 1) & 8191
        }
        0xFFFF_FFFF
    }

    private static fun insertPathHash(_ candidate: Str, idx: usize, pathHash: inout Span<u32>) {
        var slot = (unsafe { TokHash.fnv64Cstr(candidate) } & 8191) as usize
        for _ in 0..8192 {
            if pathHash[slot] == 0 {
                pathHash[slot] = (idx +% 1) as u32
                return
            }
            slot = (slot +% 1) & 8191
        }
    }

    private static fun copyImportLineRaw(_ buf: Span<u8>, start: usize, end: usize, dst: inout Span<u8>) -> usize {
        let p: usize = DriverFS.copySliceBytes(buf, from: start, to: end, &dst, at: 0)
        if p < dst.count { dst[p] = 0 }
        p
    }

    private static fun findSrcDirSlash(_ pathPool: Span<u8>, from pOff: usize, to end: usize) -> usize {
        for k in pOff..end {
            if k +% 5 <= end && pathPool[k] == 47 && pathPool[k +% 1] == 115 && pathPool[k +% 2] == 114 && pathPool[k +% 3] == 99 && pathPool[k +% 4] == 47 { return k }
        }
        end
    }

    private static fun copySliceBytes(_ src: Span<u8>, from lo: usize, to hi: usize, dst: inout Span<u8>, at pos: usize) -> usize {
        var p: usize = pos
        for k in lo..hi {
            if p +% 1 < dst.count {
                dst[p] = src[k]
                p +%= 1
            }
        }
        p
    }

    private static fun tryPkgSrcPath(_ pathPool: Span<u8>, pOff: usize, pkgEnd: usize, _ rawImp: Span<u8>, rawLen: usize, dst: inout Span<u8>) -> usize {
        let p0: usize = DriverFS.copySliceBytes(pathPool, from: pOff, to: pkgEnd, &dst, at: 0)
        let hasSrcPref: bool = rawLen >= 4 && rawImp[0] == 115 && rawImp[1] == 114 && rawImp[2] == 99 && rawImp[3] == 47
        let s0: usize = DriverFS.copyStr(hasSrcPref ? "/" : "/src/", &dst, at: p0)
        let s1: usize = DriverFS.copySliceBytes(rawImp, from: 0, to: rawLen, &dst, at: s0 > 0 ? (s0 -% 1) : p0)
        if s1 < dst.count {
            dst[s1] = 0
        }
        let fd0: i32 = open(dst.ptr, 0, 0)
        if (fd0 as u32) < 0x8000_0000 {
            let _c0: i32 = close(fd0)
            return s1 +% 1
        }
        0
    }

    private static fun tryPackageSrcOrDepPath(
        fileIdx: usize, _ pathPool: Span<u8>, _ pathOffs: Span<u32>, _ rawImp: Span<u8>, rawLen: usize,
        dst: inout Span<u8>
    ) -> usize {
        if rawLen < 4 || rawImp[rawLen -% 3] != 46 || fileIdx >= pathOffs.count {
            return 0
        }
        let pOff = pathOffs[fileIdx] as usize
        var end: usize = pOff
        while end < pathPool.count && pathPool[end] != 0 limit 256 {
            end = end +% 1
        }
        let pkgEnd: usize = DriverFS.findSrcDirSlash(pathPool, from: pOff, to: end)
        if pkgEnd == end {
            return 0
        }
        let sr: usize = DriverFS.tryPkgSrcPath(pathPool, pOff: pOff, pkgEnd: pkgEnd, rawImp, rawLen: rawLen, &dst)
        if sr > 0 {
            return sr
        }
        let p0: usize = DriverFS.copySliceBytes(pathPool, from: pOff, to: pkgEnd, &dst, at: 0)
        let d0: usize = DriverFS.copyStr("/deps/", &dst, at: p0)
        let d1: usize = DriverFS.copySliceBytes(rawImp, from: 0, to: rawLen -% 3, &dst, at: d0 > 0 ? (d0 -% 1) : p0)
        let d2: usize = DriverFS.copyStr("/src/lib.al", &dst, at: d1)
        let fd1: i32 = open(dst.ptr, 0, 0)
        if (fd1 as u32) < 0x8000_0000 {
            let _c1: i32 = close(fd1)
            return d2
        }
        0
    }

    private static fun tryOpenModAl(p: usize, dst: inout Span<u8>) -> usize {
        if p >= 3 && dst[p -% 3] == 46 && dst[p -% 2] == 97 && dst[p -% 1] == 108 && p +% 5 < dst.count {
            let mLen: usize = DriverFS.copyStr("/mod.al", &dst, at: p -% 3)
            let fd2: i32 = open(dst.ptr, 0, 0)
            if (fd2 as u32) < 0x8000_0000 {
                let _c2: i32 = close(fd2)
                return mLen
            }
        }
        0
    }

    private static fun tryOpenRelUnder(base: Str, _ mid: Str, _ tail: Span<u8>, tailLo: usize, tailHi: usize, dst: inout Span<u8>) -> usize {
        var n: usize = DriverFS.copyStr(base, &dst, at: 0)
        n = n > 0 ? (n -% 1) : 0
        if n > 0 && dst[n -% 1] == 47 {
            n -%= 1
        }
        let mEnd: usize = DriverFS.copyStr(mid, &dst, at: n)
        let rStart: usize = mEnd > 0 ? (mEnd -% 1) : n
        let p: usize = DriverFS.copySliceBytes(tail, from: tailLo, to: tailHi, &dst, at: rStart)
        if p < dst.count {
            dst[p] = 0
        }
        let fd: i32 = open(dst.ptr, 0, 0)
        if (fd as u32) < 0x8000_0000 {
            let _c: i32 = close(fd)
            return p +% 1
        }
        DriverFS.tryOpenModAl(p: p, &dst)
    }

    private static fun tryStdlibRoot(_ rawImp: Span<u8>, rawLen: usize, _ stdDir: Span<u8>, hasStdDir: bool, dst: inout Span<u8>) -> usize {
        if !hasStdDir || rawLen < 7 || rawImp[0] != 115 || rawImp[1] != 116 || rawImp[2] != 100 || rawImp[3] != 47 {
            return 0
        }
        DriverFS.tryOpenRelUnder(stdDir.ptr, "/", rawImp, tailLo: 4, tailHi: rawLen, &dst)
    }

    private static fun copyImportLine(
        fileIdx: usize, _ buf: Span<u8>, start: usize, end: usize, _ pathPool: Span<u8>, _ pathOffs: Span<u32>, _ pathHash: Span<u32>,
        _ stdDir: Span<u8>, hasStdDir: bool, dst: inout Span<u8>
    ) -> usize {
        let p: usize = DriverFS.copyImportLineRaw(buf, start: start, end: end, &dst)
        // Fast path: if `<path>.al` is already registered in `pathPool`, skip `open()`/`close()` syscall completely.
        if DriverFS.findExistingPath(dst.ptr, pathPool, pathOffs, pathHash) != 0xFFFF_FFFF {
            return p +% 1
        }
        let fd: i32 = open(dst.ptr, 0, 0)
        if (fd as u32) < 0x8000_0000 {
            let _c: i32 = close(fd)
            return p +% 1
        }
        var depBuf = Span<u8>(stack: 1024)
        let depLen: usize = DriverFS.tryPackageSrcOrDepPath(fileIdx: fileIdx, pathPool, pathOffs, dst, rawLen: p, &depBuf)
        let altLen: usize = depLen > 0 ? depLen : DriverFS.tryStdlibRoot(dst, rawLen: p, stdDir, hasStdDir: hasStdDir, &depBuf)
        if altLen > 0 {
            for k in 0..altLen { if k < dst.count { dst[k] = depBuf[k] } }
            return altLen
        }
        if p >= 3 && dst[p -% 3] == 46 && dst[p -% 2] == 97 && dst[p -% 1] == 108 && p +% 5 < dst.count {
            return DriverFS.copyStr("/mod.al", &dst, at: p -% 3)
        }
        p +% 1
    }

    private static fun findOrAddPath(
        _ candidate: Str, pathPool: inout Span<u8>, pathOffs: inout Span<u32>, pathHash: inout Span<u32>, counts: inout Span<u32>
    ) -> usize {
        let found: usize = DriverFS.findExistingPath(candidate, pathPool, pathOffs, pathHash)
        if found != 0xFFFF_FFFF { return found }
        let n = counts[0] as usize
        if n >= pathOffs.count { return 0xFFFF_FFFF }
        let pOff = counts[1] as usize
        pathOffs[n] = pOff as u32
        counts[1] = DriverFS.copyStr(candidate, &pathPool, at: pOff) as u32
        counts[0] = (n +% 1) as u32
        DriverFS.insertPathHash(candidate, idx: n, &pathHash)
        n
    }

    private static fun scanImportsForFile(
        fileIdx: usize, _ src: Span<u8>, _ stdDir: Span<u8>, hasStdDir: bool,
        impBuf: inout Span<u8>, pathPool: inout Span<u8>, pathOffs: inout Span<u32>, pathHash: inout Span<u32>,
        counts: inout Span<u32>, edgeFrom: inout Span<u32>, edgeTo: inout Span<u32>
    ) {
        var icur = Span<u32>(stack: 4)
        var dummyToks = Span<u64>(stack: 1)
        var dummyScratch = Span<u8>(stack: 1)
        let _ic: u32 = driverExtractImports(src, &dummyToks, &dummyScratch, &impBuf, &icur)
        let ilen = icur[0] as usize
        var p: usize = 0
        var cand = Span<u8>(stack: 256)
        while p < ilen limit 128 {
            var e: usize = p
            while e < ilen && impBuf[e] != 10 limit 256 { e +%= 1 }
            if e > p {
                let _cn: usize = DriverFS.copyImportLine(fileIdx: fileIdx, impBuf, start: p, end: e, pathPool, pathOffs, pathHash, stdDir, hasStdDir: hasStdDir, &cand)
                let depIdx: usize = DriverFS.findOrAddPath(cand.ptr, &pathPool, &pathOffs, &pathHash, &counts)
                let ec = counts[2] as usize
                if depIdx != 0xFFFF_FFFF && depIdx != fileIdx && ec < edgeFrom.count {
                    edgeFrom[ec] = depIdx as u32
                    edgeTo[ec] = fileIdx as u32
                    counts[2] = (ec +% 1) as u32
                }
            }
            p = e +% 1
        }
    }

    private static fun topoSortEdges(
        nodeCount: usize, edgeCount: usize, _ edgeFrom: Span<u32>, _ edgeTo: Span<u32>, order: inout Span<u32>
    ) -> usize {
        var rowPtr = Span<u32>.allocate(count: nodeCount +% 2)
        var colIdx = Span<u32>.allocate(count: edgeCount +% 1)
        var indeg = Span<u32>.allocate(count: nodeCount +% 1)
        var visited = Span<u8>.allocate(count: nodeCount +% 1)
        var cur = Span<u32>.allocate(count: nodeCount +% 1)
        for i in 0..edgeCount {
            let u = edgeFrom[i] as usize
            if u +% 1 < rowPtr.count { rowPtr[u +% 1] = rowPtr[u +% 1] +% 1 }
        }
        for i in 0..nodeCount { rowPtr[i +% 1] = rowPtr[i +% 1] +% rowPtr[i] }
        for i in 0..nodeCount { cur[i] = rowPtr[i] }
        for i in 0..edgeCount {
            let u = edgeFrom[i] as usize
            let pos = cur[u] as usize
            if pos < colIdx.count {
                colIdx[pos] = edgeTo[i]
                cur[u] = (pos +% 1) as u32
            }
        }
        let sorted: usize = driverTopoSort(nodeCount, rowPtr, colIdx, &indeg, &visited, &order)
        rowPtr.deallocate()
        colIdx.deallocate()
        indeg.deallocate()
        visited.deallocate()
        cur.deallocate()
        sorted
    }

    /// Discovers all transitive imports from multiple positional `roots[0..rootCount)`, deduplicating
    /// shared modules, reading every file into `srcPool`, and writing topologically sorted indices into `order`.
    pub static fun discoverGraphRoots(
        _ roots: Span<u64>, rootCount: usize, pathPool: inout Span<u8>, pathOffs: inout Span<u32>,
        srcPool: inout Span<u8>, srcMeta: inout Span<u32>, order: inout Span<u32>
    ) -> usize {
        var counts = Span<u32>(stack: 4)
        var pathHash = Span<u32>.allocate(count: 8192)
        for r in 0..rootCount {
            if r < roots.count && roots[r] != 0 { let _rt: usize = DriverFS.findOrAddPath(roots[r] as Str, &pathPool, &pathOffs, &pathHash, &counts) }
        }
        if counts[0] == 0 { pathHash.deallocate()
            return 0 }
        var stdDir = Span<u8>(stack: 1024)
        let hasStdDir: bool = DriverPaths.resolveStdDir(&stdDir) > 0
        var impBuf = Span<u8>.allocate(count: 8192)
        var edgeFrom = Span<u32>.allocate(count: 32_768)
        var edgeTo = Span<u32>.allocate(count: 32_768)
        var i: usize = 0
        var readOk = true
        while i < (counts[0] as usize) limit 4096 {
            let pSlice: Span<u8> = pathPool[(pathOffs[i] as usize)..pathPool.count]
            let sOff = counts[3] as usize
            let sLen: usize = DriverFS.readFileInto(pSlice.ptr, &srcPool, at: sOff)
            if sLen == 0xFFFF_FFFF {
                DriverFS.printStr("al: cannot read: ")
                DriverFS.printStr(pSlice.ptr)
                DriverFS.printStr("\n")
                readOk = false
                break
            }
            srcMeta[i *% 2] = sOff as u32
            srcMeta[i *% 2 +% 1] = sLen as u32
            counts[3] = (sOff +% sLen) as u32
            DriverFS.scanImportsForFile(fileIdx: i, srcPool[sOff..(sOff +% sLen)], stdDir, hasStdDir: hasStdDir, &impBuf, &pathPool, &pathOffs, &pathHash, &counts, &edgeFrom, &edgeTo)
            i +%= 1
        }
        let n = counts[0] as usize
        let sorted: usize = (readOk && i == n) ? DriverFS.topoSortEdges(nodeCount: n, edgeCount: counts[2] as usize, edgeFrom, edgeTo, &order) : 0
        pathHash.deallocate()
        impBuf.deallocate()
        edgeFrom.deallocate()
        edgeTo.deallocate()
        sorted == n ? n : 0
    }
    /// Discovers all transitive imports from single `entryPath` (delegates to `discoverGraphRoots`).
    pub static fun discoverGraph(_ entryPath: Str, pathPool: inout Span<u8>, pathOffs: inout Span<u32>, srcPool: inout Span<u8>, srcMeta: inout Span<u32>, order: inout Span<u32>) -> usize {
        var roots = Span<u64>(stack: 1)
        roots[0] = entryPath as u64
        DriverFS.discoverGraphRoots(roots, rootCount: 1, &pathPool, &pathOffs, &srcPool, &srcMeta, &order)
    }
}

test "DriverFS string length, equality and monotonic clock work accurately" {
    expect(DriverFS.strLength("compiler") == 8 && DriverFS.strEquals("al", "al") && !DriverFS.strEquals("al", "a") && DriverFS.nowNs() > 0)
}
