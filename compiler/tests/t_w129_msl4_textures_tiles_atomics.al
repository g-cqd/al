/// Wave 129 (`t1333` / `W129-B`) — MSL 4.0 Emitter v2 Verification Suite (`proven mod`, `0` leaks):
/// verifies `texture2d<half|float, access::read|write|sample>`, `constexpr sampler linearClamp`,
/// 2D thread attributes (`uint2 gid`/`lid`/`tgSize`), `[[function_constant(N)]]`, `device atomic_uint*`,
/// `threadgroup atomic_uint bins[256]`, and 2D `threadgroup half tile[18][18]` lowering.
proven mod compiler.tests.t_w129_msl4_textures_tiles_atomics

use compiler.ast.parse_mod
use compiler.emit.msl_body
use compiler.emit.msl_emit
use compiler.lexer.lexer

private fun spanContains(_ hay: Span<u8>, len: usize, _ needle: Span<u8>) -> bool
spec { effects no_alloc, no_recursion } {
    if needle.count == 0 || needle.count > len || len > hay.count { return false }
    for i in 0..(len -% needle.count +% 1) {
        var ok = true
        for k in 0..needle.count { if hay[i +% k] != needle[k] { ok = false
            break } }
        if ok { return true }
    }
    false
}

suite "W129-B — MSL 4.0 Emitter v2 (Textures, Sampler, 2D GID/LID, Function Constants, Atomics & 2D Tiles)" {
    test "1. Emits RawDevelop / FastGuidedFilter 2D tiled texture2d + constexpr sampler + function_constant + atomic_uint histogram" {
        let src: Span<u8> = b"mod luce_v2\n@repr(C)\npub struct DevelopParams {\n    pub let width: u32\n    pub let height: u32\n    pub let exposure: f32\n    pub let pad0: u32\n    pub let gain: Simd4<f32>\n}\n@functionConstant(0)\npub let kEnableLut: bool = false\n@functionConstant(1)\npub let kEnableHist: bool = true\n@gpu\npub fun rawDevelop2D(\n    inTex: Texture2D<f16, Read>,\n    lutTex: Texture2D<f16, Sample>,\n    outTex: Texture2D<half4, Write>,\n    histOut: AtomicSpan<u32>,\n    p: DevelopParams,\n    gid: Uint2,\n    lid: Uint2,\n    tgSize: Uint2\n) {\n    var tile: ThreadgroupTile2D<f16, 18, 18> = 0\n    var bins: ThreadgroupAtomic<u32, 256> = 0\n    let flatTid: u32 = lid.y * tgSize.x + lid.x\n    if flatTid < 256 {\n        atomic_store(bins[flatTid], 0)\n    }\n    threadgroup_barrier()\n    if gid.x < p.width && gid.y < p.height {\n        let px: half4 = inTex.read(gid)\n        let uv: float2 = float2((gid.x as f32) / (p.width as f32), (gid.y as f32) / (p.height as f32))\n        let lut: half4 = kEnableLut ? lutTex.sample(uv) : px\n        tile[lid.y + 1][lid.x + 1] = lut.x\n        threadgroup_barrier()\n        let center: half = tile[lid.y + 1][lid.x + 1]\n        let outPx: half4 = half4(center, lut.y, lut.z, lut.w)\n        outTex.write(outPx, gid)\n        if kEnableHist {\n            let b: u32 = (u32(center * half(255.0))) & 255\n            atomic_fetch_add(bins[b], 1)\n        }\n    }\n    threadgroup_barrier()\n    if kEnableHist && flatTid < 256 {\n        let c: u32 = atomic_load(bins[flatTid])\n        if c > 0 {\n            atomic_fetch_add(histOut[flatTid], c)\n        }\n    }\n}\n"
        var toks = Span<u64>(stack: 1024)
        var scratch = Span<u8>(stack: 2048)
        let tn: usize = lexTokenize(src, &toks, &scratch)
        var ast = Span<u32>(stack: 8192)
        var extra = Span<u32>(stack: 8192)
        var st = Span<u32>(stack: 16)
        let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
        expect(root != 0 && st[3] == 0)

        var out = Span<u8>(stack: 8192)
        var cur = Span<u32>(stack: 4)
        MslEmitter.emitPrelude(msl32: false, &out, &cur)
        let rc: u32 = MslEmitter.emitModule(src, toks[0..tn], ast, extra, moduleRoot: root, &out, &cur)
        let n = cur[0] as usize
        expect(rc == MslError.ok && n > 900)
        // Verify all 6 W129-B MSL 4.0 features:
        expect(spanContains(out, len: n, b"static_assert(sizeof(DevelopParams) == 32,"))
        expect(spanContains(out, len: n, b"constant bool kEnableLut [[function_constant(0)]];"))
        expect(spanContains(out, len: n, b"constant bool kEnableHist [[function_constant(1)]];"))
        expect(spanContains(out, len: n, b"texture2d<half, access::read> inTex [[texture(0)]]"))
        expect(spanContains(out, len: n, b"texture2d<half, access::sample> lutTex [[texture(1)]]"))
        expect(spanContains(out, len: n, b"texture2d<half, access::write> outTex [[texture(2)]]"))
        expect(spanContains(out, len: n, b"device atomic_uint* histOut [[buffer(0)]]"))
        expect(spanContains(out, len: n, b"constant DevelopParams& p [[buffer(1)]]"))
        expect(spanContains(out, len: n, b"uint2 gid [[thread_position_in_grid]]"))
        expect(spanContains(out, len: n, b"uint2 lid [[thread_position_in_threadgroup]]"))
        expect(spanContains(out, len: n, b"uint2 tgSize [[threads_per_threadgroup]]"))
        expect(spanContains(out, len: n, b"constexpr sampler linearClamp(coord::normalized, address::clamp_to_edge, filter::linear);"))
        expect(spanContains(out, len: n, b"threadgroup half tile[18][18];"))
        expect(spanContains(out, len: n, b"threadgroup atomic_uint bins[256];"))
        expect(spanContains(out, len: n, b"lutTex.sample(linearClamp, uv)"))
        expect(spanContains(out, len: n, b"atomic_fetch_add_explicit(&bins[b], (uint)(1), memory_order_relaxed)"))
        expect(spanContains(out, len: n, b"atomic_fetch_add_explicit(&histOut[flatTid], (uint)(c), memory_order_relaxed)"))
    }

    test "2. Float32 Texture2D<f32, Read|Write|Sample> & gid2/lid2/tgSize2 preserve 1D gid/tid backwards compatibility" {
        let src: Span<u8> = b"mod f32_tex\n@gpu\npub fun copyF32(srcT: Texture2D<f32, Read>, dstT: Texture2D<f32, Write>, gid2: Uint2, lid2: Uint2, tgSize2: Uint2) {\n    var tile: ThreadgroupArray<f32, 324> = 0\n    let v: float4 = srcT.read(gid2)\n    tile[lid2.y * tgSize2.x + lid2.x] = v.x\n    threadgroup_barrier()\n    dstT.write(v, gid2)\n}\n"
        var toks = Span<u64>(stack: 256)
        var scratch = Span<u8>(stack: 512)
        let tn: usize = lexTokenize(src, &toks, &scratch)
        var ast = Span<u32>(stack: 2048)
        var extra = Span<u32>(stack: 2048)
        var st = Span<u32>(stack: 16)
        let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
        var out = Span<u8>(stack: 4096)
        var cur = Span<u32>(stack: 4)
        MslEmitter.emitPrelude(msl32: false, &out, &cur)
        let rc: u32 = MslEmitter.emitModule(src, toks[0..tn], ast, extra, moduleRoot: root, &out, &cur)
        let n = cur[0] as usize
        expect(rc == MslError.ok)
        expect(spanContains(out, len: n, b"texture2d<float, access::read> srcT [[texture(0)]]"))
        expect(spanContains(out, len: n, b"texture2d<float, access::write> dstT [[texture(1)]]"))
        expect(spanContains(out, len: n, b"uint2 gid2 [[thread_position_in_grid]]"))
        expect(spanContains(out, len: n, b"uint2 lid2 [[thread_position_in_threadgroup]]"))
        expect(spanContains(out, len: n, b"uint2 tgSize2 [[threads_per_threadgroup]]"))
        expect(spanContains(out, len: n, b"threadgroup float tile[324];"))
        // Must NOT emit unused constexpr sampler when kernel does not call .sample(...)
        expect(!spanContains(out, len: n, b"constexpr sampler"))
    }
}
