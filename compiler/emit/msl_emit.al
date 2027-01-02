/// Canonical Apple Metal Shading Language 4.0 (`.metal`) Emitter (`compiler/emit/msl_emit.al`).
///
/// Lowers `@repr(C)` uniform structs and `@gpu` compute kernels from `AstArena` directly into
/// warning-clean MSL 4.0 (`-std=metal4.0 -Wall -Wextra -Werror`, or `--msl-std=3.2`):
/// - Rejects unpadded 3-element float vectors (`float3`, `half3`, `Simd3`) inside `@repr(C)` GPU
///   uniform structs fail-closed (prevents Metal 16B vs C 12B ABI drift).
/// - Auto-emits `static_assert(sizeof(T) == N)` & `static_assert(offsetof(T, f) == K)` computed
///   from `SemaLayout` (plus C11 `_Static_assert` companions via `emitCStaticAsserts`).
/// - Maps `al` GPU types & builtins (`f32->float`, `f16->half`, `Simd4<f32>->float4`,
///   `Simd4<f16>/half4->half4`, `Span<T>->device T*`, `ThreadgroupArray<T,N>->threadgroup T[N]`,
///   `Texture2D->texture2d<...>`, `threadgroup_barrier()`, `simd_sum`, `atomic_fetch_add`).
proven mod compiler.emit.msl_emit

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.emit.c11_buf
use compiler.emit.c11_expr_ops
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
    private static fun hasAttrBefore(_ src: Span<u8>, _ tokens: Span<u64>, nameTok: u32, _ attr: Span<u8>) -> bool {
        let nt = nameTok as usize
        if nt >= tokens.count { return false }
        let lo: usize = nt > 16 ? (nt -% 16) : 0
        var i: usize = nt
        while i > lo limit 16 {
            i -%= 1
            let k: u8 = tokenKind(tokens[i])
            if k == 33 || k == 34 { break }
            if k == 32 && AstArena.tokenMatches(src, tokens[i], attr) { return true }
        }
        false
    }

    /// Returns `true` iff declaration `declNode` has `@gpu` attribute.
    pub static fun isGpuDecl(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, declNode: u32) -> bool { MslEmitter.hasAttrBefore(src, tokens, nameTok: AstArena.nodeToken(ast, declNode), b"@gpu") }
    /// Returns `true` iff struct declaration `structNode` has `@repr(C)` attribute.
    pub static fun isReprCStruct(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, structNode: u32) -> bool { MslEmitter.hasAttrBefore(src, tokens, nameTok: AstArena.nodeToken(ast, structNode), b"@repr") }
    /// Returns `true` iff type node `tyNode` names a banned unpadded 3-element float vector (`float3`, `half3`, `Simd3`).
    pub static fun isBannedFloat3Type(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, tyNode: u32) -> bool {
        let ti = AstArena.nodeToken(ast, tyNode) as usize
        tyNode != 0 && ti < tokens.count && (AstArena.tokenMatches(src, tokens[ti], b"float3") || AstArena.tokenMatches(src, tokens[ti], b"half3") || AstArena.tokenMatches(src, tokens[ti], b"Simd3"))
    }
    private static fun innerElemTok(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, tyNode: u32) -> u32 {
        let a: u32 = AstArena.nodeA(ast, tyNode)
        if a != 0 { return AstArena.nodeToken(ast, a) }
        let ti = AstArena.nodeToken(ast, tyNode) as usize
        (ti +% 2 < tokens.count && tokenKind(tokens[ti +% 1]) == 45) ? ((ti +% 2) as u32) : 0xFFFF_FFFF
    }

    private static fun scalarPrimMslName(_ src: Span<u8>, tok: u64) -> Span<u8> {
        if AstArena.tokenMatches(src, tok, b"f32") { return b"float" }
        if AstArena.tokenMatches(src, tok, b"f16") || AstArena.tokenMatches(src, tok, b"half") { return b"half" }
        if AstArena.tokenMatches(src, tok, b"u32") { return b"uint" }
        if AstArena.tokenMatches(src, tok, b"i32") { return b"int" }
        if AstArena.tokenMatches(src, tok, b"u64") || AstArena.tokenMatches(src, tok, b"usize") { return b"ulong" }
        if AstArena.tokenMatches(src, tok, b"i64") || AstArena.tokenMatches(src, tok, b"isize") { return b"long" }
        b""
    }

    private static fun scalarVecMslName(_ src: Span<u8>, tok: u64) -> Span<u8> {
        if AstArena.tokenMatches(src, tok, b"float4") { return b"float4" }
        if AstArena.tokenMatches(src, tok, b"half4") { return b"half4" }
        if AstArena.tokenMatches(src, tok, b"float2") { return b"float2" }
        if AstArena.tokenMatches(src, tok, b"half2") { return b"half2" }
        AstArena.tokenMatches(src, tok, b"uint4") ? b"uint4" : (AstArena.tokenMatches(src, tok, b"int4") ? b"int4" : b"")
    }
    private static fun scalarMslName(_ src: Span<u8>, tok: u64) -> Span<u8> {
        let p: Span<u8> = MslEmitter.scalarPrimMslName(src, tok)
        if p.count > 0 { return p }
        if AstArena.tokenMatches(src, tok, b"u16") { return b"ushort" }
        if AstArena.tokenMatches(src, tok, b"i16") { return b"short" }
        if AstArena.tokenMatches(src, tok, b"u8") { return b"uchar" }
        if AstArena.tokenMatches(src, tok, b"i8") { return b"char" }
        if AstArena.tokenMatches(src, tok, b"bool") { return b"bool" }
        MslEmitter.scalarVecMslName(src, tok)
    }

    private static fun simdMslName(_ src: Span<u8>, _ tokens: Span<u64>, baseTok: u64, elemTok: u32) -> Span<u8> {
        let is4: bool = AstArena.tokenMatches(src, baseTok, b"Simd4")
        if !is4 && !AstArena.tokenMatches(src, baseTok, b"Simd2") { return b"" }
        if (elemTok as usize) < tokens.count {
            let et: u64 = tokens[elemTok as usize]
            if AstArena.tokenMatches(src, et, b"f16") || AstArena.tokenMatches(src, et, b"half") { return is4 ? b"half4" : b"half2" }
            if AstArena.tokenMatches(src, et, b"u32") { return is4 ? b"uint4" : b"uint2" }
            if AstArena.tokenMatches(src, et, b"i32") { return is4 ? b"int4" : b"int2" }
        }
        is4 ? b"float4" : b"float2"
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
        let sc: Span<u8> = MslEmitter.scalarMslName(src, t)
        if sc.count > 0 { return MslEmitter.mslNameSizeAlign(sc) }
        let sm: Span<u8> = MslEmitter.simdMslName(src, tokens, baseTok: t, elemTok: MslEmitter.innerElemTok(src, tokens, ast, tyNode))
        MslEmitter.mslNameSizeAlign(sm)
    }

    private static fun emitMslType(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, tyNode: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let ti = AstArena.nodeToken(ast, tyNode) as usize
        if tyNode == 0 || ti >= tokens.count { C11ExprOps.putBytes(b"float", &out, &cur)
            return }
        let t: u64 = tokens[ti]
        let sc: Span<u8> = MslEmitter.scalarMslName(src, t)
        if sc.count > 0 { C11ExprOps.putBytes(sc, &out, &cur)
            return }
        let sm: Span<u8> = MslEmitter.simdMslName(src, tokens, baseTok: t, elemTok: MslEmitter.innerElemTok(src, tokens, ast, tyNode))
        if sm.count > 0 { C11ExprOps.putBytes(sm, &out, &cur)
            return }
        C11Buf.putToken(src, tokens, ti as u32, &out, &cur)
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
                MslEmitter.emitMslType(src, tokens, ast, fTy, &out, &cur)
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

    private static fun emitMslExpr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        if node == 0 { C11Buf.putB(&out, &cur, '0')
            return }
        switch AstArena.nodeKind(ast, node) {
            case 30, 33, 34 { C11Buf.putToken(src, tokens, AstArena.nodeToken(ast, node), &out, &cur) }
            case 31 { C11ExprOps.putBytes(AstArena.nodeAux(ast, node) != 0 ? b"true" : b"false", &out, &cur) }
            case 35 {
                let op: u32 = AstArena.nodeAux(ast, node)
                if op == 99 { MslEmitter.emitMslExpr(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
                    return }
                C11Buf.putB(&out, &cur, '(')
                C11Buf.putB(&out, &cur, op == 53 ? '-' : (op == 70 ? '~' : '!'))
                MslEmitter.emitMslExpr(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
                C11Buf.putB(&out, &cur, ')')
            }
            case 36 { MslEmitter.emitMslBin(src, tokens, ast, extra, node, &out, &cur) }
            case 37 { MslEmitter.emitMslTernary(src, tokens, ast, extra, node, &out, &cur) }
            case 38 { MslEmitter.emitMslCall(src, tokens, ast, extra, node, &out, &cur) }
            case 39 { MslEmitter.emitMslExpr(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
                C11Buf.putB(&out, &cur, '[')
                MslEmitter.emitMslExpr(src, tokens, ast, extra, AstArena.nodeB(ast, node), &out, &cur)
                C11Buf.putB(&out, &cur, ']') }
            case 40 { MslEmitter.emitMslExpr(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
                C11Buf.putB(&out, &cur, '.')
                C11Buf.putToken(src, tokens, AstArena.nodeToken(ast, node), &out, &cur) }
            case 41 { C11Buf.putB(&out, &cur, '(')
                MslEmitter.emitMslType(src, tokens, ast, AstArena.nodeB(ast, node), &out, &cur)
                C11ExprOps.putBytes(b")(", &out, &cur)
                MslEmitter.emitMslExpr(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
                C11Buf.putB(&out, &cur, ')') }
            default { C11Buf.putB(&out, &cur, '0') }
        }
    }
    private static fun emitMslTernary(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let pair = AstArena.nodeB(ast, node) as usize
        C11Buf.putB(&out, &cur, '(')
        MslEmitter.emitMslExpr(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
        C11ExprOps.putBytes(b" ? ", &out, &cur)
        MslEmitter.emitMslExpr(src, tokens, ast, extra, pair < extra.count ? extra[pair] : 0, &out, &cur)
        C11ExprOps.putBytes(b" : ", &out, &cur)
        MslEmitter.emitMslExpr(src, tokens, ast, extra, pair +% 1 < extra.count ? extra[pair +% 1] : 0, &out, &cur)
        C11Buf.putB(&out, &cur, ')')
    }

    private static fun emitMslBin(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let op: u32 = AstArena.nodeAux(ast, node)
        C11Buf.putB(&out, &cur, '(')
        MslEmitter.emitMslExpr(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
        C11ExprOps.emitBinaryOpcode(op == 57 ? 52 : (op == 58 ? 53 : (op == 59 ? 54 : op)), &out, &cur)
        MslEmitter.emitMslExpr(src, tokens, ast, extra, AstArena.nodeB(ast, node), &out, &cur)
        C11Buf.putB(&out, &cur, ')')
    }
    private static fun emitMslCallArgs(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, argOff: usize, argc: usize, out: inout Span<u8>, cur: inout Span<u32>) {
        for i in 0..argc { if i > 0 { C11ExprOps.putBytes(b", ", &out, &cur) }
            if argOff +% i < extra.count { MslEmitter.emitMslExpr(src, tokens, ast, extra, AstArena.nodeA(ast, extra[argOff +% i]), &out, &cur) } }
    }

    private static fun emitMslCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let callee: u32 = AstArena.nodeA(ast, node)
        let argOff = AstArena.nodeB(ast, node) as usize
        let argc = AstArena.nodeAux(ast, node) as usize
        let cTok = AstArena.nodeToken(ast, callee) as usize
        if AstArena.nodeKind(ast, callee) == AstKind.ident && cTok < tokens.count {
            let ct: u64 = tokens[cTok]
            if AstArena.tokenMatches(src, ct, b"threadgroup_barrier") { C11ExprOps.putBytes(b"threadgroup_barrier(mem_flags::mem_threadgroup)", &out, &cur)
                return }
            if AstArena.tokenMatches(src, ct, b"atomic_fetch_add") { C11ExprOps.putBytes(b"atomic_fetch_add_explicit(", &out, &cur)
                MslEmitter.emitMslCallArgs(src, tokens, ast, extra, argOff: argOff, argc: argc, &out, &cur)
                C11ExprOps.putBytes(b", memory_order_relaxed)", &out, &cur)
                return }
        }
        if AstArena.nodeKind(ast, callee) == AstKind.member && cTok < tokens.count {
            let mt: u64 = tokens[cTok]
            let base: u32 = AstArena.nodeA(ast, callee)
            if AstArena.tokenMatches(src, mt, b"splat") { MslEmitter.emitMslType(src, tokens, ast, base, &out, &cur)
                C11Buf.putB(&out, &cur, '(')
                MslEmitter.emitMslCallArgs(src, tokens, ast, extra, argOff: argOff, argc: argc, &out, &cur)
                C11Buf.putB(&out, &cur, ')')
                return }
            if AstArena.tokenMatches(src, mt, b"min") || AstArena.tokenMatches(src, mt, b"max") || AstArena.tokenMatches(src, mt, b"fma") { C11Buf.putToken(src, tokens, cTok as u32, &out, &cur)
                C11Buf.putB(&out, &cur, '(')
                MslEmitter.emitMslExpr(src, tokens, ast, extra, base, &out, &cur)
                if argc > 0 { C11ExprOps.putBytes(b", ", &out, &cur) }
                MslEmitter.emitMslCallArgs(src, tokens, ast, extra, argOff: argOff, argc: argc, &out, &cur)
                C11Buf.putB(&out, &cur, ')')
                return }
        }
        MslEmitter.emitMslExpr(src, tokens, ast, extra, callee, &out, &cur)
        C11Buf.putB(&out, &cur, '(')
        MslEmitter.emitMslCallArgs(src, tokens, ast, extra, argOff: argOff, argc: argc, &out, &cur)
        C11Buf.putB(&out, &cur, ')')
    }
    private static fun tryEmitThreadgroupLocal(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, nt: u32, tyN: u32, out: inout Span<u8>, cur: inout Span<u32>) -> bool {
        let ti = AstArena.nodeToken(ast, tyN) as usize
        if tyN == 0 || ti >= tokens.count || !AstArena.tokenMatches(src, tokens[ti], b"ThreadgroupArray") { return false }
        let eTok: u32 = MslEmitter.innerElemTok(src, tokens, ast, tyN)
        let nTok: usize = (eTok as usize) +% 2
        C11ExprOps.putBytes(b"    threadgroup ", &out, &cur)
        if (eTok as usize) < tokens.count { C11ExprOps.putBytes(MslEmitter.scalarMslName(src, tokens[eTok as usize]), &out, &cur) } else { C11ExprOps.putBytes(b"float", &out, &cur) }
        C11Buf.putB(&out, &cur, ' ')
        C11Buf.putToken(src, tokens, nt, &out, &cur)
        C11Buf.putB(&out, &cur, '[')
        if nTok < tokens.count { C11Buf.putToken(src, tokens, nTok as u32, &out, &cur) } else { C11ExprOps.putBytes(b"256", &out, &cur) }
        C11ExprOps.putBytes(b"];\n", &out, &cur)
        true
    }

    private static fun emitMslFor(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let iv: u32 = AstArena.nodeToken(ast, node)
        let pair = AstArena.nodeA(ast, node) as usize
        C11ExprOps.putBytes(b"    for (uint ", &out, &cur)
        C11Buf.putToken(src, tokens, iv, &out, &cur)
        C11ExprOps.putBytes(b" = ", &out, &cur)
        MslEmitter.emitMslExpr(src, tokens, ast, extra, pair < extra.count ? extra[pair] : 0, &out, &cur)
        C11ExprOps.putBytes(b"; ", &out, &cur)
        C11Buf.putToken(src, tokens, iv, &out, &cur)
        C11ExprOps.putBytes((AstArena.nodeAux(ast, node) & 1) != 0 ? b" <= " : b" < ", &out, &cur)
        MslEmitter.emitMslExpr(src, tokens, ast, extra, pair +% 1 < extra.count ? extra[pair +% 1] : 0, &out, &cur)
        C11ExprOps.putBytes(b"; ++", &out, &cur)
        C11Buf.putToken(src, tokens, iv, &out, &cur)
        C11ExprOps.putBytes(b") {\n", &out, &cur)
        MslEmitter.emitMslBlock(src, tokens, ast, extra, AstArena.nodeB(ast, node), &out, &cur)
        C11ExprOps.putBytes(b"    }\n", &out, &cur)
    }
    private static fun emitMslStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        switch AstArena.nodeKind(ast, node) {
            case 11, 12 {
                let tyN: u32 = AstArena.nodeA(ast, node)
                let nt: u32 = AstArena.nodeToken(ast, node)
                if MslEmitter.tryEmitThreadgroupLocal(src, tokens, ast, nt: nt, tyN: tyN, &out, &cur) { return }
                C11ExprOps.putBytes(b"    ", &out, &cur)
                if tyN != 0 { MslEmitter.emitMslType(src, tokens, ast, tyN, &out, &cur) } else { C11ExprOps.putBytes(b"auto", &out, &cur) }
                C11Buf.putB(&out, &cur, ' ')
                C11Buf.putToken(src, tokens, nt, &out, &cur)
                C11ExprOps.putBytes(b" = ", &out, &cur)
                MslEmitter.emitMslExpr(src, tokens, ast, extra, AstArena.nodeB(ast, node), &out, &cur)
                C11ExprOps.putBytes(b";\n", &out, &cur)
            }
            case 13 { C11ExprOps.putBytes(b"    ", &out, &cur)
                MslEmitter.emitMslExpr(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
                C11ExprOps.putBytes(b" = ", &out, &cur)
                MslEmitter.emitMslExpr(src, tokens, ast, extra, AstArena.nodeB(ast, node), &out, &cur)
                C11ExprOps.putBytes(b";\n", &out, &cur) }
            case 14 {
                let pair = AstArena.nodeB(ast, node) as usize
                C11ExprOps.putBytes(b"    if (", &out, &cur)
                MslEmitter.emitMslExpr(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
                C11ExprOps.putBytes(b") {\n", &out, &cur)
                if pair < extra.count { MslEmitter.emitMslBlock(src, tokens, ast, extra, extra[pair], &out, &cur) }
                C11ExprOps.putBytes(b"    }\n", &out, &cur)
                if pair +% 1 < extra.count && extra[pair +% 1] != 0 { C11ExprOps.putBytes(b"    else {\n", &out, &cur)
                    MslEmitter.emitMslBlock(src, tokens, ast, extra, extra[pair +% 1], &out, &cur)
                    C11ExprOps.putBytes(b"    }\n", &out, &cur) }
            }
            case 17 { MslEmitter.emitMslFor(src, tokens, ast, extra, node, &out, &cur) }
            case 19 { C11ExprOps.putBytes(b"    return;\n", &out, &cur) }
            case 20 { C11ExprOps.putBytes(b"    break;\n", &out, &cur) }
            case 21 { C11ExprOps.putBytes(b"    continue;\n", &out, &cur) }
            case 22 { C11ExprOps.putBytes(b"    ", &out, &cur)
                MslEmitter.emitMslExpr(src, tokens, ast, extra, AstArena.nodeA(ast, node), &out, &cur)
                C11ExprOps.putBytes(b";\n", &out, &cur) }
            case 10 { MslEmitter.emitMslBlock(src, tokens, ast, extra, node, &out, &cur) }
            default {}
        }
    }

    private static fun emitMslBlock(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, blk: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        if blk == 0 { return }
        if AstArena.nodeKind(ast, blk) != AstKind.block { MslEmitter.emitMslStmt(src, tokens, ast, extra, blk, &out, &cur)
            return }
        let off = AstArena.nodeA(ast, blk) as usize
        for i in 0..(AstArena.nodeB(ast, blk) as usize) {
            if off +% i < extra.count { MslEmitter.emitMslStmt(src, tokens, ast, extra, extra[off +% i], &out, &cur) }
        }
    }

    private static fun tryEmitBuiltinKernelParam(_ src: Span<u8>, _ tokens: Span<u64>, pTok: u32, out: inout Span<u8>, cur: inout Span<u32>) -> bool {
        if (pTok as usize) >= tokens.count { return false }
        let pt: u64 = tokens[pTok as usize]
        if AstArena.tokenMatches(src, pt, b"gid") { C11ExprOps.putBytes(b"uint gid [[thread_position_in_grid]]", &out, &cur)
            return true }
        if AstArena.tokenMatches(src, pt, b"tid") { C11ExprOps.putBytes(b"uint tid [[thread_position_in_threadgroup]]", &out, &cur)
            return true }
        if AstArena.tokenMatches(src, pt, b"tgid") { C11ExprOps.putBytes(b"uint tgid [[threadgroup_position_in_grid]]", &out, &cur)
            return true }
        false
    }
    private static fun emitBufAttr(pTok: u32, _ src: Span<u8>, _ tokens: Span<u64>, idxBox: inout Span<u32>, isTex: bool, out: inout Span<u8>, cur: inout Span<u32>) {
        C11Buf.putToken(src, tokens, pTok, &out, &cur)
        C11ExprOps.putBytes(isTex ? b" [[texture(" : b" [[buffer(", &out, &cur)
        C11Buf.putU32(&out, &cur, idxBox[0])
        C11ExprOps.putBytes(b")]]", &out, &cur)
        idxBox[0] +%= 1
    }
    private static fun isHalfElemTok(_ src: Span<u8>, _ tokens: Span<u64>, eTok: u32) -> bool {
        (eTok as usize) < tokens.count && (AstArena.tokenMatches(src, tokens[eTok as usize], b"f16") || AstArena.tokenMatches(src, tokens[eTok as usize], b"half"))
    }
    private static fun emitKernelParam(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, pn: u32, bufIdx: inout Span<u32>, texIdx: inout Span<u32>, out: inout Span<u8>, cur: inout Span<u32>) {
        let pTok: u32 = AstArena.nodeToken(ast, pn)
        if MslEmitter.tryEmitBuiltinKernelParam(src, tokens, pTok: pTok, &out, &cur) { return }
        let tyN: u32 = AstArena.nodeA(ast, pn)
        let ti = AstArena.nodeToken(ast, tyN) as usize
        let isMut: bool = (AstArena.nodeAux(ast, pn) & 3) == 1
        if ti < tokens.count && AstArena.tokenMatches(src, tokens[ti], b"Span") {
            let eTok: u32 = MslEmitter.innerElemTok(src, tokens, ast, tyN)
            C11ExprOps.putBytes(isMut ? b"device " : b"const device ", &out, &cur)
            if (eTok as usize) < tokens.count { C11ExprOps.putBytes(MslEmitter.scalarMslName(src, tokens[eTok as usize]), &out, &cur) } else { C11ExprOps.putBytes(b"float", &out, &cur) }
            C11ExprOps.putBytes(b"* ", &out, &cur)
            MslEmitter.emitBufAttr(pTok: pTok, src, tokens, &bufIdx, isTex: false, &out, &cur)
            return
        }
        if ti < tokens.count && AstArena.tokenMatches(src, tokens[ti], b"Texture2D") {
            let isHalf: bool = MslEmitter.isHalfElemTok(src, tokens, eTok: MslEmitter.innerElemTok(src, tokens, ast, tyN))
            C11ExprOps.putBytes(isHalf ? (isMut ? b"texture2d<half, access::write> " : b"texture2d<half, access::read> ") : (isMut ? b"texture2d<float, access::write> " : b"texture2d<float, access::read> "), &out, &cur)
            MslEmitter.emitBufAttr(pTok: pTok, src, tokens, &texIdx, isTex: true, &out, &cur)
            return
        }
        C11ExprOps.putBytes(b"constant ", &out, &cur)
        MslEmitter.emitMslType(src, tokens, ast, tyN, &out, &cur)
        C11ExprOps.putBytes(b"& ", &out, &cur)
        MslEmitter.emitBufAttr(pTok: pTok, src, tokens, &bufIdx, isTex: false, &out, &cur)
    }
    private static fun emitGpuKernel(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let mOff = AstArena.nodeA(ast, fnNode) as usize
        if mOff +% 2 >= extra.count { return }
        let pOff = extra[mOff] as usize
        let pCnt = extra[mOff +% 1] as usize
        C11ExprOps.putBytes(b"kernel void ", &out, &cur)
        C11Buf.putToken(src, tokens, AstArena.nodeToken(ast, fnNode), &out, &cur)
        C11ExprOps.putBytes(b"(\n", &out, &cur)
        var bufIdx = Span<u32>(stack: 1)
        var texIdx = Span<u32>(stack: 1)
        for i in 0..pCnt { if pOff +% i >= extra.count { break }
            C11ExprOps.putBytes(b"    ", &out, &cur)
            MslEmitter.emitKernelParam(src, tokens, ast, extra[pOff +% i], &bufIdx, &texIdx, &out, &cur)
            C11ExprOps.putBytes(i +% 1 < pCnt ? b",\n" : b"\n", &out, &cur) }
        C11ExprOps.putBytes(b") {\n", &out, &cur)
        MslEmitter.emitMslBlock(src, tokens, ast, extra, AstArena.nodeB(ast, fnNode), &out, &cur)
        C11ExprOps.putBytes(b"}\n\n", &out, &cur)
    }
    /// Emits MSL 4.0 (or MSL 3.2 when `msl32 == true`) header prelude into `out`.
    pub static fun emitPrelude(msl32: bool, out: inout Span<u8>, cur: inout Span<u32>) {
        C11ExprOps.putBytes(msl32 ? b"// Auto-generated by al build --emit=msl --msl-std=3.2\n" : b"// Auto-generated by al build --emit=msl (MSL 4.0)\n", &out, &cur)
        C11ExprOps.putBytes(b"#include <metal_stdlib>\nusing namespace metal;\n\n", &out, &cur)
    }

    /// Emits all `@repr(C)` uniform structs (with `static_assert` ABI checks & `float3` ban) and `@gpu` kernels in `moduleRoot`.
    /// Returns `MslError.ok` (`0`), `MslError.float3UniformBanned` (`1`), or `MslError.invalidUniformLayout` (`2`).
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
        for i in 0..dCnt {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) == AstKind.funDeclaration && MslEmitter.isGpuDecl(src, tokens, ast, d) { MslEmitter.emitGpuKernel(src, tokens, ast, extra, fnNode: d, &out, &cur) }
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
test "MslEmitter emits MSL 4.0 uniform static_asserts + @gpu kernel and rejects banned float3 uniforms" {
    let okSrc: Span<u8> = b"mod gpu_k\n@repr(C)\npub struct Params {\n    pub let scale: f32\n    pub let count: u32\n}\n@gpu\npub fun saxpy(outBuf: inout Span<f32>, inBuf: Span<f32>, p: Params, gid: u32) {\n    if gid < p.count {\n        outBuf[gid] = inBuf[gid] * p.scale\n    }\n}\n"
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
    expect(root != 0 && rc == MslError.ok && cur[0] > 180)
    let badSrc: Span<u8> = b"mod bad_f3\n@repr(C)\npub struct BadU {\n    pub let v: float3\n}\n"
    let tn2: usize = lexTokenize(badSrc, &toks, &scratch)
    let root2: u32 = AstModParser.parseModule(badSrc, toks[0..tn2], &ast, &extra, &st)
    cur[0] = 0
    expect(MslEmitter.emitModule(badSrc, toks[0..tn2], ast, extra, moduleRoot: root2, &out, &cur) == MslError.float3UniformBanned)
}
