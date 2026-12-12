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

1.

/// Apple Silicon Metal GPU compute geometry, 16 KiB page alignment, 1D/2D/GEMM dispatch (`Metal`), and deterministic CPU reference fallback (`CpuReferenceDevice`).

2.

mod al.std.gpu.metal

3.
4.

use al.std.gpu.device

5.
6.

/// Protocol seam separating Apple Silicon GPU compute (`Metal`) from deterministic headless

7.

/// CPU reference execution (`CpuReferenceDevice`) in CI tests.

8.

/// `FormalSAT` verifies `align_page` never shrinks `bytes` on every conforming compute device!

9.

pub protocol ComputeDevice {

10.

    fun is_gpu() -> bool

11.

    fun page_size() -> usize

12.

    fun align_page(_ bytes: usize) -> usize

13.

    spec {

14.

        requires bytes <= 0xFFFF0000

15.

        ensures result >= bytes

16.

    }

17.

}

18.
19.

/// Linear handle representing a Metal Unified Memory buffer (`storageModeShared` on Apple Silicon).

20.

pub linear struct UnifiedBuffer {

21.

    let byte_len: usize

22.

    let aligned_bytes: usize

23.

}

24.
25.

/// Apple Silicon Metal GPU geometry, 16 KiB Unified Memory alignment & typed-throwing kernel dispatch (`Metal: ComputeDevice`).

26.

pub struct Metal: ComputeDevice {

27.

    /// Returns `true` because [[Metal]] dispatches compute kernels onto the Apple Silicon GPU.

28.

    pub fun is_gpu() -> bool { true }

29.
30.

    /// Apple Silicon hardware virtual memory page size is 16 KiB (`16_384` bytes).

31.

    pub fun page_size() -> usize { 16384 }

32.
33.

    /// Apple Silicon GPU SIMD-group (warp/wavefront) width is 32 threads.

34.

    pub fun simd_width() -> u32 { 32 }

35.
36.

    /// Maximum threads per threadgroup on Apple M1–M4 GPUs.

37.

    pub fun max_threads_per_group() -> u32 { 1024 }

38.
39.

    /// Rounds `bytes` up to the next 16 KiB Apple Silicon page boundary.

40.

    pub fun align_page(_ bytes: usize) -> usize

41.

    spec {

42.

        requires bytes <= 0xFFFF0000

43.

        ensures result >= bytes

44.

        ensures (result & 16383) == 0

45.

    } {

46.

        (bytes + 16383) & (~16383)

47.

    }

48.
49.

    /// Computes threadgroup count for `element_count` items with `threads_per_group` threads.

50.

    pub fun threadgroups_for(_ element_count: u32, threads_per_group: u32) -> u32

51.

    spec {

52.

        requires threads_per_group >= 1 && threads_per_group <= 1024

53.

        ensures element_count == 0 ==> result == 0

54.

        ensures element_count > 0 ==> result >= 1

55.

    } {

56.

        element_count == 0 ? 0 : (((element_count - 1) / threads_per_group) + 1)

57.

    }

58.
59.

    /// Selects an optimal Apple Silicon threadgroup size (multiple of 32, clamped to `[32, 256]`).

60.

    pub fun optimal_threadgroup(_ element_count: u32) -> u32

61.

    spec {

62.

        ensures result >= 32 && result <= 256

63.

        ensures (result & 31) == 0

64.

    } {

65.

        element_count <= 32 ? 32 : (element_count <= 128 ? 128 : 256)

66.

    }

67.
68.

    /// Dispatches a 1D Apple Silicon Metal compute shader (`vec_add_u32`) over `count` elements

69.

    /// using linear `MetalDevice` / `MetalBuffer` / `MetalPipeline` + typed `throws(MetalError)` + `defer`.

70.

    pub fun run_vec_add_u32(count: usize, threads_per_group: u32) throws(MetalError) -> bool

71.

    spec {

72.

        requires count >= 1 && count <= 16_777_216

73.

        requires threads_per_group >= 1 && threads_per_group <= 1024

74.

    } {

75.

        let dev: MetalDevice = try MetalDevice.system_default()

76.

        let queue: MetalQueue = try dev.new_queue()

77.

        defer { queue.release() }

78.

        let pipe: MetalPipeline = try dev.compile_pipeline(

79.

            source: "#include <metal_stdlib>\nusing namespace metal;\nkernel void vec_add_u32(device const uint *a [[buffer(0)]], device const uint *b [[buffer(1)]], device uint *out [[buffer(2)]], constant uint &n [[buffer(3)]], uint tid [[thread_position_in_grid]]) { if (tid < n) out[tid] = a[tid] + b[tid]; }\n",

80.

            entry: "vec_add_u32"

81.

        )

82.

        defer { pipe.release() }

83.
84.

        let aligned: usize = Metal.align_page(count * 4)

85.

        let buf_a: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)

86.

        let buf_b: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)

87.

        let buf_out: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)

88.

        defer { buf_a.release(); buf_b.release(); buf_out.release() }

89.
90.

        for i in 0..count {

91.

            buf_a.write_u32(at: i, i as u32)

92.

            buf_b.write_u32(at: i, (i as u32) *% 2 +% 1)

93.

        }

94.
95.

        let enc: MetalEncoder = queue.begin_compute()

96.

        enc.set_pipeline(pipe)

97.

        enc.bind_buffer(buf_a, at: 0)

98.

        enc.bind_buffer(buf_b, at: 1)

99.

        enc.bind_buffer(buf_out, at: 2)

100.

        enc.bind_u32(count as u32, at: 3)

101.

        enc.dispatch_1d(groups: Metal.threadgroups_for(count as u32, threads_per_group: threads_per_group), threads: threads_per_group)

102.

        enc.commit_and_wait()

103.
104.

        let last_i: u32 = (count - 1) as u32

105.

        buf_out.read_u32(at: 0) == 1 && buf_out.read_u32(at: count - 1) == (last_i +% (last_i *% 2 +% 1))

106.

    }

107.
108.

    /// Dispatches a checked 2D tiled Metal compute kernel (`mat_add_2d`) over a `rows x cols` grid.

109.

    pub fun run_tiled_mat_add_u32(rows: u32, cols: u32, tile: u32) throws(MetalError) -> bool

110.

    spec {

111.

        requires rows >= 1 && rows <= 4096 && cols >= 1 && cols <= 4096

112.

        requires tile >= 1 && tile <= 32

113.

    } {

114.

        let dev: MetalDevice = try MetalDevice.system_default()

115.

        let queue: MetalQueue = try dev.new_queue()

116.

        defer { queue.release() }

117.

        let pipe: MetalPipeline = try dev.compile_pipeline(

118.

            source: "#include <metal_stdlib>\nusing namespace metal;\nkernel void mat_add_2d(device const uint *a [[buffer(0)]], device const uint *b [[buffer(1)]], device uint *out [[buffer(2)]], constant uint &cols [[buffer(3)]], uint2 gid [[thread_position_in_grid]]) { uint idx = gid.y * cols + gid.x; out[idx] = a[idx] + b[idx]; }\n",

119.

            entry: "mat_add_2d"

120.

        )

121.

        defer { pipe.release() }

122.
123.

        let total: usize = (rows as usize) * (cols as usize)

124.

        let aligned: usize = Metal.align_page(total * 4)

125.

        let buf_a: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)

126.

        let buf_b: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)

127.

        let buf_out: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)

128.

        defer { buf_a.release(); buf_b.release(); buf_out.release() }

129.
130.

        for i in 0..total {

131.

            buf_a.write_u32(at: i, (i as u32) +% 3)

132.

            buf_b.write_u32(at: i, (i as u32) *% 5)

133.

        }

134.
135.

        let enc: MetalEncoder = queue.begin_compute()

136.

        enc.set_pipeline(pipe)

137.

        enc.bind_buffer(buf_a, at: 0)

138.

        enc.bind_buffer(buf_b, at: 1)

139.

        enc.bind_buffer(buf_out, at: 2)

140.

        enc.bind_u32(cols, at: 3)

141.

        enc.dispatch_2d(

142.

            gx: Metal.threadgroups_for(cols, threads_per_group: tile),

143.

            gy: Metal.threadgroups_for(rows, threads_per_group: tile),

144.

            tx: tile,

145.

            ty: tile

146.

        )

147.

        enc.commit_and_wait()

148.
149.

        let li: u32 = (total - 1) as u32

150.

        buf_out.read_u32(at: 0) == 3 && buf_out.read_u32(at: total - 1) == ((li +% 3) +% (li *% 5))

151.

    }

152.
153.

    /// Dispatches a checked 2D shared-memory tiled `f32` GEMM (`C = A * B`, `n x n`, 16x16 tiles)

154.

    /// directly on the Apple Silicon GPU using linear `MetalBuffer` `f32` loads/stores + `throws(MetalError)`.

155.

    pub fun run_tiled_gemm_f32(n: u32, tile: u32) throws(MetalError) -> bool

156.

    spec {

157.

        requires n >= 16 && n <= 1024

158.

        requires tile == 16

159.

    } {

160.

        let dev: MetalDevice = try MetalDevice.system_default()

161.

        let queue: MetalQueue = try dev.new_queue()

162.

        defer { queue.release() }

163.

        let pipe: MetalPipeline = try dev.compile_pipeline(

164.

            source: "#include <metal_stdlib>\nusing namespace metal;\nkernel void gemm_tiled_f32(device const float *A [[buffer(0)]], device const float *B [[buffer(1)]], device float *C [[buffer(2)]], constant uint &N [[buffer(3)]], uint2 gid [[thread_position_in_grid]], uint2 lid [[thread_position_in_threadgroup]]) { threadgroup float As[16][16]; threadgroup float Bs[16][16]; float acc = 0.0f; uint tiles = N / 16; for (uint t = 0; t < tiles; ++t) { As[lid.y][lid.x] = A[gid.y * N + t * 16 + lid.x]; Bs[lid.y][lid.x] = B[(t * 16 + lid.y) * N + gid.x]; threadgroup_barrier(mem_flags::mem_threadgroup); for (uint k = 0; k < 16; ++k) { acc = fma(As[lid.y][k], Bs[k][lid.x], acc); } threadgroup_barrier(mem_flags::mem_threadgroup); } C[gid.y * N + gid.x] = acc; }\n",

165.

            entry: "gemm_tiled_f32"

166.

        )

167.

        defer { pipe.release() }

168.
169.

        let total: usize = (n as usize) * (n as usize)

170.

        let aligned: usize = Metal.align_page(total * 4)

171.

        let buf_a: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)

172.

        let buf_b: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)

173.

        let buf_c: MetalBuffer = try dev.new_shared_buffer(bytes: aligned)

174.

        defer { buf_a.release(); buf_b.release(); buf_c.release() }

175.
176.

        // A[r, c] = 1.5f, B[r, c] = 2.0f => every C[r, c] = N * 3.0f!

177.

        for i in 0..total {

178.

            buf_a.write_f32(at: i, 1.5)

179.

            buf_b.write_f32(at: i, 2.0)

180.

        }

181.
182.

        let enc: MetalEncoder = queue.begin_compute()

183.

        enc.set_pipeline(pipe)

184.

        enc.bind_buffer(buf_a, at: 0)

185.

        enc.bind_buffer(buf_b, at: 1)

186.

        enc.bind_buffer(buf_c, at: 2)

187.

        enc.bind_u32(n, at: 3)

188.

        let g: u32 = Metal.threadgroups_for(n, threads_per_group: tile)

189.

        enc.dispatch_2d(gx: g, gy: g, tx: tile, ty: tile)

190.

        enc.commit_and_wait()

191.
192.

        let expected: f32 = (n as f32) * 3.0

193.

        buf_c.read_f32(at: 0) == expected && buf_c.read_f32(at: total - 1) == expected

194.

    }

195.

}

196.
197.

/// Deterministic headless CPU compute fallback (`CpuReferenceDevice: ComputeDevice`) for CI tests.

198.

pub struct CpuReferenceDevice: ComputeDevice {

199.

    var dispatches: u32

200.
201.

    /// Returns `false` because [[CpuReferenceDevice]] executes deterministically on CPU without GPU hardware.

202.

    pub fun is_gpu() -> bool { false }

203.
204.

    /// Returns the 128-byte Apple Silicon CPU cache-line alignment unit (`128`).

205.

    pub fun page_size() -> usize { 128 }

206.
207.

    /// Rounds `bytes` up to a 128-byte Apple Silicon cache line.

208.

    ///

209.

    /// @param bytes Unaligned byte count (`<= 0xFFFF0000`).

210.

    /// @returns Byte count rounded up to a 128-byte multiple.

211.

    pub fun align_page(_ bytes: usize) -> usize

212.

    spec {

213.

        requires bytes <= 0xFFFF0000

214.

        ensures result >= bytes

215.

        ensures (result & 127) == 0

216.

    } {

217.

        (bytes + 127) & (~127)

218.

    }

219.
220.

    /// Creates a fresh [[CpuReferenceDevice]] with `0` recorded dispatches.

221.

    ///

222.

    /// @returns Initialized headless reference device.

223.

    pub fun create() -> CpuReferenceDevice {

224.

        CpuReferenceDevice(dispatches: 0)

225.

    }

226.
227.

    /// Increments and returns the recorded dispatch counter for test assertions.

228.

    ///

229.

    /// @returns Updated total dispatch count.

230.

    pub fun record_dispatch(mut self) -> u32 {

231.

        self.dispatches += 1

232.

        self.dispatches

233.

    }

234.

}

235.
236.

suite "ComputeDevice Protocol (Metal & CpuReferenceDevice)" {

237.

    test "Metal 16 KiB page alignment and threadgroup geometry" for count in [32, 1000, 1048576] {

238.

        let aligned: usize = Metal.align_page((count as usize) * 4)

239.

        let tg: u32 = Metal.optimal_threadgroup(count as u32)

240.

        let groups: u32 = Metal.threadgroups_for(count as u32, threads_per_group: tg)

241.

        Metal.is_gpu()

242.

            && aligned >= (count as usize) * 4

243.

            && (aligned & 16383) == 0

244.

            && (tg & 31) == 0

245.

            && groups >= 1

246.

    }

247.
248.

    test "CpuReferenceDevice conforms to ComputeDevice for deterministic headless CI tests" {

249.

        var dev: CpuReferenceDevice = CpuReferenceDevice.create()

250.

        let d1: u32 = dev.record_dispatch()

251.

        !CpuReferenceDevice.is_gpu()

252.

            && CpuReferenceDevice.align_page(1) == 128

253.

            && d1 == 1

254.

            && dev.dispatches == 1

255.

    }

256.
257.

    serialized throws test "Pure-al Metal dispatches 1,048,576-element vec_add_u32 via linear MetalDevice + throws(MetalError)" {

258.

        try Metal.run_vec_add_u32(count: 1_048_576, threads_per_group: 256)

259.

    }

260.
261.

    serialized throws test "Pure-al Metal dispatches 2D tiled 128x128 mat_add_2d via linear MetalDevice + throws(MetalError)" {

262.

        try Metal.run_tiled_mat_add_u32(rows: 128, cols: 128, tile: 16)

263.

    }

264.
265.

    serialized throws test "Pure-al Metal dispatches 2D shared-memory tiled 64x64 f32 FMA GEMM on Apple Silicon GPU" {

266.

        try Metal.run_tiled_gemm_f32(n: 64, tile: 16)

267.

    }

268.

}

269.

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
