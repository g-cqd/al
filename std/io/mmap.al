/// Zero-copy shared read-only `mmap` weight loader with `madvise`, `mlock`, and direct-I/O flags (`std/io/mmap.al`).
///
/// Ported from Basalt's `MappedFile.swift` & `MappedFile+Lock.swift`:
/// - Maps model files with `PROT_READ | MAP_SHARED` (never `MAP_PRIVATE`) so unified-memory GPUs wire the
///   clean page-cache pages directly without triggering copy-on-write anonymous page duplication.
/// - Exposes explicit `madvise(MADV_WILLNEED / MADV_DONTNEED / MADV_SEQUENTIAL)` for MoE expert prefetching
///   and cold slab eviction, plus `mlock` / `munlock` for resident pinning.
/// - Verified `proven mod` with `@trustedBoundary("posix")` + `spec { effects io.fs, io.mmap }` on the
///   OS `mmap` boundary helper; pure `al.std.ml.gguf_safetensors` validates headers before any tensor read.
///
/// ```al
/// expect(MmapFlags.protRead == 1 && MmapFlags.mapShared == 1 && MmapFlags.madvWillNeed == 3)
/// ```
proven mod al.std.io.mmap

use al.std.core.protocols
use al.std.io.posix

@target(posix)
extern "C" {
    fun open(_ path: Str, _ flags: i32, _ mode: u32) -> i32
    fun write(_ fd: i32, _ buf: Span<u8>, _ len: usize) -> i64
    fun close(_ fd: i32) -> i32
    fun unlink(_ path: Str) -> i32
    fun fstat(_ fd: i32, buf: inout Span<u8>) -> i32
    fun mmap(_ addr: u64, _ len: usize, _ prot: i32, _ flags: i32, _ fd: i32, _ offset: i64) -> u64
    fun munmap(_ addr: u64, _ len: usize) -> i32
    fun madvise(_ addr: u64, _ len: usize, _ advice: i32) -> i32
    fun mlock(_ addr: u64, _ len: usize) -> i32
    fun munlock(_ addr: u64, _ len: usize) -> i32
}

/// POSIX / Darwin / Linux memory-mapping, `madvise`, and direct-I/O flag constants.
pub struct MmapFlags: Sendable {
    /// `PROT_READ` (`0x1`) — read-only mapping so writes fault rather than triggering COW copies.
    pub static var protRead: i32 { 1 }

    /// `MAP_SHARED` (`0x1`) — shares clean file-backed page-cache pages across CPU and unified-memory GPU.
    pub static var mapShared: i32 { 1 }

    /// `O_RDONLY | O_CLOEXEC` for the active target OS (`0x0100_0000` on Darwin, `0x0008_0000` on Linux).
    pub static var openReadOnlyFlags: i32 {
        Target.os == .linux ? 0x0008_0000 : 0x0100_0000
    }

    /// `MADV_SEQUENTIAL` (`2`) — hint sequential forward scans (streaming weight/checkpoint loads).
    pub static var madvSequential: i32 { 2 }

    /// `MADV_WILLNEED` (`3`) — asynchronously fault in upcoming weight slabs / MoE experts ahead of compute.
    pub static var madvWillNeed: i32 { 3 }

    /// `MADV_DONTNEED` (`4`) — release clean file-backed pages without paging to swap.
    pub static var madvDontNeed: i32 { 4 }

    /// Direct-I/O flag (`O_DIRECT` on Linux: `0x4000` x86-64 / `0x10000` ARM64; Darwin uses `fcntl(F_NOCACHE=48)`).
    pub static var directIoFlag: i32 {
        if Target.os == .linux {
            return Target.arch == .arm64 ? 0x10000 : 0x4000
        }
        48
    }

    /// `MAP_FAILED` sentinel returned by `mmap(2)` on error (`(void *)-1`).
    pub static var mapFailed: u64 { 0xFFFF_FFFF_FFFF_FFFF }
}

/// Linear zero-copy `PROT_READ | MAP_SHARED` file mapping (`Releasable`: auto-unmaps on scope exit / throw!).
pub linear struct MappedWeightFile: Releasable {
    let baseAddr: u64
    let byteLen: usize
    let valid: bool

    /// Returns `true` iff the file was opened and mapped successfully (`baseAddr != 0 && byteLen > 0`).
    pub var isMapped: bool { self.valid }

    /// Total mapped byte length of the file (`0` on failure or empty file).
    pub var byteCount: usize { self.byteLen }

    /// Raw read-only virtual address for explicit FFI / GPU `bytesNoCopy` interop (`0` if unmapped).
    pub var rawAddress: u64 { self.baseAddr }

    private static fun rawOpen(_ path: Str, _ flags: i32, _ mode: u32) -> i32
    spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { open(path, flags, mode) } }
    }

    private static fun rawWrite(_ fd: i32, _ buf: Span<u8>, _ len: usize) -> i64
    spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { write(fd, buf, len) } }
    }

    private static fun rawClose(_ fd: i32) -> i32
    spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { close(fd) } }
    }

    private static fun rawUnlink(_ path: Str) -> i32
    spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { unlink(path) } }
    }

    private static fun rawFstat(_ fd: i32, buf: inout Span<u8>) -> i32
    spec { effects io.fs, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { fstat(fd, &buf) } }
    }

    private static fun rawMmap(_ len: usize, _ prot: i32, _ flags: i32, _ fd: i32) -> u64
    spec { effects io.mmap, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return MmapFlags.mapFailed }
        switch Target.os { case .macOS, .iOS, .linux { mmap(0, len, prot, flags, fd, 0) } }
    }

    private static fun rawMunmap(_ addr: u64, _ len: usize) -> i32
    spec { effects io.mmap, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { munmap(addr, len) } }
    }

    private static fun rawMadvise(_ addr: u64, _ len: usize, _ advice: i32) -> i32
    spec { effects io.mmap, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { madvise(addr, len, advice) } }
    }

    private static fun rawMlock(_ addr: u64, _ len: usize) -> i32
    spec { effects io.mmap, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { mlock(addr, len) } }
    }

    private static fun rawMunlock(_ addr: u64, _ len: usize) -> i32
    spec { effects io.mmap, no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { munlock(addr, len) } }
    }

    /// Maps `path` read-only and shared (`PROT_READ | MAP_SHARED`), verifying `S_ISREG` via `fstat(2)`
    /// (rejecting directories, FIFOs, and special devices) before mapping and closing the descriptor immediately.
    @trustedBoundary("posix")
    pub static fun openReadOnlyShared(_ path: Str) -> MappedWeightFile
    spec { effects io.fs, io.mmap } {
        let fd: i32 = MappedWeightFile.rawOpen(path, MmapFlags.openReadOnlyFlags | Posix.oNoFollow(), 0)
        if fd < 0 {
            return MappedWeightFile(baseAddr: 0, byteLen: 0, valid: false)
        }
        var stBuf = Span<u8>(stack: 192)
        if MappedWeightFile.rawFstat(fd, &stBuf) != 0 || !Posix.statIsRegular(stBuf) {
            let _c: i32 = MappedWeightFile.rawClose(fd)
            return MappedWeightFile(baseAddr: 0, byteLen: 0, valid: false)
        }
        let sz: i64 = Posix.statSize(stBuf)
        if sz <= 0 {
            let _c: i32 = MappedWeightFile.rawClose(fd)
            return MappedWeightFile(baseAddr: 0, byteLen: 0, valid: false)
        }
        let len = sz as usize
        let addr: u64 = MappedWeightFile.rawMmap(len, MmapFlags.protRead, MmapFlags.mapShared, fd)
        let _c: i32 = MappedWeightFile.rawClose(fd)
        if addr == 0 || addr == MmapFlags.mapFailed {
            return MappedWeightFile(baseAddr: 0, byteLen: 0, valid: false)
        }
        MappedWeightFile(baseAddr: addr, byteLen: len, valid: true)
    }

    /// Bounds-checked single-byte read from the mapped weight file (`0` if out of range or unmapped).
    pub fun byteAt(offset: usize) -> u8 {
        if !self.valid || offset >= self.byteLen {
            return 0
        }
        unsafe { (self.baseAddr as *u8)[offset] }
    }

    /// Bounds-checked copy of `count` bytes from `self[offset ..< offset + count]` into `dst[0 ..< count]`.
    pub fun readInto(offset: usize, dst: inout Span<u8>, count: usize) -> bool {
        if !self.valid || count > dst.count || offset > self.byteLen || self.byteLen -% offset < count {
            return false
        }
        let base = self.baseAddr as *u8
        for i in 0..count {
            dst[i] = unsafe { base[offset +% i] }
        }
        true
    }

    /// Advises the OS VM subsystem (`MADV_WILLNEED`) to prefetch `[offset ..< offset + count]` asynchronously.
    pub fun prefetch(offset: usize, count: usize) -> bool
    spec { effects io.mmap } {
        if !self.valid || count == 0 || offset >= self.byteLen {
            return false
        }
        let avail: usize = self.byteLen -% offset
        let clamped: usize = count < avail ? count : avail
        MappedWeightFile.rawMadvise(self.baseAddr +% (offset as u64), clamped, MmapFlags.madvWillNeed) == 0
    }

    /// Advises the OS VM subsystem (`MADV_SEQUENTIAL`) for streaming forward scans over the mapping.
    pub fun adviseSequential(offset: usize, count: usize) -> bool
    spec { effects io.mmap } {
        if !self.valid || count == 0 || offset >= self.byteLen {
            return false
        }
        let avail: usize = self.byteLen -% offset
        let clamped: usize = count < avail ? count : avail
        MappedWeightFile.rawMadvise(self.baseAddr +% (offset as u64), clamped, MmapFlags.madvSequential) == 0
    }

    /// Advises the OS VM subsystem (`MADV_DONTNEED`) that clean mapped pages can be reclaimed without swap.
    pub fun releasePages(offset: usize, count: usize) -> bool
    spec { effects io.mmap } {
        if !self.valid || count == 0 || offset >= self.byteLen {
            return false
        }
        let avail: usize = self.byteLen -% offset
        let clamped: usize = count < avail ? count : avail
        MappedWeightFile.rawMadvise(self.baseAddr +% (offset as u64), clamped, MmapFlags.madvDontNeed) == 0
    }

    /// Pins mapped pages in physical RAM (`mlock`); returns `false` if OS wire limit rejects the lock.
    pub fun lockResident() -> bool
    spec { effects io.mmap } {
        if !self.valid || self.byteLen == 0 {
            return false
        }
        MappedWeightFile.rawMlock(self.baseAddr, self.byteLen) == 0
    }

    /// Unpins previously locked resident pages (`munlock`).
    pub fun unlockResident() -> bool
    spec { effects io.mmap } {
        if !self.valid || self.byteLen == 0 {
            return false
        }
        MappedWeightFile.rawMunlock(self.baseAddr, self.byteLen) == 0
    }

    /// Consumes and releases the mapping via `munmap(2)` (also releases any resident `mlock`).
    pub consuming fun unmap() -> bool
    spec { effects io.mmap } {
        if !self.valid {
            return true
        }
        MappedWeightFile.rawMunmap(self.baseAddr, self.byteLen) == 0
    }

    /// `Releasable` hook automatically unmapping on scope exit or thrown error.
    pub consuming fun release()
    spec { effects io.mmap } {
        let _u: bool = self.unmap()
    }

    /// Helper writing raw bytes to `path` (`O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW | O_CLOEXEC`)
    /// with full `EINTR` + short-write retry loop (CWE-59 symlink-clobber-proof!).
    pub static fun writeRawFile(_ path: Str, _ data: Span<u8>) -> bool
    spec { effects io.fs } {
        let flags: i32 = Posix.oWronly() | Posix.oCreat() | Posix.oTrunc() | Posix.oNoFollow() | Posix.oCloexec()
        let fd: i32 = MappedWeightFile.rawOpen(path, flags, 420)
        if fd < 0 {
            return false
        }
        var sent: usize = 0
        var ok = true
        while sent < data.count limit 1_048_576 {
            let chunk: Span<u8> = data[sent..data.count]
            let n: i64 = MappedWeightFile.rawWrite(fd, chunk, chunk.count)
            if n > 0 {
                sent = sent +% (n as usize)
            } else if n < 0 && Posix.lastErrno() == Posix.eintrCode() {
                continue
            } else {
                ok = false
                break
            }
        }
        let closeRc: i32 = MappedWeightFile.rawClose(fd)
        ok && sent == data.count && closeRc == 0
    }

    /// Removes `path` via `unlink(2)`.
    pub static fun removeFile(_ path: Str) -> bool
    spec { effects io.fs } {
        MappedWeightFile.rawUnlink(path) == 0
    }
}

test "MappedWeightFile maps PROT_READ|MAP_SHARED, prefetches via madvise, reads bounds-checked & unmaps" {
    let path: Str = "/tmp/al_mmap_weight_test.bin"
    var payload = Span<u8>(stack: 64)
    payload[0] = 0x47
    payload[1] = 0x47
    payload[2] = 0x55
    payload[3] = 0x46
    payload[4] = 3
    payload[63] = 0xA5
    expect(MappedWeightFile.writeRawFile(path, payload))

    let mapped: MappedWeightFile = MappedWeightFile.openReadOnlyShared(path)
    expect(mapped.isMapped && mapped.byteCount == 64 && mapped.rawAddress != 0)
    expect(mapped.adviseSequential(offset: 0, count: 64))
    expect(mapped.prefetch(offset: 0, count: 64))
    expect(mapped.byteAt(offset: 0) == 0x47 && mapped.byteAt(offset: 4) == 3 && mapped.byteAt(offset: 63) == 0xA5)
    expect(mapped.byteAt(offset: 64) == 0)

    var hdr = Span<u8>(stack: 8)
    expect(mapped.readInto(offset: 0, &hdr, count: 8))
    expect(hdr[0] == 0x47 && hdr[3] == 0x46 && hdr[4] == 3)
    expect(!mapped.readInto(offset: 60, &hdr, count: 8))

    expect(mapped.releasePages(offset: 0, count: 64))
    expect(mapped.unmap())
    let _rm: bool = MappedWeightFile.removeFile(path)
}
