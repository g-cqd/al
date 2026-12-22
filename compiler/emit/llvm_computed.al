/// Family 1 computed-property lowering (Slice P2b).
///
/// Accessors are always registered as overloads of the property name (`Owner__name_ovXXX`), never under the plain
/// `Owner.name` key: the getter as `name(self) -> T` (`name() -> T` when `static`), the setter as
/// `name(mut self, _ newValue: T)`. A method of the same name therefore keeps its own symbol (as in Stage-0 and
/// Swift). Calls go through the hashed-callee encoding so the binary and text IR paths resolve them like overloads.
proven mod compiler.emit.llvm_computed

use compiler.abi.wire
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
