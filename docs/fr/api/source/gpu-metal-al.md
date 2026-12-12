# gpu/metal.al · Source · al

> Syntax-highlighted source code for al.std.gpu.metal (gpu/metal.al) with line anchors.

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

[← Back to al.std.gpu.metal API](https://g-cqd.github.io/al/fr/api/al-std-gpu-metal) · [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/gpu/metal.al)

| [1](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L1) |

mod al.std.gpu.metal

 |
| [2](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L2) | |
| [3](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L3) |

use al.std.gpu.device

 |
| [4](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L4) | |
| [5](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L5) |

/// Protocol seam separating Apple Silicon GPU compute (`Metal`) from deterministic headless

 |
| [6](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L6) |

/// CPU reference execution (`CpuReferenceDevice`) in CI tests.

 |
| [7](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L7) |

/// `FormalSAT` verifies `align_page` never shrinks `bytes` on every conforming compute device!

 |
| [8](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L8) |

pub protocol ComputeDevice {

 |
| [9](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L9) |

    fun is_gpu() -> bool

 |
| [10](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L10) |

    fun page_size() -> usize

 |
| [11](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L11) |

    fun align_page(_ bytes: usize) -> usize

 |
| [12](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L12) |

    spec {

 |
| [13](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L13) |

        requires bytes <= 0xFFFF0000

 |
| [14](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L14) |

        ensures result >= bytes

 |
| [15](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L15) |

    }

 |
| [16](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L16) |

}

 |
| [17](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L17) | |
| [18](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L18) |

/// Linear handle representing a Metal Unified Memory buffer (`storageModeShared` on Apple Silicon).

 |
| [19](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L19) |

pub linear struct UnifiedBuffer {

 |
| [20](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L20) |

    let byte_len: usize

 |
| [21](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L21) |

    let aligned_bytes: usize

 |
| [22](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L22) |

}

 |
| [23](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L23) | |
| [24](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L24) |

/// Apple Silicon Metal GPU geometry, 16 KiB Unified Memory alignment & typed-throwing kernel dispatch (`Metal: ComputeDevice`).

 |
| [25](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L25) |

pub struct Metal: ComputeDevice {

 |
| [26](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L26) |

    pub fun is_gpu() -> bool { true }

 |
| [27](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L27) | |
| [28](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L28) |

    /// Apple Silicon hardware virtual memory page size is 16 KiB (`16_384` bytes).

 |
| [29](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L29) |

    pub fun page_size() -> usize { 16384 }

 |
| [30](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L30) | |
| [31](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L31) |

    /// Apple Silicon GPU SIMD-group (warp/wavefront) width is 32 threads.

 |
| [32](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L32) |

    pub fun simd_width() -> u32 { 32 }

 |
| [33](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L33) | |
| [34](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L34) |

    /// Maximum threads per threadgroup on Apple M1–M4 GPUs.

 |
| [35](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L35) |

    pub fun max_threads_per_group() -> u32 { 1024 }

 |
| [36](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L36) | |
| [37](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L37) |

    /// Rounds `bytes` up to the next 16 KiB Apple Silicon page boundary.

 |
| [38](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L38) |

    pub fun align_page(_ bytes: usize) -> usize

 |
| [39](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L39) |

    spec {

 |
| [40](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L40) |

        requires bytes <= 0xFFFF0000

 |
| [41](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L41) |

        ensures result >= bytes

 |
| [42](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L42) |

        ensures (result & 16383) == 0

 |
| [43](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L43) |

    } {

 |
| [44](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L44) |

        (bytes + 16383) & (~16383)

 |
| [45](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L45) |

    }

 |
| [46](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L46) | |
| [47](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L47) |

    /// Computes threadgroup count for `element_count` items with `threads_per_group` threads.

 |
| [48](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L48) |

    pub fun threadgroups_for(_ element_count: u32, threads_per_group: u32) -> u32

 |
| [49](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L49) |

    spec {

 |
| [50](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L50) |

        requires threads_per_group >= 1 && threads_per_group <= 1024

 |
| [51](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L51) |

        ensures element_count == 0 ==> result == 0

 |
| [52](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L52) |

        ensures element_count > 0 ==> result >= 1

 |
| [53](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L53) |

    } {

 |
| [54](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L54) |

        element_count == 0 ? 0 : (((element_count - 1) / threads_per_group) + 1)

 |
| [55](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L55) |

    }

 |
| [56](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L56) | |
| [57](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L57) |

    /// Selects an optimal Apple Silicon threadgroup size (multiple of 32, clamped to `[32, 256]`).

 |
| [58](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L58) |

    pub fun optimal_threadgroup(_ element_count: u32) -> u32

 |
| [59](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L59) |

    spec {

 |
| [60](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L60) |

        ensures result >= 32 && result <= 256

 |
| [61](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L61) |

        ensures (result & 31) == 0

 |
| [62](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L62) |

    } {

 |
| [63](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L63) |

        element_count <= 32 ? 32 : (element_count <= 128 ? 128 : 256)

 |
| [64](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L64) |

    }

 |
| [65](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L65) | |
| [66](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L66) |

    /// Dispatches a 1D Apple Silicon Metal compute shader (`vec_add_u32`) over `count` elements

 |
| [67](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L67) |

    /// using linear `MetalDevice` / `MetalBuffer` / `MetalPipeline` + typed `throws(MetalError)` + `defer`.

 |
| [68](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L68) |

    pub fun run_vec_add_u32(count: usize, threads_per_group: u32) throws(MetalError) -> bool

 |
| [69](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L69) |

    spec {

 |
| [70](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L70) |

        requires count >= 1 && count <= 16_777_216

 |
| [71](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L71) |

        requires threads_per_group >= 1 && threads_per_group <= 1024

 |
| [72](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L72) |

    } {

 |
| [73](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L73) |

        let dev: MetalDevice = try MetalDevice.system_default()

 |
| [74](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L74) |

        let queue: MetalQueue = try dev.new_queue()

 |
| [75](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L75) |

        defer { queue.release() }

 |
| [76](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L76) |

        let pipe: MetalPipeline = try dev.compile_pipeline(

 |
| [77](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L77) |

            source: "#include <metal_stdlib>\nusing namespace metal;\nkernel void vec_add_u32(device const uint *a [[buffer(0)]], device const uint *b [[buffer(1)]], device uint *out [[buffer(2)]], constant uint &n [[buffer(3)]], uint tid [[thread_position_in_grid]]) { if (tid < n) out[tid] = a[tid] + b[tid]; }\n",

 |
| [78](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L78) |

            entry: "vec_add_u32"

 |
| [79](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L79) |

        )

 |
| [80](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L80) |

        defer { pipe.release() }

 |
| [81](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L81) | |
| [82](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L82) |

        let aligned: usize = Metal.align_page(count * 4)

 |
| [83](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L83) |

        let buf_a: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)

 |
| [84](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L84) |

        let buf_b: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)

 |
| [85](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L85) |

        let buf_out: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)

 |
| [86](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L86) |

        defer { buf_a.release(); buf_b.release(); buf_out.release() }

 |
| [87](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L87) | |
| [88](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L88) |

        for i in 0..count {

 |
| [89](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L89) |

            buf_a.write_u32(at: i, i as u32)

 |
| [90](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L90) |

            buf_b.write_u32(at: i, (i as u32) *% 2 +% 1)

 |
| [91](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L91) |

        }

 |
| [92](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L92) | |
| [93](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L93) |

        let enc: MetalEncoder = queue.begin_compute()

 |
| [94](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L94) |

        enc.set_pipeline(pipe)

 |
| [95](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L95) |

        enc.bind_buffer(buf_a, at: 0)

 |
| [96](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L96) |

        enc.bind_buffer(buf_b, at: 1)

 |
| [97](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L97) |

        enc.bind_buffer(buf_out, at: 2)

 |
| [98](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L98) |

        enc.bind_u32(count as u32, at: 3)

 |
| [99](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L99) |

        enc.dispatch_1d(groups: Metal.threadgroups_for(count as u32, threads_per_group: threads_per_group), threads: threads_per_group)

 |
| [100](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L100) |

        enc.commit_and_wait()

 |
| [101](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L101) | |
| [102](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L102) |

        let last_i: u32 = (count - 1) as u32

 |
| [103](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L103) |

        buf_out.read_u32(at: 0) == 1 && buf_out.read_u32(at: count - 1) == (last_i +% (last_i *% 2 +% 1))

 |
| [104](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L104) |

    }

 |
| [105](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L105) | |
| [106](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L106) |

    /// Dispatches a checked 2D tiled Metal compute kernel (`mat_add_2d`) over a `rows x cols` grid.

 |
| [107](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L107) |

    pub fun run_tiled_mat_add_u32(rows: u32, cols: u32, tile: u32) throws(MetalError) -> bool

 |
| [108](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L108) |

    spec {

 |
| [109](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L109) |

        requires rows >= 1 && rows <= 4096 && cols >= 1 && cols <= 4096

 |
| [110](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L110) |

        requires tile >= 1 && tile <= 32

 |
| [111](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L111) |

    } {

 |
| [112](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L112) |

        let dev: MetalDevice = try MetalDevice.system_default()

 |
| [113](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L113) |

        let queue: MetalQueue = try dev.new_queue()

 |
| [114](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L114) |

        defer { queue.release() }

 |
| [115](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L115) |

        let pipe: MetalPipeline = try dev.compile_pipeline(

 |
| [116](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L116) |

            source: "#include <metal_stdlib>\nusing namespace metal;\nkernel void mat_add_2d(device const uint *a [[buffer(0)]], device const uint *b [[buffer(1)]], device uint *out [[buffer(2)]], constant uint &cols [[buffer(3)]], uint2 gid [[thread_position_in_grid]]) { uint idx = gid.y * cols + gid.x; out[idx] = a[idx] + b[idx]; }\n",

 |
| [117](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L117) |

            entry: "mat_add_2d"

 |
| [118](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L118) |

        )

 |
| [119](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L119) |

        defer { pipe.release() }

 |
| [120](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L120) | |
| [121](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L121) |

        let total: usize = (rows as usize) * (cols as usize)

 |
| [122](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L122) |

        let aligned: usize = Metal.align_page(total * 4)

 |
| [123](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L123) |

        let buf_a: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)

 |
| [124](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L124) |

        let buf_b: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)

 |
| [125](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L125) |

        let buf_out: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)

 |
| [126](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L126) |

        defer { buf_a.release(); buf_b.release(); buf_out.release() }

 |
| [127](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L127) | |
| [128](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L128) |

        for i in 0..total {

 |
| [129](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L129) |

            buf_a.write_u32(at: i, (i as u32) +% 3)

 |
| [130](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L130) |

            buf_b.write_u32(at: i, (i as u32) *% 5)

 |
| [131](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L131) |

        }

 |
| [132](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L132) | |
| [133](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L133) |

        let enc: MetalEncoder = queue.begin_compute()

 |
| [134](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L134) |

        enc.set_pipeline(pipe)

 |
| [135](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L135) |

        enc.bind_buffer(buf_a, at: 0)

 |
| [136](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L136) |

        enc.bind_buffer(buf_b, at: 1)

 |
| [137](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L137) |

        enc.bind_buffer(buf_out, at: 2)

 |
| [138](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L138) |

        enc.bind_u32(cols, at: 3)

 |
| [139](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L139) |

        enc.dispatch_2d(

 |
| [140](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L140) |

            gx: Metal.threadgroups_for(cols, threads_per_group: tile),

 |
| [141](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L141) |

            gy: Metal.threadgroups_for(rows, threads_per_group: tile),

 |
| [142](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L142) |

            tx: tile,

 |
| [143](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L143) |

            ty: tile

 |
| [144](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L144) |

        )

 |
| [145](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L145) |

        enc.commit_and_wait()

 |
| [146](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L146) | |
| [147](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L147) |

        let li: u32 = (total - 1) as u32

 |
| [148](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L148) |

        buf_out.read_u32(at: 0) == 3 && buf_out.read_u32(at: total - 1) == ((li +% 3) +% (li *% 5))

 |
| [149](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L149) |

    }

 |
| [150](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L150) | |
| [151](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L151) |

    /// Dispatches a checked 2D shared-memory tiled `f32` GEMM (`C = A * B`, `n x n`, 16x16 tiles)

 |
| [152](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L152) |

    /// directly on the Apple Silicon GPU using linear `MetalBuffer` `f32` loads/stores + `throws(MetalError)`.

 |
| [153](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L153) |

    pub fun run_tiled_gemm_f32(n: u32, tile: u32) throws(MetalError) -> bool

 |
| [154](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L154) |

    spec {

 |
| [155](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L155) |

        requires n >= 16 && n <= 1024

 |
| [156](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L156) |

        requires tile == 16

 |
| [157](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L157) |

    } {

 |
| [158](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L158) |

        let dev: MetalDevice = try MetalDevice.system_default()

 |
| [159](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L159) |

        let queue: MetalQueue = try dev.new_queue()

 |
| [160](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L160) |

        defer { queue.release() }

 |
| [161](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L161) |

        let pipe: MetalPipeline = try dev.compile_pipeline(

 |
| [162](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L162) |

            source: "#include <metal_stdlib>\nusing namespace metal;\nkernel void gemm_tiled_f32(device const float *A [[buffer(0)]], device const float *B [[buffer(1)]], device float *C [[buffer(2)]], constant uint &N [[buffer(3)]], uint2 gid [[thread_position_in_grid]], uint2 lid [[thread_position_in_threadgroup]]) { threadgroup float As[16][16]; threadgroup float Bs[16][16]; float acc = 0.0f; uint tiles = N / 16; for (uint t = 0; t < tiles; ++t) { As[lid.y][lid.x] = A[gid.y * N + t * 16 + lid.x]; Bs[lid.y][lid.x] = B[(t * 16 + lid.y) * N + gid.x]; threadgroup_barrier(mem_flags::mem_threadgroup); for (uint k = 0; k < 16; ++k) { acc = fma(As[lid.y][k], Bs[k][lid.x], acc); } threadgroup_barrier(mem_flags::mem_threadgroup); } C[gid.y * N + gid.x] = acc; }\n",

 |
| [163](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L163) |

            entry: "gemm_tiled_f32"

 |
| [164](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L164) |

        )

 |
| [165](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L165) |

        defer { pipe.release() }

 |
| [166](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L166) | |
| [167](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L167) |

        let total: usize = (n as usize) * (n as usize)

 |
| [168](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L168) |

        let aligned: usize = Metal.align_page(total * 4)

 |
| [169](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L169) |

        let buf_a: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)

 |
| [170](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L170) |

        let buf_b: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)

 |
| [171](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L171) |

        let buf_c: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)

 |
| [172](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L172) |

        defer { buf_a.release(); buf_b.release(); buf_c.release() }

 |
| [173](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L173) | |
| [174](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L174) |

        // A[r, c] = 1.5f, B[r, c] = 2.0f => every C[r, c] = N * 3.0f!

 |
| [175](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L175) |

        for i in 0..total {

 |
| [176](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L176) |

            buf_a.write_f32(at: i, 1.5)

 |
| [177](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L177) |

            buf_b.write_f32(at: i, 2.0)

 |
| [178](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L178) |

        }

 |
| [179](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L179) | |
| [180](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L180) |

        let enc: MetalEncoder = queue.begin_compute()

 |
| [181](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L181) |

        enc.set_pipeline(pipe)

 |
| [182](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L182) |

        enc.bind_buffer(buf_a, at: 0)

 |
| [183](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L183) |

        enc.bind_buffer(buf_b, at: 1)

 |
| [184](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L184) |

        enc.bind_buffer(buf_c, at: 2)

 |
| [185](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L185) |

        enc.bind_u32(n, at: 3)

 |
| [186](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L186) |

        let g: u32 = Metal.threadgroups_for(n, threads_per_group: tile)

 |
| [187](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L187) |

        enc.dispatch_2d(gx: g, gy: g, tx: tile, ty: tile)

 |
| [188](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L188) |

        enc.commit_and_wait()

 |
| [189](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L189) | |
| [190](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L190) |

        let expected: f32 = (n as f32) * 3.0

 |
| [191](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L191) |

        buf_c.read_f32(at: 0) == expected && buf_c.read_f32(at: total - 1) == expected

 |
| [192](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L192) |

    }

 |
| [193](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L193) |

}

 |
| [194](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L194) | |
| [195](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L195) |

/// Deterministic headless CPU compute fallback (`CpuReferenceDevice: ComputeDevice`) for CI tests.

 |
| [196](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L196) |

pub struct CpuReferenceDevice: ComputeDevice {

 |
| [197](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L197) |

    var dispatches: u32

 |
| [198](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L198) | |
| [199](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L199) |

    pub fun is_gpu() -> bool { false }

 |
| [200](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L200) |

    pub fun page_size() -> usize { 128 }

 |
| [201](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L201) | |
| [202](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L202) |

    /// Rounds `bytes` up to a 128-byte Apple Silicon cache line.

 |
| [203](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L203) |

    pub fun align_page(_ bytes: usize) -> usize

 |
| [204](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L204) |

    spec {

 |
| [205](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L205) |

        requires bytes <= 0xFFFF0000

 |
| [206](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L206) |

        ensures result >= bytes

 |
| [207](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L207) |

        ensures (result & 127) == 0

 |
| [208](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L208) |

    } {

 |
| [209](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L209) |

        (bytes + 127) & (~127)

 |
| [210](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L210) |

    }

 |
| [211](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L211) | |
| [212](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L212) |

    pub fun create() -> CpuReferenceDevice {

 |
| [213](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L213) |

        CpuReferenceDevice(dispatches: 0)

 |
| [214](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L214) |

    }

 |
| [215](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L215) | |
| [216](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L216) |

    pub fun record_dispatch(mut self) -> u32 {

 |
| [217](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L217) |

        self.dispatches += 1

 |
| [218](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L218) |

        self.dispatches

 |
| [219](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L219) |

    }

 |
| [220](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L220) |

}

 |
| [221](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L221) | |
| [222](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L222) |

suite "ComputeDevice Protocol (Metal & CpuReferenceDevice)" {

 |
| [223](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L223) |

    test "Metal 16 KiB page alignment and threadgroup geometry" for count in [32, 1000, 1048576] {

 |
| [224](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L224) |

        let aligned: usize = Metal.align_page((count as usize) * 4)

 |
| [225](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L225) |

        let tg: u32 = Metal.optimal_threadgroup(count as u32)

 |
| [226](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L226) |

        let groups: u32 = Metal.threadgroups_for(count as u32, threads_per_group: tg)

 |
| [227](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L227) |

        Metal.is_gpu()

 |
| [228](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L228) |

            && aligned >= (count as usize) * 4

 |
| [229](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L229) |

            && (aligned & 16383) == 0

 |
| [230](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L230) |

            && (tg & 31) == 0

 |
| [231](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L231) |

            && groups >= 1

 |
| [232](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L232) |

    }

 |
| [233](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L233) | |
| [234](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L234) |

    test "CpuReferenceDevice conforms to ComputeDevice for deterministic headless CI tests" {

 |
| [235](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L235) |

        var dev: CpuReferenceDevice = CpuReferenceDevice.create()

 |
| [236](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L236) |

        let d1: u32 = dev.record_dispatch()

 |
| [237](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L237) |

        !CpuReferenceDevice.is_gpu()

 |
| [238](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L238) |

            && CpuReferenceDevice.align_page(1) == 128

 |
| [239](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L239) |

            && d1 == 1

 |
| [240](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L240) |

            && dev.dispatches == 1

 |
| [241](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L241) |

    }

 |
| [242](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L242) | |
| [243](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L243) |

    serialized throws test "Pure-al Metal dispatches 1,048,576-element vec_add_u32 via linear MetalDevice + throws(MetalError)" {

 |
| [244](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L244) |

        try Metal.run_vec_add_u32(count: 1_048_576, threads_per_group: 256)

 |
| [245](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L245) |

    }

 |
| [246](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L246) | |
| [247](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L247) |

    serialized throws test "Pure-al Metal dispatches 2D tiled 128x128 mat_add_2d via linear MetalDevice + throws(MetalError)" {

 |
| [248](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L248) |

        try Metal.run_tiled_mat_add_u32(rows: 128, cols: 128, tile: 16)

 |
| [249](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L249) |

    }

 |
| [250](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L250) | |
| [251](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L251) |

    serialized throws test "Pure-al Metal dispatches 2D shared-memory tiled 64x64 f32 FMA GEMM on Apple Silicon GPU" {

 |
| [252](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L252) |

        try Metal.run_tiled_gemm_f32(n: 64, tile: 16)

 |
| [253](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L253) |

    }

 |
| [254](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L254) |

}

 |
| [255](https://g-cqd.github.io/al/fr/api/source/gpu-metal-al#L255) | |

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
