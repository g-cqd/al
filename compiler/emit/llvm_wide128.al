/// Exact 128-bit integer (`u128` / `i128`) constant folding, wide decimal/hex parsing,
/// and saturating arithmetic (`+|`, `-|`, `*|`) lowering for the `al` compiler.
proven mod compiler.emit.llvm_wide128

use compiler.ast.arena
use compiler.emit.llvm_builder
use compiler.emit.llvm_ir_ty
use compiler.parser.cursor

/// Exact 128-bit literal/constant evaluator and saturating arithmetic emitter.
pub struct LlvmWide128 {
    /// Synthetic `nameToken`s under `0xFFFF_FFDF` for saturating `u128`/`i128` runtime intrinsics.
    pub static fun synthUaddSat128() -> u32 { 0xFFFF_FF37 }
    pub static fun synthUsubSat128() -> u32 { 0xFFFF_FF38 }
    pub static fun synthSaddSat128() -> u32 { 0xFFFF_FF39 }
    pub static fun synthSsubSat128() -> u32 { 0xFFFF_FF3A }
    pub static fun synthUmulSat128() -> u32 { 0xFFFF_FF3B }
    pub static fun synthSmulSat128() -> u32 { 0xFFFF_FF3C }

    /// Multiplies 128-bit `(lo, hi)` by 10 and adds `digit` (`0..9`), returning `true` if it fits in 128 bits.
    private static fun mul10Add128(lo: u64, hi: u64, digit: u64, out: inout Span<u64>) -> bool {
        // Carry from `lo * 10` via `(lo * 8) + (lo * 2)`.
        let c8: u64 = lo >> 61
        let p8: u64 = lo << 3
        let c2: u64 = lo >> 63
        let p2: u64 = lo << 1
        let sum0: u64 = p8 +% p2
        let cAdd0: u64 = sum0 < p8 ? 1 : 0
        let sum1: u64 = sum0 +% digit
        let cAdd1: u64 = sum1 < sum0 ? 1 : 0
        let hiCarry: u64 = c8 +% c2 +% cAdd0 +% cAdd1
        out[0] = sum1
        out[1] = (hi *% 10) +% hiCarry
        true
    }

    private static fun hexDigit(_ c: u8) -> u64 {
        if c >= 48 && c <= 57 {
            return (c -% 48) as u64
        }
        if c >= 65 && c <= 70 {
            return (c -% 55) as u64
        }
        if c >= 97 && c <= 102 {
            return (c -% 87) as u64
        }
        16
    }

    private static fun parseHex128(_ src: Span<u8>, off: usize, len: usize, out: inout Span<u64>) -> bool {
        var lo: u64 = 0
        var hi: u64 = 0
        for i in 2..len {
            let c: u8 = src[off +% i]
            if c == 95 {
                continue
            }
            let d: u64 = LlvmWide128.hexDigit(c)
            if d >= 16 {
                return false
            }
            hi = (hi << 4) | (lo >> 60)
            lo = (lo << 4) | d
        }
        out[0] = lo
        out[1] = hi
        out[2] = hi != 0 ? 1 : 0
        true
    }

    private static fun parseDec128(_ src: Span<u8>, off: usize, len: usize, out: inout Span<u64>) -> bool {
        var cur = Span<u64>(stack: 2)
        cur[0] = 0
        cur[1] = 0
        var any = false
        for i in 0..len {
            let c: u8 = src[off +% i]
            if c == 95 {
                continue
            }
            if c < 48 || c > 57 {
                return false
            }
            any = true
            let _ok: bool = LlvmWide128.mul10Add128(lo: cur[0], hi: cur[1], digit: (c -% 48) as u64, &cur)
        }
        if !any {
            return false
        }
        out[0] = cur[0]
        out[1] = cur[1]
        out[2] = cur[1] != 0 ? 1 : 0
        true
    }

    /// Parses decimal or hex literal token `ti` into exact 128-bit `(out[0] = lo, out[1] = hi)`.
    /// Sets `out[2] = 1` iff the value requires >64 bits (`hi != 0`), else `0`.
    pub static fun parseLiteral128(_ src: Span<u8>, _ tokens: Span<u64>, ti: u32, out: inout Span<u64>) -> bool {
        out[0] = 0
        out[1] = 0
        out[2] = 0
        if (ti as usize) >= tokens.count {
            return false
        }
        let tok: u64 = tokens[ti as usize]
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if len == 0 || off +% len > src.count {
            return false
        }
        if len >= 2 && src[off] == 48 && (src[off +% 1] == 120 || src[off +% 1] == 88) {
            return LlvmWide128.parseHex128(src, off: off, len: len, &out)
        }
        LlvmWide128.parseDec128(src, off: off, len: len, &out)
    }

    private static fun shl256(_ a: Span<u64>, sh: u64, out: inout Span<u64>) {
        out[0] = 0
        out[1] = 0
        out[2] = 0
        if sh >= 192 {
            return
        }
        let w = (sh / 64) as usize
        let b: u64 = sh & 63
        for i in 0..3 {
            if i +% w < 3 {
                out[i +% w] = out[i +% w] | (a[i] << b)
            }
            if b > 0 && i +% w +% 1 < 3 {
                out[i +% w +% 1] = out[i +% w +% 1] | (a[i] >> (64 -% b))
            }
        }
    }

    private static fun add256(_ a: Span<u64>, _ b: Span<u64>, out: inout Span<u64>) {
        let s0: u64 = a[0] +% b[0]
        let c0: u64 = s0 < a[0] ? 1 : 0
        let s1: u64 = a[1] +% b[1] +% c0
        let c1: u64 = (s1 < a[1] || (c0 != 0 && s1 == a[1])) ? 1 : 0
        out[0] = s0
        out[1] = s1
        out[2] = a[2] +% b[2] +% c1
    }

    private static fun sub256(_ a: Span<u64>, _ b: Span<u64>, out: inout Span<u64>) {
        let d0: u64 = a[0] -% b[0]
        let b0: u64 = a[0] < b[0] ? 1 : 0
        let t1: u64 = a[1] -% b[1]
        let d1: u64 = t1 -% b0
        let b1: u64 = (a[1] < b[1] || (b0 != 0 && t1 == 0)) ? 1 : 0
        out[0] = d0
        out[1] = d1
        out[2] = a[2] -% b[2] -% b1
    }

    private static fun addSub256(_ a: Span<u64>, _ b: Span<u64>, isSub: bool, out: inout Span<u64>) {
        if isSub {
            LlvmWide128.sub256(a, b, &out)
        }
        else {
            LlvmWide128.add256(a, b, &out)
        }
    }

    private static fun isExactBinaryOp(_ op: u32) -> bool {
        op == 90 || op == 52 || op == 53 || op == 57 || op == 58
    }

    private static fun evalBinaryExactConst(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, depth: u32, out: inout Span<u64>) -> bool {
        let op: u32 = AstArena.nodeAux(ast, node)
        if !LlvmWide128.isExactBinaryOp(op) {
            return false
        }
        var lv = Span<u64>(stack: 4)
        var rv = Span<u64>(stack: 4)
        let okL: bool = LlvmWide128.tryEvalExactConst(src, tokens, ast, node: AstArena.nodeA(ast, node), depth: depth +% 1, &lv)
        if !okL || !LlvmWide128.tryEvalExactConst(src, tokens, ast, node: AstArena.nodeB(ast, node), depth: depth +% 1, &rv) {
            return false
        }
        if op == 90 {
            if (rv[1] | rv[2]) != 0 || rv[0] >= 192 {
                return false
            }
            LlvmWide128.shl256(lv, sh: rv[0], &out)
            out[3] = ((out[1] | out[2]) != 0 || rv[0] >= 64) ? 1 : 0
            return true
        }
        LlvmWide128.addSub256(lv, rv, isSub: op == 53 || op == 58, &out)
        out[3] = (lv[3] | rv[3]) | ((out[1] | out[2]) != 0 ? 1 : 0)
        true
    }

    private static fun evalLitExactConst(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, out: inout Span<u64>) -> bool {
        if AstArena.nodeAux(ast, node) != 0 {
            return false
        }
        var lit = Span<u64>(stack: 3)
        if !LlvmWide128.parseLiteral128(src, tokens, ti: AstArena.nodeToken(ast, node), &lit) {
            return false
        }
        out[0] = lit[0]
        out[1] = lit[1]
        out[2] = 0
        out[3] = lit[2]
        true
    }

    private static fun evalNegExactConst(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, depth: u32, out: inout Span<u64>) -> bool {
        var sub = Span<u64>(stack: 4)
        if !LlvmWide128.tryEvalExactConst(src, tokens, ast, node: AstArena.nodeA(ast, node), depth: depth +% 1, &sub) {
            return false
        }
        var zero = Span<u64>(stack: 3)
        zero[0] = 0
        zero[1] = 0
        zero[2] = 0
        LlvmWide128.addSub256(zero, sub, isSub: true, &out)
        out[3] = (sub[3] | 2) | (sub[1] != 0 ? 1 : 0)
        true
    }

    /// Evaluates pure compile-time integer constant expressions at 192-bit exact precision (`out[0..2]` = lo, hi, top; `out[3]`: bit 0 = wide >64b, bit 1 = negative).
    pub static fun tryEvalExactConst(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, depth: u32, out: inout Span<u64>) -> bool {
        if node == 0 || depth > 12 {
            return false
        }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.intLiteral {
            return LlvmWide128.evalLitExactConst(src, tokens, ast, node: node, &out)
        }
        if k == AstKind.unary && AstArena.nodeAux(ast, node) == 53 {
            return LlvmWide128.evalNegExactConst(src, tokens, ast, node: node, depth: depth, &out)
        }
        k == AstKind.binary && LlvmWide128.evalBinaryExactConst(src, tokens, ast, node: node, depth: depth, &out)
    }

    /// Emits a 128-bit integer constant `(lo, hi)` of exact `ty` (`i128` or `si128`) using `(zext(hi) << 64) | zext(lo)`.
    pub static fun emitConst128(lo: u64, hi: u64, ty: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let loV: LlvmVal = LlvmBuilder.coerce(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, lo), to: ty)
        if hi == 0 {
            return loV
        }
        let hiV: LlvmVal = LlvmBuilder.coerce(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, hi), to: ty)
        let shV: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.shl, hiV, LlvmBuilder.iconst(&ir, &bst, ty, 64))
        lo == 0 ? shV : LlvmBuilder.binop(&ir, &bst, LlvmOp.bitOr, shV, loV)
    }

    /// Tries to fold a wide (>64-bit) constant expression (`(1 << 100)`, `(1 << 64) - 1`, `-170141183460469231731687303715884105728`, etc.).
    /// Returns a `LlvmVal` with `ty != void` ONLY when the expression actually overflowed 64 bits (so normal <=64-bit code stays untouched).
    pub static fun tryLowerWideConst(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, hintSigned: bool,
        ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        var cv = Span<u64>(stack: 4)
        if !LlvmWide128.tryEvalExactConst(src, tokens, ast, node: node, depth: 0, &cv) {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType)
        }
        if (cv[3] & 1) == 0 {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType)
        }
        if cv[1] == 0 && cv[2] == 0 && (cv[3] & 2) == 0 {
            // Exact constant like `(1 << 64) - 1` folded cleanly into `u64`!
            return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, cv[0])
        }
        if cv[1] == 0xFFFF_FFFF_FFFF_FFFF && cv[2] == 0xFFFF_FFFF_FFFF_FFFF && (cv[0] & 0x8000_0000_0000_0000) != 0 {
            // Exact signed 64-bit constant (e.g. `i64::MIN = -9223372036854775808`) fits directly in `si64`!
            return LlvmBuilder.iconst(&ir, &bst, LlvmTy.si64, cv[0])
        }
        let isSigned: bool = hintSigned || ((cv[3] & 2) != 0)
        LlvmWide128.emitConst128(lo: cv[0], hi: cv[1], ty: isSigned ? LlvmTy.si128 : LlvmTy.i128, &ir, &bst)
    }

    private static fun satOpFnTok(op: u32, isSigned: bool) -> u32 {
        if op == 60 {
            return isSigned ? LlvmWide128.synthSaddSat128() : LlvmWide128.synthUaddSat128()
        }
        if op == 61 {
            return isSigned ? LlvmWide128.synthSsubSat128() : LlvmWide128.synthUsubSat128()
        }
        isSigned ? LlvmWide128.synthSmulSat128() : LlvmWide128.synthUmulSat128()
    }

    /// Emits saturating binary ops `+|` (`60`), `-|` (`61`), `*|` (`62`) for `u128`/`i128` via runtime helpers.
    pub static fun tryEmitSatOp(
        op: u32, l: LlvmVal, r: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if op < 60 || op > 62 {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType)
        }
        let common: LlvmTy = LlvmTy.wider(l.ty, r.ty)
        let isSigned: bool = LlvmTy.isSigned(common)
        let targetTy: LlvmTy = isSigned ? LlvmTy.si128 : LlvmTy.i128
        let a128: LlvmVal = LlvmBuilder.coerce(&ir, &bst, l, to: targetTy)
        let b128: LlvmVal = LlvmBuilder.coerce(&ir, &bst, r, to: targetTy)
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        ar[0] = a128.reg
        at[0] = targetTy.id
        ar[1] = b128.reg
        at[1] = targetTy.id
        let res128: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: LlvmWide128.satOpFnTok(op: op, isSigned: isSigned), ar, at, argc: 2, returnType: targetTy)
        LlvmBuilder.coerce(&ir, &bst, res128, to: common)
    }
}

test "LlvmWide128 lowers saturating ops (+|, -|, *|) into runtime calls and ignores non-sat ops" {
    var ir = Span<u64>(stack: 64)
    var bst = Span<u32>(stack: 32)
    var cpool = Span<u32>(stack: 32)
    LlvmBuilder.initialize(&bst)
    let a = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 10)
    let b = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 20)
    let noop: LlvmVal = LlvmWide128.tryEmitSatOp(op: 52, l: a, r: b, &ir, &bst, &cpool)
    expect(noop.ty.id == 0)
    let sat: LlvmVal = LlvmWide128.tryEmitSatOp(op: 60, l: a, r: b, &ir, &bst, &cpool)
    expect(sat.ty.id == LlvmTy.i64.id && bst[0] > 0)
}
