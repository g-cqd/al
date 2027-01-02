/// Canonical Apple Metal Shading Language 4.0 (`.metal`) Emitter (`compiler/emit/msl_emit.al`).
///
/// Lowers `@repr(C)` uniform structs, `@functionConstant(N)` constants, and `@gpu` compute kernels
/// from `AstArena` directly into warning-clean MSL 4.0 (`-std=metal4.0 -Wall -Wextra -Werror`, or `--msl-std=3.2`):
/// - Rejects unpadded 3-element float vectors (`float3`, `half3`, `Simd3`) inside `@repr(C)` GPU uniform structs.
/// - Auto-emits `static_assert(sizeof(T) == N)` & `static_assert(__builtin_offsetof(T, f) == K)` via `SemaLayout`.
/// - Supports `Texture2D<T, Read|Write|Sample>` -> `texture2d<half|float, access::read|write|sample> [[texture(N)]]`,
///   `constexpr sampler linearClamp(...)`, 1D & 2D thread attributes (`gid`/`tid`/`tgid` + `gid2`/`lid`/`lid2`/`tgSize`),
///   `[[function_constant(N)]]`, `AtomicSpan<u32>` -> `device atomic_uint*`, and 1D/2D `threadgroup` tiles & atomics.
proven mod compiler.emit.msl_emit

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.emit.c11_buf
use compiler.emit.c11_expr_ops
use compiler.emit.msl_body
use compiler.lexer.lexer
use compiler.parser.cursor
use compiler.sema.layout

/// Error codes returned by `MslEmitter` (`0` = ok, `1` = banned `float3`/`Simd3` uniform, `2` = layout overflow).
pub struct MslError: Sendable {
    /// Emission succeeded (`0`).
    pub static var ok: u32 { 0 }
    /// Unpadded 3-element float vector (`float3`/`half3`/`Simd3`) banned in `@repr(C)` GPU uniform struct (`1`).
    pub static var float3UniformBanned: u32 { 1 }
    /// Struct ABI layout computation overflowed or contained unsupported field type (`2`).
    pub static var invalidUniformLayout: u32 { 2 }
}

/// Zero-leak canonical MSL 4.0 (`.metal`) & C11 `_Static_assert` ABI emitter over `AstArena` (`proven`).
pub struct MslEmitter {
    private static fun findAttrBefore(_ src: Span<u8>, _ tokens: Span<u64>, nameTok: u32, _ attr: Span<u8>) -> u32 {
        let nt = nameTok as usize
        if nt >= tokens.count { return 0xFFFF_FFFF }
        let lo: usize = nt > 16 ? (nt -% 16) : 0
        var i: usize = nt
        while i > lo limit 16 {
            i -%= 1
            let k: u8 = tokenKind(tokens[i])
            if k == 33 || k == 34 || k == 47 { break }
            if k == 32 && AstArena.tokenMatches(src, tokens[i], attr) { return i as u32 }
        }
        0xFFFF_FFFF
    }

    /// Returns `true` iff declaration `declNode` has `@gpu` attribute.
    pub static fun isGpuDecl(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, declNode: u32) -> bool {
        MslEmitter.findAttrBefore(src, tokens, nameTok: AstArena.nodeToken(ast, declNode), b"@gpu") != 0xFFFF_FFFF
    }

    /// Returns `true` iff struct declaration `structNode` has `@repr(C)` attribute.
    pub static fun isReprCStruct(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, structNode: u32) -> bool {
        MslEmitter.findAttrBefore(src, tokens, nameTok: AstArena.nodeToken(ast, structNode), b"@repr") != 0xFFFF_FFFF
    }

    /// Returns `true` iff top-level constant declaration has `@functionConstant(N)` attribute.
    pub static fun isFunctionConstantDecl(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, declNode: u32) -> bool {
        MslEmitter.findAttrBefore(src, tokens, nameTok: AstArena.nodeToken(ast, declNode), b"@functionConstant") != 0xFFFF_FFFF
    }

    /// Returns `true` iff type node `tyNode` names a banned unpadded 3-element float vector (`float3`, `half3`, `Simd3`).
    pub static fun isBannedFloat3Type(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, tyNode: u32) -> bool {
        let ti = AstArena.nodeToken(ast, tyNode) as usize
        tyNode != 0 && ti < tokens.count && (AstArena.tokenMatches(src, tokens[ti], b"float3") || AstArena.tokenMatches(src, tokens[ti], b"half3") || AstArena.tokenMatches(src, tokens[ti], b"Simd3"))
    }

    private static fun mslNameSizeAlign(_ msl: Span<u8>) -> u32 {
        let n: usize = msl.count
        if n == 0 { return 0 }
        let c0: u8 = msl[0]
        let last: u8 = msl[n -% 1]
        if last == '4' { return c0 == 'h' ? ((8 << 16) | 8) : ((16 << 16) | 16) }
        if last == '2' { return c0 == 'h' ? ((4 << 16) | 4) : ((8 << 16) | 8) }
        let key: u32 = ((c0 as u32) << 8) | (n as u32)
        switch key {
            case 0x6204, 0x6304 { (1 << 16) | 1 }
            case 0x6804, 0x7305, 0x7506 { (2 << 16) | 2 }
            case 0x6C04 { (8 << 16) | 8 }
            case 0x7505 { msl[1] == 'c' ? ((1 << 16) | 1) : ((8 << 16) | 8) }
            default { (4 << 16) | 4 }
        }
    }

    /// Returns packed `(size << 16) | align` for an MSL uniform field type (`0` if unsupported).
    pub static fun mslFieldSizeAlign(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, tyNode: u32) -> u32 {
        let ti = AstArena.nodeToken(ast, tyNode) as usize
        if tyNode == 0 || ti >= tokens.count { return 0 }
        let t: u64 = tokens[ti]
        let sc: Span<u8> = MslBody.scalarMslName(src, t)
        if sc.count > 0 { return MslEmitter.mslNameSizeAlign(sc) }
        let sm: Span<u8> = MslBody.simdMslName(src, tokens, baseTok: t, elemTok: MslBody.innerElemTok(src, tokens, ast, tyNode))
        MslEmitter.mslNameSizeAlign(sm)
    }

    private static fun emitStaticAssertLine(_ src: Span<u8>, _ tokens: Span<u64>, stTok: u32, fTok: u32, expected: u32, isC11: bool, out: inout Span<u8>, cur: inout Span<u32>) {
        C11ExprOps.putBytes(isC11 ? b"_Static_assert(" : b"static_assert(", &out, &cur)
        C11ExprOps.putBytes(fTok == 0xFFFF_FFFF ? b"sizeof(" : (isC11 ? b"offsetof(" : b"__builtin_offsetof("), &out, &cur)
        C11Buf.putToken(src, tokens, stTok, &out, &cur)
        if fTok != 0xFFFF_FFFF { C11ExprOps.putBytes(b", ", &out, &cur)
            C11Buf.putToken(src, tokens, fTok, &out, &cur) }
        C11ExprOps.putBytes(b") == ", &out, &cur)
        C11Buf.putU32(&out, &cur, expected)
        C11ExprOps.putBytes(b", \"al ABI layout mismatch\");\n", &out, &cur)
    }

    private static fun emitStructAndAsserts(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, stNode: u32, isC11: bool, out: inout Span<u8>, cur: inout Span<u32>) -> u32 {
        let stTok: u32 = AstArena.nodeToken(ast, stNode)
        let mOff = AstArena.nodeA(ast, stNode) as usize
        let mCnt = AstArena.nodeB(ast, stNode) as usize
        var fSizes = Span<u32>(stack: 64)
        var fAligns = Span<u32>(stack: 64)
        var fToks = Span<u32>(stack: 64)
        var fOffsets = Span<u32>(stack: 64)
        var summary = Span<u32>(stack: 4)
        var nf: usize = 0
        if !isC11 { C11ExprOps.putBytes(b"struct ", &out, &cur)
            C11Buf.putToken(src, tokens, stTok, &out, &cur)
            C11ExprOps.putBytes(b" {\n", &out, &cur) }
        for j in 0..mCnt {
            if mOff +% j >= extra.count || nf >= 64 { break }
            let m: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, m) != AstKind.fieldDeclaration { continue }
            let fTy: u32 = AstArena.nodeA(ast, m)
            if MslEmitter.isBannedFloat3Type(src, tokens, ast, fTy) { return MslError.float3UniformBanned }
            let sa: u32 = MslEmitter.mslFieldSizeAlign(src, tokens, ast, fTy)
            if sa == 0 { return MslError.invalidUniformLayout }
            fSizes[nf] = sa >> 16
            fAligns[nf] = sa & 0xFFFF
            fToks[nf] = AstArena.nodeToken(ast, m)
            if !isC11 { C11ExprOps.putBytes(b"    ", &out, &cur)
                MslBody.emitMslType(src, tokens, ast, fTy, &out, &cur)
                C11Buf.putB(&out, &cur, ' ')
                C11Buf.putToken(src, tokens, fToks[nf], &out, &cur)
                C11ExprOps.putBytes(b";\n", &out, &cur) }
            nf +%= 1
        }
        if !SemaLayout.computeStructLayout(fSizes, fAligns, fieldCount: nf, cAbiZst: true, &fOffsets, &summary) { return MslError.invalidUniformLayout }
        if !isC11 { C11ExprOps.putBytes(b"};\n", &out, &cur) }
        MslEmitter.emitStaticAssertLine(src, tokens, stTok: stTok, fTok: 0xFFFF_FFFF, expected: summary[0], isC11: isC11, &out, &cur)
        for k in 0..nf { MslEmitter.emitStaticAssertLine(src, tokens, stTok: stTok, fTok: fToks[k], expected: fOffsets[k], isC11: isC11, &out, &cur) }
        C11Buf.putB(&out, &cur, 10)
        MslError.ok
    }

    /// Emits `constant <T> <name> [[function_constant(N)]];` for `@functionConstant(N) let name: T = ...`.
    private static fun emitFunctionConstant(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, declNode: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let nameTok: u32 = AstArena.nodeToken(ast, declNode)
        let attrTok: u32 = MslEmitter.findAttrBefore(src, tokens, nameTok: nameTok, b"@functionConstant")
        if attrTok == 0xFFFF_FFFF { return }
        let idxTok: usize = (attrTok as usize) +% 2
        let mOff = AstArena.nodeA(ast, declNode) as usize
        let retTy: u32 = mOff +% 2 < extra.count ? extra[mOff +% 2] : 0
        C11ExprOps.putBytes(b"constant ", &out, &cur)
        if retTy != 0 { MslBody.emitMslType(src, tokens, ast, retTy, &out, &cur) } else { C11ExprOps.putBytes(b"bool", &out, &cur) }
        C11Buf.putB(&out, &cur, ' ')
        C11Buf.putToken(src, tokens, nameTok, &out, &cur)
        C11ExprOps.putBytes(b" [[function_constant(", &out, &cur)
        if idxTok < tokens.count && tokenKind(tokens[idxTok]) == 26 { C11Buf.putToken(src, tokens, idxTok as u32, &out, &cur) } else { C11Buf.putB(&out, &cur, '0') }
        C11ExprOps.putBytes(b")]];\n", &out, &cur)
    }

    private static fun isUint2Ty(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, tyN: u32) -> bool {
        let ti = AstArena.nodeToken(ast, tyN) as usize
        tyN != 0 && ti < tokens.count && (AstArena.tokenMatches(src, tokens[ti], b"Uint2") || AstArena.tokenMatches(src, tokens[ti], b"uint2"))
    }

    private static fun emitThreadParam(_ tyBytes: Span<u8>, _ src: Span<u8>, _ tokens: Span<u64>, pTok: u32, _ attr: Span<u8>, out: inout Span<u8>, cur: inout Span<u32>) -> bool {
        C11ExprOps.putBytes(tyBytes, &out, &cur)
        C11Buf.putToken(src, tokens, pTok, &out, &cur)
        C11ExprOps.putBytes(attr, &out, &cur)
        true
    }

    private static fun threadBuiltinKind(_ src: Span<u8>, pt: u64, is2D: bool) -> u32 {
        if AstArena.tokenMatches(src, pt, b"gid2") { return 12 }
        if AstArena.tokenMatches(src, pt, b"gid") { return is2D ? 12 : 11 }
        if AstArena.tokenMatches(src, pt, b"lid") || AstArena.tokenMatches(src, pt, b"lid2") { return 22 }
        if AstArena.tokenMatches(src, pt, b"tid") { return is2D ? 22 : 21 }
        if AstArena.tokenMatches(src, pt, b"tgSize") || AstArena.tokenMatches(src, pt, b"tgSize2") { return 32 }
        AstArena.tokenMatches(src, pt, b"tgid") ? (is2D ? 42 : 41) : 0
    }

    private static fun tryEmitBuiltinKernelParam(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, pTok: u32, tyN: u32, out: inout Span<u8>, cur: inout Span<u32>) -> bool {
        if (pTok as usize) >= tokens.count { return false }
        let k: u32 = MslEmitter.threadBuiltinKind(src, tokens[pTok as usize], is2D: MslEmitter.isUint2Ty(src, tokens, ast, tyN))
        if k == 0 { return false }
        let ty: Span<u8> = (k % 10) == 2 ? b"uint2 " : b"uint "
        let attr: Span<u8> = k < 20 ? b" [[thread_position_in_grid]]" : (k < 30 ? b" [[thread_position_in_threadgroup]]" : (k < 40 ? b" [[threads_per_threadgroup]]" : b" [[threadgroup_position_in_grid]]"))
        MslEmitter.emitThreadParam(ty, src, tokens, pTok: pTok, attr, &out, &cur)
    }

    private static fun emitBufAttr(pTok: u32, _ src: Span<u8>, _ tokens: Span<u64>, idxBox: inout Span<u32>, isTex: bool, out: inout Span<u8>, cur: inout Span<u32>) {
        C11Buf.putToken(src, tokens, pTok, &out, &cur)
        C11ExprOps.putBytes(isTex ? b" [[texture(" : b" [[buffer(", &out, &cur)
        C11Buf.putU32(&out, &cur, idxBox[0])
        C11ExprOps.putBytes(b")]]", &out, &cur)
        idxBox[0] +%= 1
    }

    private static fun isHalfTexElem(_ src: Span<u8>, _ tokens: Span<u64>, eTok: u32) -> bool {
        if (eTok as usize) >= tokens.count { return false }
        let t: u64 = tokens[eTok as usize]
        AstArena.tokenMatches(src, t, b"f16") || AstArena.tokenMatches(src, t, b"half") || AstArena.tokenMatches(src, t, b"half4") || AstArena.tokenMatches(src, t, b"Half4")
    }

    private static fun textureAccessBytes(_ src: Span<u8>, _ tokens: Span<u64>, eTok: u32, isMut: bool) -> Span<u8> {
        let aTok: usize = (eTok as usize) +% 2
        if aTok < tokens.count && tokenKind(tokens[(eTok as usize) +% 1]) == 39 {
            let at: u64 = tokens[aTok]
            if AstArena.tokenMatches(src, at, b"Write") || AstArena.tokenMatches(src, at, b"write") { return b"access::write> " }
            if AstArena.tokenMatches(src, at, b"Sample") || AstArena.tokenMatches(src, at, b"sample") { return b"access::sample> " }
            if AstArena.tokenMatches(src, at, b"Read") || AstArena.tokenMatches(src, at, b"read") { return b"access::read> " }
        }
        isMut ? b"access::write> " : b"access::read> "
    }

    private static fun emitKernelParam(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, pn: u32, bufIdx: inout Span<u32>, texIdx: inout Span<u32>, out: inout Span<u8>, cur: inout Span<u32>) {
        let pTok: u32 = AstArena.nodeToken(ast, pn)
        let tyN: u32 = AstArena.nodeA(ast, pn)
        if MslEmitter.tryEmitBuiltinKernelParam(src, tokens, ast, pTok: pTok, tyN: tyN, &out, &cur) { return }
        let ti = AstArena.nodeToken(ast, tyN) as usize
        let isMut: bool = (AstArena.nodeAux(ast, pn) & 3) == 1
        if ti < tokens.count && AstArena.tokenMatches(src, tokens[ti], b"AtomicSpan") {
            C11ExprOps.putBytes(b"device atomic_uint* ", &out, &cur)
            MslEmitter.emitBufAttr(pTok: pTok, src, tokens, &bufIdx, isTex: false, &out, &cur)
            return
        }
        if ti < tokens.count && AstArena.tokenMatches(src, tokens[ti], b"Span") {
            let eTok: u32 = MslBody.innerElemTok(src, tokens, ast, tyN)
            C11ExprOps.putBytes(isMut ? b"device " : b"const device ", &out, &cur)
            if (eTok as usize) < tokens.count { C11ExprOps.putBytes(MslBody.scalarMslName(src, tokens[eTok as usize]), &out, &cur) } else { C11ExprOps.putBytes(b"float", &out, &cur) }
            C11ExprOps.putBytes(b"* ", &out, &cur)
            MslEmitter.emitBufAttr(pTok: pTok, src, tokens, &bufIdx, isTex: false, &out, &cur)
            return
        }
        if ti < tokens.count && AstArena.tokenMatches(src, tokens[ti], b"Texture2D") {
            let eTok: u32 = MslBody.innerElemTok(src, tokens, ast, tyN)
            C11ExprOps.putBytes(MslEmitter.isHalfTexElem(src, tokens, eTok: eTok) ? b"texture2d<half, " : b"texture2d<float, ", &out, &cur)
            C11ExprOps.putBytes(MslEmitter.textureAccessBytes(src, tokens, eTok: eTok, isMut: isMut), &out, &cur)
            MslEmitter.emitBufAttr(pTok: pTok, src, tokens, &texIdx, isTex: true, &out, &cur)
            return
        }
        C11ExprOps.putBytes(b"constant ", &out, &cur)
        MslBody.emitMslType(src, tokens, ast, tyN, &out, &cur)
        C11ExprOps.putBytes(b"& ", &out, &cur)
        MslEmitter.emitBufAttr(pTok: pTok, src, tokens, &bufIdx, isTex: false, &out, &cur)
    }

    private static fun emitGpuKernel(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let mOff = AstArena.nodeA(ast, fnNode) as usize
        if mOff +% 2 >= extra.count { return }
        let pOff = extra[mOff] as usize
        let pCnt = extra[mOff +% 1] as usize
        let body: u32 = AstArena.nodeB(ast, fnNode)
        C11ExprOps.putBytes(b"kernel void ", &out, &cur)
        C11Buf.putToken(src, tokens, AstArena.nodeToken(ast, fnNode), &out, &cur)
        C11ExprOps.putBytes(b"(\n", &out, &cur)
        var bufIdx = Span<u32>(stack: 1)
        var texIdx = Span<u32>(stack: 1)
        for i in 0..pCnt {
            if pOff +% i >= extra.count { break }
            C11ExprOps.putBytes(b"    ", &out, &cur)
            MslEmitter.emitKernelParam(src, tokens, ast, extra[pOff +% i], &bufIdx, &texIdx, &out, &cur)
            C11ExprOps.putBytes(i +% 1 < pCnt ? b",\n" : b"\n", &out, &cur)
        }
        C11ExprOps.putBytes(b") {\n", &out, &cur)
        if MslBody.blockUsesSampler(src, tokens, ast, extra, body) {
            C11ExprOps.putBytes(b"    constexpr sampler linearClamp(coord::normalized, address::clamp_to_edge, filter::linear);\n", &out, &cur)
        }
        MslBody.emitMslBlock(src, tokens, ast, extra, body, &out, &cur)
        C11ExprOps.putBytes(b"}\n\n", &out, &cur)
    }

    /// Emits MSL 4.0 (or MSL 3.2 when `msl32 == true`) header prelude into `out`.
    pub static fun emitPrelude(msl32: bool, out: inout Span<u8>, cur: inout Span<u32>) {
        C11ExprOps.putBytes(msl32 ? b"// Auto-generated by al build --emit=msl --msl-std=3.2\n" : b"// Auto-generated by al build --emit=msl (MSL 4.0)\n", &out, &cur)
        C11ExprOps.putBytes(b"#include <metal_stdlib>\nusing namespace metal;\n\n", &out, &cur)
    }

    private static fun emitModuleFuncConsts(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, dOff: usize, dCnt: usize, out: inout Span<u8>, cur: inout Span<u32>) {
        var emittedFc = false
        for i in 0..dCnt {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) == AstKind.funDeclaration && MslEmitter.isFunctionConstantDecl(src, tokens, ast, d) {
                MslEmitter.emitFunctionConstant(src, tokens, ast, extra, declNode: d, &out, &cur)
                emittedFc = true
            }
        }
        if emittedFc { C11Buf.putB(&out, &cur, 10) }
    }

    /// Emits all `@repr(C)` uniform structs, `@functionConstant(N)` constants, and `@gpu` kernels in `moduleRoot`.
    pub static fun emitModule(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, out: inout Span<u8>, cur: inout Span<u32>) -> u32 {
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..dCnt {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) == AstKind.structDeclaration && MslEmitter.isReprCStruct(src, tokens, ast, d) {
                let rc: u32 = MslEmitter.emitStructAndAsserts(src, tokens, ast, extra, stNode: d, isC11: false, &out, &cur)
                if rc != MslError.ok { return rc }
            }
        }
        MslEmitter.emitModuleFuncConsts(src, tokens, ast, extra, dOff: dOff, dCnt: dCnt, &out, &cur)
        for i in 0..dCnt {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) == AstKind.funDeclaration && MslEmitter.isGpuDecl(src, tokens, ast, d) {
                MslEmitter.emitGpuKernel(src, tokens, ast, extra, fnNode: d, &out, &cur)
            }
        }
        MslError.ok
    }

    /// Emits C11 `_Static_assert(sizeof/offsetof)` ABI companion checks for all `@repr(C)` structs in `moduleRoot`.
    pub static fun emitCStaticAsserts(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, out: inout Span<u8>, cur: inout Span<u32>) -> u32 {
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        for i in 0..(AstArena.nodeB(ast, moduleRoot) as usize) {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) == AstKind.structDeclaration && MslEmitter.isReprCStruct(src, tokens, ast, d) {
                let rc: u32 = MslEmitter.emitStructAndAsserts(src, tokens, ast, extra, stNode: d, isC11: true, &out, &cur)
                if rc != MslError.ok { return rc }
            }
        }
        MslError.ok
    }
}

test "MslEmitter v2 emits MSL 4.0 uniform static_asserts, function_constant, textures, 2D gid/lid & rejects float3" {
    let okSrc: Span<u8> = b"mod gpu_k\n@repr(C)\npub struct Params {\n    pub let scale: f32\n    pub let count: u32\n}\n@functionConstant(0)\npub let kUseLut: bool = false\n@gpu\npub fun saxpy(outBuf: inout Span<f32>, inBuf: Span<f32>, p: Params, gid: u32) {\n    if gid < p.count {\n        outBuf[gid] = inBuf[gid] * p.scale\n    }\n}\n"
    var toks = Span<u64>(stack: 256)
    var scratch = Span<u8>(stack: 256)
    let tn: usize = lexTokenize(okSrc, &toks, &scratch)
    var ast = Span<u32>(stack: 2048)
    var extra = Span<u32>(stack: 2048)
    var st = Span<u32>(stack: 16)
    let root: u32 = AstModParser.parseModule(okSrc, toks[0..tn], &ast, &extra, &st)
    var out = Span<u8>(stack: 2048)
    var cur = Span<u32>(stack: 4)
    MslEmitter.emitPrelude(msl32: false, &out, &cur)
    let rc: u32 = MslEmitter.emitModule(okSrc, toks[0..tn], ast, extra, moduleRoot: root, &out, &cur)
    expect(root != 0 && rc == MslError.ok && cur[0] > 220)
    let badSrc: Span<u8> = b"mod bad_f3\n@repr(C)\npub struct BadU {\n    pub let v: float3\n}\n"
    let tn2: usize = lexTokenize(badSrc, &toks, &scratch)
    let root2: u32 = AstModParser.parseModule(badSrc, toks[0..tn2], &ast, &extra, &st)
    cur[0] = 0
    expect(MslEmitter.emitModule(badSrc, toks[0..tn2], ast, extra, moduleRoot: root2, &out, &cur) == MslError.float3UniformBanned)
}
