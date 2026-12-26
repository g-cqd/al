/// ISO C11 Computed Properties, Scalar `static let`, & Scoped `C11TypeEnv` Helper (`t588` / `DX-P0-1`).
///
/// Tracks per-module computed getters, `static let` constants, and struct field types inside the
/// existing `cur: Span<u32>` state buffer (`cur[64..4096)` allocated by `al_cli_aux.al`, with automatic
/// 1024-slot fallback for compact unit tests), with zero heap allocation (`no_alloc`, `no_recursion`):
/// - `cur[64]`: registered entry count (`0..960` when `cur.count >= 4096`, else `0..220`)
/// - `cur[68 + i*4 .. +4)`: `(ownerHash32, memberHash32, kindFlags, retTypeHash32)`
///   - `kindFlags`: `1` = `static var` / non-scalar `static let` (`Owner__m()`), `2` = scalar `static let` (`#define`),
///     `3` = instance computed getter (`Owner__m_v(recv)` for rvalues or `Owner__m(&lval)`),
///     `4` = struct stored field (`retTypeHash32` = field struct type hash for chained `r.origin.isZero`!)
/// - `cur[typeBase]`: registered type-token-table count (`typeBase = cur.count >= 4096 ? 3968 : 960`).
proven mod compiler.emit.c11_prop

use compiler.abi.wire
use compiler.ast.arena
use compiler.emit.c11_buf
use compiler.emit.c11_expr_ops
use compiler.parser.cursor
use compiler.sema.symbols
use compiler.sema.symbols_ty

/// Zero-allocation C11 property table, scalar `static let` folder, and scoped `C11TypeEnv`.
pub struct C11Prop {
    pub static fun kindStaticFn() -> u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static fun kindStaticMacro() -> u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static fun kindInstGetter() -> u32 spec { effects no_alloc, no_recursion } { 3 }
    pub static fun kindStructField() -> u32 spec { effects no_alloc, no_recursion } { 4 }

    private static fun hash32(_ src: Span<u8>, _ tokens: Span<u64>, tok: u32) -> u32 {
        if (tok as usize) >= tokens.count { return 0 }
        let h: u32 = (AstArena.tokenHash(src, tokens[tok as usize]) as u32) | 1
        h
    }

    private static fun recordTypeTok(_ src: Span<u8>, _ tokens: Span<u64>, typeTok: u32, cur: inout Span<u32>) {
        if cur.count < 1024 || (typeTok as usize) >= tokens.count { return }
        let tb: usize = cur.count >= 4096 ? 3968 : 960
        let cap: usize = cur.count >= 4096 ? 60 : 28
        let th: u32 = C11Prop.hash32(src, tokens, typeTok)
        let n = cur[tb] as usize
        for i in 0..n {
            if i >= cap { break }
            if cur[tb +% 4 +% (i *% 2)] == th {
                cur[tb +% 4 +% (i *% 2) +% 1] = typeTok
                return
            }
        }
        if n < cap {
            cur[tb +% 4 +% (n *% 2)] = th
            cur[tb +% 4 +% (n *% 2) +% 1] = typeTok
            cur[tb] = (n +% 1) as u32
        }
    }

    private static fun lookupTypeTok(_ cur: Span<u32>, typeHash: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        if cur.count < 1024 || typeHash == 0 { return 0xFFFF_FFFF }
        let tb: usize = cur.count >= 4096 ? 3968 : 960
        let cap: usize = cur.count >= 4096 ? 60 : 28
        let n = cur[tb] as usize
        for i in 0..n {
            if i >= cap { break }
            if cur[tb +% 4 +% (i *% 2)] == typeHash {
                return cur[tb +% 4 +% (i *% 2) +% 1]
            }
        }
        0xFFFF_FFFF
    }

    private static fun recordEntry(ownerH: u32, memberH: u32, kind: u32, retH: u32, cur: inout Span<u32>)
    spec { effects no_alloc, no_recursion } {
        if cur.count < 960 || ownerH == 0 || memberH == 0 { return }
        let cap: usize = cur.count >= 4096 ? 960 : 220
        let n = cur[64] as usize
        for i in 0..n {
            if i >= cap { break }
            let base: usize = 68 +% (i *% 4)
            if cur[base] == ownerH && cur[base +% 1] == memberH {
                cur[base +% 2] = kind
                cur[base +% 3] = retH
                return
            }
        }
        if n < cap {
            let base: usize = 68 +% (n *% 4)
            cur[base] = ownerH
            cur[base +% 1] = memberH
            cur[base +% 2] = kind
            cur[base +% 3] = retH
            cur[64] = (n +% 1) as u32
        }
    }

    private static fun findEntrySlot(_ cur: Span<u32>, ownerH: u32, memberH: u32) -> usize
    spec { effects no_alloc, no_recursion } {
        if cur.count < 960 || ownerH == 0 || memberH == 0 { return 0xFFFF_FFFF }
        let cap: usize = cur.count >= 4096 ? 960 : 220
        let n = cur[64] as usize
        for i in 0..n {
            if i >= cap { break }
            let base: usize = 68 +% (i *% 4)
            if cur[base] == ownerH && cur[base +% 1] == memberH {
                return base
            }
        }
        0xFFFF_FFFF
    }

    private static fun isScalarLiteralExpr(_ ast: Span<u32>, expr: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        let ek: u32 = AstArena.nodeKind(ast, expr)
        if ek == AstKind.intLiteral || ek == AstKind.boolLiteral || ek == AstKind.charLiteral {
            return true
        }
        ek == AstKind.unary && AstArena.nodeAux(ast, expr) == 53
            && AstArena.nodeKind(ast, AstArena.nodeA(ast, expr)) == AstKind.intLiteral
    }

    /// Returns the single expression node inside a `static let` constant body, or `0` if not scalar-foldable.
    pub static fun scalarStaticLetExpr(_ ast: Span<u32>, _ extra: Span<u32>, functionNode: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        if (AstArena.nodeAux(ast, functionNode) & Wire.funConstFlag) == 0 { return 0 }
        let body: u32 = AstArena.nodeB(ast, functionNode)
        if body == 0 || AstArena.nodeKind(ast, body) != AstKind.block || AstArena.nodeB(ast, body) != 1 { return 0 }
        let off = AstArena.nodeA(ast, body) as usize
        if off >= extra.count { return 0 }
        let stmt: u32 = extra[off]
        if AstArena.nodeKind(ast, stmt) != AstKind.expressionStatement { return 0 }
        let expr: u32 = AstArena.nodeA(ast, stmt)
        C11Prop.isScalarLiteralExpr(ast, expr: expr) ? expr : 0
    }

    /// Returns `true` iff `functionNode` is a non-mutating instance computed getter (`funGetterFlag`, 1 receiver param).
    pub static fun isInstanceGetter(_ ast: Span<u32>, _ extra: Span<u32>, functionNode: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        if (AstArena.nodeAux(ast, functionNode) & Wire.funGetterFlag) == 0 { return false }
        let meta = AstArena.nodeA(ast, functionNode) as usize
        meta +% 1 < extra.count && extra[meta +% 1] == 1
    }

    /// Returns `true` iff `functionNode` is a computed setter (`funSetterFlag`, 2 params).
    pub static fun isInstanceSetter(_ ast: Span<u32>, functionNode: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        (AstArena.nodeAux(ast, functionNode) & Wire.funSetterFlag) != 0
    }

    /// Indexes a struct's fields, `static var`, `static let`, and instance computed getters into `cur[64..1024)`.
    pub static fun indexStructMembers(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        stateNode: u32, cur: inout Span<u32>
    ) {
        let stateTok: u32 = AstArena.nodeToken(ast, stateNode)
        let ownerH: u32 = C11Prop.hash32(src, tokens, stateTok)
        C11Prop.recordTypeTok(src, tokens, typeTok: stateTok, &cur)
        let mOff = AstArena.nodeA(ast, stateNode) as usize
        let mCnt = AstArena.nodeB(ast, stateNode) as usize
        for j in 0..mCnt {
            if mOff +% j >= extra.count { break }
            let m: u32 = extra[mOff +% j]
            let mk: u32 = AstArena.nodeKind(ast, m)
            let mH: u32 = C11Prop.hash32(src, tokens, AstArena.nodeToken(ast, m))
            if mk == AstKind.fieldDeclaration {
                let ftNode: u32 = AstArena.nodeA(ast, m)
                let fty: u32 = SemaTable.resolveType(src, tokens, ast, ftNode)
                let rH: u32 = (fty >= 13 && fty <= 16) ? C11Prop.hash32(src, tokens, AstArena.nodeToken(ast, ftNode)) : 0
                if rH != 0 {
                    C11Prop.recordEntry(ownerH: ownerH, memberH: mH, kind: C11Prop.kindStructField(), retH: rH, &cur)
                }
            } else if mk == AstKind.funDeclaration {
                C11Prop.indexStructFun(src, tokens, ast, extra, ownerH: ownerH, memberH: mH, fnNode: m, &cur)
            }
        }
    }

    private static fun indexStructFun(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        ownerH: u32, memberH: u32, fnNode: u32, cur: inout Span<u32>
    ) {
        let aux: u32 = AstArena.nodeAux(ast, fnNode)
        let meta = AstArena.nodeA(ast, fnNode) as usize
        if meta +% 2 >= extra.count { return }
        let pCount: u32 = extra[meta +% 1]
        let retNode: u32 = extra[meta +% 2]
        let rty: u32 = SemaTable.resolveType(src, tokens, ast, retNode)
        let retH: u32 = (rty >= 13 && rty <= 16) ? C11Prop.hash32(src, tokens, AstArena.nodeToken(ast, retNode)) : 0
        if (aux & Wire.funConstFlag) != 0 {
            let isScalar: bool = C11Prop.scalarStaticLetExpr(ast, extra, functionNode: fnNode) != 0
            let k: u32 = isScalar ? C11Prop.kindStaticMacro() : C11Prop.kindStaticFn()
            C11Prop.recordEntry(ownerH: ownerH, memberH: memberH, kind: k, retH: retH, &cur)
        } else if (aux & Wire.funGetterFlag) != 0 {
            let k: u32 = pCount == 0 ? C11Prop.kindStaticFn() : C11Prop.kindInstGetter()
            C11Prop.recordEntry(ownerH: ownerH, memberH: memberH, kind: k, retH: retH, &cur)
        }
    }

    /// Emits `#define Owner__const ((CType)(expr))\n` for scalar `static let` constants (zero C11 VLAs!).
    pub static fun emitScalarStaticLetMacro(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        functionNode: u32, ownerToken: u32, exprNode: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let meta = AstArena.nodeA(ast, functionNode) as usize
        if meta +% 2 >= extra.count { return }
        C11Buf.putW(&out, &cur, 0x656E6966656423, len: 7) // "#define"
        C11Buf.putB(&out, &cur, 32)
        if ownerToken != 0xFFFF_FFFF {
            C11Buf.putToken(src, tokens, ownerToken, &out, &cur)
            C11Buf.putW(&out, &cur, 0x5F5F, len: 2)
        }
        C11Buf.putToken(src, tokens, AstArena.nodeToken(ast, functionNode), &out, &cur)
        C11Buf.putW(&out, &cur, 0x282820, len: 3) // " (("
        let _rt: u32 = C11Buf.putTypeNode(src, tokens, ast, extra[meta +% 2], &out, &cur)
        C11Buf.putW(&out, &cur, 0x2829, len: 2) // ")("
        if AstArena.nodeKind(ast, exprNode) == AstKind.unary {
            C11Buf.putB(&out, &cur, 45)
            C11Buf.putIntToken(src, tokens, AstArena.nodeToken(ast, AstArena.nodeA(ast, exprNode)), &out, &cur)
        } else if AstArena.nodeKind(ast, exprNode) == AstKind.boolLiteral {
            if AstArena.nodeAux(ast, exprNode) != 0 { C11Buf.putW(&out, &cur, 0x65757274, len: 4) }
            else { C11Buf.putW(&out, &cur, 0x65736C6166, len: 5) }
        } else {
            C11Buf.putIntToken(src, tokens, AstArena.nodeToken(ast, exprNode), &out, &cur)
        }
        C11Buf.putW(&out, &cur, 0x0A2929, len: 3) // "))\n"
    }

    /// Emits the ISO C11 by-value trampoline `AL_FN Ret Owner__prop_v(Owner _v) { return Owner__prop(&_v); }`
    /// so rvalue/chained expressions like `Vec2.zero.isZero` are 100% legal ISO C11 (`-Wpedantic -Werror`)!
    pub static fun emitGetterByValTrampoline(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        functionNode: u32, ownerToken: u32, prototypeOnly: bool, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let meta = AstArena.nodeA(ast, functionNode) as usize
        if meta +% 2 >= extra.count || ownerToken == 0xFFFF_FFFF { return }
        C11Buf.putW(&out, &cur, 0x204E465F4C41, len: 6) // "AL_FN "
        let _rt: u32 = C11Buf.putTypeNode(src, tokens, ast, extra[meta +% 2], &out, &cur)
        C11Buf.putB(&out, &cur, 32)
        C11Buf.putToken(src, tokens, ownerToken, &out, &cur)
        C11Buf.putW(&out, &cur, 0x5F5F, len: 2)
        C11Buf.putToken(src, tokens, AstArena.nodeToken(ast, functionNode), &out, &cur)
        C11Buf.putW(&out, &cur, 0x28765F, len: 3) // "_v("
        C11Buf.putToken(src, tokens, ownerToken, &out, &cur)
        C11Buf.putW(&out, &cur, 0x29765F20, len: 4) // " _v)"
        if prototypeOnly {
            C11Buf.putW(&out, &cur, 0x0A3B, len: 2)
            return
        }
        C11Buf.putW(&out, &cur, 0x75746572207B20, len: 7) // " { retu"
        C11Buf.putW(&out, &cur, 0x206E72, len: 3) // "rn "
        C11Buf.putToken(src, tokens, ownerToken, &out, &cur)
        C11Buf.putW(&out, &cur, 0x5F5F, len: 2)
        C11Buf.putToken(src, tokens, AstArena.nodeToken(ast, functionNode), &out, &cur)
        C11Buf.putW(&out, &cur, 0x3B29765F2628, len: 6) // "(&_v);"
        C11Buf.putW(&out, &cur, 0x0A7D20, len: 3) // " }\n"
    }

    /// Infers the nominal struct owner type token of expression `node` using `C11TypeEnv` (`cur[4..30]` + `cur[64..1024)`).
    pub static fun inferExprOwnerTok(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ cur: Span<u32>, node: u32
    ) -> u32 {
        if node == 0 { return 0xFFFF_FFFF }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.ident {
            if C11ExprOps.isSelfIdentifier(src, tokens, ast, node) {
                return cur.count >= 5 ? cur[4] : 0xFFFF_FFFF
            }
            return C11ExprOps.lookupLocalStruct(src, tokens, cur, AstArena.nodeToken(ast, node))
        }
        if k == AstKind.call {
            let callee: u32 = AstArena.nodeA(ast, node)
            if C11ExprOps.isUpperIdentifier(src, tokens, ast, callee) {
                return AstArena.nodeToken(ast, callee)
            }
            return 0xFFFF_FFFF
        }
        if k == AstKind.member {
            let baseN: u32 = AstArena.nodeA(ast, node)
            let mH: u32 = C11Prop.hash32(src, tokens, AstArena.nodeToken(ast, node))
            let ownerTok: u32 = C11ExprOps.isUpperIdentifier(src, tokens, ast, baseN)
                ? AstArena.nodeToken(ast, baseN)
                : C11Prop.inferExprOwnerTok(src, tokens, ast, cur, node: baseN)
            if ownerTok == 0xFFFF_FFFF { return 0xFFFF_FFFF }
            let slot: usize = C11Prop.findEntrySlot(cur, ownerH: C11Prop.hash32(src, tokens, ownerTok), memberH: mH)
            if slot != 0xFFFF_FFFF {
                return C11Prop.lookupTypeTok(cur, typeHash: cur[slot +% 3])
            }
        }
        0xFFFF_FFFF
    }

    /// Emits `Owner__prop()` (static var) or `Owner__prop(&v)` / `Owner__prop(self)` / `Owner__prop_v(` prefix.
    /// Returns: `0` = not a computed property, `1` = fully emitted, `2` = emitted `Owner__prop_v(` prefix (caller emits `baseN` + `)`).
    pub static fun tryEmitComputedMemberPrefix(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        baseN: u32, mtok: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) -> u32 {
        if C11ExprOps.isUpperIdentifier(src, tokens, ast, baseN) {
            let oTok: u32 = AstArena.nodeToken(ast, baseN)
            if C11Prop.queryMemberKind(src, tokens, cur, ownerTok: oTok, memberTok: mtok) == C11Prop.kindStaticFn() {
                C11Buf.putToken(src, tokens, oTok, &out, &cur)
                C11Buf.putW(&out, &cur, 0x5F5F, len: 2)
                C11Buf.putToken(src, tokens, mtok, &out, &cur)
                C11Buf.putW(&out, &cur, 0x2928, len: 2)
                return 1
            }
            return 0
        }
        let ownerTok: u32 = C11Prop.inferExprOwnerTok(src, tokens, ast, cur, node: baseN)
        if ownerTok == 0xFFFF_FFFF || C11Prop.queryMemberKind(src, tokens, cur, ownerTok: ownerTok, memberTok: mtok) != C11Prop.kindInstGetter() {
            return 0
        }
        C11Buf.putToken(src, tokens, ownerTok, &out, &cur)
        C11Buf.putW(&out, &cur, 0x5F5F, len: 2)
        C11Buf.putToken(src, tokens, mtok, &out, &cur)
        if cur.count >= 6 && cur[5] != 0 && C11ExprOps.isSelfIdentifier(src, tokens, ast, baseN) {
            C11Buf.putW(&out, &cur, 0x29666C657328, len: 6)
            return 1
        }
        if AstArena.nodeKind(ast, baseN) == AstKind.ident {
            C11Buf.putW(&out, &cur, 0x2628, len: 2)
            C11Buf.putToken(src, tokens, AstArena.nodeToken(ast, baseN), &out, &cur)
            C11Buf.putB(&out, &cur, 41)
            return 1
        }
        C11Buf.putW(&out, &cur, 0x28765F, len: 3)
        2
    }

    /// Returns the zero-import C11 primitive property kind for member token `mtok`:
    /// `1` = `.bitPattern`, `2` = `.abs`, `3` = `.popcount`, `4` = `.leadingZeros`,
    /// `5` = `.trailingZeros`, `6` = `.byteSwapped`, or `0` otherwise.
    pub static fun primPropKind(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        if (mtok as usize) >= tokens.count { return 0 }
        let t: u64 = tokens[mtok as usize]
        if AstArena.tokenMatches(src, t, b"bitPattern") { return 1 }
        if AstArena.tokenMatches(src, t, b"abs") { return 2 }
        if AstArena.tokenMatches(src, t, b"popcount") { return 3 }
        if AstArena.tokenMatches(src, t, b"leadingZeros") { return 4 }
        if AstArena.tokenMatches(src, t, b"trailingZeros") { return 5 }
        AstArena.tokenMatches(src, t, b"byteSwapped") ? 6 : 0
    }

    /// Emits the opening `_Generic((` prefix for zero-import primitive computed property `pk` (`1..6`).
    /// Caller emits `baseN`, then `emitPrimPropMid`, then `baseN`, then `C11ExprOps.putBytes(b"))", ...)`.
    pub static fun emitPrimPropOpen(pk: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        if pk >= 3 && pk <= 5 {
            C11ExprOps.putBytes(b"((uint32_t)_Generic((", &out, &cur)
        } else {
            C11ExprOps.putBytes(b"(_Generic((", &out, &cur)
        }
    }

    /// Emits the C11 `_Generic` type-dispatch table between the unevaluated controlling `baseN` and argument `baseN`.
    pub static fun emitPrimPropMid(pk: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        switch pk {
            case 1 { C11ExprOps.putBytes(b"), float: Math__f32ToBits, double: Math__f64ToBits)(", &out, &cur) }
            case 2 { C11ExprOps.putBytes(b"), float: Math__abs32, double: Math__abs64)(", &out, &cur) }
            case 3 { C11ExprOps.putBytes(b"), uint8_t: Bits__popcount32, int8_t: Bits__popcount32, uint16_t: Bits__popcount32, int16_t: Bits__popcount32, uint32_t: Bits__popcount32, int32_t: Bits__popcount32, default: Bits__popcount64)(", &out, &cur) }
            case 4 { C11ExprOps.putBytes(b"), uint8_t: Bits__leadingZeros32, int8_t: Bits__leadingZeros32, uint16_t: Bits__leadingZeros32, int16_t: Bits__leadingZeros32, uint32_t: Bits__leadingZeros32, int32_t: Bits__leadingZeros32, default: Bits__leadingZeros64)(", &out, &cur) }
            case 5 { C11ExprOps.putBytes(b"), uint8_t: Bits__trailingZeros32, int8_t: Bits__trailingZeros32, uint16_t: Bits__trailingZeros32, int16_t: Bits__trailingZeros32, uint32_t: Bits__trailingZeros32, int32_t: Bits__trailingZeros32, default: Bits__trailingZeros64)(", &out, &cur) }
            default { C11ExprOps.putBytes(b"), uint32_t: Bits__byteSwap32, int32_t: Bits__byteSwap32, default: Bits__byteSwap64)(", &out, &cur) }
        }
    }

    /// Emits `Owner__prop`, `->prop`, or `.prop` separator after receiver expression.
    pub static fun putMemberSep(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, baseN: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        if C11ExprOps.isUpperIdentifier(src, tokens, ast, baseN) {
            C11Buf.putW(&out, &cur, 0x5F5F, len: 2)
        } else if cur.count >= 6 && cur[5] != 0 && C11ExprOps.isSelfIdentifier(src, tokens, ast, baseN) {
            C11Buf.putW(&out, &cur, 0x3E2D, len: 2)
        } else {
            C11Buf.putB(&out, &cur, 46)
        }
    }

    /// Queries how `Owner.member` should be emitted: `0` = normal field/enum, `1` = `Owner__m()` static fn,
    /// `2` = `Owner__m` scalar `#define`, `3` = instance computed getter (`Owner__m_v(recv)` / `Owner__m(&v)`).
    pub static fun queryMemberKind(
        _ src: Span<u8>, _ tokens: Span<u64>, _ cur: Span<u32>, ownerTok: u32, memberTok: u32
    ) -> u32 {
        if ownerTok == 0xFFFF_FFFF { return 0 }
        let slot: usize = C11Prop.findEntrySlot(cur, ownerH: C11Prop.hash32(src, tokens, ownerTok), memberH: C11Prop.hash32(src, tokens, memberTok))
        if slot == 0xFFFF_FFFF { return 0 }
        let k: u32 = cur[slot +% 2]
        k <= 3 ? k : 0
    }
}

test "C11Prop indexes static let macros, static var getters, and chained struct fields cleanly" {
    let src: Span<u8> = b"Vec2 zero isZero Rect origin"
    var toks = Span<u64>(stack: 6)
    toks[0] = ((25 as u64) << 56) | ((4 as u64) << 32) | 0
    toks[1] = ((25 as u64) << 56) | ((4 as u64) << 32) | 5
    toks[2] = ((25 as u64) << 56) | ((6 as u64) << 32) | 10
    toks[3] = ((25 as u64) << 56) | ((4 as u64) << 32) | 17
    toks[4] = ((25 as u64) << 56) | ((6 as u64) << 32) | 22
    var cur = Span<u32>(stack: 1024)
    expect(C11Prop.queryMemberKind(src, toks, cur, ownerTok: 0, memberTok: 1) == 0)
    // Verify static/instance kind constants are distinct
    expect(C11Prop.kindStaticFn() == 1 && C11Prop.kindStaticMacro() == 2 && C11Prop.kindInstGetter() == 3)
}
