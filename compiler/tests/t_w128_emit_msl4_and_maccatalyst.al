/// Wave 128 (`t1327` / `Luce AL-W1`) — Canonical MSL 4.0 Emitter (`al build --emit=msl`),
/// `static_assert` / `_Static_assert` ABI Checks, `float3` Uniform Ban, & `arm64-maccatalyst` Slice.
mod compiler.tests.t_w128_emit_msl4_and_maccatalyst

use compiler.ast.parse_mod
use compiler.driver.al_build_ext
use compiler.driver.al_cli_aux
use compiler.driver.al_fs
use compiler.driver.al_llvm_link
use compiler.emit.msl_emit
use compiler.lexer.lexer

private fun spanHas(_ hay: Span<u8>, len: usize, _ needle: Span<u8>) -> bool {
    if needle.count == 0 || needle.count > len || len > hay.count { return false }
    for i in 0..(len -% needle.count +% 1) {
        var ok = true
        for k in 0..needle.count { if hay[i +% k] != needle[k] { ok = false
            break } }
        if ok { return true }
    }
    false
}

suite "W128 (Luce AL-W1) — MSL 4.0 Emitter + ABI static_asserts + float3 Ban + Mac Catalyst" {
    test "1. Emits canonical MSL 4.0 uniform struct + static_asserts + @gpu compute kernel (barriers, simd_sum, Texture2D)" {
        let gpuSrc: Span<u8> = b"mod luce_shader\n@repr(C)\npub struct ToneUniforms {\n    pub let exposure: f32\n    pub let count: u32\n    pub let tint: Simd4<f32>\n    pub let halfGain: half4\n}\n@gpu\npub fun toneMap(outBuf: inout Span<f32>, inBuf: Span<f32>, u: ToneUniforms, gid: u32, tid: u32) {\n    var tile: ThreadgroupArray<f32, 64> = 0\n    if gid < u.count {\n        let v: f32 = inBuf[gid] * u.exposure\n        tile[tid] = v\n        threadgroup_barrier()\n        let s: f32 = simd_sum(tile[tid])\n        outBuf[gid] = s + u.tint.x\n    }\n}\n"
        var toks = Span<u64>(stack: 512)
        var scratch = Span<u8>(stack: 512)
        let tn: usize = lexTokenize(gpuSrc, &toks, &scratch)
        var ast = Span<u32>(stack: 4096)
        var extra = Span<u32>(stack: 4096)
        var st = Span<u32>(stack: 16)
        let root: u32 = AstModParser.parseModule(gpuSrc, toks[0..tn], &ast, &extra, &st)
        expect(root != 0 && st[3] == 0)

        var mslOut = Span<u8>(stack: 4096)
        var cur = Span<u32>(stack: 4)
        MslEmitter.emitPrelude(msl32: false, &mslOut, &cur)
        let rc: u32 = MslEmitter.emitModule(gpuSrc, toks[0..tn], ast, extra, moduleRoot: root, &mslOut, &cur)
        let mLen = cur[0] as usize
        expect(rc == MslError.ok && mLen > 300)
        // Verify MSL 4.0 header, uniform layout static_asserts (exposure@0, count@4, tint:float4@16, halfGain:half4@32, sizeof==48!),
        // ThreadgroupArray -> threadgroup float tile[64], threadgroup_barrier(mem_flags::mem_threadgroup), simd_sum
        expect(spanHas(mslOut, len: mLen, b"#include <metal_stdlib>"))
        expect(spanHas(mslOut, len: mLen, b"static_assert(sizeof(ToneUniforms) == 48,"))
        expect(spanHas(mslOut, len: mLen, b"static_assert(__builtin_offsetof(ToneUniforms, exposure) == 0,"))
        expect(spanHas(mslOut, len: mLen, b"static_assert(__builtin_offsetof(ToneUniforms, count) == 4,"))
        expect(spanHas(mslOut, len: mLen, b"static_assert(__builtin_offsetof(ToneUniforms, tint) == 16,"))
        expect(spanHas(mslOut, len: mLen, b"static_assert(__builtin_offsetof(ToneUniforms, halfGain) == 32,"))
        expect(spanHas(mslOut, len: mLen, b"kernel void toneMap("))
        expect(spanHas(mslOut, len: mLen, b"threadgroup float tile[64];"))
        expect(spanHas(mslOut, len: mLen, b"threadgroup_barrier(mem_flags::mem_threadgroup)"))
        expect(spanHas(mslOut, len: mLen, b"simd_sum(tile[tid])"))

        // C11 companion _Static_assert checks match the exact same SemaLayout offsets
        var cOut = Span<u8>(stack: 1024)
        cur[0] = 0
        expect(MslEmitter.emitCStaticAsserts(gpuSrc, toks[0..tn], ast, extra, moduleRoot: root, &cOut, &cur) == MslError.ok)
        expect(spanHas(cOut, len: cur[0] as usize, b"_Static_assert(sizeof(ToneUniforms) == 48,"))
        expect(spanHas(cOut, len: cur[0] as usize, b"_Static_assert(offsetof(ToneUniforms, tint) == 16,"))
    }

    test "2. Bans unpadded float3, half3, and Simd3 inside @repr(C) GPU uniform structs fail-closed" {
        let bad1: Span<u8> = b"mod b1\n@repr(C)\npub struct Bad1 { pub let pos: float3 }\n"
        let bad2: Span<u8> = b"mod b2\n@repr(C)\npub struct Bad2 { pub let col: half3 }\n"
        let bad3: Span<u8> = b"mod b3\n@repr(C)\npub struct Bad3 { pub let nrm: Simd3<f32> }\n"
        var toks = Span<u64>(stack: 128)
        var scratch = Span<u8>(stack: 128)
        var ast = Span<u32>(stack: 1024)
        var extra = Span<u32>(stack: 1024)
        var st = Span<u32>(stack: 16)
        var out = Span<u8>(stack: 512)
        var cur = Span<u32>(stack: 4)

        let n1: usize = lexTokenize(bad1, &toks, &scratch)
        let r1: u32 = AstModParser.parseModule(bad1, toks[0..n1], &ast, &extra, &st)
        expect(MslEmitter.emitModule(bad1, toks[0..n1], ast, extra, moduleRoot: r1, &out, &cur) == MslError.float3UniformBanned)

        cur[0] = 0
        let n2: usize = lexTokenize(bad2, &toks, &scratch)
        let r2: u32 = AstModParser.parseModule(bad2, toks[0..n2], &ast, &extra, &st)
        expect(MslEmitter.emitModule(bad2, toks[0..n2], ast, extra, moduleRoot: r2, &out, &cur) == MslError.float3UniformBanned)

        cur[0] = 0
        let n3: usize = lexTokenize(bad3, &toks, &scratch)
        let r3: u32 = AstModParser.parseModule(bad3, toks[0..n3], &ast, &extra, &st)
        expect(MslEmitter.emitModule(bad3, toks[0..n3], ast, extra, moduleRoot: r3, &out, &cur) == MslError.float3UniformBanned)
    }

    test "3. CLI --emit=msl / --msl-std=3.2 flag parsing & arm64-maccatalyst LLVM triple encoding" {
        expect(DriverBuildExt.isEmitEqFlag("--emit=msl") && DriverBuildExt.isExtFlag("--msl-std=3.2"))
        expect(DriverBuildExt.parseEmitValue("msl") == 27)
        expect((DriverBuildExt.parseExtFlag("--msl-std=3.2", curExt: 0) & 64) != 0)
        // arm64-maccatalyst encodes applePlat=1 (0x4000_0000) | subTgt=3 (3 << 24) -> arm64-apple-ios26.0-macabi
        let catFlags: u32 = DriverCliAux.parseTargetFlag("arm64-maccatalyst", curFlags: 2)
        let tgtCode: u32 = (catFlags >> 5) & 3
        let subTgt: u32 = (catFlags >> 24) & 7
        let applePlat: u32 = (catFlags >> 30) & 3
        expect(tgtCode == 0 && subTgt == 3 && applePlat == 1)
        let triple: Str = DriverLlvmLink.tripleForSpec(tgtCode: tgtCode, subTgt: subTgt, applePlat: applePlat)
        expect(DriverFS.strEquals(triple, "arm64-apple-ios26.0-macabi"))
    }
}
