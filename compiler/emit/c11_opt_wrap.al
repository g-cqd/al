/// ISO C11 Optional (`al_opt_i64`), Wrapping Arithmetic (`AL_WADD/WSUB/WMUL`), Signed-Literal (`LL`/`ULL`),
/// and `switch` Range-Case Expansion Helpers (`t928` — closes Day-1 `al-smith` C11 bugs #1–#5).
proven mod compiler.emit.c11_opt_wrap

use compiler.ast.arena
use compiler.emit.c11_buf
use compiler.emit.c11_expr_ops
use compiler.parser.cursor
use compiler.sema.symbols
use compiler.sema.symbols_ty

/// Pure zero-allocation C11 helpers for tagged optionals, signed literals, wrapping ops, and switch ranges.
pub struct C11OptWrap {
    /// Emits `al_opt_i64` tagged optional + `AL_WADD/WSUB/WMUL` two's-complement macros (zero C11 signed-overflow UB).
    pub static fun emitPreludeHelpers(out: inout Span<u8>, cur: inout Span<u32>) {
        C11ExprOps.putBytes(b"typedef struct { int64_t val; uint8_t has; } al_opt_i64;\n#define AL_OPT_NONE ((al_opt_i64){ 0, 0 })\n#define AL_OPT_SOME(v) ((al_opt_i64){ (int64_t)(v), 1 })\n", &out, &cur)
        C11ExprOps.putBytes(b"AL_FN int64_t al_wadd_i64(int64_t a, int64_t b) { return (int64_t)((uint64_t)a + (uint64_t)b); }\nAL_FN int64_t al_wsub_i64(int64_t a, int64_t b) { return (int64_t)((uint64_t)a - (uint64_t)b); }\nAL_FN int64_t al_wmul_i64(int64_t a, int64_t b) { return (int64_t)((uint64_t)a * (uint64_t)b); }\n", &out, &cur)
        C11ExprOps.putBytes(b"AL_FN int32_t al_wadd_i32(int32_t a, int32_t b) { return (int32_t)((uint32_t)a + (uint32_t)b); }\nAL_FN int32_t al_wsub_i32(int32_t a, int32_t b) { return (int32_t)((uint32_t)a - (uint32_t)b); }\nAL_FN int32_t al_wmul_i32(int32_t a, int32_t b) { return (int32_t)((uint32_t)a * (uint32_t)b); }\n", &out, &cur)
        C11ExprOps.putBytes(b"AL_FN uint64_t al_wadd_u64(uint64_t a, uint64_t b) { return a + b; }\nAL_FN uint64_t al_wsub_u64(uint64_t a, uint64_t b) { return a - b; }\nAL_FN uint64_t al_wmul_u64(uint64_t a, uint64_t b) { return a * b; }\n", &out, &cur)
        C11ExprOps.putBytes(b"AL_FN uint32_t al_wadd_u32(uint32_t a, uint32_t b) { return a + b; }\nAL_FN uint32_t al_wsub_u32(uint32_t a, uint32_t b) { return a - b; }\nAL_FN uint32_t al_wmul_u32(uint32_t a, uint32_t b) { return a * b; }\n", &out, &cur)
        C11ExprOps.putBytes(b"AL_FN uint8_t al_wadd_u8(uint8_t a, uint8_t b) { return (uint8_t)(a + b); }\nAL_FN uint8_t al_wsub_u8(uint8_t a, uint8_t b) { return (uint8_t)(a - b); }\nAL_FN uint8_t al_wmul_u8(uint8_t a, uint8_t b) { return (uint8_t)(a * b); }\n", &out, &cur)
        C11ExprOps.putBytes(b"#define AL_WADD(a, b) _Generic((a)+(b), int64_t: al_wadd_i64, int32_t: al_wadd_i32, uint32_t: al_wadd_u32, uint8_t: al_wadd_u8, default: al_wadd_u64)((a), (b))\n", &out, &cur)
        C11ExprOps.putBytes(b"#define AL_WSUB(a, b) _Generic((a)-(b), int64_t: al_wsub_i64, int32_t: al_wsub_i32, uint32_t: al_wsub_u32, uint8_t: al_wsub_u8, default: al_wsub_u64)((a), (b))\n", &out, &cur)
        C11ExprOps.putBytes(b"#define AL_WMUL(a, b) _Generic((a)*(b), int64_t: al_wmul_i64, int32_t: al_wmul_i32, uint32_t: al_wmul_u32, uint8_t: al_wmul_u8, default: al_wmul_u64)((a), (b))\n", &out, &cur)
    }

    /// Emits `#ifndef _al_dot_<case> / #define _al_dot_<case> <Enum>__<case> / #endif` for shorthand `.case` resolution.
    pub static fun emitDotMacro(_ src: Span<u8>, _ tokens: Span<u64>, enTok: u32, caseTok: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        C11ExprOps.putBytes(b"#ifndef _al_dot_", &out, &cur)
        C11Buf.putToken(src, tokens, caseTok, &out, &cur)
        C11ExprOps.putBytes(b"\n#define _al_dot_", &out, &cur)
        C11Buf.putToken(src, tokens, caseTok, &out, &cur)
        C11Buf.putB(&out, &cur, ' ')
        C11Buf.putToken(src, tokens, enTok, &out, &cur)
        C11ExprOps.putBytes(b"__", &out, &cur)
        C11Buf.putToken(src, tokens, caseTok, &out, &cur)
        C11ExprOps.putBytes(b"\n#endif\n", &out, &cur)
    }

    /// Returns `true` iff `tok` is the `nil` identifier.
    pub static fun isNilTok(_ src: Span<u8>, _ tokens: Span<u64>, tok: u32) -> bool {
        (tok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[tok as usize], 0x6C696E, len: 3)
    }

    /// Returns `true` iff `typeNode` is an optional `i64?` type (`nodeAux & 32 != 0` and primitive `i64`).
    pub static fun isOptI64Type(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, typeNode: u32) -> bool {
        if typeNode == 0 || (AstArena.nodeAux(ast, typeNode) & 32) == 0 { return false }
        let tk = AstArena.nodeToken(ast, typeNode) as usize
        tk < tokens.count && SemaTable.resolvePrimitiveToken(src, tokens[tk]) == SemaTy.typeI64
    }

    /// Returns `true` iff `varTok` is recorded as an `al_opt_i64` local (`0x4000_0001`) in `cur[8..32)`.
    pub static fun isLocalOptI64(_ src: Span<u8>, _ tokens: Span<u64>, _ cur: Span<u32>, varTok: u32) -> bool {
        if cur.count < 8 || (varTok as usize) >= tokens.count { return false }
        let vh: u64 = AstArena.tokenHash(src, tokens[varTok as usize])
        let n = cur[6] as usize
        for i in 0..n {
            let slot: usize = 8 +% (i *% 2)
            if slot +% 1 < cur.count && cur[slot +% 1] == 0x4000_0001 {
                let stTok = cur[slot] as usize
                if stTok < tokens.count && AstArena.tokenHash(src, tokens[stTok]) == vh { return true }
            }
        }
        false
    }

    /// Returns `true` iff AST `node` is an identifier referencing a tracked `al_opt_i64` local.
    pub static fun isOptI64Node(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ cur: Span<u32>, node: u32) -> bool {
        AstArena.nodeKind(ast, node) == AstKind.ident && C11OptWrap.isLocalOptI64(src, tokens, cur, varTok: AstArena.nodeToken(ast, node))
    }

    /// Returns `true` iff `lhs`/`rhs` compares an `al_opt_i64` local with `nil`.
    pub static fun isOptNilCmp(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ cur: Span<u32>, lhs: u32, rhs: u32) -> bool {
        let lOpt: bool = C11OptWrap.isOptI64Node(src, tokens, ast, cur, node: lhs)
        let rOpt: bool = C11OptWrap.isOptI64Node(src, tokens, ast, cur, node: rhs)
        let lNil: bool = AstArena.nodeKind(ast, lhs) == AstKind.ident && C11OptWrap.isNilTok(src, tokens, tok: AstArena.nodeToken(ast, lhs))
        let rNil: bool = AstArena.nodeKind(ast, rhs) == AstKind.ident && C11OptWrap.isNilTok(src, tokens, tok: AstArena.nodeToken(ast, rhs))
        (lOpt && rNil) || (rOpt && lNil)
    }

    /// Maps compact span element kind (`0=u8`, `1=u32`, `2=u64`, `3=i64`) to its `SemaTy` span/element code.
    pub static fun spanSemaTy(_ ek: u32) -> u32 {
        ek == 3 ? SemaTy.typeSpanI64 : (ek == 2 ? SemaTy.typeSpanU64 : (ek == 1 ? SemaTy.typeSpanU32 : SemaTy.typeSpanU8))
    }

    pub static fun spanElemSemaTy(_ ek: u32) -> u32 {
        ek == 3 ? SemaTy.typeI64 : (ek == 2 ? SemaTy.typeU64 : (ek == 1 ? SemaTy.typeU32 : SemaTy.typeU8))
    }

    private static fun parseDecStatus(_ src: Span<u8>, off: usize, len: usize) -> u32 {
        var val: u64 = 0
        var over = false
        for i in 0..len {
            if off +% i >= src.count { break }
            let b: u8 = src[off +% i]
            if b == '_' { continue }
            if b < '0' || b > '9' { return 0 }
            let d = (b -% '0') as u64
            if val > 922_337_203_685_477_580 || (val == 922_337_203_685_477_580 && d > 7) { over = true }
            val = val *% 10 +% d
        }
        over ? 2 : (val > 2_147_483_647 ? 1 : 0)
    }

    private static fun isFloatOrHex(_ src: Span<u8>, off: usize, len: usize) -> u32 {
        let isHex: bool = len >= 2 && off +% 1 < src.count && src[off] == '0' && (src[off +% 1] == 'x' || src[off +% 1] == 'X')
        for i in 0..len {
            if off +% i >= src.count { break }
            let b: u8 = src[off +% i]
            if b == 46 || (!isHex && (b == 101 || b == 69)) { return 2 }
        }
        isHex ? 1 : 0
    }

    /// Emits a signed-safe integer literal (`LL` for `2^31 .. INT64_MAX`, `ULL` only for `> INT64_MAX` or wide hex).
    pub static fun emitIntLit(_ src: Span<u8>, _ tokens: Span<u64>, ti: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        if (ti as usize) >= tokens.count || cur.count == 0 { return }
        let tok: u64 = tokens[ti as usize]
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        let kind: u32 = C11OptWrap.isFloatOrHex(src, off: off, len: len)
        var digits: usize = 0
        for i in 0..len {
            if off +% i < src.count && src[off +% i] != 95 {
                C11Buf.putB(&out, &cur, src[off +% i])
                digits +%= 1
            }
        }
        if kind == 2 { return }
        if kind == 1 {
            if digits >= 10 { C11Buf.putW(&out, &cur, 0x4C4C55, len: 3) }
            return
        }
        let st: u32 = C11OptWrap.parseDecStatus(src, off: off, len: len)
        if st == 2 { C11Buf.putW(&out, &cur, 0x4C4C55, len: 3) }
        else if st == 1 { C11Buf.putW(&out, &cur, 0x4C4C, len: 2) }
    }

    /// Emits `if let` / `guard let` binding & condition header (handling both `al_opt_i64` and legacy scalar optionals).
    pub static fun emitIfLetTail(isOpt: bool, isGuard: bool, _ src: Span<u8>, _ tokens: Span<u64>, bindTok: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        if isOpt {
            C11ExprOps.putBytes(b").has) {\n", &out, &cur)
            return
        }
        cur[0] = cur[0] -% 1
        C11Buf.putToken(src, tokens, bindTok, &out, &cur)
        C11ExprOps.putBytes(b")) {\n", &out, &cur)
    }

    /// Emits `AL_WADD(`, `AL_WSUB(`, or `AL_WMUL(` prefix for wrapping binary ops `57..59`.
    pub static fun emitWrapPrefix(_ op: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        C11ExprOps.putBytes(op == 57 ? b"AL_WADD(" : (op == 58 ? b"AL_WSUB(" : b"AL_WMUL("), &out, &cur)
    }

    private static fun evalConstInt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, okOut: inout Span<u32>) -> i64 {
        let isNeg: bool = AstArena.nodeKind(ast, node) == AstKind.unary && AstArena.nodeAux(ast, node) == 53
        let lit: u32 = isNeg ? AstArena.nodeA(ast, node) : node
        if AstArena.nodeKind(ast, lit) != AstKind.intLiteral { return 0 }
        let ti = AstArena.nodeToken(ast, lit) as usize
        if ti >= tokens.count { return 0 }
        let off: usize = tokenOffset(tokens[ti])
        let len: usize = tokenLength(tokens[ti])
        var v: i64 = 0
        for i in 0..len {
            if off +% i >= src.count { break }
            let b: u8 = src[off +% i]
            if b == '_' { continue }
            if b < '0' || b > '9' { return 0 }
            v = v *% 10 +% ((b -% '0') as i64)
        }
        okOut[0] = 1
        isNeg ? (0 -% v) : v
    }

    private static fun putSignedI64(out: inout Span<u8>, cur: inout Span<u32>, _ v0: i64) {
        var v: i64 = v0
        if v < 0 {
            C11Buf.putB(&out, &cur, '-')
            v = 0 -% v
        }
        C11Buf.putU32(&out, &cur, v as u32)
    }

    /// Attempts to emit a constant `switch` range pattern (`case lo..=hi` or `case lo..hi`) as C11 `case` labels.
    pub static fun tryEmitSwitchRange(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, pat: u32, out: inout Span<u8>, cur: inout Span<u32>) -> bool {
        if AstArena.nodeKind(ast, pat) != AstKind.sliceExpression || AstArena.nodeA(ast, pat) != 0 { return false }
        let off = AstArena.nodeB(ast, pat) as usize
        if off +% 1 >= extra.count { return false }
        var okLo = Span<u32>(stack: 1)
        var okHi = Span<u32>(stack: 1)
        okLo[0] = 0
        okHi[0] = 0
        let lo: i64 = C11OptWrap.evalConstInt(src, tokens, ast, node: extra[off], &okLo)
        let hiRaw: i64 = C11OptWrap.evalConstInt(src, tokens, ast, node: extra[off +% 1], &okHi)
        let hi: i64 = AstArena.nodeAux(ast, pat) != 0 ? hiRaw : (hiRaw -% 1)
        if okLo[0] == 0 || okHi[0] == 0 || hi < lo || (hi -% lo) > 64 { return false }
        var v: i64 = lo
        while v <= hi limit 65 {
            C11Buf.putIndent(&out, &cur)
            C11Buf.putW(&out, &cur, 0x2065736163, len: 5)
            C11OptWrap.putSignedI64(&out, &cur, v)
            C11Buf.putW(&out, &cur, 0x0A3A, len: 2)
            v += 1
        }
        true
    }
}

test "C11OptWrap emits signed LL literals (not ULL for <= INT64_MAX) and wrapping/optional prelude" {
    var out = Span<u8>(stack: 2048)
    var cur = Span<u32>(stack: 4)
    cur[0] = 0
    C11OptWrap.emitPreludeHelpers(&out, &cur)
    expect(cur[0] > 400)
    let src: Span<u8> = b"2101462553 3000000000 9223372036854775808"
    var toks = Span<u64>(stack: 3)
    toks[0] = (0 as u64) | ((10 as u64) << 32) | ((3 as u64) << 56)
    toks[1] = (11 as u64) | ((10 as u64) << 32) | ((3 as u64) << 56)
    toks[2] = (22 as u64) | ((19 as u64) << 32) | ((3 as u64) << 56)
    cur[0] = 0
    C11OptWrap.emitIntLit(src, toks, ti: 0, &out, &cur)
    expect(cur[0] == 10)
    cur[0] = 0
    C11OptWrap.emitIntLit(src, toks, ti: 1, &out, &cur)
    expect(cur[0] == 12 && out[10] == 'L' && out[11] == 'L')
    cur[0] = 0
    C11OptWrap.emitIntLit(src, toks, ti: 2, &out, &cur)
    expect(cur[0] == 22 && out[19] == 'U' && out[20] == 'L' && out[21] == 'L')
}
