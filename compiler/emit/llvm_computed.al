/// Family 1 computed-property lowering (Slice P2b).
///
/// Accessors are always registered as overloads of the property name (`Owner__name_ovXXX`), never under the plain
/// `Owner.name` key: the getter as `name(self) -> T` (`name() -> T` when `static`), the setter as
/// `name(mut self, _ newValue: T)`. A method of the same name therefore keeps its own symbol (as in Stage-0 and
/// Swift). Calls go through the hashed-callee encoding so the binary and text IR paths resolve them like overloads.
proven mod compiler.emit.llvm_computed

use compiler.abi.wire
use compiler.ast.arena
use compiler.emit.llvm_builder
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_obj
use compiler.sema.symbols

/// Getter / setter resolution and call emission for computed properties.
pub struct LlvmComputedOps {
    /// Returns the symbol index of the computed getter registered under `key`, or `0xFFFF_FFFF`.
    pub static fun getterSymbol(_ syms: Span<u64>, symbolCount: u32, key: u64) -> u32 {
        let s: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, key)
        SemaTable.symbolIsComputedGetter(syms, s) ? s : 0xFFFF_FFFF
    }

    /// Returns the symbol key of the getter overload (`pCount` `1`, or `0` for a `static var`).
    pub static fun getterKey(_ src: Span<u8>, _ tokens: Span<u64>, ownerPrefix: u64, nameToken: u32, isStatic: bool) -> u64 {
        SemaTable.overloadQualHash(src, tokens, ownerPrefix: ownerPrefix, nameToken: nameToken, pCount: isStatic ? 0 : 1, allLblHash: 0)
    }

    /// Returns the symbol key of the setter overload for the property whose owner prefix is `ownerPrefix`.
    pub static fun setterKey(_ src: Span<u8>, _ tokens: Span<u64>, ownerPrefix: u64, nameToken: u32) -> u64 {
        SemaTable.overloadQualHash(src, tokens, ownerPrefix: ownerPrefix, nameToken: nameToken, pCount: 2, allLblHash: 0)
    }

    /// Emits a direct call to the function registered under symbol `key` (hashed-callee encoding).
    pub static fun hashedCall(
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>, key: u64,
        _ args: Span<u32>, _ types: Span<u32>, argc: usize, returnType: LlvmTy
    ) -> LlvmVal {
        let ot: u32 = Wire.calleeTag() | ((key & Wire.calleeKeyMask()) as u32)
        let nt = ((key >> 16) & 0xFFFF_FFFF) as u32
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: ot, nameToken: nt, args, types, argc: argc, returnType: returnType)
    }

    /// Calls getter `sym` (key `key`) on receiver `recv`, loading it first when it is a pointer (`mut self`, slot).
    pub static fun emitGetter(
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>, _ syms: Span<u64>, sym: u32, key: u64, recv: LlvmVal
    ) -> LlvmVal {
        let recvTy = LlvmTy.fromSema(SemaTable.symbolParameterType(syms, sym, 0))
        var value: LlvmVal = recv
        if recv.ty.id == 6 && recvTy.id != 6 {
            value = LlvmBuilder.load(&ir, &bst, recv, recvTy)
        } else if recvTy.id == 6 && recv.ty.id == 13 {
            let tmp: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.userObject())
            LlvmBuilder.store(&ir, &bst, recv, into: tmp, ty: LlvmTy.userObject())
            value = tmp
        }
        var ar = Span<u32>(stack: 1)
        var at = Span<u32>(stack: 1)
        ar[0] = value.reg
        at[0] = value.ty.id
        let rty = LlvmTy.fromSema(SemaTable.symbolReturnType(syms, sym))
        let effTy: LlvmTy = rty.id == 13 ? LlvmTy.fromIdentifier(SemaTable.symbolCompactReturnTyId(syms, symCount: bst[25], sym)) : rty
        LlvmObjOps.unpackCompactToObj(&ir, &bst, LlvmComputedOps.hashedCall(&ir, &bst, &cpool, key: key, ar, at, argc: 1, returnType: effTy))
    }

    /// Calls the receiver-less getter of a `static var` (symbol `sym`, key `key`).
    pub static fun emitStaticGetter(ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>, _ syms: Span<u64>, sym: u32, key: u64) -> LlvmVal {
        var ar = Span<u32>(stack: 1)
        var at = Span<u32>(stack: 1)
        let rty = LlvmTy.fromSema(SemaTable.symbolReturnType(syms, sym))
        let effTy: LlvmTy = rty.id == 13 ? LlvmTy.fromIdentifier(SemaTable.symbolCompactReturnTyId(syms, symCount: bst[25], sym)) : rty
        LlvmObjOps.unpackCompactToObj(&ir, &bst, LlvmComputedOps.hashedCall(&ir, &bst, &cpool, key: key, ar, at, argc: 0, returnType: effTy))
    }

    /// Calls setter `setSym` (key `setKey`) with the receiver pointer `ptr` and the new value `v`.
    pub static fun emitSetter(
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>, _ syms: Span<u64>, setSym: u32, setKey: u64,
        ptr: LlvmVal, v: LlvmVal
    ) {
        let vTy = LlvmTy.fromSema(SemaTable.symbolParameterType(syms, setSym, 1))
        let nv: LlvmVal = LlvmBuilder.coerce(&ir, &bst, v, to: vTy)
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        ar[0] = ptr.reg
        at[0] = LlvmTy.pointerType().id
        ar[1] = nv.reg
        at[1] = nv.ty.id
        let _r: LlvmVal = LlvmComputedOps.hashedCall(&ir, &bst, &cpool, key: setKey, ar, at, argc: 2, returnType: LlvmTy.voidType())
    }

    /// Calls a zero-arg `static let` constant registered under `key` via hashed-callee dispatch (cross-module safe).
    pub static fun emitHashedConst(ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>, _ syms: Span<u64>, sym: u32, key: u64) -> LlvmVal {
        var ar = Span<u32>(stack: 1)
        var at = Span<u32>(stack: 1)
        let rty = LlvmTy.fromSema(SemaTable.symbolReturnType(syms, sym))
        let effTy: LlvmTy = rty.id == 13 ? LlvmTy.fromIdentifier(SemaTable.symbolCompactReturnTyId(syms, symCount: bst[25], sym)) : rty
        LlvmObjOps.unpackCompactToObj(&ir, &bst, LlvmComputedOps.hashedCall(&ir, &bst, &cpool, key: key, ar, at, argc: 0, returnType: effTy))
    }

    /// Calls a binary struct operator (`opH`) via hashed-callee dispatch when no local owner token exists.
    pub static fun emitHashedStructOp(
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>, _ syms: Span<u64>,
        opH: u64, opCode: u32, first: LlvmVal, second: LlvmVal, negate: bool
    ) -> LlvmVal {
        let s: u32 = SemaTable.lookup(syms, symbolCount: bst[25], opH)
        let rty: LlvmTy = s != 0xFFFF_FFFF
        ? LlvmTy.fromSema(SemaTable.symbolReturnType(syms, s))
        : (opCode <= 2 ? LlvmTy.i1() : LlvmTy.userObject())
        let effTy: LlvmTy = (s != 0xFFFF_FFFF && rty.id == 13) ? LlvmTy.fromIdentifier(SemaTable.symbolCompactReturnTyId(syms, symCount: bst[25], s)) : rty
        let fVal: LlvmVal = (s != 0xFFFF_FFFF && LlvmTy.fromSema(SemaTable.symbolParameterType(syms, s, 0)).id == 6) ? LlvmObjOps.ensureObjPtr(first, &ir, &bst) : first
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        ar[0] = fVal.reg
        at[0] = fVal.ty.id
        ar[1] = second.reg
        at[1] = second.ty.id
        let res: LlvmVal = LlvmObjOps.unpackCompactToObj(&ir, &bst, LlvmComputedOps.hashedCall(&ir, &bst, &cpool, key: opH, ar, at, argc: 2, returnType: effTy))
        if !negate {
            return res
        }
        let bres: LlvmVal = LlvmBuilder.coerce(&ir, &bst, res, to: LlvmTy.i1())
        LlvmBuilder.binop(&ir, &bst, LlvmOp.bitXor(), bres, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1(), 1))
    }

    /// Returns `true` iff `tyId` is a built-in nominal IR struct (`LlvmTy`=10, `LlvmOp`=11, `LlvmVal`=12).
    pub static fun isNominalIrTy(_ tyId: u32) -> bool { tyId >= 10 && tyId <= 12 }

    /// Returns `true` iff AST binary operator token `op` is a comparison (`==`, `!=`, `<`, `<=`, `>`, `>=`).
    pub static fun isComparisonOp(_ op: u32) -> bool {
        op == 48 || op == 49 || op == 45 || op == 50 || op == 46 || op == 51
    }

    /// Saves `(bst[21], bst[239], bst[240])` into `saved[0..3]` and pushes `ownerTok` or 64-bit `ownerPref`.
    pub static fun pushExpectedOwner(ownerTok: u32, ownerPref: u64, saved: inout Span<u32>, bst: inout Span<u32>) {
        saved[0] = bst.count >= 22 ? bst[21] : 0xFFFF_FFFF
        saved[1] = bst.count >= 241 ? bst[239] : 0
        saved[2] = bst.count >= 241 ? bst[240] : 0
        if bst.count < 22 {
            return
        }
        if ownerTok != 0xFFFF_FFFF {
            bst[21] = ownerTok
            if bst.count >= 241 {
                bst[239] = 0
                bst[240] = 0
            }
            return
        }
        if ownerPref != 0 && bst.count >= 241 {
            bst[21] = 0xFFFF_FFFF
            bst[239] = (ownerPref & 0xFFFF_FFFF) as u32
            bst[240] = (ownerPref >> 32) as u32
        }
    }

    /// Pushes parameter owner token (same-file) or 64-bit owner prefix (cross-module) for call-argument leading-dot sugar.
    pub static fun pushCallArgOwner(_ syms: Span<u64>, symIdx: u32, argIdx: usize, saved: inout Span<u32>, bst: inout Span<u32>) {
        let fnKey: u64 = (bst.count >= 22 && symIdx != 0xFFFF_FFFF) ? SemaTable.symbolKey(syms, symIdx) : 0
        let epSym: u32 = fnKey != 0 ? SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.paramEnumPrefixKey(fnKey, argIdx)) : 0xFFFF_FFFF
        let sameFile: bool = epSym != 0xFFFF_FFFF && SemaTable.symbolFileIdentifier(syms, epSym) == bst[78]
        let ot: u32 = sameFile ? SemaTable.symbolOwnerToken(syms, epSym) : 0xFFFF_FFFF
        let pref: u64 = (epSym != 0xFFFF_FFFF && !sameFile) ? SemaTable.symbolPackedWord(syms, epSym) : 0
        LlvmComputedOps.pushExpectedOwner(ownerTok: ot, ownerPref: pref, &saved, &bst)
    }

    /// Emits branchless word-wise bitwise equality (`xor`/`or`/`icmp eq/ne`) for a 1..8 word POD struct (ZERO branches, ZERO call!).
    pub static fun emitBranchlessPodEq(
        l: LlvmVal, r: LlvmVal, wordCount: u32, negate: bool, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let lv: LlvmVal = l.ty.id == 6 ? LlvmBuilder.load(&ir, &bst, l, LlvmTy.userObject()) : l
        let rv: LlvmVal = r.ty.id == 6 ? LlvmBuilder.load(&ir, &bst, r, LlvmTy.userObject()) : r
        let cmpOp: LlvmOp = negate ? LlvmOp.icmpNotEquals() : LlvmOp.icmpEquals()
        if wordCount <= 1 {
            let l0: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, lv, fieldIndex: 0, fieldType: LlvmTy.i64())
            let r0: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, rv, fieldIndex: 0, fieldType: LlvmTy.i64())
            return LlvmBuilder.icmp(&ir, &bst, cmpOp, l0, r0)
        }
        var acc: LlvmVal = LlvmBuilder.binop(
            &ir, &bst, LlvmOp.bitXor(),
            LlvmObjOps.objectGet(&ir, &bst, lv, fieldIndex: 0, fieldType: LlvmTy.i64()),
            LlvmObjOps.objectGet(&ir, &bst, rv, fieldIndex: 0, fieldType: LlvmTy.i64())
        )
        let lim = (wordCount <= 8 ? wordCount : 8) as usize
        for k in 1..lim {
            let diff: LlvmVal = LlvmBuilder.binop(
                &ir, &bst, LlvmOp.bitXor(),
                LlvmObjOps.objectGet(&ir, &bst, lv, fieldIndex: k as u32, fieldType: LlvmTy.i64()),
                LlvmObjOps.objectGet(&ir, &bst, rv, fieldIndex: k as u32, fieldType: LlvmTy.i64())
            )
            acc = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitOr(), acc, diff)
        }
        LlvmBuilder.icmp(&ir, &bst, cmpOp, acc, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 0))
    }

    /// Opportunistically emits branchless POD `==`/`!=` whenever no MANUAL `operator ==` exists
    /// (`opSym == 0xFFFF_FFFF` OR auto-synthesized by `ValueDeriveSynth`) and the struct carries `Wire.symPodEqHashBit()`.
    pub static fun tryEmitOpportunisticPodEq(
        _ syms: Span<u64>, ownerPref: u64, opH: u64, op: u32, l: LlvmVal, r: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        if (op != 48 && op != 49) || ownerPref == 0 {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let opSym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], opH)
        if opSym != 0xFFFF_FFFF && !SemaTable.symbolIsSynthEq(syms, opSym) {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let w: u32 = SemaTable.podWordCountByPrefix(syms, symCount: bst[25], ownerPrefHash: ownerPref)
        w >= 1 ? LlvmComputedOps.emitBranchlessPodEq(l: l, r: r, wordCount: w, negate: op == 49, &ir, &bst) : LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }

    /// Opportunistically hashes a 1..8 word POD struct directly from registers via `Hasher.combineU64` (zero 512B stack spill!).
    pub static fun emitOpportunisticPodHash(
        hasherPtr: LlvmVal, val: LlvmVal, wordCount: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let obj: LlvmVal = val.ty.id == 6 ? LlvmBuilder.load(&ir, &bst, val, LlvmTy.userObject()) : val
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        ar[0] = hasherPtr.reg
        at[0] = LlvmTy.pointerType().id
        at[1] = LlvmTy.i64().id
        let lim = (wordCount <= 8 ? wordCount : 8) as usize
        for k in 0..lim {
            let wk: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, obj, fieldIndex: k as u32, fieldType: LlvmTy.i64())
            ar[1] = wk.reg
            let _h: LlvmVal = LlvmComputedOps.hashedCall(&ir, &bst, &cpool, key: 0x613C_7EDF_CDBB_28CA, ar, at, argc: 2, returnType: LlvmTy.voidType())
        }
        LlvmVal(reg: 0xFFFF_FFFF, ty: LlvmTy.voidType())
    }

    private static fun isOpportunisticCallEligible(_ syms: Span<u64>, symIdx: u32) -> bool {
        symIdx == 0xFFFF_FFFF || (SemaTable.symbolFlags(syms, symIdx) & 0x40) != 0 || SemaTable.symbolIsSynthHash(syms, symIdx)
    }

    /// Classifies an unresolved, field-only, or auto-synthesized instance call (`entity.id()` -> `1`, `pod.hash(into: &h)` -> `2`, else `0`).
    /// Always returns `0` when a real manual method symbol exists.
    pub static fun classifyOpportunisticCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, _ bst: Span<u32>,
        symIdx: u32, mtok: u32, argc: usize, recvPref: u64, meta: inout Span<u32>
    ) -> u32 {
        if !LlvmComputedOps.isOpportunisticCallEligible(syms, symIdx: symIdx) || recvPref == 0 || (mtok as usize) >= tokens.count {
            return 0
        }
        if argc == 0 && AstArena.tokenIsWord(src, tokens[mtok as usize], 0x6469, len: 2) {
            if !SemaTable.structHasW9BitByPrefix(syms, symCount: bst[25], ownerPrefHash: recvPref, bit: Wire.symIdentifiableBit()) {
                return 0
            }
            let fs: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHashFromPrefix(recvPref, src, tokens, nameToken: mtok))
            return (fs != 0xFFFF_FFFF && (SemaTable.symbolFlags(syms, fs) & 0x40) != 0) ? 1 : 0
        }
        if argc == 1 && AstArena.tokenIsWord(src, tokens[mtok as usize], 0x68736168, len: 4) {
            let w: u32 = SemaTable.podWordCountByPrefix(syms, symCount: bst[25], ownerPrefHash: recvPref)
            meta[0] = w
            return w >= 1 ? 2 : 0
        }
        0
    }

    /// Resolves the same-file return-owner token of a `static var` computed property (`Type.allCases` -> `TypeAllCases`).
    pub static fun staticGetterRetOwnerTok(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, _ bst: Span<u32>, ownerToken: u32, nameToken: u32
    ) -> u32 {
        let pref: u64 = SemaTable.ownerPrefixHash(src, tokens, ownerToken: ownerToken)
        if pref == 0 {
            return 0xFFFF_FFFF
        }
        let sg: u32 = LlvmComputedOps.getterSymbol(syms, symbolCount: bst[25], key: LlvmComputedOps.getterKey(src, tokens, ownerPrefix: pref, nameToken: nameToken, isStatic: true))
        (sg != 0xFFFF_FFFF && SemaTable.symbolFileIdentifier(syms, sg) == bst[78]) ? SemaTable.symbolConstReturnOwnerToken(syms, sg) : 0xFFFF_FFFF
    }

    /// Zero-cost `==` / `!=` comparison on single-word nominal IR types (`LlvmTy` / `LlvmOp`); returns void if inapplicable.
    pub static fun tryEmitNominalIrEq(op: u32, l: LlvmVal, r: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        if (op != 48 && op != 49) || (l.ty.id != 10 && l.ty.id != 11) || r.ty.id != l.ty.id {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let lf: LlvmVal = LlvmBuilder.getField(&ir, &bst, l, fieldIndex: 0, fieldType: LlvmTy.i32())
        let rf: LlvmVal = LlvmBuilder.getField(&ir, &bst, r, fieldIndex: 0, fieldType: LlvmTy.i32())
        LlvmBuilder.icmp(&ir, &bst, op == 48 ? LlvmOp.icmpEquals() : LlvmOp.icmpNotEquals(), lf, rf)
    }
}

test "LlvmComputedOps derives distinct instance getter, static getter, and setter overload keys" {
    let src: Span<u8> = "Box value"
    var toks = Span<u64>(stack: 2)
    toks[0] = ((25 as u64) << 56) | ((3 as u64) << 32) | 0
    toks[1] = ((25 as u64) << 56) | ((5 as u64) << 32) | 4
    let pref: u64 = SemaTable.ownerPrefixHash(src, toks, ownerToken: 0)
    let gInst: u64 = LlvmComputedOps.getterKey(src, toks, ownerPrefix: pref, nameToken: 1, isStatic: false)
    let gStat: u64 = LlvmComputedOps.getterKey(src, toks, ownerPrefix: pref, nameToken: 1, isStatic: true)
    let sKey: u64 = LlvmComputedOps.setterKey(src, toks, ownerPrefix: pref, nameToken: 1)
    expect(gInst != gStat && gInst != sKey && gStat != sKey)
}
