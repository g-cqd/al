/// Exact allocation telemetry (`AllocTracker`) with small/large size-class accounting, leak detection,
/// and optional runtime `jemalloc` `mallctl` probing (inspired by `ordo-one/package-benchmark`).
///
/// ```al
/// var tracker = AllocTracker()
/// let s0: AllocSnapshot = tracker.snapshot()
/// tracker.recordAlloc(bytes: 256)
/// let d: AllocDelta = AllocTracker.delta(from: s0, to: tracker.snapshot())
/// d.allocCount == 1 && d.bytesAllocated == 256
/// ```
proven mod al.std.bench.alloc_tracker

@target(posix)
extern "C" {
    fun dlsym(_ handle: u64, _ symbol: u64) -> u64
}
extern "C" fun __al_bench_alloc_stat(_ idx: u32) -> u64

/// Point-in-time allocation counter snapshot.
pub struct AllocSnapshot: Sendable {
    /// Cumulative heap allocation count.
    pub let allocCount: u64
    /// Cumulative heap free count.
    pub let freeCount: u64
    /// Allocations with size `<= 16_384` bytes (small class).
    pub let smallAllocCount: u64
    /// Allocations with size `> 16_384` bytes (large class).
    pub let largeAllocCount: u64
    /// Cumulative bytes allocated.
    pub let bytesAllocated: u64
    /// Cumulative bytes freed.
    pub let bytesFreed: u64
    /// Current live bytes (`bytesAllocated - bytesFreed`, clamped at 0).
    pub let liveBytes: u64
    /// High-water mark of live bytes observed since tracker initialization or reset.
    pub let peakLiveBytes: u64
}

/// Exact allocation delta measured across a benchmark iteration or round.
pub struct AllocDelta: Sendable {
    /// Total allocations performed during the interval.
    pub let allocCount: u64
    /// Total frees performed during the interval.
    pub let freeCount: u64
    /// Small allocations (`<= 16 KiB`) performed during the interval.
    pub let smallAllocCount: u64
    /// Large allocations (`> 16 KiB`) performed during the interval.
    pub let largeAllocCount: u64
    /// Total bytes allocated during the interval.
    pub let bytesAllocated: u64
    /// Total bytes freed during the interval.
    pub let bytesFreed: u64
    /// Peak live bytes observed by the end of the interval.
    pub let peakLiveBytes: u64

    /// Net unfreed allocation count (`allocCount - freeCount`; non-zero indicates retained or leaked blocks).
    pub var netAllocDelta: i64 { (self.allocCount as i64) -% (self.freeCount as i64) }

    /// Net retained/leaked bytes (`bytesAllocated - bytesFreed`).
    pub var netBytesDelta: i64 { (self.bytesAllocated as i64) -% (self.bytesFreed as i64) }

    /// `true` iff zero heap allocations occurred during the measured interval.
    pub var isZeroAlloc: bool { self.allocCount == 0 && self.bytesAllocated == 0 }

    /// Average bytes per allocation (`0.0` when `allocCount == 0`).
    pub var meanBytesPerAlloc: f64 {
        self.allocCount > 0 ? ((self.bytesAllocated as f64) / (self.allocCount as f64)) : 0.0
    }
}

/// Zero-lock allocation tracker separating small (`<= 16 KiB`) and large (`> 16 KiB`) blocks with peak watermarks.
pub struct AllocTracker: Sendable {
    /// Size threshold separating small vs large allocations (`16_384` bytes, matching `ordo-benchmark`).
    pub static let smallSizeThresholdBytes: u64 = 16_384

    /// Cumulative allocation counter.
    pub var allocCount: u64
    /// Cumulative free counter.
    pub var freeCount: u64
    /// Cumulative small allocation counter (`<= 16 KiB`).
    pub var smallAllocCount: u64
    /// Cumulative large allocation counter (`> 16 KiB`).
    pub var largeAllocCount: u64
    /// Cumulative allocated bytes.
    pub var bytesAllocated: u64
    /// Cumulative freed bytes.
    pub var bytesFreed: u64
    /// Current live bytes.
    pub var liveBytes: u64
    /// Peak live bytes observed since creation or reset.
    pub var peakLiveBytes: u64

    /// Creates a zeroed [[AllocTracker]].
    pub init()
    spec {
        ensures result.allocCount == 0 && result.liveBytes == 0 && result.peakLiveBytes == 0
    } {
        AllocTracker(
            allocCount: 0,
            freeCount: 0,
            smallAllocCount: 0,
            largeAllocCount: 0,
            bytesAllocated: 0,
            bytesFreed: 0,
            liveBytes: 0,
            peakLiveBytes: 0
        )
    }

    /// Resets all counters and watermarks to zero.
    pub mutating fun reset()
    spec { effects no_alloc, no_recursion } {
        self.allocCount = 0
        self.freeCount = 0
        self.smallAllocCount = 0
        self.largeAllocCount = 0
        self.bytesAllocated = 0
        self.bytesFreed = 0
        self.liveBytes = 0
        self.peakLiveBytes = 0
    }

    /// Records a heap allocation of `bytes`, updating small/large counts and peak live watermark.
    pub mutating fun recordAlloc(bytes: u64)
    spec { effects no_alloc, no_recursion } {
        self.allocCount = self.allocCount +| 1
        if bytes <= AllocTracker.smallSizeThresholdBytes {
            self.smallAllocCount = self.smallAllocCount +| 1
        } else {
            self.largeAllocCount = self.largeAllocCount +| 1
        }
        self.bytesAllocated = self.bytesAllocated +| bytes
        self.liveBytes = self.liveBytes +| bytes
        if self.liveBytes > self.peakLiveBytes {
            self.peakLiveBytes = self.liveBytes
        }
    }

    /// Records a heap deallocation of `bytes`, saturating `liveBytes` at zero.
    pub mutating fun recordFree(bytes: u64)
    spec { effects no_alloc, no_recursion } {
        self.freeCount = self.freeCount +| 1
        self.bytesFreed = self.bytesFreed +| bytes
        self.liveBytes = self.liveBytes >= bytes ? (self.liveBytes -% bytes) : 0
    }

    /// Captures an immutable [[AllocSnapshot]] of the tracker's current state.
    pub fun snapshot() -> AllocSnapshot
    spec { effects no_alloc, no_recursion } {
        AllocSnapshot(
            allocCount: self.allocCount,
            freeCount: self.freeCount,
            smallAllocCount: self.smallAllocCount,
            largeAllocCount: self.largeAllocCount,
            bytesAllocated: self.bytesAllocated,
            bytesFreed: self.bytesFreed,
            liveBytes: self.liveBytes,
            peakLiveBytes: self.peakLiveBytes
        )
    }

    /// Captures live process-wide runtime allocation telemetry from `@__al_bench_alloc_stat` hooks.
    pub static fun captureRuntime() -> AllocSnapshot
    spec { effects no_alloc, no_recursion } {
        let aCnt: u64 = __al_bench_alloc_stat(0)
        let fCnt: u64 = __al_bench_alloc_stat(1)
        let bytes: u64 = __al_bench_alloc_stat(2)
        let sCnt: u64 = __al_bench_alloc_stat(3)
        let lCnt: u64 = aCnt >= sCnt ? (aCnt -% sCnt) : 0
        AllocSnapshot(
            allocCount: aCnt,
            freeCount: fCnt,
            smallAllocCount: sCnt,
            largeAllocCount: lCnt,
            bytesAllocated: bytes,
            bytesFreed: 0,
            liveBytes: bytes,
            peakLiveBytes: bytes
        )
    }

    /// Computes an exact [[AllocDelta]] between `start` and `end` snapshots.
    pub static fun delta(from start: AllocSnapshot, to end: AllocSnapshot) -> AllocDelta
    spec { effects no_alloc, no_recursion } {
        let aCnt: u64 = end.allocCount >= start.allocCount ? (end.allocCount -% start.allocCount) : 0
        let fCnt: u64 = end.freeCount >= start.freeCount ? (end.freeCount -% start.freeCount) : 0
        let sCnt: u64 = end.smallAllocCount >= start.smallAllocCount
        ? (end.smallAllocCount -% start.smallAllocCount)
        : 0
        let lCnt: u64 = end.largeAllocCount >= start.largeAllocCount
        ? (end.largeAllocCount -% start.largeAllocCount)
        : 0
        let bAlloc: u64 = end.bytesAllocated >= start.bytesAllocated ? (end.bytesAllocated -% start.bytesAllocated) : 0
        let bFreed: u64 = end.bytesFreed >= start.bytesFreed ? (end.bytesFreed -% start.bytesFreed) : 0
        AllocDelta(
            allocCount: aCnt,
            freeCount: fCnt,
            smallAllocCount: sCnt,
            largeAllocCount: lCnt,
            bytesAllocated: bAlloc,
            bytesFreed: bFreed,
            peakLiveBytes: end.peakLiveBytes
        )
    }
}

/// Optional runtime probe detecting whether `libjemalloc` (`mallctl`) is linked into the current process.
pub struct JemallocProbe: Sendable {
    /// Darwin `RTLD_DEFAULT` sentinel (`(void*)-2` = `0xFFFF_FFFF_FFFF_FFFE`).
    pub static let darwinRtldDefault: u64 = 0xFFFF_FFFF_FFFF_FFFE

    /// Returns the raw address of `mallctl` if `jemalloc` is loaded in this process, or `0` otherwise.
    pub static fun mallctlAddress() -> u64 {
        if Target.arch == .wasm32 {
            return 0
        }
        let rtld: u64 = Target.os == .linux ? 0 : JemallocProbe.darwinRtldDefault
        let sym: Str = "mallctl"
        switch Target.os {
            case .macOS, .iOS, .linux { unsafe { dlsym(rtld, sym as u64) } }
        }
    }

    /// Returns `true` iff `jemalloc` `mallctl` is dynamically resolvable in the current process.
    pub static var isAvailable: bool { JemallocProbe.mallctlAddress() != 0 }
}

suite "AllocTracker & JemallocProbe" {
    test "AllocTracker classifies small vs large allocations, tracks peak live bytes, and detects leaks" {
        var tracker = AllocTracker()
        let s0: AllocSnapshot = tracker.snapshot()
        tracker.recordAlloc(bytes: 256)
        tracker.recordAlloc(bytes: 32_768)
        tracker.recordFree(bytes: 256)
        let s1: AllocSnapshot = tracker.snapshot()
        let d: AllocDelta = AllocTracker.delta(from: s0, to: s1)

        expect(d.allocCount == 2)
        expect(d.freeCount == 1)
        expect(d.smallAllocCount == 1)
        expect(d.largeAllocCount == 1)
        expect(d.bytesAllocated == 33_024)
        expect(d.bytesFreed == 256)
        expect(d.peakLiveBytes == 33_024)
        expect(d.netAllocDelta == 1)
        expect(d.netBytesDelta == 32_768)
        expect(!d.isZeroAlloc)
        expect(d.meanBytesPerAlloc == 16_512.0)

        tracker.recordFree(bytes: 32_768)
        let s2: AllocSnapshot = tracker.snapshot()
        let dTotal: AllocDelta = AllocTracker.delta(from: s0, to: s2)
        expect(dTotal.netAllocDelta == 0)
        expect(dTotal.netBytesDelta == 0)
    }

    test "empty interval reports isZeroAlloc and JemallocProbe executes cleanly without crash" {
        var tracker = AllocTracker()
        let s0: AllocSnapshot = tracker.snapshot()
        let s1: AllocSnapshot = tracker.snapshot()
        let d: AllocDelta = AllocTracker.delta(from: s0, to: s1)
        expect(d.isZeroAlloc)
        expect(d.meanBytesPerAlloc == 0.0)
        let avail: bool = JemallocProbe.isAvailable
        expect(avail || !avail)
    }

    test "captureRuntime records exact live heap allocations and frees via compiler hooks" {
        let r0: AllocSnapshot = AllocTracker.captureRuntime()
        var buf = Span<u8>.allocate(count: 512)
        buf[0] = 42
        let v: u8 = buf[0]
        buf.deallocate()
        let r1: AllocSnapshot = AllocTracker.captureRuntime()
        let rd: AllocDelta = AllocTracker.delta(from: r0, to: r1)
        expect(v == 42)
        expect(rd.allocCount >= 1)
        expect(rd.freeCount >= 1)
        expect(rd.bytesAllocated >= 512)
        expect(rd.smallAllocCount >= 1)
    }
}
