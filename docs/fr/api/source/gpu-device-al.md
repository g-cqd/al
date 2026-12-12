# gpu/device.al · Source · al

> Syntax-highlighted source code for al.std.gpu.device (gpu/device.al) with line anchors.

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
3. gpu/device.al

SOURCE · al.std.gpu.device

## gpu/device.al

[← Back to al.std.gpu.device API](https://g-cqd.github.io/al/fr/api/al-std-gpu-device) · [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al)

| [1](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L1) |

mod al.std.gpu.device

 |
| [2](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L2) | |
| [3](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L3) |

/// Typed error domain for Apple Silicon Metal GPU device, pipeline, and buffer operations.

 |
| [4](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L4) |

pub enum MetalError {

 |
| [5](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L5) |

    case no_device

 |
| [6](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L6) |

    case queue_creation_failed

 |
| [7](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L7) |

    case shader_compile_failed

 |
| [8](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L8) |

    case function_not_found

 |
| [9](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L9) |

    case pipeline_creation_failed

 |
| [10](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L10) |

    case buffer_allocation_failed

 |
| [11](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L11) |

}

 |
| [12](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L12) | |
| [13](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L13) |

/// Linear zero-copy Apple Silicon Unified Memory buffer (`MTLBuffer`, `storageModeShared`).

 |
| [14](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L14) |

///

 |
| [15](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L15) |

/// Declared `linear` so `AlCheck` proves at compile time that every allocated buffer is

 |
| [16](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L16) |

/// explicitly released (`defer { buf.release() }` or `buf.release()`) and never double-released.

 |
| [17](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L17) |

pub linear struct MetalBuffer {

 |
| [18](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L18) |

    let handle: u64

 |
| [19](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L19) |

    let contents: u64

 |
| [20](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L20) |

    let byte_len: usize

 |
| [21](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L21) | |
| [22](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L22) |

    /// Writes a 32-bit unsigned integer at element index `index` in shared Unified Memory.

 |
| [23](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L23) |

    pub fun write_u32(self, at index: usize, _ value: u32) {

 |
| [24](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L24) |

        ObjC.store_u32(self.contents, at: index, value)

 |
| [25](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L25) |

    }

 |
| [26](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L26) | |
| [27](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L27) |

    /// Reads a 32-bit unsigned integer from element index `index` in shared Unified Memory.

 |
| [28](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L28) |

    pub fun read_u32(self, at index: usize) -> u32 {

 |
| [29](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L29) |

        ObjC.load_u32(self.contents, at: index)

 |
| [30](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L30) |

    }

 |
| [31](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L31) | |
| [32](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L32) |

    /// Writes an IEEE-754 `f32` at element index `index` in shared Unified Memory.

 |
| [33](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L33) |

    pub fun write_f32(self, at index: usize, _ value: f32) {

 |
| [34](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L34) |

        ObjC.store_f32(self.contents, at: index, value)

 |
| [35](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L35) |

    }

 |
| [36](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L36) | |
| [37](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L37) |

    /// Reads an IEEE-754 `f32` from element index `index` in shared Unified Memory.

 |
| [38](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L38) |

    pub fun read_f32(self, at index: usize) -> f32 {

 |
| [39](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L39) |

        ObjC.load_f32(self.contents, at: index)

 |
| [40](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L40) |

    }

 |
| [41](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L41) | |
| [42](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L42) |

    /// Consumes this linear buffer handle and releases the underlying Objective-C `MTLBuffer`.

 |
| [43](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L43) |

    pub fun release(move self) {

 |
| [44](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L44) |

        if self.handle != 0 {

 |
| [45](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L45) |

            ObjC.void0(self.handle, "release")

 |
| [46](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L46) |

        }

 |
| [47](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L47) |

    }

 |
| [48](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L48) |

}

 |
| [49](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L49) | |
| [50](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L50) |

/// Linear compiled Apple Silicon Metal compute pipeline (`MTLComputePipelineState`).

 |
| [51](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L51) |

pub linear struct MetalPipeline {

 |
| [52](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L52) |

    let handle: u64

 |
| [53](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L53) | |
| [54](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L54) |

    /// Consumes this linear pipeline handle and releases the underlying `MTLComputePipelineState`.

 |
| [55](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L55) |

    pub fun release(move self) {

 |
| [56](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L56) |

        if self.handle != 0 {

 |
| [57](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L57) |

            ObjC.void0(self.handle, "release")

 |
| [58](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L58) |

        }

 |
| [59](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L59) |

    }

 |
| [60](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L60) |

}

 |
| [61](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L61) | |
| [62](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L62) |

/// Active Metal compute command encoder (`MTLCommandBuffer` + `MTLComputeCommandEncoder`).

 |
| [63](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L63) |

pub struct MetalEncoder {

 |
| [64](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L64) |

    let cmd: u64

 |
| [65](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L65) |

    let enc: u64

 |
| [66](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L66) | |
| [67](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L67) |

    /// Selects the compiled compute pipeline for subsequent dispatches.

 |
| [68](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L68) |

    pub fun set_pipeline(self, _ pipeline: MetalPipeline) {

 |
| [69](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L69) |

        ObjC.void1(self.enc, "setComputePipelineState:", pipeline.handle)

 |
| [70](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L70) |

    }

 |
| [71](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L71) | |
| [72](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L72) |

    /// Binds a `MetalBuffer` at buffer slot `index` with zero offset.

 |
| [73](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L73) |

    pub fun bind_buffer(self, _ buffer: MetalBuffer, at index: u64) {

 |
| [74](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L74) |

        ObjC.void3(self.enc, "setBuffer:offset:atIndex:", buffer.handle, 0, index)

 |
| [75](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L75) |

    }

 |
| [76](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L76) | |
| [77](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L77) |

    /// Binds a constant 32-bit unsigned integer uniform at buffer slot `index`.

 |
| [78](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L78) |

    pub fun bind_u32(self, _ value: u32, at index: u64) {

 |
| [79](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L79) |

        ObjC.set_bytes_u32(self.enc, value, at: index)

 |
| [80](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L80) |

    }

 |
| [81](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L81) | |
| [82](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L82) |

    /// Dispatches a 1D compute grid (`groups` threadgroups × `threads` threads per group).

 |
| [83](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L83) |

    pub fun dispatch_1d(self, groups: u32, threads: u32) {

 |
| [84](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L84) |

        ObjC.dispatch_1d(self.enc, groups: groups as u64, threads: threads as u64)

 |
| [85](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L85) |

    }

 |
| [86](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L86) | |
| [87](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L87) |

    /// Dispatches a 2D tiled compute grid (`gx × gy` threadgroups × `tx × ty` threads per tile).

 |
| [88](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L88) |

    pub fun dispatch_2d(self, gx: u32, gy: u32, tx: u32, ty: u32) {

 |
| [89](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L89) |

        ObjC.dispatch_2d(self.enc, gx: gx as u64, gy: gy as u64, tx: tx as u64, ty: ty as u64)

 |
| [90](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L90) |

    }

 |
| [91](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L91) | |
| [92](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L92) |

    /// Ends encoding, commits the command buffer to the GPU, and waits synchronously for completion.

 |
| [93](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L93) |

    pub fun commit_and_wait(self) {

 |
| [94](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L94) |

        ObjC.void0(self.enc, "endEncoding")

 |
| [95](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L95) |

        ObjC.void0(self.cmd, "commit")

 |
| [96](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L96) |

        ObjC.void0(self.cmd, "waitUntilCompleted")

 |
| [97](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L97) |

    }

 |
| [98](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L98) |

}

 |
| [99](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L99) | |
| [100](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L100) |

/// Linear Metal GPU command submission queue (`MTLCommandQueue`).

 |
| [101](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L101) |

pub linear struct MetalQueue {

 |
| [102](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L102) |

    let handle: u64

 |
| [103](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L103) | |
| [104](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L104) |

    /// Allocates a command buffer and opens a compute command encoder on this queue.

 |
| [105](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L105) |

    pub fun begin_compute(self) -> MetalEncoder {

 |
| [106](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L106) |

        let cmd: u64 = ObjC.msg0(self.handle, "commandBuffer")

 |
| [107](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L107) |

        let enc: u64 = ObjC.msg0(cmd, "computeCommandEncoder")

 |
| [108](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L108) |

        MetalEncoder(cmd: cmd, enc: enc)

 |
| [109](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L109) |

    }

 |
| [110](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L110) | |
| [111](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L111) |

    /// Consumes this linear queue handle and releases the underlying `MTLCommandQueue`.

 |
| [112](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L112) |

    pub fun release(move self) {

 |
| [113](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L113) |

        if self.handle != 0 {

 |
| [114](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L114) |

            ObjC.void0(self.handle, "release")

 |
| [115](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L115) |

        }

 |
| [116](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L116) |

    }

 |
| [117](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L117) |

}

 |
| [118](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L118) | |
| [119](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L119) |

/// Handle to the system default Apple Silicon Metal GPU (`MTLDevice`).

 |
| [120](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L120) |

pub struct MetalDevice {

 |
| [121](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L121) |

    let handle: u64

 |
| [122](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L122) | |
| [123](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L123) |

    /// Acquires the system default Metal GPU device, throwing `MetalError.no_device` if unavailable.

 |
| [124](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L124) |

    pub fun system_default() throws(MetalError) -> MetalDevice {

 |
| [125](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L125) |

        let raw: u64 = ObjC.metal_device()

 |
| [126](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L126) |

        if raw == 0 { throw MetalError.no_device }

 |
| [127](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L127) |

        MetalDevice(handle: raw)

 |
| [128](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L128) |

    }

 |
| [129](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L129) | |
| [130](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L130) |

    /// Creates a new linear `MetalQueue` on this device, throwing `MetalError.queue_creation_failed` on failure.

 |
| [131](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L131) |

    pub fun new_queue(self) throws(MetalError) -> MetalQueue {

 |
| [132](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L132) |

        let q: u64 = ObjC.msg0(self.handle, "newCommandQueue")

 |
| [133](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L133) |

        if q == 0 { throw MetalError.queue_creation_failed }

 |
| [134](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L134) |

        MetalQueue(handle: q)

 |
| [135](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L135) |

    }

 |
| [136](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L136) | |
| [137](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L137) |

    /// Compiles a Metal Shading Language (MSL) compute kernel into a linear [[MetalPipeline]].

 |
| [138](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L138) |

    ///

 |
| [139](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L139) |

    /// Release the returned pipeline with `defer { pipe.release() }` so `AlCheck` proves

 |
| [140](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L140) |

    /// zero GPU pipeline leaks on both normal return and `throw` paths.

 |
| [141](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L141) |

    ///

 |
| [142](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L142) |

    /// @param source Metal Shading Language source code containing the `kernel` function.

 |
| [143](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L143) |

    /// @param entry Name of the `kernel` entry point inside `source`.

 |
| [144](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L144) |

    /// @returns Linear [[MetalPipeline]] ready to bind on a [[MetalEncoder]].

 |
| [145](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L145) |

    /// @throws MetalError `shader_compile_failed`, `function_not_found`, or `pipeline_creation_failed`.

 |
| [146](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L146) |

    /// @see MetalEncoder, MetalBuffer

 |
| [147](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L147) |

    pub fun compile_pipeline(self, source: Str, entry: Str) throws(MetalError) -> MetalPipeline {

 |
| [148](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L148) |

        let src: u64 = ObjC.nsstring(source)

 |
| [149](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L149) |

        let library: u64 = ObjC.compile_library(self.handle, src)

 |
| [150](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L150) |

        if library == 0 { throw MetalError.shader_compile_failed }

 |
| [151](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L151) |

        let mtl_fn: u64 = ObjC.msg1(library, "newFunctionWithName:", ObjC.nsstring(entry))

 |
| [152](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L152) |

        if mtl_fn == 0 {

 |
| [153](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L153) |

            ObjC.void0(library, "release")

 |
| [154](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L154) |

            throw MetalError.function_not_found

 |
| [155](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L155) |

        }

 |
| [156](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L156) |

        let pipe: u64 = ObjC.msg2(self.handle, "newComputePipelineStateWithFunction:error:", mtl_fn, 0)

 |
| [157](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L157) |

        ObjC.void0(mtl_fn, "release")

 |
| [158](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L158) |

        ObjC.void0(library, "release")

 |
| [159](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L159) |

        if pipe == 0 { throw MetalError.pipeline_creation_failed }

 |
| [160](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L160) |

        MetalPipeline(handle: pipe)

 |
| [161](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L161) |

    }

 |
| [162](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L162) | |
| [163](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L163) |

    /// Allocates a linear `storageModeShared` zero-copy Unified Memory `MetalBuffer` of `bytes` bytes.

 |
| [164](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L164) |

    pub fun new_shared_buffer(self, bytes: usize) throws(MetalError) -> MetalBuffer {

 |
| [165](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L165) |

        let raw: u64 = ObjC.msg2(self.handle, "newBufferWithLength:options:", bytes as u64, 0)

 |
| [166](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L166) |

        if raw == 0 { throw MetalError.buffer_allocation_failed }

 |
| [167](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L167) |

        let ptr: u64 = ObjC.msg0(raw, "contents")

 |
| [168](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L168) |

        if ptr == 0 {

 |
| [169](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L169) |

            ObjC.void0(raw, "release")

 |
| [170](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L170) |

            throw MetalError.buffer_allocation_failed

 |
| [171](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L171) |

        }

 |
| [172](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L172) |

        MetalBuffer(handle: raw, contents: ptr, byte_len: bytes)

 |
| [173](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L173) |

    }

 |
| [174](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L174) |

}

 |
| [175](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L175) | |
| [176](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L176) |

suite "MetalDevice Linear GPU Wrappers & Typed throws(MetalError)" {

 |
| [177](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L177) |

    serialized throws test "MetalDevice allocates linear shared u32/f32 buffers & throws MetalError.shader_compile_failed on bad MSL" {

 |
| [178](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L178) |

        let dev: MetalDevice = try MetalDevice.system_default()

 |
| [179](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L179) |

        let buf: MetalBuffer = try dev.new_shared_buffer(bytes: 16384)

 |
| [180](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L180) |

        defer { buf.release() }

 |
| [181](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L181) |

        buf.write_u32(at: 0, 0xCAFEBABE)

 |
| [182](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L182) |

        buf.write_f32(at: 1, 3.5)

 |
| [183](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L183) | |
| [184](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L184) |

        let caught_compile_err: bool = do {

 |
| [185](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L185) |

            let bad: MetalPipeline = try dev.compile_pipeline(

 |
| [186](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L186) |

                source: "this is not valid metal shader syntax {{{",

 |
| [187](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L187) |

                entry: "missing"

 |
| [188](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L188) |

            )

 |
| [189](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L189) |

            defer { bad.release() }

 |
| [190](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L190) |

            false

 |
| [191](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L191) |

        } catch err {

 |
| [192](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L192) |

            switch err {

 |
| [193](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L193) |

                case .shader_compile_failed { true }

 |
| [194](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L194) |

                default { false }

 |
| [195](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L195) |

            }

 |
| [196](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L196) |

        }

 |
| [197](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L197) |

        buf.read_u32(at: 0) == 0xCAFEBABE && buf.read_f32(at: 1) == 3.5 && caught_compile_err

 |
| [198](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L198) |

    }

 |
| [199](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L199) |

}

 |
| [200](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L200) | |

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
