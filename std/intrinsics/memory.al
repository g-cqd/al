/// Built-in `Span<T>` storage constructors, heap allocation intrinsics, and raw pointer operations (`UnsafeRawBuffer`).
///
/// Declarations in this file are compiler intrinsics (`native "intrinsic"`): their implementations are emitted
/// directly by `AlEmitLLVM` / `AlEmitC`, while this `.al` file is the single source of truth for `al doc` and `AlLSP`.
proven mod al.std.intrinsics.memory

/// Bounds-checked non-owning slice `(ptr, count: usize)`.
///
/// Loop indexing `a[i]` over `0..a.count` is proven in-bounds by `FormalSAT` (`span_index_in_bounds`).
pub struct Span<T> {
    /// A zeroed span of `count` elements in the stack frame (`count` is a compile-time constant; 64 KiB frame limit).
    ///
    /// ```al no-run
    /// var tmp = Span<u8>(stack: 64)
    /// ```
    pub native "intrinsic" init(stack count: usize)

    /// A zeroed heap span of `count` elements, automatically released when its enclosing scope ends.
    pub native "intrinsic" init(heap count: usize)

    /// Page-aligned anonymous memory (`MAP_PRIVATE | MAP_ANON`) for arenas or cryptographic working sets,
    /// wiped and unmapped when its enclosing scope ends.
    pub native "intrinsic" init(mapped count: usize)

    /// Allocates a zeroed span of `count` elements (stack for small constants `<= 4096`, otherwise scope-managed heap).
    pub native "intrinsic" init(capacity count: usize)

    /// Allocates a span of `count` elements filled with `value`.
    pub native "intrinsic" init(repeating value: T, count: usize)

    /// Non-owning view over `count` elements starting at raw pointer `start` (`unsafe` FFI/raw-buffer borrow;
    /// equivalent to `unsafe { start[0..count] }`, emitting zero-overhead inline `MK_SPAN` without `as Str`).
    pub native "intrinsic" init(_ start: *T, count: usize)

    /// Labeled form of `Span(_ start: *T, count:)` for explicit call-site clarity at FFI boundaries.
    pub native "intrinsic" init(unsafeStart start: *T, count: usize)

    /// Allocates a zeroed heap span that the function releases manually with `deallocate()`; the checker rejects
    /// leaks, double frees, and uses after release.
    pub native "intrinsic" static fun allocate(count: usize) -> Span<T>

    /// Releases a heap span obtained from `Span<T>.allocate(count:)` in the same function.
    pub native "intrinsic" fun deallocate()
}

/// Low-level owned raw-memory and pointer intrinsics backing linear containers and FFI bridges.
///
/// Calling `UnsafeRawBuffer` from a `safe` or `proven` user module requires `effects unsafe` or an `unsafe { ... }` block.
pub struct UnsafeRawBuffer {
    /// Allocates `bytes` of zero-initialized heap memory and returns its raw address (`0` on failure).
    pub native "intrinsic" static fun alloc(bytes: u64) -> u64

    /// Resizes a previously allocated raw buffer at `ptr` to `bytes`, returning the new address (`0` on failure).
    pub native "intrinsic" static fun realloc(_ ptr: u64, bytes: u64) -> u64

    /// Frees a raw heap buffer previously returned by `UnsafeRawBuffer.alloc` or `realloc`.
    pub native "intrinsic" static fun free(_ ptr: u64)

    /// Loads one element of type `T` at element index `index` from raw pointer `ptr`.
    pub native "intrinsic" static fun load<T>(_ ptr: u64, at index: u64) -> T

    /// Stores `value` of type `T` at element index `index` in raw pointer `ptr`.
    pub native "intrinsic" static fun store<T>(_ ptr: u64, at index: u64, _ value: T)

    /// Reads the byte at `index` from a `Str` literal view.
    pub native "intrinsic" static fun stringByte(_ s: Str, at index: u64) -> u8

    /// Returns the byte stride of type `T` in memory.
    pub native "intrinsic" static fun stride<T>() -> u64

    /// Loads a `u64` atomically with acquire ordering from an 8-byte aligned `Span<u64>` at `index`.
    pub native "intrinsic" static fun atomicLoad(_ buf: Span<u64>, at index: u64) -> u64

    /// Stores `value` atomically with release ordering into an 8-byte aligned `Span<u64>` at `index`.
    pub native "intrinsic" static fun atomicStore(buf: inout Span<u64>, at index: u64, _ value: u64)

    /// Loads 16 contiguous bytes as a `Simd16<u8>` vector from raw pointer `ptr` at byte offset `index`.
    pub native "intrinsic" static fun loadSIMD16(_ ptr: u64, at index: u64) -> Simd16<u8>

    /// Returns the `index`-th C-ABI `argv` string from a `main(argc, argv)` vector.
    pub native "intrinsic" static fun argvAt(_ argv: Str, at index: u64) -> Str

    /// Reinterprets a non-zero raw memory address as a `Str` pointer.
    pub native "intrinsic" static fun u64ToPointer(_ addr: u64) -> Str

    /// Returns the numeric address of a `Str` or pointer value as `u64`.
    pub native "intrinsic" static fun pointerToU64(_ s: Str) -> u64

    /// Wraps a raw pointer (`*T`, `Str`, or `u64` address) and element `count` into a typed `Span<T>`
    /// via universal inline `MK_SPAN` (all scalar/float/signed/unsigned types; prefer `unsafe { ptr[0..count] }` or `unsafe { Span(ptr, count: count) }`).
    pub native "intrinsic" static fun makeSpan<T>(_ ptr: Str, _ count: usize) -> Span<T>

    /// Aborts execution immediately via `@llvm.trap()`.
    pub native "intrinsic" static fun trap()

    /// Reads the per-thread `u64` thread-local storage slot.
    pub native "intrinsic" static fun tlsGet() -> u64

    /// Writes `value` into the per-thread `u64` thread-local storage slot.
    pub native "intrinsic" static fun tlsSet(_ value: u64)

    /// Invokes a raw C function pointer `fnPtr` with 0 `u64` arguments.
    pub native "intrinsic" static fun call0(_ fnPtr: u64) -> u64

    /// Invokes a raw C function pointer `fnPtr` with 1 `u64` argument.
    pub native "intrinsic" static fun call1(_ fnPtr: u64, _ a0: u64) -> u64

    /// Invokes a raw C function pointer `fnPtr` with 2 `u64` arguments.
    pub native "intrinsic" static fun call2(_ fnPtr: u64, _ a0: u64, _ a1: u64) -> u64

    /// Invokes a raw C function pointer `fnPtr` with 3 `u64` arguments.
    pub native "intrinsic" static fun call3(_ fnPtr: u64, _ a0: u64, _ a1: u64, _ a2: u64) -> u64

    /// Invokes a raw C function pointer `fnPtr` with 4 `u64` arguments.
    pub native "intrinsic" static fun call4(_ fnPtr: u64, _ a0: u64, _ a1: u64, _ a2: u64, _ a3: u64) -> u64

    /// Invokes a raw C function pointer `fnPtr` with 5 `u64` arguments.
    pub native "intrinsic" static fun call5(_ fnPtr: u64, _ a0: u64, _ a1: u64, _ a2: u64, _ a3: u64, _ a4: u64) -> u64

    /// Invokes a raw C function pointer `fnPtr` with 6 `u64` arguments.
    pub native "intrinsic" static fun call6(_ fnPtr: u64, _ a0: u64, _ a1: u64, _ a2: u64, _ a3: u64, _ a4: u64, _ a5: u64) -> u64

    /// Invokes a raw C function pointer `fnPtr` with 7 `u64` arguments.
    pub native "intrinsic" static fun call7(_ fnPtr: u64, _ a0: u64, _ a1: u64, _ a2: u64, _ a3: u64, _ a4: u64, _ a5: u64, _ a6: u64) -> u64
}
