/// LLVM Local-Variable Environment, Parameter Type Resolution, and Integer Literal Parser (`proven`).
///
/// Extracted from `LlvmObjOps` to separate local-variable binding and ABI parameter classification
/// from `%al_obj` aggregate operations and typed-`throws` channel lowering.
proven mod compiler.emit.llvm_lvar

use compiler.abi.wire
use compiler.ast.arena
use compiler.emit.llvm_builder
use compiler.emit.llvm_emit_err
use compiler.emit.llvm_ir_ty
use compiler.parser.cursor
use compiler.sema.symbols

/// Parameter ABI resolution, local-variable (`lvars`) table management, and integer parsing helpers.
pub struct LlvmLvar {
    private static fun parseHex(_ src: Span<u8>, off: usize, len: usize) -> u64 {
        var acc: u64 = 0
        for i in 2..len {
            if off +% i >= src.count || src[off +% i] == 95 {
                continue
            }
            let b: u8 = src[off +% i]
            let d: u64 = b >= 48 && b <= 57 ? ((b - 48) as u64) : (b >= 97 && b <= 102 ? ((b - 87) as u64) : ((b - 55) as u64))
            acc = (acc << 4) | d
        }
        acc
    }

    private static fun parseRadix(_ src: Span<u8>, off: usize, len: usize, base: u64, maxDig: u8) -> u64 {
        var acc: u64 = 0
        for i in 2..len {
            if off +% i < src.count {
                let c: u8 = src[off +% i]
                if c >= 48 && c <= maxDig {
                    acc = (acc *% base) +% ((c - 48) as u64)
                }
            }
        }
        acc
    }

    private static fun parsePrefixedInt(_ src: Span<u8>, off: usize, len: usize, p: u8) -> u64 {
        if p == 120 || p == 88 {
            return LlvmLvar.parseHex(src, off: off, len: len)
        }
        if p == 98 || p == 66 {
            return LlvmLvar.parseRadix(src, off: off, len: len, base: 2, maxDig: 49)
        }
        LlvmLvar.parseRadix(src, off: off, len: len, base: 8, maxDig: 55)
    }

    /// Parses a decimal, `0x` hex, `0b` binary, or `0o` octal integer token into an unsigned 64-bit value.
    pub static fun parseInt(_ src: Span<u8>, _ tokens: Span<u64>, _ ti: u32) -> u64 {
        if (ti as usize) >= tokens.count {
            return 0
        }
        let tok: u64 = tokens[ti as usize]
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if len >= 2 && off +% 1 < src.count && src[off] == 48 && src[off +% 1] > 57 {
            return LlvmLvar.parsePrefixedInt(src, off: off, len: len, p: src[off +% 1])
        }
        var acc: u64 = 0
        for i in 0..len {
            if off +% i < src.count && src[off +% i] >= 48 && src[off +% i] <= 57 {
                acc = (acc *% 10) +% ((src[off +% i] - 48) as u64)
            }
        }
        acc
    }

    /// Resolves `self`'s LLVM type: primitive, nominal IR struct (`LlvmTy`/`LlvmOp`/`LlvmVal`), `i32` for scalar enum, or `%al_obj` for struct / payload enum.
    pub static fun resolveSelfTypeForOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symbolCount: u32, ownerToken: u32
    ) -> LlvmTy {
        if ownerToken != 0xFFFF_FFFF && (ownerToken as usize) < tokens.count {
            let tok: u64 = tokens[ownerToken as usize]
            let prim: u32 = SemaTable.resolvePrimitiveToken(src, tok)
            if prim != 0 {
                return LlvmTy.fromSema(prim)
            }
            if AstArena.tokenMatches(src, tok, b"LlvmTy") {
                return LlvmTy.llvmType()
            }
            if AstArena.tokenMatches(src, tok, b"LlvmOp") {
                return LlvmTy.llvmOpcode()
            }
            if AstArena.tokenMatches(src, tok, b"LlvmVal") {
                return LlvmTy.llvmValue()
            }
        }
        let es: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: ownerToken))
        (es != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, es) == 0x80 && SemaTable.symbolReturnType(syms, es) != SemaTy.typeUser())
        ? LlvmTy.i32()
        : LlvmTy.userObject()
    }

    private static fun isSelfTypeNode(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, ownerToken: u32, ptn: u32) -> bool {
        if ptn == 0 || ownerToken == 0xFFFF_FFFF {
            return false
        }
        let ti = AstArena.nodeToken(ast, ptn) as usize
        ti < tokens.count && AstArena.tokenMatches(src, tokens[ti], b"Self")
    }

    /// Resolves the LLVM ABI type of parameter node `pn` using semantic symbol metadata.
    pub static fun parameterLLVMTypeWithSyms(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symbolCount: u32, ownerToken: u32, _ pn: u32
    ) -> LlvmTy {
        let paux: u32 = AstArena.nodeAux(ast, pn) & 3
        if paux == 2 {
            let st: LlvmTy = LlvmLvar.resolveSelfTypeForOwner(src, tokens, syms, symbolCount: symbolCount, ownerToken: ownerToken)
            return (st.id == 13 && (AstArena.nodeAux(ast, pn) & Wire.paramOwnedFlag()) == 0) ? LlvmTy.pointerType() : st
        }
        if paux == 3 {
            return LlvmTy.pointerType()
        }
        let ptn: u32 = AstArena.nodeA(ast, pn)
        let baseTy: LlvmTy = LlvmLvar.isSelfTypeNode(src, tokens, ast, ownerToken: ownerToken, ptn: ptn)
        ? LlvmLvar.resolveSelfTypeForOwner(src, tokens, syms, symbolCount: symbolCount, ownerToken: ownerToken)
        : LlvmTy.fromSema(SemaTable.resolveTypeWithSyms(src, tokens, ast, syms, symbolCount: symbolCount, ptn))
        (paux == 1 && !LlvmTy.isAnyPtr(baseTy)) ? LlvmTy.pointerType() : baseTy
    }

    /// Resolves the LLVM ABI type of parameter node `pn` without semantic symbol lookup.
    pub static fun parameterLLVMType(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ pn: u32) -> LlvmTy {
        let paux: u32 = AstArena.nodeAux(ast, pn) & 3
        if paux == 2 {
            return LlvmTy.userObject()
        }
        if paux == 3 {
            return LlvmTy.pointerType()
        }
        let baseTy = LlvmTy.fromSema(SemaTable.resolveType(src, tokens, ast, AstArena.nodeA(ast, pn)))
        (paux == 1 && !LlvmTy.isAnyPtr(baseTy)) ? LlvmTy.pointerType() : baseTy
    }

    /// Encodes a function-pointer type node's return type into the `lvars` owner slot (`0x8000_0000 | retId`).
    pub static fun fnPtrReturnMeta(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, typeN: u32, _ bst: Span<u32>
    ) -> u32 {
        let retN: u32 = AstArena.nodeA(ast, typeN)
        let retId: u32 = retN != 0 ? LlvmTy.fromSema(SemaTable.resolveTypeWithSyms(src, tokens, ast, syms, symbolCount: bst[25], retN)).id : 0
        0x8000_0000 | (retId & 0xFFFF)
    }

    private static fun bindFnPtrParam(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>,
        pn: u32, pVal: LlvmVal, lvars: inout Span<u64>, bst: inout Span<u32>
    ) -> bool {
        let tn: u32 = AstArena.nodeA(ast, pn)
        if tn == 0 || (AstArena.nodeAux(ast, tn) & 16) == 0 {
            return false
        }
        let meta: u32 = LlvmLvar.fnPtrReturnMeta(src, tokens, ast, syms, typeN: tn, bst)
        LlvmLvar.lvarBindSSAOwner(src, tokens, AstArena.nodeToken(ast, pn), pVal, ownerToken: meta, &lvars, &bst)
        true
    }

    private static fun isTokReassignOrAddr(_ tokens: Span<u64>, at i: usize, bStart: usize) -> bool {
        (i > bStart +% 1 && tokenKind(tokens[i -% 1]) == 65)
            || (i +% 1 < tokens.count && tokenKind(tokens[i +% 1]) == 47)
    }

    /// Returns `true` iff `bodyNode` contains `name =` or `&name` (passing descriptor by-ref).
    /// When `false`, an `inout Span<T>` parameter's descriptor (`{ ptr, len }`) is never replaced or aliased inside the body,
    /// so we can soundly load `{ ptr, len }` ONCE at function entry into an SSA register (100% safe, zero per-access reloads!).
    private static fun spanParamReassignedOrEscaped(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, bodyNode: u32, pTok: u32
    ) -> bool {
        if bodyNode == 0 || (pTok as usize) >= tokens.count {
            return true
        }
        let bStart = AstArena.nodeToken(ast, bodyNode) as usize
        if bStart >= tokens.count || tokenKind(tokens[bStart]) != 33 {
            return true
        }
        let pHash: u64 = AstArena.tokenHash(src, tokens[pTok as usize])
        var depth: u32 = 1
        var i: usize = bStart +% 1
        for i < tokens.count && depth > 0 limit 16_384 {
            let tk: u8 = tokenKind(tokens[i])
            if tk == 33 {
                depth +%= 1
            } else if tk == 34 {
                depth -%= 1
            } else if tk == 25 && AstArena.tokenHash(src, tokens[i]) == pHash && LlvmLvar.isTokReassignOrAddr(tokens, at: i, bStart: bStart) {
                return true
            }
            i +%= 1
        }
        false
    }

    private static fun bindMutScalarParam(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>,
        pn: u32, bodyNode: u32, pVal: LlvmVal, lvars: inout Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> bool {
        let baseTy = LlvmTy.fromSema(SemaTable.resolveTypeWithSyms(src, tokens, ast, syms, symbolCount: bst[25], AstArena.nodeA(ast, pn)))
        if baseTy.id == 13 || LlvmTy.isAnyPtr(baseTy) {
            return false
        }
        let otok: u32 = baseTy.id == 27 ? LlvmLvar.parameterOwnerToken(ast, pn, pty: baseTy, ownerToken: 0xFFFF_FFFF) : 0xFFFF_FFFF
        let pTok: u32 = AstArena.nodeToken(ast, pn)
        if LlvmTy.isSpan(baseTy) && !LlvmLvar.spanParamReassignedOrEscaped(src, tokens, ast, bodyNode: bodyNode, pTok: pTok) {
            let loaded: LlvmVal = LlvmBuilder.load(&ir, &bst, pVal, baseTy)
            LlvmLvar.lvarBindSSAOwner(src, tokens, pTok, loaded, ownerToken: otok, &lvars, &bst)
            return true
        }
        LlvmLvar.lvarBindOwner(src, tokens, pTok, pVal, valueType: baseTy, ownerToken: otok, &lvars, &bst)
        true
    }

    private static fun bindReceiverParam(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, pn: u32, pVal: LlvmVal, ownerToken: u32,
        lvars: inout Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> bool {
        let aux: u32 = AstArena.nodeAux(ast, pn)
        if (aux & 3) == 2 && pVal.ty.id == 6 && (aux & Wire.paramOwnedFlag()) == 0 {
            LlvmLvar.lvarBindOwner(src, tokens, AstArena.nodeToken(ast, pn), pVal, valueType: LlvmTy.userObject(), ownerToken: ownerToken, &lvars, &bst)
            return true
        }
        if (aux & 1) != 0 || (aux & Wire.paramOwnedFlag()) == 0 {
            return false
        }
        let slot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, pVal.ty)
        LlvmBuilder.store(&ir, &bst, pVal, into: slot, ty: pVal.ty)
        LlvmLvar.lvarBindOwner(src, tokens, AstArena.nodeToken(ast, pn), slot, valueType: pVal.ty, ownerToken: ownerToken, &lvars, &bst)
        true
    }

    private static fun effectiveParamOwner(_ ast: Span<u32>, _ pn: u32, pty: LlvmTy, ownerToken: u32, paramIdx: u32, _ bst: Span<u32>) -> u32 {
        if bst.count >= 254 && bst[252] == (paramIdx | 0x10000) {
            return bst[253]
        }
        LlvmLvar.parameterOwnerToken(ast, pn, pty: pty, ownerToken: ownerToken)
    }

    /// Binds one function parameter into `lvars`, handling `inout` scalars, hoisted non-reassigned `inout Span<T>`, function pointers, receivers, and `Atomic<T>`.
    pub static fun bindFunctionParam(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>,
        pn: u32, paramIdx: u32, pty: LlvmTy, ownerToken: u32, bodyNode: u32, lvars: inout Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>
    ) {
        let paux: u32 = AstArena.nodeAux(ast, pn) & 3
        let pVal: LlvmVal = LlvmBuilder.parameterSSA(parameterIndex: paramIdx, pty)
        if paux == 1 && pty.id == 6 && LlvmLvar.bindMutScalarParam(src, tokens, ast, syms, pn: pn, bodyNode: bodyNode, pVal: pVal, &lvars, &ir, &bst) {
            return
        }
        if LlvmLvar.bindFnPtrParam(src, tokens, ast, syms, pn: pn, pVal: pVal, &lvars, &bst) {
            return
        }
        let pOtok: u32 = LlvmLvar.effectiveParamOwner(ast, pn, pty: pty, ownerToken: ownerToken, paramIdx: paramIdx, bst)
        if LlvmLvar.bindReceiverParam(src, tokens, ast, pn: pn, pVal: pVal, ownerToken: pOtok, &lvars, &ir, &bst) {
            return
        }
        LlvmLvar.lvarBindSSAOwner(src, tokens, AstArena.nodeToken(ast, pn), pVal, ownerToken: pOtok, &lvars, &bst)
        if pOtok != 0xFFFF_FFFF && (pOtok as usize) < tokens.count && AstArena.tokenMatches(src, tokens[pOtok as usize], b"Atomic") {
            let aw: u32 = LlvmLvar.atomicWidthCode(src, tokens, ast, typeNode: AstArena.nodeA(ast, pn), initNode: 0)
            if aw == 1 {
                LlvmLvar.markLastLvarAtomic32(&lvars, bst)
            } else if aw == 2 {
                LlvmEmitErr.record(&bst, code: LlvmEmitErr.unsupportedRawOrAtomic(), tok: pOtok)
            }
        }
    }

    /// Resolves the struct or enum owner token for a parameter (`self`, `mut self`, user struct, or enum).
    pub static fun parameterOwnerToken(_ ast: Span<u32>, _ pn: u32, pty: LlvmTy, ownerToken: u32) -> u32 {
        let paux: u32 = AstArena.nodeAux(ast, pn) & 3
        if paux >= 2 {
            return ownerToken
        }
        if pty.id == 13 || pty.id == 4 || (pty.id >= 10 && pty.id <= 12) || (paux == 1 && pty.id == 6) {
            return AstArena.nodeToken(ast, AstArena.nodeA(ast, pn))
        }
        if pty.id == 27 {
            let tn: u32 = AstArena.nodeA(ast, pn)
            let inner: u32 = tn != 0 ? AstArena.nodeA(ast, tn) : 0
            return inner != 0 ? AstArena.nodeToken(ast, inner) : 0xFFFF_FFFF
        }
        0xFFFF_FFFF
    }

    /// Binds a stack/pointer-backed local variable (`slot`) with its value type and owner token into `lvars`.
    pub static fun lvarBindOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ nameToken: u32, slot: LlvmVal, valueType: LlvmTy, ownerToken: u32,
        lvars: inout Span<u64>, bst: inout Span<u32>
    ) {
        if (nameToken as usize) >= tokens.count {
            return
        }
        let n = bst[5] as usize
        let base: usize = n *% 3
        if base +% 2 < lvars.count {
            lvars[base] = AstArena.tokenHash(src, tokens[nameToken as usize])
            lvars[base +% 1] = slot.reg as u64
            lvars[base +% 2] = (valueType.id as u64) | ((ownerToken as u64) << 32)
            bst[5] = (n +% 1) as u32
        }
    }

    /// Binds an immutable SSA local value (`val`) with its owner token into `lvars`.
    pub static fun lvarBindSSAOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ nameToken: u32, val: LlvmVal, ownerToken: u32,
        lvars: inout Span<u64>, bst: inout Span<u32>
    ) {
        if (nameToken as usize) >= tokens.count {
            return
        }
        let n = bst[5] as usize
        let base: usize = n *% 3
        if base +% 2 < lvars.count {
            lvars[base] = AstArena.tokenHash(src, tokens[nameToken as usize])
            lvars[base +% 1] = (val.reg as u64) | 0x10000
            lvars[base +% 2] = (val.ty.id as u64) | ((ownerToken as u64) << 32)
            bst[5] = (n +% 1) as u32
        }
    }

    /// Returns `true` when local `nameToken` was bound with 32-bit `Atomic<u32>` / `Atomic<i32>` width.
    pub static fun lvarIsAtomic32(_ src: Span<u8>, _ tokens: Span<u64>, _ nameToken: u32, _ lvars: Span<u64>, _ bst: Span<u32>) -> bool {
        if (nameToken as usize) >= tokens.count {
            return false
        }
        let h: u64 = AstArena.tokenHash(src, tokens[nameToken as usize])
        var i = bst[5] as usize
        for i > 0 limit 128 {
            i -%= 1
            let base: usize = i *% 3
            if base +% 2 < lvars.count && lvars[base] == h {
                return (lvars[base +% 2] & 0x0100_0000) != 0
            }
        }
        false
    }

    /// Marks the most recently bound local variable as 32-bit `Atomic<u32>` / `Atomic<i32>` (bit 24 of `lvars[base + 2]`).
    pub static fun markLastLvarAtomic32(lvars: inout Span<u64>, _ bst: Span<u32>) {
        if bst[5] == 0 {
            return
        }
        let base: usize = ((bst[5] -% 1) as usize) *% 3
        if base +% 2 < lvars.count {
            lvars[base +% 2] |= 0x0100_0000
        }
    }

    private static fun isAtomic64Tok(_ src: Span<u8>, _ t: u64) -> bool {
        AstArena.tokenMatches(src, t, b"u64")
            || AstArena.tokenMatches(src, t, b"i64")
            || AstArena.tokenMatches(src, t, b"usize")
            || AstArena.tokenMatches(src, t, b"isize")
    }

    /// Returns `0` for 64-bit `Atomic<u64/i64/usize/isize>`, `1` for 32-bit `Atomic<u32/i32>`, or `2` for unsupported narrow widths.
    pub static fun atomicWidthCode(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, typeNode: u32, initNode: u32) -> u32 {
        let etok: u32 = typeNode != 0 && AstArena.nodeA(ast, typeNode) != 0
        ? AstArena.nodeToken(ast, AstArena.nodeA(ast, typeNode))
        : ((initNode != 0 && AstArena.nodeKind(ast, initNode) == AstKind.call()) ? AstArena.nodeToken(ast, initNode) : 0)
        if etok == 0 || (etok as usize) >= tokens.count {
            return 0
        }
        let t: u64 = tokens[etok as usize]
        if LlvmLvar.isAtomic64Tok(src, t) {
            return 0
        }
        (AstArena.tokenMatches(src, t, b"u32") || AstArena.tokenMatches(src, t, b"i32")) ? 1 : 2
    }

    /// Looks up the most recent binding for `nameToken` in `lvars`, returning a void value if absent.
    pub static fun lvarFind(_ src: Span<u8>, _ tokens: Span<u64>, _ nameToken: u32, _ lvars: Span<u64>, _ bst: Span<u32>) -> LlvmVal {
        if (nameToken as usize) >= tokens.count {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let h: u64 = AstArena.tokenHash(src, tokens[nameToken as usize])
        var i = bst[5] as usize
        for i > 0 limit 128 {
            i -%= 1
            let base: usize = i *% 3
            if base +% 2 < lvars.count && lvars[base] == h {
                return LlvmVal(reg: lvars[base +% 1] as u32, ty: LlvmTy.fromIdentifier((lvars[base +% 2] & 0x00FF_FFFF) as u32))
            }
        }
        LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }

    /// Looks up the owner type token associated with `nameToken` in `lvars`, or `0xFFFF_FFFF` if none.
    pub static fun lvarOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ nameToken: u32, _ lvars: Span<u64>, _ bst: Span<u32>) -> u32 {
        if (nameToken as usize) >= tokens.count {
            return 0xFFFF_FFFF
        }
        let h: u64 = AstArena.tokenHash(src, tokens[nameToken as usize])
        var i = bst[5] as usize
        for i > 0 limit 128 {
            i -%= 1
            let base: usize = i *% 3
            if base +% 2 < lvars.count && lvars[base] == h {
                return ((lvars[base +% 2] >> 32) & 0xFFFF_FFFF) as u32
            }
        }
        0xFFFF_FFFF
    }
}

test "LlvmLvar parses decimal/hex integers and binds/resolves local variables and owners" {
    let src: Span<u8> = b"0x1A 42 foo"
    var toks = Span<u64>(stack: 3)
    toks[0] = (0 as u64) | ((4 as u64) << 32) | ((26 as u64) << 56)
    toks[1] = (5 as u64) | ((2 as u64) << 32) | ((26 as u64) << 56)
    toks[2] = (8 as u64) | ((3 as u64) << 32) | ((25 as u64) << 56)
    expect(LlvmLvar.parseInt(src, toks, 0) == 26 && LlvmLvar.parseInt(src, toks, 1) == 42)

    var lvars = Span<u64>(stack: 12)
    var bst = Span<u32>(stack: 32)
    LlvmLvar.lvarBindSSAOwner(src, toks, 2, LlvmVal(reg: 7, ty: LlvmTy.i64()), ownerToken: 99, &lvars, &bst)
    let found: LlvmVal = LlvmLvar.lvarFind(src, toks, 2, lvars, bst)
    expect((found.reg & 0xFFFF) == 7 && found.ty.id == LlvmTy.i64().id)
    expect(LlvmLvar.lvarOwner(src, toks, 2, lvars, bst) == 99)
}
