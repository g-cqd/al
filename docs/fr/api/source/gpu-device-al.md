# gpu/device.al · Source · al

> Syntax-highlighted source code for al.std.gpu.device (gpu/device.al) with line anchors and clickable API links.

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

Typed linear Apple Silicon Metal GPU primitives ([`MetalDevice`](/fr/api/al-std-gpu-device/metaldevice), [`MetalQueue`](/fr/api/al-std-gpu-device/metalqueue), [`MetalPipeline`](/fr/api/al-std-gpu-device/metalpipeline), [`MetalBuffer`](/fr/api/al-std-gpu-device/metalbuffer), [`MetalEncoder`](/fr/api/al-std-gpu-device/metalencoder)) with `throws(MetalError)`.

[← Back to al.std.gpu.device API](https://g-cqd.github.io/al/fr/api/al-std-gpu-device) [View gpu/device.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/gpu/device.al)

Jump to definition

[MetalError :5](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L5) [MetalBuffer :18](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L18) [MetalPipeline :52](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L52) [MetalEncoder :64](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L64) [MetalQueue :102](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L102) [MetalDevice :121](https://g-cqd.github.io/al/fr/api/source/gpu-device-al#L121)

1.

/// Typed linear Apple Silicon Metal GPU primitives (`MetalDevice`, `MetalQueue`, `MetalPipeline`, `MetalBuffer`, `MetalEncoder`) with `throws(MetalError)`.

2.

mod al.std.gpu.device

3.
4.

/// Typed error domain for Apple Silicon Metal GPU device, pipeline, and buffer operations.

5.

pub enum MetalError {

6.

    case no_device

7.

    case queue_creation_failed

8.

    case shader_compile_failed

9.

    case function_not_found

10.

    case pipeline_creation_failed

11.

    case buffer_allocation_failed

12.

}

13.
14.

/// Linear zero-copy Apple Silicon Unified Memory buffer (`MTLBuffer`, `storageModeShared`).

15.

///

16.

/// Declared `linear` so `AlCheck` proves at compile time that every allocated buffer is

17.

/// explicitly released (`defer { buf.release() }` or `buf.release()`) and never double-released.

18.

pub linear struct MetalBuffer {

19.

    let handle: u64

20.

    let contents: u64

21.

    let byte_len: usize

22.
23.

    /// Writes a 32-bit unsigned integer at element index `index` in shared Unified Memory.

24.

    pub fun write_u32(self, at index: usize, _ value: u32) {

25.

        ObjC.store_u32(self.contents, at: index, value)

26.

    }

27.
28.

    /// Reads a 32-bit unsigned integer from element index `index` in shared Unified Memory.

29.

    pub fun read_u32(self, at index: usize) -> u32 {

30.

        ObjC.load_u32(self.contents, at: index)

31.

    }

32.
33.

    /// Writes an IEEE-754 `f32` at element index `index` in shared Unified Memory.

34.

    pub fun write_f32(self, at index: usize, _ value: f32) {

35.

        ObjC.store_f32(self.contents, at: index, value)

36.

    }

37.
38.

    /// Reads an IEEE-754 `f32` from element index `index` in shared Unified Memory.

39.

    pub fun read_f32(self, at index: usize) -> f32 {

40.

        ObjC.load_f32(self.contents, at: index)

41.

    }

42.
43.

    /// Consumes this linear buffer handle and releases the underlying Objective-C `MTLBuffer`.

44.

    pub fun release(move self) {

45.

        if self.handle != 0 {

46.

            ObjC.void0(self.handle, "release")

47.

        }

48.

    }

49.

}

50.
51.

/// Linear compiled Apple Silicon Metal compute pipeline (`MTLComputePipelineState`).

52.

pub linear struct MetalPipeline {

53.

    let handle: u64

54.
55.

    /// Consumes this linear pipeline handle and releases the underlying `MTLComputePipelineState`.

56.

    pub fun release(move self) {

57.

        if self.handle != 0 {

58.

            ObjC.void0(self.handle, "release")

59.

        }

60.

    }

61.

}

62.
63.

/// Active Metal compute command encoder (`MTLCommandBuffer` + `MTLComputeCommandEncoder`).

64.

pub struct MetalEncoder {

65.

    let cmd: u64

66.

    let enc: u64

67.
68.

    /// Selects the compiled compute pipeline for subsequent dispatches.

69.

    pub fun set_pipeline(self, _ pipeline: MetalPipeline) {

70.

        ObjC.void1(self.enc, "setComputePipelineState:", pipeline.handle)

71.

    }

72.
73.

    /// Binds a `MetalBuffer` at buffer slot `index` with zero offset.

74.

    pub fun bind_buffer(self, _ buffer: MetalBuffer, at index: u64) {

75.

        ObjC.void3(self.enc, "setBuffer:offset:atIndex:", buffer.handle, 0, index)

76.

    }

77.
78.

    /// Binds a constant 32-bit unsigned integer uniform at buffer slot `index`.

79.

    pub fun bind_u32(self, _ value: u32, at index: u64) {

80.

        ObjC.set_bytes_u32(self.enc, value, at: index)

81.

    }

82.
83.

    /// Dispatches a 1D compute grid (`groups` threadgroups × `threads` threads per group).

84.

    pub fun dispatch_1d(self, groups: u32, threads: u32) {

85.

        ObjC.dispatch_1d(self.enc, groups: groups as u64, threads: threads as u64)

86.

    }

87.
88.

    /// Dispatches a 2D tiled compute grid (`gx × gy` threadgroups × `tx × ty` threads per tile).

89.

    pub fun dispatch_2d(self, gx: u32, gy: u32, tx: u32, ty: u32) {

90.

        ObjC.dispatch_2d(self.enc, gx: gx as u64, gy: gy as u64, tx: tx as u64, ty: ty as u64)

91.

    }

92.
93.

    /// Ends encoding, commits the command buffer to the GPU, and waits synchronously for completion.

94.

    pub fun commit_and_wait(self) {

95.

        ObjC.void0(self.enc, "endEncoding")

96.

        ObjC.void0(self.cmd, "commit")

97.

        ObjC.void0(self.cmd, "waitUntilCompleted")

98.

    }

99.

}

100.
101.

/// Linear Metal GPU command submission queue (`MTLCommandQueue`).

102.

pub linear struct MetalQueue {

103.

    let handle: u64

104.
105.

    /// Allocates a command buffer and opens a compute command encoder on this queue.

106.

    pub fun begin_compute(self) -> MetalEncoder {

107.

        let cmd: u64 = ObjC.msg0(self.handle, "commandBuffer")

108.

        let enc: u64 = ObjC.msg0(cmd, "computeCommandEncoder")

109.

        MetalEncoder(cmd: cmd, enc: enc)

110.

    }

111.
112.

    /// Consumes this linear queue handle and releases the underlying `MTLCommandQueue`.

113.

    pub fun release(move self) {

114.

        if self.handle != 0 {

115.

            ObjC.void0(self.handle, "release")

116.

        }

117.

    }

118.

}

119.
120.

/// Handle to the system default Apple Silicon Metal GPU (`MTLDevice`).

121.

pub struct MetalDevice {

122.

    let handle: u64

123.
124.

    /// Acquires the system default Metal GPU device, throwing `MetalError.no_device` if unavailable.

125.

    pub fun system_default() throws(MetalError) -> MetalDevice {

126.

        let raw: u64 = ObjC.metal_device()

127.

        if raw == 0 { throw MetalError.no_device }

128.

        MetalDevice(handle: raw)

129.

    }

130.
131.

    /// Creates a new linear `MetalQueue` on this device, throwing `MetalError.queue_creation_failed` on failure.

132.

    pub fun new_queue(self) throws(MetalError) -> MetalQueue {

133.

        let q: u64 = ObjC.msg0(self.handle, "newCommandQueue")

134.

        if q == 0 { throw MetalError.queue_creation_failed }

135.

        MetalQueue(handle: q)

136.

    }

137.
138.

    /// Compiles a Metal Shading Language (MSL) compute kernel into a linear [[MetalPipeline]].

139.

    ///

140.

    /// Release the returned pipeline with `defer { pipe.release() }` so `AlCheck` proves

141.

    /// zero GPU pipeline leaks on both normal return and `throw` paths.

142.

    ///

143.

    /// @param source Metal Shading Language source code containing the `kernel` function.

144.

    /// @param entry Name of the `kernel` entry point inside `source`.

145.

    /// @returns Linear [[MetalPipeline]] ready to bind on a [[MetalEncoder]].

146.

    /// @throws MetalError `shader_compile_failed`, `function_not_found`, or `pipeline_creation_failed`.

147.

    /// @see MetalEncoder, MetalBuffer

148.

    pub fun compile_pipeline(self, source: Str, entry: Str) throws(MetalError) -> MetalPipeline {

149.

        let src: u64 = ObjC.nsstring(source)

150.

        let library: u64 = ObjC.compile_library(self.handle, src)

151.

        if library == 0 { throw MetalError.shader_compile_failed }

152.

        let mtl_fn: u64 = ObjC.msg1(library, "newFunctionWithName:", ObjC.nsstring(entry))

153.

        if mtl_fn == 0 {

154.

            ObjC.void0(library, "release")

155.

            throw MetalError.function_not_found

156.

        }

157.

        let pipe: u64 = ObjC.msg2(self.handle, "newComputePipelineStateWithFunction:error:", mtl_fn, 0)

158.

        ObjC.void0(mtl_fn, "release")

159.

        ObjC.void0(library, "release")

160.

        if pipe == 0 { throw MetalError.pipeline_creation_failed }

161.

        MetalPipeline(handle: pipe)

162.

    }

163.
164.

    /// Allocates a linear `storageModeShared` zero-copy Unified Memory `MetalBuffer` of `bytes` bytes.

165.

    pub fun new_shared_buffer(self, bytes: usize) throws(MetalError) -> MetalBuffer {

166.

        let raw: u64 = ObjC.msg2(self.handle, "newBufferWithLength:options:", bytes as u64, 0)

167.

        if raw == 0 { throw MetalError.buffer_allocation_failed }

168.

        let ptr: u64 = ObjC.msg0(raw, "contents")

169.

        if ptr == 0 {

170.

            ObjC.void0(raw, "release")

171.

            throw MetalError.buffer_allocation_failed

172.

        }

173.

        MetalBuffer(handle: raw, contents: ptr, byte_len: bytes)

174.

    }

175.

}

176.
177.

suite "MetalDevice Linear GPU Wrappers & Typed throws(MetalError)" {

178.

    serialized throws test "MetalDevice allocates linear shared u32/f32 buffers & throws MetalError.shader_compile_failed on bad MSL" {

179.

        let dev: MetalDevice = try MetalDevice.system_default()

180.

        let buf: MetalBuffer = try dev.new_shared_buffer(bytes: 16384)

181.

        defer { buf.release() }

182.

        buf.write_u32(at: 0, 0xCAFEBABE)

183.

        buf.write_f32(at: 1, 3.5)

184.
185.

        let caught_compile_err: bool = do {

186.

            let bad: MetalPipeline = try dev.compile_pipeline(

187.

                source: "this is not valid metal shader syntax {{{",

188.

                entry: "missing"

189.

            )

190.

            defer { bad.release() }

191.

            false

192.

        } catch err {

193.

            switch err {

194.

                case .shader_compile_failed { true }

195.

                default { false }

196.

            }

197.

        }

198.

        buf.read_u32(at: 0) == 0xCAFEBABE && buf.read_f32(at: 1) == 3.5 && caught_compile_err

199.

    }

200.

}

201.

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
