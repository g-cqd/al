# gpu/metal.al · Source · al

> Syntax-highlighted source code for al.std.gpu.metal (gpu/metal.al) with line anchors and clickable API links.

[Retour](https://g-cqd.github.io/al/fr/api)

[Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

Guides

- [Tous les guides](https://g-cqd.github.io/al/fr/guides)
- [First Steps](https://g-cqd.github.io/al/fr/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/fr/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/fr/guides/13-documentation-format)

Référence

- [Standard Library API](https://g-cqd.github.io/al/fr/api)
- [Architecture](https://g-cqd.github.io/al/fr/architecture)

Navigation

Guides

- [Tous les guides](https://g-cqd.github.io/al/fr/guides)
- [First Steps](https://g-cqd.github.io/al/fr/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/fr/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/fr/guides/13-documentation-format)

Référence

- [Standard Library API](https://g-cqd.github.io/al/fr/api)
- [Architecture](https://g-cqd.github.io/al/fr/architecture)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. gpu/metal.al

SOURCE · al.std.gpu.metal

## gpu/metal.al

Apple Silicon Metal GPU compute geometry, 16 KiB page alignment, 1D/2D/GEMM dispatch ([`Metal`](/fr/api/al-std-gpu-metal/metal)), and deterministic CPU reference fallback ([`CpuReferenceDevice`](/fr/api/al-std-gpu-metal/cpureferencedevice)).

[← Back to al.std.gpu.metal API](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal) [View gpu/metal.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al)

Jump to definition

[ComputeDevice :9](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L9) [UnifiedBuffer :20](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L20) [Metal :26](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L26) [CpuReferenceDevice :198](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L198)

```al
/// Apple Silicon Metal GPU compute geometry, 16 KiB page alignment, 1D/2D/GEMM dispatch (`Metal`), and deterministic CPU reference fallback (`CpuReferenceDevice`).
mod al.std.gpu.metal

use al.std.gpu.device

/// Protocol seam separating Apple Silicon GPU compute (`Metal`) from deterministic headless
/// CPU reference execution (`CpuReferenceDevice`) in CI tests.
/// `FormalSAT` verifies `align_page` never shrinks `bytes` on every conforming compute device!
pub protocol ComputeDevice {
    fun is_gpu() -> bool
    fun page_size() -> usize
    fun align_page(_ bytes: usize) -> usize
    spec {
        requires bytes <= 0xFFFF0000
        ensures  result >= bytes
    }
}

/// Linear handle representing a Metal Unified Memory buffer (`storageModeShared` on Apple Silicon).
pub linear struct UnifiedBuffer {
    let byte_len: usize
    let aligned_bytes: usize
}

/// Apple Silicon Metal GPU geometry, 16 KiB Unified Memory alignment & typed-throwing kernel dispatch (`Metal: ComputeDevice`).
pub struct Metal: ComputeDevice {
    /// Returns `true` because [[Metal]] dispatches compute kernels onto the Apple Silicon GPU.
    pub fun is_gpu() -> bool { true }

    /// Apple Silicon hardware virtual memory page size is 16 KiB (`16_384` bytes).
    pub fun page_size() -> usize { 16384 }

    /// Apple Silicon GPU SIMD-group (warp/wavefront) width is 32 threads.
    pub fun simd_width() -> u32 { 32 }

    /// Maximum threads per threadgroup on Apple M1–M4 GPUs.
    pub fun max_threads_per_group() -> u32 { 1024 }

    /// Rounds `bytes` up to the next 16 KiB Apple Silicon page boundary.
    pub fun align_page(_ bytes: usize) -> usize
    spec {
        requires bytes <= 0xFFFF0000
        ensures  result >= bytes
        ensures  (result & 16383) == 0
    } {
        (bytes + 16383) & (~16383)
    }

    /// Computes threadgroup count for `element_count` items with `threads_per_group` threads.
    pub fun threadgroups_for(_ element_count: u32, threads_per_group: u32) -> u32
    spec {
        requires threads_per_group >= 1 && threads_per_group <= 1024
        ensures  element_count == 0 ==> result == 0
        ensures  element_count > 0 ==> result >= 1
    } {
        element_count == 0 ? 0 : (((element_count - 1) / threads_per_group) + 1)
    }

    /// Selects an optimal Apple Silicon threadgroup size (multiple of 32, clamped to `[32, 256]`).
    pub fun optimal_threadgroup(_ element_count: u32) -> u32
    spec {
        ensures result >= 32 && result <= 256
        ensures (result & 31) == 0
    } {
        element_count <= 32 ? 32 : (element_count <= 128 ? 128 : 256)
    }

    /// Dispatches a 1D Apple Silicon Metal compute shader (`vec_add_u32`) over `count` elements
    /// using linear `MetalDevice` / `MetalBuffer` / `MetalPipeline` + typed `throws(MetalError)` + `defer`.
    pub fun run_vec_add_u32(count: usize, threads_per_group: u32) throws(MetalError) -> bool
    spec {
        requires count >= 1 && count <= 16_777_216
        requires threads_per_group >= 1 && threads_per_group <= 1024
    } {
        let dev: MetalDevice = try MetalDevice.system_default()
        let queue: MetalQueue = try dev.new_queue()
        defer { queue.release() }
        let pipe: MetalPipeline = try dev.compile_pipeline(
            source: "#include <metal_stdlib>\nusing namespace metal;\nkernel void vec_add_u32(device const uint *a [[buffer(0)]], device const uint *b [[buffer(1)]], device uint *out [[buffer(2)]], constant uint &n [[buffer(3)]], uint tid [[thread_position_in_grid]]) { if (tid < n) out[tid] = a[tid] + b[tid]; }\n",
            entry: "vec_add_u32"
        )
        defer { pipe.release() }

        let aligned: usize = Metal.align_page(count * 4)
        let buf_a: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)
        let buf_b: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)
        let buf_out: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)
        defer { buf_a.release(); buf_b.release(); buf_out.release() }

        for i in 0..count {
            buf_a.write_u32(at: i, i as u32)
            buf_b.write_u32(at: i, (i as u32) *% 2 +% 1)
        }

        let enc: MetalEncoder = queue.begin_compute()
        enc.set_pipeline(pipe)
        enc.bind_buffer(buf_a, at: 0)
        enc.bind_buffer(buf_b, at: 1)
        enc.bind_buffer(buf_out, at: 2)
        enc.bind_u32(count as u32, at: 3)
        enc.dispatch_1d(groups: Metal.threadgroups_for(count as u32, threads_per_group: threads_per_group), threads: threads_per_group)
        enc.commit_and_wait()

        let last_i: u32 = (count - 1) as u32
        buf_out.read_u32(at: 0) == 1 && buf_out.read_u32(at: count - 1) == (last_i +% (last_i *% 2 +% 1))
    }

    /// Dispatches a checked 2D tiled Metal compute kernel (`mat_add_2d`) over a `rows x cols` grid.
    pub fun run_tiled_mat_add_u32(rows: u32, cols: u32, tile: u32) throws(MetalError) -> bool
    spec {
        requires rows >= 1 && rows <= 4096 && cols >= 1 && cols <= 4096
        requires tile >= 1 && tile <= 32
    } {
        let dev: MetalDevice = try MetalDevice.system_default()
        let queue: MetalQueue = try dev.new_queue()
        defer { queue.release() }
        let pipe: MetalPipeline = try dev.compile_pipeline(
            source: "#include <metal_stdlib>\nusing namespace metal;\nkernel void mat_add_2d(device const uint *a [[buffer(0)]], device const uint *b [[buffer(1)]], device uint *out [[buffer(2)]], constant uint &cols [[buffer(3)]], uint2 gid [[thread_position_in_grid]]) { uint idx = gid.y * cols + gid.x; out[idx] = a[idx] + b[idx]; }\n",
            entry: "mat_add_2d"
        )
        defer { pipe.release() }

        let total: usize = (rows as usize) * (cols as usize)
        let aligned: usize = Metal.align_page(total * 4)
        let buf_a: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)
        let buf_b: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)
        let buf_out: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)
        defer { buf_a.release(); buf_b.release(); buf_out.release() }

        for i in 0..total {
            buf_a.write_u32(at: i, (i as u32) +% 3)
            buf_b.write_u32(at: i, (i as u32) *% 5)
        }

        let enc: MetalEncoder = queue.begin_compute()
        enc.set_pipeline(pipe)
        enc.bind_buffer(buf_a, at: 0)
        enc.bind_buffer(buf_b, at: 1)
        enc.bind_buffer(buf_out, at: 2)
        enc.bind_u32(cols, at: 3)
        enc.dispatch_2d(
            gx: Metal.threadgroups_for(cols, threads_per_group: tile),
            gy: Metal.threadgroups_for(rows, threads_per_group: tile),
            tx: tile,
            ty: tile
        )
        enc.commit_and_wait()

        let li: u32 = (total - 1) as u32
        buf_out.read_u32(at: 0) == 3 && buf_out.read_u32(at: total - 1) == ((li +% 3) +% (li *% 5))
    }

    /// Dispatches a checked 2D shared-memory tiled `f32` GEMM (`C = A * B`, `n x n`, 16x16 tiles)
    /// directly on the Apple Silicon GPU using linear `MetalBuffer` `f32` loads/stores + `throws(MetalError)`.
    pub fun run_tiled_gemm_f32(n: u32, tile: u32) throws(MetalError) -> bool
    spec {
        requires n >= 16 && n <= 1024
        requires tile == 16
    } {
        let dev: MetalDevice = try MetalDevice.system_default()
        let queue: MetalQueue = try dev.new_queue()
        defer { queue.release() }
        let pipe: MetalPipeline = try dev.compile_pipeline(
            source: "#include <metal_stdlib>\nusing namespace metal;\nkernel void gemm_tiled_f32(device const float *A [[buffer(0)]], device const float *B [[buffer(1)]], device float *C [[buffer(2)]], constant uint &N [[buffer(3)]], uint2 gid [[thread_position_in_grid]], uint2 lid [[thread_position_in_threadgroup]]) { threadgroup float As[16][16]; threadgroup float Bs[16][16]; float acc = 0.0f; uint tiles = N / 16; for (uint t = 0; t < tiles; ++t) { As[lid.y][lid.x] = A[gid.y * N + t * 16 + lid.x]; Bs[lid.y][lid.x] = B[(t * 16 + lid.y) * N + gid.x]; threadgroup_barrier(mem_flags::mem_threadgroup); for (uint k = 0; k < 16; ++k) { acc = fma(As[lid.y][k], Bs[k][lid.x], acc); } threadgroup_barrier(mem_flags::mem_threadgroup); } C[gid.y * N + gid.x] = acc; }\n",
            entry: "gemm_tiled_f32"
        )
        defer { pipe.release() }

        let total: usize = (n as usize) * (n as usize)
        let aligned: usize = Metal.align_page(total * 4)
        let buf_a: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)
        let buf_b: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)
        let buf_c: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)
        defer { buf_a.release(); buf_b.release(); buf_c.release() }

        // A[r, c] = 1.5f, B[r, c] = 2.0f => every C[r, c] = N * 3.0f!
        for i in 0..total {
            buf_a.write_f32(at: i, 1.5)
            buf_b.write_f32(at: i, 2.0)
        }

        let enc: MetalEncoder = queue.begin_compute()
        enc.set_pipeline(pipe)
        enc.bind_buffer(buf_a, at: 0)
        enc.bind_buffer(buf_b, at: 1)
        enc.bind_buffer(buf_c, at: 2)
        enc.bind_u32(n, at: 3)
        let g: u32 = Metal.threadgroups_for(n, threads_per_group: tile)
        enc.dispatch_2d(gx: g, gy: g, tx: tile, ty: tile)
        enc.commit_and_wait()

        let expected: f32 = (n as f32) * 3.0
        buf_c.read_f32(at: 0) == expected && buf_c.read_f32(at: total - 1) == expected
    }
}

/// Deterministic headless CPU compute fallback (`CpuReferenceDevice: ComputeDevice`) for CI tests.
pub struct CpuReferenceDevice: ComputeDevice {
    var dispatches: u32

    /// Returns `false` because [[CpuReferenceDevice]] executes deterministically on CPU without GPU hardware.
    pub fun is_gpu() -> bool { false }

    /// Returns the 128-byte Apple Silicon CPU cache-line alignment unit (`128`).
    pub fun page_size() -> usize { 128 }

    /// Rounds `bytes` up to a 128-byte Apple Silicon cache line.
    ///
    /// @param bytes Unaligned byte count (`<= 0xFFFF0000`).
    /// @returns Byte count rounded up to a 128-byte multiple.
    pub fun align_page(_ bytes: usize) -> usize
    spec {
        requires bytes <= 0xFFFF0000
        ensures  result >= bytes
        ensures  (result & 127) == 0
    } {
        (bytes + 127) & (~127)
    }

    /// Creates a fresh [[CpuReferenceDevice]] with `0` recorded dispatches.
    ///
    /// @returns Initialized headless reference device.
    pub fun create() -> CpuReferenceDevice {
        CpuReferenceDevice(dispatches: 0)
    }

    /// Increments and returns the recorded dispatch counter for test assertions.
    ///
    /// @returns Updated total dispatch count.
    pub fun record_dispatch(mut self) -> u32 {
        self.dispatches += 1
        self.dispatches
    }
}

suite "ComputeDevice Protocol (Metal & CpuReferenceDevice)" {
    test "Metal 16 KiB page alignment and threadgroup geometry" for count in [32, 1000, 1048576] {
        let aligned: usize = Metal.align_page((count as usize) * 4)
        let tg: u32 = Metal.optimal_threadgroup(count as u32)
        let groups: u32 = Metal.threadgroups_for(count as u32, threads_per_group: tg)
        Metal.is_gpu()
            && aligned >= (count as usize) * 4
            && (aligned & 16383) == 0
            && (tg & 31) == 0
            && groups >= 1
    }

    test "CpuReferenceDevice conforms to ComputeDevice for deterministic headless CI tests" {
        var dev: CpuReferenceDevice = CpuReferenceDevice.create()
        let d1: u32 = dev.record_dispatch()
        !CpuReferenceDevice.is_gpu()
            && CpuReferenceDevice.align_page(1) == 128
            && d1 == 1
            && dev.dispatches == 1
    }

    serialized throws test "Pure-al Metal dispatches 1,048,576-element vec_add_u32 via linear MetalDevice + throws(MetalError)" {
        try Metal.run_vec_add_u32(count: 1_048_576, threads_per_group: 256)
    }

    serialized throws test "Pure-al Metal dispatches 2D tiled 128x128 mat_add_2d via linear MetalDevice + throws(MetalError)" {
        try Metal.run_tiled_mat_add_u32(rows: 128, cols: 128, tile: 16)
    }

    serialized throws test "Pure-al Metal dispatches 2D shared-memory tiled 64x64 f32 FMA GEMM on Apple Silicon GPU" {
        try Metal.run_tiled_gemm_f32(n: 64, tile: 16)
    }
}

```

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
