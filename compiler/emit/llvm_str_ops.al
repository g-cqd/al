/// `al` string equality (`==`/`!=`), string `switch`, and implicit `"..."` -> `Substring` lowering (`compiler/emit/llvm_str_ops.al`).
///
/// Works uniformly across all 3 string representations in `al`:
/// - `Str` (`ty.id == 6`, NUL-terminated `ptr`)
/// - `Span<u8>` (`ty.id == 7`, `%al_span { ptr, i64 }`)
/// - `Substring` (`ty.id == 13`, `%al_obj` `{ address: u64, count: usize }`, identified by owner name `"Substring"`)
proven mod compiler.emit.llvm_str_ops

use compiler.abi.wire
use compiler.ast.arena
use compiler.ast.tok_hash
use compiler.emit.llvm_builder
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_obj
use compiler.emit.llvm_raii
use compiler.emit.llvm_synth_tok
use compiler.emit.string_decode
use compiler.parser.cursor
use compiler.sema.symbols

pub struct LlvmStrOps {
    /// Returns `true` iff `tok` is the 9-byte type name `"Substring"`, or `prefixHash == FNV1a("Substring.")`.
    pub static fun isSubstringPrefixHash(_ h: u64) -> bool {
        h == 0xB828_5C0F_98B6_ED32
    }

    /// Returns `true` iff `tok` is the 9-byte type name `"Substring"`.
    pub static fun isSubstringToken(_ src: Span<u8>, _ tokens: Span<u64>, tok: u32) -> bool {
        if tok == 0xFFFF_FFFF || (tok as usize) >= tokens.count {
            return false
        }
        let t: u64 = tokens[tok as usize]
        if tokenLength(t) != 9 {
            return false
        }
        let off: usize = tokenOffset(t)
        if off +% 9 > src.count {
            return false
        }
        var lo: u64 = 0
        for i in 0..8 {
            lo = lo | ((src[off +% i] as u64) << ((i *% 8) as u64))
        }
        lo == 0x6E69727473627553 && src[off +% 8] == 103
    }

    /// Computes `FNV1a("Owner.init_h<hex>")` for `init(stringLiteral:)` matching `DriverCapiFnMap.fnMapPut`.
    /// When `ownerToken != 0xFFFF_FFFF` (same file), emits direct `(ownerToken, 0xFFFF_E000 | tag)`;
    /// when `ownerToken == 0xFFFF_FFFF` (cross-module struct field), emits hashed `fnMap` callee.
    pub static fun stringLiteralInitSynthTok() -> u32 {
        let h: u64 = LlvmSynthTok.hashSuffixBytes(TokHash.basis64 ^ 1, b"stringLiteral")
        0xFFFF_E000 | ((((h ^ (h >> 32)) ^ (h >> 16)) & 0x0FFF) as u32)
    }

    private static fun stringLiteralFnMapHash(_ ownerPrefix: u64) -> u64 {
        let tag: u32 = LlvmStrOps.stringLiteralInitSynthTok() & 0x0FFF
        var h: u64 = LlvmSynthTok.hashSuffixBytes(ownerPrefix, b"init_h")
        for i in 0..3 {
            let nib: u32 = (tag >> ((8 -% (i *% 4)) as u32)) & 0xF
            h = TokHash.fnv64Mix(h, (nib < 10 ? (48 +% nib) : (87 +% nib)) as u8)
        }
        h
    }

    /// Computes `FNV1a("Owner.init#1:stringLiteral")` from an `ownerPrefixHash` (`"Owner."`).
    pub static fun stringLiteralInitHash(_ ownerPrefix: u64) -> u64 {
        LlvmSynthTok.hashSuffixBytes(ownerPrefix, b"init#1:stringLiteral")
    }

    /// Looks up `init(stringLiteral:)` for `ownerPrefix` (`"Owner."`) and emits a call passing either
    /// `Span<u8>` (O(1) length, zero `strlen`) or `Str` (`ptr`) matching the init's declared parameter type.
    pub static fun tryEmitExpressibleByStringLit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>,
        litNode: u32, ownerToken: u32, ownerPrefix: u64,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if ownerPrefix == 0 {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType)
        }
        let h: u64 = LlvmStrOps.stringLiteralInitHash(ownerPrefix)
        let symIdx: u32 = SemaTable.lookup(syms, symbolCount: bst[25], h)
        if symIdx != 0xFFFF_FFFF {
            let pTy: LlvmTy = LlvmTy.fromSema(SemaTable.symbolParameterType(syms, symIdx, 0))
            let argV: LlvmVal = pTy.id == 7
            ? LlvmStrOps.emitSpanLit(src, tokens, ast, litNode: litNode, &ir, &bst)
            : LlvmStrOps.emitStrPtrLit(ast, litNode: litNode, &ir, &bst)
            var ar = Span<u32>(stack: 1)
            var at = Span<u32>(stack: 1)
            ar[0] = argV.reg
            at[0] = argV.ty.id
            let cRetId: u32 = SemaTable.compactObjTyByPrefix(syms, symCount: bst[25], ownerPrefHash: ownerPrefix)
            if ownerToken != 0xFFFF_FFFF {
                return LlvmObjOps.unpackCompactToObj(&ir, &bst, LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: ownerToken, nameToken: LlvmStrOps.stringLiteralInitSynthTok(), ar, at, argc: 1, returnType: LlvmTy.fromIdentifier(cRetId)))
            }
            let fh: u64 = LlvmStrOps.stringLiteralFnMapHash(ownerPrefix)
            let ot: u32 = Wire.calleeTag | ((fh & Wire.calleeKeyMask) as u32)
            let nt = ((fh >> 16) & 0xFFFF_FFFF) as u32
            return LlvmObjOps.unpackCompactToObj(&ir, &bst, LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: ot, nameToken: nt, ar, at, argc: 1, returnType: LlvmTy.fromIdentifier(cRetId)))
        }
        if LlvmStrOps.isSubstringPrefixHash(ownerPrefix) {
            return LlvmStrOps.emitSubstringLit(src, tokens, ast, litNode: litNode, &ir, &bst, &cpool)
        }
        LlvmVal(reg: 0, ty: LlvmTy.voidType)
    }

    private static fun emitSpanLit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, litNode: u32,
        ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let sid: u32 = bst.count >= 27 ? bst[26] : 0
        if bst.count >= 27 {
            bst[26] = sid +% 1
        }
        let ti: u32 = AstArena.nodeToken(ast, litNode)
        let len: u64 = (ti as usize) < tokens.count ? (StringDecode.decodedLength(src, tokens[ti as usize]) as u64) : 0
        LlvmObjOps.stringSpanConst(&ir, &bst, stringToken: ti, stringIdentifier: sid, count: len)
    }

    private static fun emitStrPtrLit(
        _ ast: Span<u32>, litNode: u32, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let sid: u32 = bst.count >= 27 ? bst[26] : 0
        if bst.count >= 27 {
            bst[26] = sid +% 1
        }
        LlvmBuilder.stringConst(&ir, &bst, stringToken: AstArena.nodeToken(ast, litNode), stringIdentifier: sid)
    }

    /// Lowers a string literal to `Span<u8>`, any `ExpressibleByStringLiteral` type, or falls back to `Optional.some(ptr)`.
    pub static fun tryEmitTypedStringLitOrDefault(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, litNode: u32, tyId: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let sl: LlvmVal = LlvmStrOps.tryEmitTypedStringLit(src, tokens, ast, syms, litNode: litNode, tyId: tyId, &ir, &bst, &cpool)
        if sl.ty.id != 0 {
            return sl
        }
        let sp: LlvmVal = LlvmStrOps.emitStrPtrLit(ast, litNode: litNode, &ir, &bst)
        let z: LlvmVal = LlvmObjOps.objectUndef(&ir, &bst)
        let tagged: LlvmVal = LlvmObjOps.objectSet(&ir, &bst, z, fieldIndex: 0, value: LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 1))
        LlvmObjOps.objectSet(&ir, &bst, tagged, fieldIndex: 1, value: LlvmBuilder.coerce(&ir, &bst, sp, to: LlvmTy.i64))
    }

    /// Resolves a cross-module `ExpressibleByStringLiteral` call-argument string literal (for static methods
    /// or cross-module free functions where `bst[21]` cannot hold a foreign-file token).
    pub static fun tryLowerCrossModuleStringArg(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>,
        symIdx: u32, argIdx: usize, argNode: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if symIdx == 0xFFFF_FFFF || AstArena.nodeKind(ast, argNode) != AstKind.stringLiteral {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType)
        }
        let fnKey: u64 = SemaTable.symbolKey(syms, symIdx)
        if fnKey == 0 {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType)
        }
        let epSym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.paramEnumPrefixKey(fnKey, argIdx))
        if epSym == 0xFFFF_FFFF {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType)
        }
        let prefH: u64 = SemaTable.symbolPackedWord(syms, epSym)
        let sameFile: bool = SemaTable.symbolFileIdentifier(syms, epSym) == bst[78]
        let ot: u32 = sameFile ? SemaTable.symbolOwnerToken(syms, epSym) : 0xFFFF_FFFF
        LlvmStrOps.tryEmitExpressibleByStringLit(src, tokens, ast, syms, litNode: argNode, ownerToken: ot, ownerPrefix: prefH, &ir, &bst, &cpool)
    }

    /// Lowers a string literal directly to `Span<u8>` (`tyId == 7`) or any `ExpressibleByStringLiteral` type (`tyId == 13`).
    pub static fun tryEmitTypedStringLit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, litNode: u32, tyId: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if tyId == 7 {
            return LlvmStrOps.emitSpanLit(src, tokens, ast, litNode: litNode, &ir, &bst)
        }
        if tyId == 13 && bst.count >= 22 && bst[21] != 0xFFFF_FFFF {
            let pfx: u64 = SemaTable.ownerPrefixHash(src, tokens, ownerToken: bst[21])
            return LlvmStrOps.tryEmitExpressibleByStringLit(src, tokens, ast, syms, litNode: litNode, ownerToken: bst[21], ownerPrefix: pfx, &ir, &bst, &cpool)
        }
        LlvmVal(reg: 0, ty: LlvmTy.voidType)
    }

    /// Emits a `Substring` (`%al_obj { ptr_u64, decoded_len }`) directly from a string literal AST node.
    pub static fun emitSubstringLit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, litNode: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let sid: u32 = bst.count >= 27 ? bst[26] : 0
        if bst.count >= 27 {
            bst[26] = sid +% 1
        }
        let ti: u32 = AstArena.nodeToken(ast, litNode)
        let len: u64 = (ti as usize) < tokens.count ? (StringDecode.decodedLength(src, tokens[ti as usize]) as u64) : 0
        let sp: LlvmVal = LlvmBuilder.stringConst(&ir, &bst, stringToken: ti, stringIdentifier: sid)
        var ar = Span<u32>(stack: 1)
        var at = Span<u32>(stack: 1)
        ar[0] = sp.reg
        at[0] = LlvmTy.pointerType.id
        let addrU64: LlvmVal = len == 0
        ? LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0)
        : LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF47, ar, at, argc: 1, returnType: LlvmTy.i64)
        let z: LlvmVal = LlvmObjOps.objectUndef(&ir, &bst)
        let o1: LlvmVal = LlvmObjOps.objectSet(&ir, &bst, z, fieldIndex: 0, value: addrU64)
        LlvmObjOps.objectSet(&ir, &bst, o1, fieldIndex: 1, value: LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, len))
    }

    /// Extracts `(ptr: ptr, len: i64)` from a string-like operand (`Span<u8>`, `Substring`, or string-literal `Str`)
    /// into `out[0] = ptr.reg`, `out[1] = len.reg`. Returns `true` if operand is byte-counted (not raw C `Str`).
    private static fun extractPtrLen(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, val: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>,
        out: inout Span<u32>
    ) -> bool {
        if val.ty.id == 7 {
            let p: LlvmVal = LlvmBuilder.spanPointer(&ir, &bst, val)
            let n: LlvmVal = LlvmBuilder.spanLength(&ir, &bst, val)
            out[0] = p.reg
            out[1] = n.reg
            return true
        }
        if val.ty.id == 13 {
            let addr: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, val, fieldIndex: 0, fieldType: LlvmTy.i64)
            let len: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, val, fieldIndex: 1, fieldType: LlvmTy.i64)
            var ar = Span<u32>(stack: 1)
            var at = Span<u32>(stack: 1)
            ar[0] = addr.reg
            at[0] = LlvmTy.i64.id
            let p: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF99, ar, at, argc: 1, returnType: LlvmTy.pointerType)
            out[0] = p.reg
            out[1] = len.reg
            return true
        }
        if val.ty.id == 6 && node != 0 && AstArena.nodeKind(ast, node) == AstKind.stringLiteral {
            let ti: u32 = AstArena.nodeToken(ast, node)
            let len: u64 = (ti as usize) < tokens.count ? (StringDecode.decodedLength(src, tokens[ti as usize]) as u64) : 0
            let lv: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, len)
            out[0] = val.reg
            out[1] = lv.reg
            return true
        }
        false
    }

    private static fun isStringCmpOp(_ op: u32) -> bool {
        op == 48 || op == 49
    }

    private static fun callStrEq(
        l: LlvmVal, r: LlvmVal, negate: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        ar[0] = l.reg
        at[0] = LlvmTy.pointerType.id
        ar[1] = r.reg
        at[1] = LlvmTy.pointerType.id
        let eq: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF45, ar, at, argc: 2, returnType: LlvmTy.i1)
        negate ? LlvmBuilder.binop(&ir, &bst, LlvmOp.bitXor, eq, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1, 1)) : eq
    }

    private static fun callBytesEq(
        _ lp: Span<u32>, _ rp: Span<u32>, negate: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        var ar = Span<u32>(stack: 4)
        var at = Span<u32>(stack: 4)
        ar[0] = lp[0]
        at[0] = LlvmTy.pointerType.id
        ar[1] = lp[1]
        at[1] = LlvmTy.i64.id
        ar[2] = rp[0]
        at[2] = LlvmTy.pointerType.id
        ar[3] = rp[1]
        at[3] = LlvmTy.i64.id
        let eq: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF46, ar, at, argc: 4, returnType: LlvmTy.i1)
        negate ? LlvmBuilder.binop(&ir, &bst, LlvmOp.bitXor, eq, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1, 1)) : eq
    }

    private static fun isByteCountedPair(_ lId: u32, _ rId: u32) -> bool {
        lId == 7 || rId == 7 || (lId == 13 && rId == 6) || (rId == 13 && lId == 6)
    }

    private static fun isLitNode(_ ast: Span<u32>, _ node: u32) -> bool {
        node != 0 && AstArena.nodeKind(ast, node) == AstKind.stringLiteral
    }

    /// Emits `a == b` (or `a != b` when `negate == true`) for `Span<u8>`, `Substring`, or `Str` operands.
    /// Returns `LlvmTy.voidType` when operands are not a string equality comparison.
    pub static fun tryEmitStringEq(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        lhsNode: u32, rhsNode: u32, l: LlvmVal, r: LlvmVal, negate: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if l.ty.id == 6 && r.ty.id == 6 && (LlvmStrOps.isLitNode(ast, lhsNode) || LlvmStrOps.isLitNode(ast, rhsNode)) {
            return LlvmStrOps.callStrEq(l: l, r: r, negate: negate, &ir, &bst, &cpool)
        }
        if !LlvmStrOps.isByteCountedPair(l.ty.id, r.ty.id) {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType)
        }
        var lp = Span<u32>(stack: 2)
        var rp = Span<u32>(stack: 2)
        if !LlvmStrOps.extractPtrLen(src, tokens, ast, node: lhsNode, val: l, &ir, &bst, &cpool, &lp) {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType)
        }
        if !LlvmStrOps.extractPtrLen(src, tokens, ast, node: rhsNode, val: r, &ir, &bst, &cpool, &rp) {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType)
        }
        LlvmStrOps.callBytesEq(lp, rp, negate: negate, &ir, &bst, &cpool)
    }

    /// Emits `Substring == Substring` (both `ty.id == 13` with owner `"Substring"`) via `__al_bytes_eq`.
    pub static fun emitSubstringPairEq(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        l: LlvmVal, r: LlvmVal, negate: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        var lp = Span<u32>(stack: 2)
        var rp = Span<u32>(stack: 2)
        let _ok1: bool = LlvmStrOps.extractPtrLen(src, tokens, ast, node: 0, val: l, &ir, &bst, &cpool, &lp)
        let _ok2: bool = LlvmStrOps.extractPtrLen(src, tokens, ast, node: 0, val: r, &ir, &bst, &cpool, &rp)
        LlvmStrOps.callBytesEq(lp, rp, negate: negate, &ir, &bst, &cpool)
    }

    /// Packs `cfg = [off, cnt, maxN, unwrapArg]` for `evalPackedList` (keeps `llvm_lower_expr.al` <= 500L).
    pub static fun packEvalCfg(off: usize, cnt: usize, maxN: usize, unwrap: usize, cfg: inout Span<usize>) {
        cfg[0] = off
        cfg[1] = cnt
        cfg[2] = maxN
        cfg[3] = unwrap
    }

    /// Merges outer `tokens` with `subToks[0..tn)` so interpolated expression parsing preserves ALL outer token indices.
    pub static fun mergeSubTokens(_ tokens: Span<u64>, _ subToks: Span<u64>, tn: usize) -> Span<u64> {
        var merged = Span<u64>.allocate(count: tokens.count +% tn)
        for i in 0..tokens.count { merged[i] = tokens[i] }
        for j in 0..tn { merged[tokens.count +% j] = subToks[j] }
        merged
    }

    /// Lowers `LlvmVal` / `LlvmTy` / `LlvmOp` built-in self-host struct literals (`lowerStructCtor` fast path).
    pub static fun isCompilerBuiltinStruct(_ src: Span<u8>, _ tok: u64) -> u32 {
        if AstArena.tokenIsWord(src, tok, 0x6C61566D766C4C, len: 7) { return 2 }
        if AstArena.tokenIsWord(src, tok, 0x704F6D766C4C, len: 6) { return 11 }
        AstArena.tokenIsWord(src, tok, 0x79546D766C4C, len: 6) ? 10 : 0
    }

    /// Converts a `%al_span` (`Span<u8>`) into a `Substring` (`%al_obj { ptr_u64, count }`) without reallocation.
    pub static fun spanToSubstring(
        sp: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let p: LlvmVal = LlvmBuilder.spanPointer(&ir, &bst, sp)
        let n: LlvmVal = LlvmBuilder.spanLength(&ir, &bst, sp)
        var pa = Span<u32>(stack: 1)
        var pt = Span<u32>(stack: 1)
        pa[0] = p.reg
        pt[0] = LlvmTy.pointerType.id
        let addrU64: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF47, pa, pt, argc: 1, returnType: LlvmTy.i64)
        let z: LlvmVal = LlvmObjOps.objectUndef(&ir, &bst)
        let o1: LlvmVal = LlvmObjOps.objectSet(&ir, &bst, z, fieldIndex: 0, value: addrU64)
        LlvmObjOps.objectSet(&ir, &bst, o1, fieldIndex: 1, value: n)
    }

    /// Emits `@__al_interp_new() -> %al_span` and notes heap-Span RAII cleanup.
    pub static fun interpNew(ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        var ar = Span<u32>(stack: 1)
        var at = Span<u32>(stack: 1)
        LlvmRaii.noteSpanAlloc(isMapped: false, styId: LlvmTy.spanU8.id, &bst)
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF48, ar, at, argc: 0, returnType: LlvmTy.spanU8)
    }

    /// Appends decoded literal segment `seg[0..2]` onto interpolated `%al_span acc`.
    pub static fun interpAppendLit(
        _ src: Span<u8>, acc: LlvmVal, _ seg: Span<usize>, _ hdr: Span<usize>, firstSeg: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let s: usize = seg[0]
        let e: usize = seg[1]
        if s >= e || e > src.count {
            return acc
        }
        var dec = Span<u8>.allocate(count: e -% s +% 1)
        let isTriple: bool = hdr[3] != 0
        let n: usize = StringDecode.decodeSlice(src, s: s, e: e, hashes: hdr[2], isTriple: isTriple, dedent: hdr[4], atLineStart: isTriple && firstSeg, &dec)
        if n == 0 {
            dec.deallocate()
            return acc
        }
        let sp: LlvmVal = LlvmBuilder.stackSpan(&ir, &bst, spanType: LlvmTy.spanU8, count: n as u64)
        for i in 0..n {
            LlvmBuilder.storeSpan(&ir, &bst, sp, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, i as u64), LlvmBuilder.iconst(&ir, &bst, LlvmTy.i8, dec[i] as u64))
        }
        dec.deallocate()
        let p: LlvmVal = LlvmBuilder.spanPointer(&ir, &bst, sp)
        LlvmStrOps.interpCallBytes(acc: acc, ptrV: p, lenV: LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, n as u64), &ir, &bst, &cpool)
    }

    private static fun interpCallBytes(
        acc: LlvmVal, ptrV: LlvmVal, lenV: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        var ar = Span<u32>(stack: 3)
        var at = Span<u32>(stack: 3)
        ar[0] = acc.reg
        at[0] = LlvmTy.spanU8.id
        ar[1] = ptrV.reg
        at[1] = LlvmTy.pointerType.id
        ar[2] = lenV.reg
        at[2] = LlvmTy.i64.id
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF49, ar, at, argc: 3, returnType: LlvmTy.spanU8)
    }

    /// Appends a `%al_obj` string-like value (`Substring` `{address, count}`, heap `String`, or `<= 16 B` SSO `String`) onto `acc`.
    private static fun interpAppendObj(
        acc: LlvmVal, v: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let w0: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, v, fieldIndex: 0, fieldType: LlvmTy.i64)
        let w1: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, v, fieldIndex: 1, fieldType: LlvmTy.i64)
        let w2: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, v, fieldIndex: 2, fieldType: LlvmTy.i64)
        let isInl: LlvmVal = LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpNotEquals, LlvmBuilder.binop(&ir, &bst, LlvmOp.lshr, w2, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 63)), LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0))
        let inlLen: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd, LlvmBuilder.binop(&ir, &bst, LlvmOp.lshr, w2, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 56)), LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 127))
        let tmpP: LlvmVal = LlvmBuilder.spanPointer(&ir, &bst, LlvmBuilder.stackSpan(&ir, &bst, spanType: LlvmTy.spanU8, count: 16))
        var sa = Span<u32>(stack: 3)
        var st = Span<u32>(stack: 3)
        sa[0] = tmpP.reg
        st[0] = LlvmTy.pointerType.id
        sa[1] = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0).reg
        st[1] = LlvmTy.i64.id
        sa[2] = w0.reg
        st[2] = LlvmTy.i64.id
        let _s0: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF66, sa, st, argc: 3, returnType: LlvmTy.voidType)
        sa[1] = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 1).reg
        sa[2] = w1.reg
        let _s1: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF66, sa, st, argc: 3, returnType: LlvmTy.voidType)
        sa[0] = w0.reg
        st[0] = LlvmTy.i64.id
        let heapP: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF99, sa, st, argc: 1, returnType: LlvmTy.pointerType)
        let pReg: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        LlvmBuilder.push(&ir, &bst, LlvmOp.selectOpcode, LlvmTy.pointerType, dst: pReg, lhs: tmpP.reg, rhs: heapP.reg, aux: isInl.reg as u64)
        let lReg: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        LlvmBuilder.push(&ir, &bst, LlvmOp.selectOpcode, LlvmTy.i64, dst: lReg, lhs: inlLen.reg, rhs: w1.reg, aux: isInl.reg as u64)
        LlvmStrOps.interpCallBytes(acc: acc, ptrV: LlvmVal(reg: pReg, ty: LlvmTy.pointerType), lenV: LlvmVal(reg: lReg, ty: LlvmTy.i64), &ir, &bst, &cpool)
    }

    /// Appends a lowered expression `v` (`bool`/`Str`/`Span<u8>`/`Substring`/`String` SSO+heap/`i32`/`i64`/`u64`/`f64`) onto `acc`.
    pub static fun interpAppendVal(
        acc: LlvmVal, v: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if v.ty.id == 7 {
            return LlvmStrOps.interpCallBytes(acc: acc, ptrV: LlvmBuilder.spanPointer(&ir, &bst, v), lenV: LlvmBuilder.spanLength(&ir, &bst, v), &ir, &bst, &cpool)
        }
        if v.ty.id == 13 {
            return LlvmStrOps.interpAppendObj(acc: acc, v: v, &ir, &bst, &cpool)
        }
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        ar[0] = acc.reg
        at[0] = LlvmTy.spanU8.id
        if v.ty.id == 1 {
            ar[1] = v.reg
            at[1] = LlvmTy.i1.id
            return LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF4E, ar, at, argc: 2, returnType: LlvmTy.spanU8)
        }
        if v.ty.id == 6 {
            ar[1] = v.reg
            at[1] = LlvmTy.pointerType.id
            return LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF4A, ar, at, argc: 2, returnType: LlvmTy.spanU8)
        }
        if v.ty.id == 18 || v.ty.id == 19 {
            let dv: LlvmVal = LlvmBuilder.coerce(&ir, &bst, v, to: LlvmTy.f64)
            ar[1] = dv.reg
            at[1] = LlvmTy.f64.id
            return LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF4D, ar, at, argc: 2, returnType: LlvmTy.spanU8)
        }
        let isSigned: bool = LlvmTy.isSigned(v.ty)
        let iv: LlvmVal = LlvmBuilder.coerce(&ir, &bst, v, to: isSigned ? LlvmTy.si64 : LlvmTy.i64)
        ar[1] = iv.reg
        at[1] = LlvmTy.i64.id
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: isSigned ? 0xFFFF_FF4B : 0xFFFF_FF4C, ar, at, argc: 2, returnType: LlvmTy.spanU8)
    }

    /// Emits equality for a `switch` arm matching `scrut` against pattern `patN` (`pv`), handling string patterns
    /// (`Str`, `Span<u8>`, `Substring`) seamlessly alongside integer/enum patterns.
    pub static fun emitSwitchArmEq(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        scrut: LlvmVal, patN: u32, pv: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if patN != 0 && AstArena.nodeKind(ast, patN) == AstKind.stringLiteral {
            let strEq: LlvmVal = LlvmStrOps.tryEmitStringEq(src, tokens, ast, lhsNode: 0, rhsNode: patN, l: scrut, r: pv, negate: false, &ir, &bst, &cpool)
            if strEq.ty.id != 0 { return strEq }
        }
        let scrutTag: LlvmVal = scrut.ty.id == 13 ? LlvmBuilder.coerce(&ir, &bst, LlvmObjOps.objectGet(&ir, &bst, scrut, fieldIndex: 0, fieldType: LlvmTy.i64), to: LlvmTy.i32) : (scrut.ty.id == 6 && !LlvmTy.isAnyPtr(pv.ty) ? LlvmBuilder.load(&ir, &bst, scrut, pv.ty) : scrut)
        let patTag: LlvmVal = pv.ty.id == 13 ? LlvmBuilder.coerce(&ir, &bst, LlvmObjOps.objectGet(&ir, &bst, pv, fieldIndex: 0, fieldType: LlvmTy.i64), to: LlvmTy.i32) : pv
        LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpEquals, scrutTag, patTag)
    }
}
