extension AlBuiltinDocs {
    static let stdlibEntries: [Entry] = simdEntries + concurrencyAndCryptoEntries + metalAndDataEntries

    private static let simdEntries: [Entry] = [
        Entry(
            name: "Simd2",
            signature: "struct Simd2<u64>",
            summary:
                "128-bit hardware SIMD vector of two `u64` lanes (`<2 x i64>`). Lowers directly to Apple Silicon NEON + ARMv8.2 SHA3 (`UMULL.2D`, `XAR`, `EOR3`, `EXT.16B`), x86-64 SSE/AVX2, and WASM `v128`.",
            example: "let v: Simd2<u64> = Simd2<u64>.load(buf, at: 0).xar(other, 32)"
        ),
        Entry(
            name: "load",
            owner: "Simd2",
            signature: "Simd2<u64>.load(_ buf: Span<u64>, at offset: usize) -> Simd2<u64>",
            summary: "Loads 2 contiguous `u64` lanes (`128` bits) starting at `buf[offset]`.",
            params: ["buf: Span<u64>", "at offset: usize"]
        ),
        Entry(
            name: "store",
            owner: "Simd2",
            signature: "v.store(mut buf: Span<u64>, at offset: usize)",
            summary: "Stores 2 `u64` lanes into `buf[offset ..< offset + 2]`.",
            params: ["mut buf: Span<u64>", "at offset: usize"]
        ),
        Entry(
            name: "blamka",
            owner: "Simd2",
            signature: "a.blamka(_ b: Simd2<u64>) -> Simd2<u64>",
            summary: "2-lane RFC 9106 BlaMka multiply-add (`a + b + 2 * lo32(a) * lo32(b)`) emitting NEON `UMULL.2D`.",
            params: ["b: Simd2<u64>"]
        ),
        Entry(
            name: "xar",
            owner: "Simd2",
            signature: "a.xar(_ b: Simd2<u64>, _ rot: u64) -> Simd2<u64>",
            summary: "Fused XOR-and-rotate-right emitting ARMv8.2 SHA3 `@llvm.aarch64.crypto.xar` (`XAR`).",
            params: ["b: Simd2<u64>", "rot: u64"]
        ),
        Entry(
            name: "eor3",
            owner: "Simd2",
            signature: "a.eor3(_ b: Simd2<u64>, _ c: Simd2<u64>) -> Simd2<u64>",
            summary: "3-way fused XOR emitting ARMv8.2 SHA3 `@llvm.aarch64.crypto.eor3u.v2i64` (`EOR3`).",
            params: ["b: Simd2<u64>", "c: Simd2<u64>"]
        ),
        Entry(
            name: "Simd4",
            signature: "struct Simd4<u32> / Simd4<f32>",
            summary:
                "128-bit hardware SIMD vector of four `u32` or `f32` lanes (`<4 x i32>` / `<4 x float>`), with hardware `fma(b, c)` lowering to NEON `FMLA.4S`."
        ),
        Entry(
            name: "fma",
            owner: "Simd4",
            signature: "a.fma(_ b: Simd4<f32>, _ c: Simd4<f32>) -> Simd4<f32>",
            summary:
                "Fused multiply-add (`a * b + c`) lowering to `@llvm.fma.v4f32` → Apple Silicon NEON `FMLA.4S` / AVX2 `VFMADD231PS`.",
            params: ["b: Simd4<f32>", "c: Simd4<f32>"]
        ),
        Entry(
            name: "Simd16",
            signature: "struct Simd16<u8>",
            summary:
                "128-bit hardware SIMD vector of sixteen `u8` lanes (`<16 x i8>`), ideal for byte scanning & UTF-8 fast paths.",
            example: "if Simd16<u8>.load(bytes, at: i).and(Simd16<u8>.splat(0x80)).all_zero() { i += 16 }"
        ),
        Entry(
            name: "splat",
            owner: "Simd16",
            signature: "Simd16<u8>.splat(_ byte: u8) -> Simd16<u8>",
            summary: "Broadcasts `byte` across all 16 lanes of a 128-bit vector.",
            params: ["byte: u8"]
        ),
        Entry(
            name: "all_zero",
            owner: "Simd16",
            signature: "v.all_zero() -> bool",
            summary: "Returns `true` when all 16 lanes are `0` (horizontal vector OR reduction)."
        )
    ]

    private static let concurrencyAndCryptoEntries: [Entry] = [
        Entry(
            name: "Atomic",
            signature: "struct Atomic<T>",
            summary:
                "Hardware atomic primitive (`load`, `store`, `fetch_add`, `fetch_sub`, `cmpxchg`) lowering to LLVM atomics → ARM64 LSE (`LDAR`/`STLR`/`LDADDAL`/`CASAL`)."
        ),
        Entry(
            name: "Mutex",
            signature: "struct Mutex<T>",
            summary:
                "Hardware mutual exclusion lock backed by Darwin `os_unfair_lock` with scoped `with_lock { val in ... }` closure access."
        ),
        Entry(
            name: "Semaphore",
            signature: "struct Semaphore",
            summary:
                "Counting OS semaphore backed directly by Darwin `dispatch_semaphore_create` / `wait` / `signal` / `destroy`."
        ),
        Entry(
            name: "TaskGroup",
            signature: "struct TaskGroup<T>",
            summary:
                "Structured parallel worker pool (`TaskGroup<T>.run(workers: N) { wid in ... }`) spawning real POSIX `pthread`s with caller-thread worker 0."
        ),
        Entry(
            name: "run",
            owner: "TaskGroup",
            signature: "TaskGroup<T>.run(workers: u32) { wid in ... }",
            summary:
                "Runs `workers` parallel POSIX threads (worker `0` inline on caller thread, `1..<workers` on `pthread`s) capturing outer variables with zero heap allocation.",
            params: ["workers: u32", "body: (usize) -> Void"]
        ),
        Entry(
            name: "ConstantTime",
            signature: "struct ConstantTime",
            summary:
                "Hardware timing-safety primitives: ARMv8.4 `PSTATE.DIT` (`begin_timing_safe` / `end_timing_safe`), non-eliminable volatile `wipe`, inline asm `barrier`, and `equal_bytes`."
        ),
        Entry(
            name: "wipe",
            owner: "ConstantTime",
            signature: "ConstantTime.wipe(mut buf: Span<T>)",
            summary:
                "Zeroes `buf` using volatile `@llvm.memset.p0.i64(..., i1 true)` so `-O3` cannot eliminate secret wiping.",
            params: ["mut buf: Span<T>"]
        ),
        Entry(
            name: "equal_bytes",
            owner: "ConstantTime",
            signature: "ConstantTime.equal_bytes(_ a: Span<u8>, _ b: Span<u8>) -> bool",
            summary: "Constant-time byte slice comparison with optimization barriers under `effects constant_time`.",
            params: ["a: Span<u8>", "b: Span<u8>"]
        ),
        Entry(
            name: "Blake2b",
            signature: "struct Blake2b (use al.std.crypto.blake2b)",
            summary:
                "Pure-`al` RFC 7693 BLAKE2b cryptographic hash (`Blake2b.hash(input, byte_len:, mut out, digest_len:)`)."
        ),
        Entry(
            name: "Argon2",
            signature: "struct Argon2 (use al.std.crypto.argon2)",
            summary:
                "Timing-safe NEON+SHA3 RFC 9106 Argon2 (`d`, `i`, `id`) KDF running under `PSTATE.DIT` + page-aligned `mmap`/`munmap` + volatile wipe."
        )
    ]

    private static let metalAndDataEntries: [Entry] = [
        Entry(
            name: "MetalDevice",
            signature: "struct MetalDevice (use al.std.gpu.device)",
            summary:
                "Ergonomic pure-`al` handle to Apple Silicon Metal GPU (`MTLDevice`). Acquires device via `MetalDevice.system_default()`, compiles MSL shaders, creates `MetalQueue` and zero-copy `MetalBuffer`s.",
            example:
                "let dev: MetalDevice = MetalDevice.system_default()\nlet buf: MetalBuffer = dev.new_shared_buffer(bytes: 16384)\ndefer { buf.release() }"
        ),
        Entry(
            name: "system_default",
            owner: "MetalDevice",
            signature: "MetalDevice.system_default() -> MetalDevice",
            summary: "Returns the system default Apple Silicon Metal GPU (`MTLCreateSystemDefaultDevice`)."
        ),
        Entry(
            name: "new_queue",
            owner: "MetalDevice",
            signature: "dev.new_queue() -> MetalQueue",
            summary:
                "Creates a Metal command submission queue (`newCommandQueue`). Release with `defer { queue.release() }`."
        ),
        Entry(
            name: "compile_pipeline",
            owner: "MetalDevice",
            signature: "dev.compile_pipeline(source: Str, entry: Str) -> MetalPipeline",
            summary:
                "Compiles Metal Shading Language (MSL) source and builds a compute pipeline for kernel function `entry`.",
            params: ["source: Str", "entry: Str"]
        ),
        Entry(
            name: "new_shared_buffer",
            owner: "MetalDevice",
            signature: "dev.new_shared_buffer(bytes: usize) -> MetalBuffer",
            summary: "Allocates a zero-copy `storageModeShared` Apple Silicon Unified Memory buffer.",
            params: ["bytes: usize"]
        ),
        Entry(
            name: "MetalBuffer",
            signature: "linear struct MetalBuffer (use al.std.gpu.device)",
            summary:
                "Linear zero-copy Apple Silicon Unified Memory buffer (`write_u32`, `read_u32`, `write_f32`, `read_f32`, `release(move self)`)."
        ),
        Entry(
            name: "MetalError",
            signature: "enum MetalError (use al.std.gpu.device)",
            summary:
                "Typed error enum thrown by `MetalDevice` (`no_device`, `queue_creation_failed`, `shader_compile_failed`, `function_not_found`, `pipeline_creation_failed`, `buffer_allocation_failed`)."
        ),
        Entry(
            name: "IoError",
            signature: "enum IoError (use al.std.io.file)",
            summary:
                "Typed error enum thrown by linear `File` and `InMemoryFileSystem` (`open_failed`, `write_failed`, `read_failed`, `permission_denied(i32)`)."
        ),
        Entry(
            name: "MetalPipeline",
            signature: "struct MetalPipeline (use al.std.gpu.device)",
            summary: "Compiled Metal compute pipeline state (`is_valid`, `release`)."
        ),
        Entry(
            name: "MetalEncoder",
            signature: "struct MetalEncoder (use al.std.gpu.device)",
            summary:
                "Active Metal compute command encoder (`set_pipeline`, `bind_buffer`, `bind_u32`, `dispatch_1d`, `dispatch_2d`, `commit_and_wait`)."
        ),
        Entry(
            name: "MetalQueue",
            signature: "struct MetalQueue (use al.std.gpu.device)",
            summary: "Metal GPU command queue (`begin_compute`, `is_valid`, `release`)."
        ),
        Entry(
            name: "ObjC",
            signature: "intrinsic struct ObjC",
            summary:
                "Low-level Objective-C runtime C-ABI intrinsics (`metal_device`, `nsstring`, `msg0..3`, `void0/1/3`, `set_bytes_u32`, `dispatch_1d`, `dispatch_2d`, `load_u32`, `store_u32`). Prefer `al.std.gpu.device` wrappers in application code."
        ),
        Entry(
            name: "BumpArena",
            signature: "struct BumpArena (use al.std.memory.arena)",
            summary:
                "Cache-line-aligned region bump allocator paired with `defer { HeapBuf.munmap_u64(...) }` for `O(1)` bulk teardown."
        ),
        Entry(
            name: "VecU64",
            signature: "struct VecU64 (use al.std.collections.vec)",
            summary: "Pure-`al` growable `u64` vector operations with `FormalSAT`-proven capacity doubling and bounds."
        ),
        Entry(
            name: "Dictionary",
            signature: "linear struct Dictionary<K, V> (use al.std.collections.dictionary)",
            summary:
                "Single-allocation `Simd16<u8>` SwissTable hash map keyed with OS-CSPRNG 128-bit SipHash-1-3 (`Hashable` + `Hasher`)."
        ),
        Entry(
            name: "Hasher",
            signature: "struct Hasher (use al.std.core.ops)",
            summary:
                "Keyed streaming SipHash-1-3 hasher (`Hashable.hash(self, into hasher: mut Hasher)`)."
        ),
        Entry(
            name: "Utf8",
            signature: "struct Utf8 (use al.std.text.utf8)",
            summary:
                "SIMD-accelerated (`Simd16<u8>`) RFC 3629 UTF-8 validator rejecting overlong encodings and UTF-16 surrogates."
        )
    ]
}
