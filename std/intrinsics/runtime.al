/// Hardware timing-safety (`ConstantTime`), concurrency (`Atomic`, `Mutex`, `Semaphore`, `TaskGroup`), and Apple Objective-C bridge (`ObjC`) intrinsics.
///
/// ```al
/// var ran = true
/// if Target.os != .linux {
///     let saved: u64 = ConstantTime.beginTimingSafe()
///     ConstantTime.endTimingSafe(saved)
///     ran = true
/// }
/// expect(ran)
/// ```
proven mod al.std.intrinsics.runtime

/// Hardware timing-safety primitives: ARMv8.4 `PSTATE.DIT`, non-eliminable volatile `wipe`, optimization `barrier`, and branchless `select`.
pub struct ConstantTime {
    /// Enables Apple Silicon ARMv8.4 `PSTATE.DIT` (`timingsafe_enable_if_supported`) and returns the saved state token.
    pub native "intrinsic" static fun beginTimingSafe() -> u64

    /// Restores the saved `PSTATE.DIT` hardware state token returned by `beginTimingSafe()`.
    pub native "intrinsic" static fun endTimingSafe(_ saved: u64)

    /// Returns `true` when hardware Data Independent Timing (`PSTATE.DIT` bit 24) is currently active.
    pub native "intrinsic" static fun isDITEnabled() -> bool

    /// Branchless constant-time select returning `a` when `cond` is `true`, otherwise `b` (for `u32` or `u64`).
    pub native "intrinsic" static fun select<T>(_ cond: bool, _ a: T, _ b: T) -> T

    /// Zeroes `buf` using volatile `@llvm.memset.p0.i64(..., i1 true)` so `-O3` cannot eliminate secret wiping.
    pub native "intrinsic" static fun wipe<T>(buf: inout Span<T>)

    /// Optimization barrier preventing LLVM from folding secret-dependent expressions into branches.
    pub native "intrinsic" static fun barrier<T>(_ value: T) -> T
}

/// Hardware atomic operations on `Atomic<T>` lowering to ARM64 LSE (`LDAR`/`STLR`/`LDADDAL`/`CASAL`).
pub struct Atomic<T> {
    /// Atomically loads the current value with acquire (or `.sequentiallyConsistent`) ordering.
    pub native "intrinsic" fun load() -> T

    /// Atomically stores `value` with release (or `.sequentiallyConsistent`) ordering.
    pub native "intrinsic" mutating fun store(_ value: T)

    /// Atomically adds `delta` with acquire-release ordering and returns the previous value.
    pub native "intrinsic" mutating fun fetchAdd(_ delta: T) -> T

    /// Atomically subtracts `delta` with acquire-release ordering and returns the previous value.
    pub native "intrinsic" mutating fun fetchSubtract(_ delta: T) -> T

    /// Atomically replaces the stored value with `desired` if it equals `expected`, returning `true` on success.
    pub native "intrinsic" mutating fun compareExchange(expected: T, desired: T) -> bool

    /// Emits a full sequentially-consistent hardware memory fence (`DMB ISH` / `MFENCE`).
    pub native "intrinsic" fun fence()
}

/// Scoped hardware mutual exclusion intrinsic on `Mutex<T>` backed by Darwin `os_unfair_lock`.
pub struct Mutex<T> {
    /// Acquires the unfair lock, passes the guarded value to `body`, and releases the lock on exit.
    pub native "intrinsic" mutating fun withLock(_ body: (T) -> void)
}

/// OS counting semaphore intrinsics backed by Darwin `dispatch_semaphore` or POSIX `sem_t`.
pub struct Semaphore {
    /// Creates an OS counting semaphore with `initialCount` permits.
    pub native "intrinsic" static fun create(_ initialCount: i64) -> Semaphore

    /// Decrements the semaphore count, blocking the calling thread until a permit is available.
    pub native "intrinsic" mutating fun wait() -> i64

    /// Attempts to decrement the semaphore count without blocking; returns `true` if a permit was acquired.
    pub native "intrinsic" mutating fun tryWait() -> bool

    /// Increments the semaphore count, waking a waiting thread if any.
    pub native "intrinsic" mutating fun signal() -> i64

    /// Releases the underlying OS semaphore handle.
    pub native "intrinsic" mutating fun destroy()
}

/// Structured parallel POSIX thread pool intrinsic (`TaskGroup<T>`).
pub struct TaskGroup<T> {
    /// Runs `workers` parallel POSIX threads (worker `0` inline on caller thread, `1..<workers` on `pthread`s)
    /// capturing outer variables with zero heap allocation.
    pub native "intrinsic" static fun run(workers: u32, _ body: (usize) -> void)
}

/// Low-level Objective-C / Metal / AppKit runtime C-ABI intrinsics.
///
/// Prefer the safe `al.std.platform.gpu.device` (`MetalDevice`, `MetalBuffer`) and `al.std.ui` wrappers in application code.
pub struct ObjC {
    /// Returns the system default Apple Silicon `MTLDevice` handle (`MTLCreateSystemDefaultDevice`).
    pub native "intrinsic" static fun metalDevice() -> u64
    /// Looks up an Objective-C class pointer by name (`objc_getClass`).
    pub native "intrinsic" static fun cls(_ name: Str) -> u64
    /// Creates an Objective-C `NSString` from a UTF-8 `Str` literal.
    pub native "intrinsic" static fun nsstring(_ text: Str) -> u64
    /// Sends an Objective-C message with 0 pointer/integer arguments returning `u64`.
    pub native "intrinsic" static fun msg0(_ obj: u64, _ sel: Str) -> u64
    /// Sends an Objective-C message with 1 `u64` argument returning `u64`.
    pub native "intrinsic" static fun msg1(_ obj: u64, _ sel: Str, _ a0: u64) -> u64
    /// Sends an Objective-C message with 2 `u64` arguments returning `u64`.
    pub native "intrinsic" static fun msg2(_ obj: u64, _ sel: Str, _ a0: u64, _ a1: u64) -> u64
    /// Sends an Objective-C message with 3 `u64` arguments returning `u64`.
    pub native "intrinsic" static fun msg3(_ obj: u64, _ sel: Str, _ a0: u64, _ a1: u64, _ a2: u64) -> u64
    /// Sends an Objective-C message with 4 `u64` arguments returning `u64`.
    pub native "intrinsic" static fun msg4(_ obj: u64, _ sel: Str, _ a0: u64, _ a1: u64, _ a2: u64, _ a3: u64) -> u64
    /// Sends an Objective-C message with 0 arguments returning `f64` (e.g. `backingScaleFactor`).
    pub native "intrinsic" static fun msgFloat0(_ obj: u64, _ sel: Str) -> f64
    /// Sends an Objective-C message with 1 `f64` argument returning `u64`.
    pub native "intrinsic" static fun msgWithFloat1(_ obj: u64, _ sel: Str, _ a0: f64) -> u64
    /// Sends an Objective-C message returning a `CGPoint` (`2 * f64`) into raw scratch buffer `outPtr`.
    pub native "intrinsic" static fun msgPoint0(_ obj: u64, _ sel: Str, _ outPtr: u64)
    /// Sends an Objective-C message returning a `CGRect` (`4 * f64`) into raw scratch buffer `outPtr`.
    pub native "intrinsic" static fun msgRect0(_ obj: u64, _ sel: Str, _ outPtr: u64)
    /// Sends an Objective-C message taking a `CGRect` (`x, y, w, h`) plus 3 `u64` args returning `u64`.
    pub native "intrinsic" static fun msgRect3(_ obj: u64, _ sel: Str, _ x: f64, _ y: f64, _ w: f64, _ h: f64, _ a0: u64, _ a1: u64, _ a2: u64) -> u64
    /// Sends a `void`-returning Objective-C message with 0 arguments.
    pub native "intrinsic" static fun void0(_ obj: u64, _ sel: Str)
    /// Sends a `void`-returning Objective-C message with 1 `u64` argument.
    pub native "intrinsic" static fun void1(_ obj: u64, _ sel: Str, _ a0: u64)
    /// Sends a `void`-returning Objective-C message with 2 `u64` arguments.
    pub native "intrinsic" static fun void2(_ obj: u64, _ sel: Str, _ a0: u64, _ a1: u64)
    /// Sends a `void`-returning Objective-C message with 3 `u64` arguments.
    pub native "intrinsic" static fun void3(_ obj: u64, _ sel: Str, _ a0: u64, _ a1: u64, _ a2: u64)
    /// Sends a `void`-returning Objective-C message with 1 `f64` argument.
    pub native "intrinsic" static fun voidFloat1(_ obj: u64, _ sel: Str, _ a0: f64)
    /// Sends a `void`-returning Objective-C message with 2 `f64` arguments.
    pub native "intrinsic" static fun voidFloat2(_ obj: u64, _ sel: Str, _ a0: f64, _ a1: f64)
    /// Sends a `void`-returning Objective-C message with 4 `f64` arguments (e.g. `setBackgroundColor:` / `CGRect`).
    pub native "intrinsic" static fun voidFloat4(_ obj: u64, _ sel: Str, _ a0: f64, _ a1: f64, _ a2: f64, _ a3: f64)
    /// Compiles a Metal Shading Language source string into an `MTLLibrary` handle.
    pub native "intrinsic" static fun compileLibrary(_ device: u64, _ source: Str) -> u64
    /// Binds a scalar `u32` constant buffer at `index` on a Metal compute command encoder.
    pub native "intrinsic" static fun setBytes(_ encoder: u64, _ value: u32, _ index: u64)
    /// Dispatches a 1D Metal compute grid `(groups, threads)`.
    pub native "intrinsic" static fun dispatch1D(_ encoder: u64, _ groups: u32, _ threads: u32)
    /// Dispatches a 2D Metal compute grid `(gx, gy, tx, ty)`.
    pub native "intrinsic" static fun dispatch2D(_ encoder: u64, _ gx: u32, _ gy: u32, _ tx: u32, _ ty: u32)
    /// Loads a typed scalar (`u32` or `f32`) from a shared Metal buffer contents pointer at element `index`.
    pub native "intrinsic" static fun load<T>(_ ptr: u64, at index: u64) -> T
    /// Stores a typed scalar (`u32` or `f32`) into a shared Metal buffer contents pointer at element `index`.
    pub native "intrinsic" static fun store<T>(_ ptr: u64, at index: u64, _ value: T)
    /// Pushes an Objective-C `@autoreleasepool` frame (`objc_autoreleasePoolPush`).
    pub native "intrinsic" static fun autoreleasePush() -> u64
    /// Pops an Objective-C `@autoreleasepool` frame (`objc_autoreleasePoolPop`).
    pub native "intrinsic" static fun autoreleasePop(_ pool: u64)
    /// Attaches an AppKit live-resize delegate to `window` invoking `callback` on resize.
    pub native "intrinsic" static fun attachResizeDelegate(_ window: u64, _ callback: u64) -> u64
    /// Dispatches an AppKit `NSEvent` while coalescing live-resize callbacks.
    pub native "intrinsic" static fun sendEventWithResize(_ app: u64, _ event: u64)
}
