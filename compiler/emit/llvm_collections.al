/// `al` collection lowering helpers (`Array<T>`/`[T]`, `Dictionary<K,V>`/`[K:V]`, `String`,
/// user-defined `subscript`, spread literals `[...s]`, `hello.utf8`, `for x in col`, `Array(s)`, `String(a)`).
proven mod compiler.emit.llvm_collections

use compiler.abi.wire
use compiler.ast.arena
use compiler.emit.llvm_array_mw
use compiler.emit.llvm_builder
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_obj
use compiler.emit.llvm_synth_tok
use compiler.parser.cursor
use compiler.sema.symbols

pub struct LlvmCollections {
    pub static fun synthArrayOwner() -> u32 { 0xFFFF_FE01 }
    pub static fun synthDictOwner() -> u32 { 0xFFFF_FE02 }
    pub static fun synthSubscriptGet() -> u32 { 0xFFFF_FF9C }
    pub static fun synthSubscriptSet() -> u32 { 0xFFFF_FF9D }
    pub static fun arrayPrefixHash() -> u64 { 0x4F26_D9DC_02B1_8F78 }
    pub static fun dictPrefixHash() -> u64 { 0xD482_C29F_3369_5161 }
    pub static fun stringPrefixHash() -> u64 { 0xA66F_D16D_CBF7_AB62 }
    pub static fun hashSuffix(_ prefix: u64, _ name: Span<u8>) -> u64 { LlvmSynthTok.hashSuffixBytes(prefix, name) }
    /// Calls a compiled function directly via its 48-bit `Wire.calleeTag` hash key.
    pub static fun callHash(key: u64, _ ar: Span<u32>, _ at: Span<u32>, argc: usize, retTy: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: Wire.calleeTag | ((key & Wire.calleeKeyMask) as u32), nameToken: ((key >> 16) & 0xFFFF_FFFF) as u32, ar, at, argc: argc, returnType: retTy)
    }
    pub static fun emitArrayEmpty(ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        var ar = Span<u32>(stack: 1)
        LlvmCollections.callHash(0xB74D_8114_8CA8_FC0D, ar, ar, argc: 0, retTy: LlvmTy.userObject, &ir, &bst, &cpool)
    }
    /// Packs an `f64`/`f32` value bit-exactly into `i64` (IEEE-754 `bitcast`), or coerces integers into `i64`.
    pub static fun bitcastToGenericI64(v: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        if v.ty.id == 19 { return LlvmBuilder.bitcast(&ir, &bst, v, to: LlvmTy.i64) }
        if v.ty.id == 18 { return LlvmBuilder.coerce(&ir, &bst, LlvmBuilder.bitcast(&ir, &bst, v, to: LlvmTy.i32), to: LlvmTy.i64) }
        LlvmBuilder.coerce(&ir, &bst, v, to: LlvmTy.i64)
    }
    /// Unpacks an erased `i64` generic collection element back to bit-exact `f64` (`19`) or `f32` (`18`).
    pub static fun unpackGenericFloat(raw: LlvmVal, floatTyId: u32, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        if floatTyId == 19 && (raw.ty.id == 5 || raw.ty.id == 15) { return LlvmBuilder.bitcast(&ir, &bst, raw, to: LlvmTy.f64) }
        if floatTyId == 18 && (raw.ty.id == 5 || raw.ty.id == 15) { return LlvmBuilder.bitcast(&ir, &bst, LlvmBuilder.coerce(&ir, &bst, raw, to: LlvmTy.i32), to: LlvmTy.f32) }
        raw
    }
    private static fun dictValTokIdx(_ tokens: Span<u64>, ot: usize) -> usize {
        for d in 2..12 { if ot +% d +% 1 < tokens.count && tokenKind(tokens[ot +% d]) == 39 { return ot +% d +% 1 } }
        tokens.count
    }
    /// Delegates `LlvmCollections` multi-word `Array<Struct>` checks when `genericFloatElemTy` is called.
    pub static fun genericFloatElemTy(_ src: Span<u8>, _ tokens: Span<u64>, ownerTok: u32) -> u32 {
        let ot = ownerTok as usize
        if ownerTok == 0xFFFF_FFFF || ot +% 2 >= tokens.count { return 0 }
        let t0: u64 = tokens[ot]
        var eIdx: usize = tokenKind(t0) == 37 ? (ot +% 1) : tokens.count
        if eIdx >= tokens.count && tokenKind(tokens[ot +% 1]) == 45 {
            if AstArena.tokenIsWord(src, t0, 0x7961727241, len: 5) { eIdx = ot +% 2 }
            else if AstArena.tokenMatches(src, t0, b"Dictionary") { eIdx = LlvmCollections.dictValTokIdx(tokens, ot: ot) }
        }
        eIdx >= tokens.count ? 0 : (AstArena.tokenMatches(src, tokens[eIdx], b"f64") ? 19 : (AstArena.tokenMatches(src, tokens[eIdx], b"f32") ? 18 : 0))
    }
    /// Calls `Array.append(&slot, elem)` (storing full multi-word POD structs when `elem` is `%al_obj`, or bit-casting `f64`/`f32`).
    pub static fun emitArrayAppend(slotPtr: LlvmVal, elem: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        if elem.ty.id == 13 || (elem.ty.id >= 45 && elem.ty.id <= 48) {
            let cw: u32 = LlvmArrayMw.cachedCallWords(bst, reg: elem.reg)
            let w: usize = cw > 0 ? (cw as usize) : ((elem.ty.id >= 45 && elem.ty.id <= 48) ? ((elem.ty.id -% 44) as usize) : LlvmCollections.structWordCount(ir, instCnt: bst[0] as usize, reg: elem.reg, bst, depth: 0))
            if w >= 1 && w <= 64 { LlvmArrayMw.emitAppend(arrPtr: slotPtr, val: elem, words: w as u32, &ir, &bst, &cpool)
                return }
        }
        let ev: LlvmVal = LlvmCollections.bitcastToGenericI64(elem, &ir, &bst)
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        ar[0] = slotPtr.reg
        at[0] = LlvmTy.pointerType.id
        ar[1] = ev.reg
        at[1] = LlvmTy.i64.id
        let _r: LlvmVal = LlvmCollections.callHash(0xF66E_5482_911B_F280, ar, at, argc: 2, retTy: LlvmTy.voidType, &ir, &bst, &cpool)
    }
    pub static fun emitDictEmpty(ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        var ar = Span<u32>(stack: 1)
        LlvmCollections.callHash(0x5EA9_7BF4_1DE8_E290, ar, ar, argc: 0, retTy: LlvmTy.userObject, &ir, &bst, &cpool)
    }
    private static fun structSlotWords(_ ir: Span<u64>, instCnt: usize, slotReg: u32, _ bst: Span<u32>, depth: u32) -> usize {
        var best: usize = 0
        for k in 0..instCnt {
            let w0: u64 = ir[k *% 2]
            if (w0 & 0xFF) == 4 && (((w0 >> 48) & 0xFFFF) as u32) == slotReg {
                let sw: usize = LlvmCollections.structWordCount(ir, instCnt: instCnt, reg: ((w0 >> 32) & 0xFFFF) as u32, bst, depth: depth +% 1)
                if sw > best { best = sw }
            }
        }
        best
    }
    private static fun stepWordCount(_ ir: Span<u64>, k: usize, instCnt: usize, _ bst: Span<u32>, depth: u32) -> usize {
        let w0: u64 = ir[k *% 2]
        let op = (w0 & 0xFF) as u32
        let lhs = ((w0 >> 32) & 0xFFFF) as u32
        let rhs = ((w0 >> 48) & 0xFFFF) as u32
        if op == 42 {
            let fw = (ir[k *% 2 +% 1] +% 1) as usize
            let pw: usize = LlvmCollections.structWordCount(ir, instCnt: k, reg: lhs, bst, depth: depth +% 1)
            return fw >= pw ? fw : pw
        }
        if op == 3 {
            let sw: usize = LlvmCollections.structSlotWords(ir, instCnt: instCnt, slotReg: lhs, bst, depth: depth)
            return sw > 0 ? sw : 1
        }
        if op == 40 || op == 23 {
            let lw: usize = LlvmCollections.structWordCount(ir, instCnt: k, reg: lhs, bst, depth: depth +% 1)
            let rw: usize = LlvmCollections.structWordCount(ir, instCnt: k, reg: rhs, bst, depth: depth +% 1)
            return lw >= rw ? lw : rw
        }
        if op == 34 { return 65 }
        op == 41 ? 0 : 1
    }
    private static fun definesVreg(_ w0: u64, reg: u32) -> bool {
        let op = (w0 & 0xFF) as u32
        let isDef: bool = op != 4 && op != 28 && op != 29 && op != 30 && op != 31 && op != 32
        isDef && (((w0 >> 16) & 0xFFFF) as u32) == reg
    }
    /// Determines the exact initialized field word count (`1..64`) of an `%al_obj` SSA register without reading `undef` padding.
    pub static fun structWordCount(_ ir: Span<u64>, instCnt: usize, reg: u32, _ bst: Span<u32>, depth: u32) -> usize {
        if depth > 12 { return 1 }
        if reg >= 0x8000 && reg < 0xC000 { let pw: u32 = LlvmObjOps.paramStructWords(bst, paramIdx: reg -% 0x8000)
            return pw > 0 ? (pw as usize) : 1 }
        var k: usize = instCnt
        while k > 0 limit 4096 { k -%= 1
            if LlvmCollections.definesVreg(ir[k *% 2], reg: reg) { return LlvmCollections.stepWordCount(ir, k: k, instCnt: instCnt, bst, depth: depth) } }
        1
    }
    /// Inline FNV-1a byte hash over `ptr[0..len)` (zero `cpool`, matches `emitPtrKeyHash` byte-for-byte!).
    private static fun emitSliceByteHash(ptrV: LlvmVal, lenV: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let pU8 = LlvmVal(reg: ptrV.reg, ty: LlvmTy(id: 30))
        let hSlot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.i64)
        let iSlot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.i64)
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 14_695_981_039_346_656_037), into: hSlot, ty: LlvmTy.i64)
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0), into: iSlot, ty: LlvmTy.i64)
        let lc: u32 = LlvmBuilder.nextLabel(&bst)
        let lb: u32 = LlvmBuilder.nextLabel(&bst)
        let le: u32 = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.br(&ir, &bst, to: lc)
        LlvmBuilder.label(&ir, &bst, lc)
        let iv: LlvmVal = LlvmBuilder.load(&ir, &bst, iSlot, LlvmTy.i64)
        LlvmBuilder.conditionBranch(&ir, &bst, LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpUlt, iv, lenV), thenL: lb, elseL: le)
        LlvmBuilder.label(&ir, &bst, lb)
        let bv: LlvmVal = LlvmBuilder.coerce(&ir, &bst, LlvmBuilder.loadSpan(&ir, &bst, pU8, iv), to: LlvmTy.i64)
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.binop(&ir, &bst, LlvmOp.mul, LlvmBuilder.binop(&ir, &bst, LlvmOp.bitXor, LlvmBuilder.load(&ir, &bst, hSlot, LlvmTy.i64), bv), LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 1_099_511_628_211)), into: hSlot, ty: LlvmTy.i64)
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.binop(&ir, &bst, LlvmOp.add, iv, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 1)), into: iSlot, ty: LlvmTy.i64)
        LlvmBuilder.br(&ir, &bst, to: lc)
        LlvmBuilder.label(&ir, &bst, le)
        LlvmBuilder.load(&ir, &bst, hSlot, LlvmTy.i64)
    }
    private static fun emitPtrKeyHash(ptrV: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let pU8 = LlvmVal(reg: ptrV.reg, ty: LlvmTy(id: 30))
        let iSlot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.i64)
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0), into: iSlot, ty: LlvmTy.i64)
        let lc: u32 = LlvmBuilder.nextLabel(&bst)
        let lb: u32 = LlvmBuilder.nextLabel(&bst)
        let le: u32 = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.br(&ir, &bst, to: lc)
        LlvmBuilder.label(&ir, &bst, lc)
        let iv: LlvmVal = LlvmBuilder.load(&ir, &bst, iSlot, LlvmTy.i64)
        LlvmBuilder.conditionBranch(&ir, &bst, LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpNotEquals, LlvmBuilder.loadSpan(&ir, &bst, pU8, iv), LlvmBuilder.iconst(&ir, &bst, LlvmTy.i8, 0)), thenL: lb, elseL: le)
        LlvmBuilder.label(&ir, &bst, lb)
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.binop(&ir, &bst, LlvmOp.add, iv, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 1)), into: iSlot, ty: LlvmTy.i64)
        LlvmBuilder.br(&ir, &bst, to: lc)
        LlvmBuilder.label(&ir, &bst, le)
        LlvmCollections.emitSliceByteHash(ptrV, LlvmBuilder.load(&ir, &bst, iSlot, LlvmTy.i64), &ir, &bst)
    }
    private static fun emitStringOrObjHash(objV: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let w0: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, objV, fieldIndex: 0, fieldType: LlvmTy.i64)
        let w1: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, objV, fieldIndex: 1, fieldType: LlvmTy.i64)
        let w2: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, objV, fieldIndex: 2, fieldType: LlvmTy.i64)
        let isInl: LlvmVal = LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpNotEquals, LlvmBuilder.binop(&ir, &bst, LlvmOp.lshr, w2, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 63)), LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0))
        let inlLen: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd, LlvmBuilder.binop(&ir, &bst, LlvmOp.lshr, w2, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 56)), LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 127))
        let hSlot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.i64)
        let lInl: u32 = LlvmBuilder.nextLabel(&bst)
        let lChk: u32 = LlvmBuilder.nextLabel(&bst)
        let lHp: u32 = LlvmBuilder.nextLabel(&bst)
        let lFb: u32 = LlvmBuilder.nextLabel(&bst)
        let lDone: u32 = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.conditionBranch(&ir, &bst, isInl, thenL: lInl, elseL: lChk)
        LlvmBuilder.label(&ir, &bst, lInl)
        let tmp: LlvmVal = LlvmBuilder.stackSpan(&ir, &bst, spanType: LlvmTy.spanU64, count: 2)
        LlvmBuilder.storeSpanUnchecked(&ir, &bst, tmp, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0), w0)
        LlvmBuilder.storeSpanUnchecked(&ir, &bst, tmp, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 1), w1)
        LlvmBuilder.store(&ir, &bst, LlvmCollections.emitSliceByteHash(LlvmBuilder.spanPointer(&ir, &bst, tmp), inlLen, &ir, &bst), into: hSlot, ty: LlvmTy.i64)
        LlvmBuilder.br(&ir, &bst, to: lDone)
        LlvmBuilder.label(&ir, &bst, lChk)
        let isHp: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd, LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd, LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpUge, w0, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 4096)), LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpUgt, w1, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0))), LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd, LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpUle, w1, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 67_108_864)), LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpUge, w2, w1)))
        LlvmBuilder.conditionBranch(&ir, &bst, isHp, thenL: lHp, elseL: lFb)
        LlvmBuilder.label(&ir, &bst, lHp)
        let pReg: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        LlvmBuilder.push(&ir, &bst, LlvmOp.fpCast, LlvmTy.pointerType, dst: pReg, lhs: w0.reg, rhs: 0, aux: (LlvmTy.i64.id as u64) | (7 << 8))
        LlvmBuilder.store(&ir, &bst, LlvmCollections.emitSliceByteHash(LlvmVal(reg: pReg, ty: LlvmTy.pointerType), w1, &ir, &bst), into: hSlot, ty: LlvmTy.i64)
        LlvmBuilder.br(&ir, &bst, to: lDone)
        LlvmBuilder.label(&ir, &bst, lFb)
        LlvmBuilder.store(&ir, &bst, w0, into: hSlot, ty: LlvmTy.i64)
        LlvmBuilder.br(&ir, &bst, to: lDone)
        LlvmBuilder.label(&ir, &bst, lDone)
        LlvmBuilder.load(&ir, &bst, hSlot, LlvmTy.i64)
    }
    /// Lowers a struct value (`%al_obj` or compact `%al_reg1..4`) passed to an erased generic `i64` key parameter:
    /// hashes `String` keys (both `<= 16 B` SSO AND `> 16 B` heap) by UTF-8 bytes, 1-word structs by word 0, and POD structs by initialized words `0..w-1`.
    pub static fun coerceStructKeyToI64(rawV: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        var objV: LlvmVal = rawV
        var w: usize = 1
        if rawV.ty.id >= 45 && rawV.ty.id <= 48 {
            w = (rawV.ty.id -% 44) as usize
            objV = LlvmObjOps.unpackCompactToObj(&ir, &bst, rawV)
        } else {
            let det: usize = LlvmCollections.structWordCount(ir, instCnt: bst[0] as usize, reg: rawV.reg, bst, depth: 0)
            if det == 65 { return LlvmCollections.emitStringOrObjHash(objV, &ir, &bst) }
            w = det == 0 ? 1 : (det > 64 ? 64 : det)
        }
        let w0: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, objV, fieldIndex: 0, fieldType: LlvmTy.i64)
        if w <= 1 { return w0 }
        let prime: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 1_099_511_628_211)
        var h: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 14_695_981_039_346_656_037)
        h = LlvmBuilder.binop(&ir, &bst, LlvmOp.mul, LlvmBuilder.binop(&ir, &bst, LlvmOp.bitXor, h, w0), prime)
        for i in 1..w {
            let wi: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, objV, fieldIndex: i as u32, fieldType: LlvmTy.i64)
            h = LlvmBuilder.binop(&ir, &bst, LlvmOp.mul, LlvmBuilder.binop(&ir, &bst, LlvmOp.bitXor, h, wi), prime)
        }
        h
    }
    private static fun coerceGenericKey(v: LlvmVal, target: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        if target.id == 5 || target.id == 15 {
            if v.ty.id == 18 || v.ty.id == 19 { return LlvmCollections.bitcastToGenericI64(v, &ir, &bst) }
            if v.ty.id == 6 { return LlvmCollections.emitPtrKeyHash(v, &ir, &bst) }
            if v.ty.id == 7 { return LlvmCollections.emitSliceByteHash(LlvmBuilder.spanPointer(&ir, &bst, v), LlvmBuilder.spanLength(&ir, &bst, v), &ir, &bst) }
            if v.ty.id == 13 || (v.ty.id >= 45 && v.ty.id <= 48) { return LlvmCollections.coerceStructKeyToI64(v, &ir, &bst) }
        }
        LlvmBuilder.coerce(&ir, &bst, v, to: target)
    }
    /// Calls `Dictionary.set(&slot, k, v)` (hashing struct/`String`/`Str`/`Span<u8>` keys cleanly into `i64`).
    pub static fun emitDictSet(slotPtr: LlvmVal, k: LlvmVal, v: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        let kv: LlvmVal = LlvmCollections.coerceGenericKey(k, target: LlvmTy.i64, &ir, &bst)
        let vv: LlvmVal = LlvmCollections.coerceGenericKey(v, target: LlvmTy.i64, &ir, &bst)
        var ar = Span<u32>(stack: 3)
        var at = Span<u32>(stack: 3)
        ar[0] = slotPtr.reg
        at[0] = LlvmTy.pointerType.id
        ar[1] = kv.reg
        at[1] = LlvmTy.i64.id
        ar[2] = vv.reg
        at[2] = LlvmTy.i64.id
        let _r: LlvmVal = LlvmCollections.callHash(0x7AF8_66A6_4613_07C7, ar, at, argc: 3, retTy: LlvmTy.voidType, &ir, &bst, &cpool)
    }
    pub static fun emitPrimitiveHash(hasherPtr: LlvmVal, val: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let v64: LlvmVal = LlvmBuilder.coerce(&ir, &bst, val, to: LlvmTy.i64)
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        ar[0] = hasherPtr.reg
        at[0] = LlvmTy.pointerType.id
        ar[1] = v64.reg
        at[1] = LlvmTy.i64.id
        LlvmCollections.callHash(0x613C_7EDF_CDBB_28CA, ar, at, argc: 2, retTy: LlvmTy.voidType, &ir, &bst, &cpool)
    }
    /// Emits `Owner.subscript_get(base, idx)` for a struct receiver with `ownerPref`.
    pub static fun emitSubscriptGet(_ syms: Span<u64>, ownerPref: u64, base: LlvmVal, idx: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let key: u64 = LlvmCollections.hashSuffix(ownerPref, b"subscript_get")
        let sym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], key)
        if sym == 0xFFFF_FFFF { return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0) }
        let retTy = LlvmTy.fromSema(SemaTable.symbolReturnType(syms, sym))
        let p0Ty = LlvmTy.fromSema(SemaTable.symbolParameterType(syms, sym, 0))
        let recv: LlvmVal = p0Ty.id == 6 ? LlvmObjOps.ensureObjPtr(base, &ir, &bst) : base
        let iv: LlvmVal = LlvmCollections.coerceGenericKey(idx, target: LlvmTy.fromSema(SemaTable.symbolParameterType(syms, sym, 1)), &ir, &bst)
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        ar[0] = recv.reg
        at[0] = recv.ty.id
        ar[1] = iv.reg
        at[1] = iv.ty.id
        LlvmCollections.callHash(key, ar, at, argc: 2, retTy: retTy, &ir, &bst, &cpool)
    }
    /// Emits `Owner.subscript_set(&base, idx, val)` (or multi-word `Array<Struct>` store when `val` is a POD struct).
    pub static fun emitSubscriptSet(_ syms: Span<u64>, ownerPref: u64, basePtrReg: u32, idx: LlvmVal, val: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        if ownerPref == LlvmCollections.arrayPrefixHash() && (val.ty.id == 13 || (val.ty.id >= 45 && val.ty.id <= 48)) {
            let cw: u32 = LlvmArrayMw.cachedCallWords(bst, reg: val.reg)
            let w: u32 = cw > 0 ? cw : ((val.ty.id >= 45 && val.ty.id <= 48) ? (val.ty.id -% 44) : (LlvmCollections.structWordCount(ir, instCnt: bst[0] as usize, reg: val.reg, bst, depth: 0) as u32))
            if w >= 1 && w <= 64 { LlvmArrayMw.emitSet(arrPtr: LlvmVal(reg: basePtrReg, ty: LlvmTy.pointerType), idx: idx, val: val, words: w, &ir, &bst, &cpool)
                return }
        }
        let key: u64 = LlvmCollections.hashSuffix(ownerPref, b"subscript_set")
        let sym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], key)
        if sym == 0xFFFF_FFFF { return }
        let iv: LlvmVal = LlvmCollections.coerceGenericKey(idx, target: LlvmTy.fromSema(SemaTable.symbolParameterType(syms, sym, parameterIndex: 1)), &ir, &bst)
        let vv: LlvmVal = LlvmCollections.coerceGenericKey(val, target: LlvmTy.fromSema(SemaTable.symbolParameterType(syms, sym, parameterIndex: 2)), &ir, &bst)
        var ar = Span<u32>(stack: 3)
        var at = Span<u32>(stack: 3)
        ar[0] = basePtrReg
        at[0] = LlvmTy.pointerType.id
        ar[1] = iv.reg
        at[1] = iv.ty.id
        ar[2] = vv.reg
        at[2] = vv.ty.id
        let _r: LlvmVal = LlvmCollections.callHash(key, ar, at, argc: 3, retTy: LlvmTy.voidType, &ir, &bst, &cpool)
    }
    private static fun selectVal(ir: inout Span<u64>, bst: inout Span<u32>, cond: LlvmVal, _ a: LlvmVal, _ b: LlvmVal) -> LlvmVal {
        let r: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        LlvmBuilder.push(&ir, &bst, LlvmOp.selectOpcode, a.ty, dst: r, lhs: a.reg, rhs: b.reg, aux: cond.reg as u64)
        LlvmVal(reg: r, ty: a.ty)
    }
    /// Zero-alloc `hello.utf8` -> `Span<u8>` working identically for both 24-byte inline SSO and heap `String`!
    pub static fun emitStringUtf8(base: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let w0: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, base, fieldIndex: 0, fieldType: LlvmTy.i64)
        let w1: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, base, fieldIndex: 1, fieldType: LlvmTy.i64)
        let w2: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, base, fieldIndex: 2, fieldType: LlvmTy.i64)
        let isInl: LlvmVal = LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpNotEquals, LlvmBuilder.binop(&ir, &bst, LlvmOp.lshr, w2, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 63)), LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0))
        let inlLen: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd, LlvmBuilder.binop(&ir, &bst, LlvmOp.lshr, w2, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 56)), LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 127))
        let tmp: LlvmVal = LlvmBuilder.stackSpan(&ir, &bst, spanType: LlvmTy.spanU64, count: 2)
        LlvmBuilder.storeSpanUnchecked(&ir, &bst, tmp, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0), w0)
        LlvmBuilder.storeSpanUnchecked(&ir, &bst, tmp, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 1), w1)
        let pReg: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        LlvmBuilder.push(&ir, &bst, LlvmOp.fpCast, LlvmTy.pointerType, dst: pReg, lhs: w0.reg, rhs: 0, aux: (LlvmTy.i64.id as u64) | (7 << 8))
        var pa = Span<u32>(stack: 2)
        var pt = Span<u32>(stack: 2)
        pa[0] = LlvmCollections.selectVal(&ir, &bst, cond: isInl, LlvmBuilder.spanPointer(&ir, &bst, tmp), LlvmVal(reg: pReg, ty: LlvmTy.pointerType)).reg
        pt[0] = LlvmTy.pointerType.id
        pa[1] = LlvmCollections.selectVal(&ir, &bst, cond: isInl, inlLen, w1).reg
        pt[1] = LlvmTy.i64.id
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF33, pa, pt, argc: 2, returnType: LlvmTy.spanU8)
    }
    /// Resolves `Owner.count` as either a plain method (`count()`) or computed-property getter (`count_ov9b1`).
    private static fun emitCountCall(_ syms: Span<u64>, ownerPref: u64, recvVal: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        var key: u64 = LlvmCollections.hashSuffix(ownerPref, b"count")
        var sym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], key)
        if sym == 0xFFFF_FFFF {
            let gk: u64 = LlvmCollections.hashSuffix(ownerPref, b"count_ov9b1")
            let gs: u32 = SemaTable.lookup(syms, symbolCount: bst[25], gk)
            if gs != 0xFFFF_FFFF && SemaTable.symbolIsComputedGetter(syms, gs) { key = gk
                sym = gs }
        }
        var argV: LlvmVal = recvVal
        if sym != 0xFFFF_FFFF {
            let p0Ty: LlvmTy = LlvmTy.fromSema(SemaTable.symbolParameterType(syms, sym, 0))
            if recvVal.ty.id == 6 && p0Ty.id != 6 { argV = LlvmBuilder.load(&ir, &bst, recvVal, p0Ty) }
            else if p0Ty.id == 6 && recvVal.ty.id != 6 { argV = LlvmObjOps.ensureObjPtr(recvVal, &ir, &bst) }
        }
        var ca = Span<u32>(stack: 1)
        var ct = Span<u32>(stack: 1)
        ca[0] = argV.reg
        ct[0] = argV.ty.id
        LlvmCollections.callHash(key, ca, ct, argc: 1, retTy: LlvmTy.i64, &ir, &bst, &cpool)
    }
    /// Appends all elements of `srcVal` (`Span<u8>` or `String`/`Array` `%al_obj`) into `arrSlot` (`ptr` to `Array`).
    pub static fun emitAppendSpread(_ syms: Span<u64>, arrSlot: LlvmVal, srcVal: LlvmVal, srcPref: u64, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        let isSpan: bool = LlvmTy.isSpan(srcVal.ty)
        let srcPtr: LlvmVal = isSpan ? srcVal : LlvmObjOps.ensureObjPtr(srcVal, &ir, &bst)
        if !isSpan && srcPref == 0 { return }
        let lenV: LlvmVal = isSpan ? LlvmBuilder.spanLength(&ir, &bst, srcVal) : LlvmCollections.emitCountCall(syms, ownerPref: srcPref, recvVal: srcPtr, &ir, &bst, &cpool)
        let iSlot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.i64)
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0), into: iSlot, ty: LlvmTy.i64)
        let lc: u32 = LlvmBuilder.nextLabel(&bst)
        let lb: u32 = LlvmBuilder.nextLabel(&bst)
        let le: u32 = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.br(&ir, &bst, to: lc)
        LlvmBuilder.label(&ir, &bst, lc)
        let iv: LlvmVal = LlvmBuilder.load(&ir, &bst, iSlot, LlvmTy.i64)
        LlvmBuilder.conditionBranch(&ir, &bst, LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpUlt, iv, lenV), thenL: lb, elseL: le)
        LlvmBuilder.label(&ir, &bst, lb)
        LlvmCollections.emitArrayAppend(slotPtr: arrSlot, elem: isSpan ? LlvmBuilder.loadSpan(&ir, &bst, srcVal, iv) : LlvmCollections.emitSubscriptGet(syms, ownerPref: srcPref, base: srcPtr, idx: iv, &ir, &bst, &cpool), &ir, &bst, &cpool)
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.binop(&ir, &bst, LlvmOp.add, iv, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 1)), into: iSlot, ty: LlvmTy.i64)
        LlvmBuilder.br(&ir, &bst, to: lc)
        LlvmBuilder.label(&ir, &bst, le)
    }
    /// Builds a `String` from an `Array` (`String(a1)`), supporting both `Array.count()` and `pub var count: usize` (`t669`).
    pub static fun emitStringFromArray(_ syms: Span<u64>, arrVal: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        let sSlot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.userObject)
        LlvmBuilder.store(&ir, &bst, LlvmCollections.callHash(0x981E_7F11_F3C9_407F, ar, at, argc: 0, retTy: LlvmTy.userObject, &ir, &bst, &cpool), into: sSlot, ty: LlvmTy.userObject)
        let arrPtr: LlvmVal = LlvmObjOps.ensureObjPtr(arrVal, &ir, &bst)
        let lenV: LlvmVal = LlvmCollections.emitCountCall(syms, ownerPref: LlvmCollections.arrayPrefixHash(), recvVal: arrPtr, &ir, &bst, &cpool)
        let iSlot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.i64)
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0), into: iSlot, ty: LlvmTy.i64)
        let lc: u32 = LlvmBuilder.nextLabel(&bst)
        let lb: u32 = LlvmBuilder.nextLabel(&bst)
        let le: u32 = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.br(&ir, &bst, to: lc)
        LlvmBuilder.label(&ir, &bst, lc)
        let iv: LlvmVal = LlvmBuilder.load(&ir, &bst, iSlot, LlvmTy.i64)
        LlvmBuilder.conditionBranch(&ir, &bst, LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpUlt, iv, lenV), thenL: lb, elseL: le)
        LlvmBuilder.label(&ir, &bst, lb)
        ar[0] = arrPtr.reg
        at[0] = arrPtr.ty.id
        ar[1] = iv.reg
        at[1] = LlvmTy.i64.id
        let bv: LlvmVal = LlvmBuilder.coerce(&ir, &bst, LlvmCollections.callHash(0x869B_F2B1_D106_72F6, ar, at, argc: 2, retTy: LlvmTy.i64, &ir, &bst, &cpool), to: LlvmTy.i8)
        ar[0] = sSlot.reg
        at[0] = LlvmTy.pointerType.id
        ar[1] = bv.reg
        at[1] = LlvmTy.i8.id
        let _ap: LlvmVal = LlvmCollections.callHash(0x8831_18EE_2C81_B146, ar, at, argc: 2, retTy: LlvmTy.voidType, &ir, &bst, &cpool)
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.binop(&ir, &bst, LlvmOp.add, iv, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 1)), into: iSlot, ty: LlvmTy.i64)
        LlvmBuilder.br(&ir, &bst, to: lc)
        LlvmBuilder.label(&ir, &bst, le)
        LlvmBuilder.load(&ir, &bst, sSlot, LlvmTy.userObject)
    }
    /// Lowers `for x in col` for indexed collections (`Array`, `String`, `EAllCases`) having `count()` + `subscript_get(i)`.
    pub static fun lowerIndexedForIn(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, colVal: LlvmVal, colPref: u64, varTok: u32, lvars: inout Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>, outLabels: inout Span<u32>, outRegs: inout Span<u32>) -> bool {
        if colPref == 0 { return false }
        var cntKey: u64 = LlvmCollections.hashSuffix(colPref, b"count")
        var cntSym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], cntKey)
        if cntSym == 0xFFFF_FFFF { cntKey = LlvmCollections.hashSuffix(colPref, b"count_ov9b1")
            cntSym = SemaTable.lookup(syms, symbolCount: bst[25], cntKey) }
        let subKey: u64 = LlvmCollections.hashSuffix(colPref, b"subscript_get")
        let subSym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], subKey)
        if cntSym == 0xFFFF_FFFF || subSym == 0xFFFF_FFFF { return false }
        let cntRecv: LlvmVal = LlvmTy.fromSema(SemaTable.symbolParameterType(syms, cntSym, 0)).id == 6 ? LlvmObjOps.ensureObjPtr(colVal, &ir, &bst) : colVal
        var ar = Span<u32>(stack: 1)
        var at = Span<u32>(stack: 1)
        ar[0] = cntRecv.reg
        at[0] = cntRecv.ty.id
        let lenV: LlvmVal = LlvmCollections.callHash(cntKey, ar, at, argc: 1, retTy: LlvmTy.i64, &ir, &bst, &cpool)
        let iSlot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.i64)
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0), into: iSlot, ty: LlvmTy.i64)
        let lc: u32 = LlvmBuilder.nextLabel(&bst)
        let lb: u32 = LlvmBuilder.nextLabel(&bst)
        let ls: u32 = LlvmBuilder.nextLabel(&bst)
        let le: u32 = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.br(&ir, &bst, to: lc)
        LlvmBuilder.label(&ir, &bst, lc)
        let iv: LlvmVal = LlvmBuilder.load(&ir, &bst, iSlot, LlvmTy.i64)
        LlvmBuilder.conditionBranch(&ir, &bst, LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpUlt, iv, lenV), thenL: lb, elseL: le)
        LlvmBuilder.pushLoop(&bst, contL: ls, endL: le)
        LlvmBuilder.label(&ir, &bst, lb)
        if colPref == LlvmCollections.arrayPrefixHash() && bst.count >= 219 && bst[216] == colVal.reg && bst[218] >= 1 && bst[218] <= 64 {
            let eSlot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.userObject)
            LlvmBuilder.store(&ir, &bst, LlvmArrayMw.emitGet(arrPtr: cntRecv, idx: iv, words: bst[218], &ir, &bst, &cpool), into: eSlot, ty: LlvmTy.userObject)
            LlvmObjOps.lvarBindOwner(src, tokens, varTok, eSlot, valueType: LlvmTy.userObject, ownerToken: bst[217], &lvars, &bst)
        } else {
            let elemV: LlvmVal = LlvmCollections.emitSubscriptGet(syms, ownerPref: colPref, base: colVal, idx: iv, &ir, &bst, &cpool)
            let elemOwner: u32 = (SemaTable.symbolFileIdentifier(syms, subSym) == bst[78]) ? SemaTable.symbolConstReturnOwnerToken(syms, subSym) : 0xFFFF_FFFF
            LlvmObjOps.lvarBindSSAOwner(src, tokens, varTok, elemV, ownerToken: elemOwner, &lvars, &bst)
        }
        outLabels[0] = lc
        outLabels[1] = ls
        outLabels[2] = le
        outRegs[0] = iSlot.reg
        outRegs[1] = iv.reg
        true
    }
    /// Resolves effective struct ctor `nameToken`, handling `.()` (`callee == 0`) and bracket `[T](...)` / `[K: V](...)`.
    pub static fun effectiveCtorToken(_ ast: Span<u32>, calleeN: u32, _ bst: Span<u32>) -> u32 {
        if calleeN == 0 { return bst.count >= 22 ? bst[21] : 0xFFFF_FFFF }
        if AstArena.nodeKind(ast, calleeN) == AstKind.ident {
            let ax: u32 = AstArena.nodeAux(ast, calleeN)
            if ax == 2 { return LlvmCollections.synthArrayOwner() }
            if ax == 3 { return LlvmCollections.synthDictOwner() }
        }
        AstArena.nodeToken(ast, calleeN)
    }
    /// Returns `1` for 1-arg unlabeled `Array(src)`, `2` for `String(src)`, `0` otherwise.
    pub static fun convCtorKind(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, nameToken: u32, argOff: usize, argc: usize) -> u32 {
        if argc != 1 || argOff >= extra.count || (nameToken as usize) >= tokens.count || AstArena.nodeToken(ast, extra[argOff]) != 0 { return 0 }
        let tok: u64 = tokens[nameToken as usize]
        if AstArena.tokenIsWord(src, tok, 0x7961727241, len: 5) { return 1 }
        AstArena.tokenIsWord(src, tok, 0x676E69727453, len: 6) ? 2 : 0
    }
    /// Lowers 1-arg `Array(src)` (`kind == 1`) or `String(a1)` (`kind == 2`) from pre-evaluated `srcVal`.
    pub static fun emitConvCtor(_ syms: Span<u64>, kind: u32, srcVal: LlvmVal, srcPref: u64, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        if kind == 2 { return LlvmCollections.emitStringFromArray(syms, arrVal: srcVal, &ir, &bst, &cpool) }
        let slot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.userObject)
        LlvmBuilder.store(&ir, &bst, LlvmCollections.emitArrayEmpty(&ir, &bst, &cpool), into: slot, ty: LlvmTy.userObject)
        LlvmCollections.emitAppendSpread(syms, arrSlot: slot, srcVal: srcVal, srcPref: srcPref, &ir, &bst, &cpool)
        LlvmBuilder.load(&ir, &bst, slot, LlvmTy.userObject)
    }
    /// Returns `true` when `sv.hash(&hasher)` is a generic primitive hash call.
    pub static fun isPrimHashCall(_ src: Span<u8>, _ tokens: Span<u64>, sv: LlvmVal, nameToken: u32, argc: usize) -> bool {
        argc == 1 && sv.ty.id != 13 && sv.ty.id != 6 && sv.ty.id != 0 && (nameToken as usize) < tokens.count
            && AstArena.tokenIsWord(src, tokens[nameToken as usize], 0x68736168, len: 4)
    }
    /// Evaluates `bn[idx]` using direct local slot pointer when `bn` is a struct ident (zero 512B copy).
    pub static fun lowerSubscriptExpr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, bn: u32, iv: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        if AstArena.nodeKind(ast, bn) == AstKind.ident {
            let btok: u32 = AstArena.nodeToken(ast, bn)
            let lv: LlvmVal = LlvmExprP1.lvarFind(src, tokens, btok, lvars, bst)
            if lv.ty.id == 13 || lv.ty.id == 6 {
                let ot: u32 = LlvmObjOps.lvarOwner(src, tokens, btok, lvars, bst)
                let basePtr: LlvmVal = (lv.ty.id == 6 || (lv.reg & 0xFFFF_0000) == 0) ? LlvmVal(reg: lv.reg & 0xFFFF, ty: LlvmTy.pointerType) : LlvmObjOps.ensureObjPtr(LlvmVal(reg: lv.reg & 0xFFFF, ty: LlvmTy.userObject), &ir, &bst)
                var mw = Span<u32>(stack: 3)
                if LlvmArrayMw.arrayStructElemInfo(src, tokens, syms, symCount: bst[25], ownerTok: ot, &mw) { return LlvmArrayMw.emitGet(arrPtr: basePtr, idx: iv, words: mw[1], &ir, &bst, &cpool) }
                if (lv.ty.id == 13 && (lv.reg & 0xFFFF_0000) == 0) || lv.ty.id == 6 {
                    let pref: u64 = LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: bn, depth: 0)
                    if pref != 0 { return LlvmCollections.unpackGenericFloat(LlvmCollections.emitSubscriptGet(syms, ownerPref: pref, base: basePtr, idx: iv, &ir, &bst, &cpool), floatTyId: LlvmCollections.genericFloatElemTy(src, tokens, ownerTok: ot), &ir, &bst) }
                }
            }
        }
        LlvmVal(reg: 0, ty: LlvmTy.voidType)
    }
}
