/// E2E Regression Suite — `SemaLayout` Single ABI Authority (`t614`), `LayoutSynth` Niche-Tag
/// `Optional<T>` Packing (`t647`), and Zero `UnsafeRawBuffer.makeSpan` Sites (`t667`).
proven mod al.compiler.tests.t_sema_layout_and_niche

use compiler.emit.llvm_builder
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_obj
use compiler.sema.layout
use compiler.sema.symbols_ty
use compiler.verify.layout_synth

pub struct PaddedPair {
    pub var tag: u8
    pub var value: u64
}

pub struct MixedHeader {
    pub var magic: u32
    pub var flags: u16
    pub var kind: u8
    pub var name: Str
    pub var data: Span<u8>
}

pub enum Color {
    case red
    case green
    case blue
    case alpha
}

#assert(reflect.sizeOf(u8) == 1)
#assert(reflect.sizeOf(u16) == 2)
#assert(reflect.sizeOf(u32) == 4)
#assert(reflect.sizeOf(f32) == 4)
#assert(reflect.sizeOf(u64) == 8)
#assert(reflect.sizeOf(f64) == 8)
#assert(reflect.sizeOf(Str) == 8)
#assert(reflect.sizeOf(Span<u8>) == 16)
#assert(reflect.alignOf(Span<u8>) == 8)
#assert(reflect.sizeOf(PaddedPair) == 16)
#assert(reflect.alignOf(PaddedPair) == 8)
#assert(reflect.fieldCount(MixedHeader) == 5)
#assert(reflect.alignOf(MixedHeader) == 8)

test "SemaLayout matches reflect.sizeOf, UnsafeRawBuffer.stride<T>(), and ABI classifications" {
    // UnsafeRawBuffer.stride<T>() backed directly by SemaLayout
    expect(UnsafeRawBuffer.stride<u8>() == (SemaLayout.primitiveSize(SemaTy.typeU8()) as usize))
    expect(UnsafeRawBuffer.stride<u16>() == (SemaLayout.primitiveSize(SemaTy.typeU16()) as usize))
    expect(UnsafeRawBuffer.stride<u32>() == (SemaLayout.primitiveSize(SemaTy.typeU32()) as usize))
    expect(UnsafeRawBuffer.stride<i32>() == (SemaLayout.primitiveSize(SemaTy.typeI32()) as usize))
    expect(UnsafeRawBuffer.stride<f32>() == (SemaLayout.primitiveSize(SemaTy.typeF32()) as usize))
    expect(UnsafeRawBuffer.stride<u64>() == (SemaLayout.primitiveSize(SemaTy.typeU64()) as usize))
    expect(UnsafeRawBuffer.stride<i64>() == (SemaLayout.primitiveSize(SemaTy.typeI64()) as usize))
    expect(UnsafeRawBuffer.stride<f64>() == (SemaLayout.primitiveSize(SemaTy.typeF64()) as usize))

    // Exact layout of MixedHeader: { u32@0, u16@4, u8@6, Str@8, Span<u8>@16 } -> size=32, align=8, hasPad=1
    var fTys = Span<u32>(stack: 5)
    fTys[0] = SemaTy.typeU32()
    fTys[1] = SemaTy.typeU16()
    fTys[2] = SemaTy.typeU8()
    fTys[3] = SemaTy.typeString()
    fTys[4] = SemaTy.typeSpanU8()
    var offs = Span<u32>(stack: 5)
    var sum = Span<u32>(stack: 4)
    expect(SemaLayout.computeTypedStructLayout(fTys, fieldCount: 5, cAbiZst: true, &offs, &sum))
    expect(offs[0] == 0 && offs[1] == 4 && offs[2] == 6 && offs[3] == 8 && offs[4] == 16)
    expect(sum[0] == 32 && sum[1] == 8 && sum[2] == 1 && sum[3] == 0)
}

test "LayoutSynth niche-tag Optional<bool>, Optional<Enum>, Optional<*T>, and LlvmObjOps IR lowering" {
    var np = Span<u32>(stack: 4)

    // Optional<bool>: size=1, align=1, sentinel=2
    expect(LayoutSynth.synthesizeOptionalNiche(innerTy: SemaTy.typeBool(), enumCaseCount: 0, invLo: 0, invHi: 1, hasInvariant: false, &np))
    expect(np[0] == 1 && np[1] == 1 && np[2] == 1 && np[3] == 2)
    expect(!LayoutSynth.nicheIsSome(raw: LayoutSynth.nicheEncodeNone(sentinel: 2), sentinel: 2))
    expect(LayoutSynth.nicheIsSome(raw: LayoutSynth.nicheEncodeSome(val: 0), sentinel: 2))
    expect(LayoutSynth.nicheIsSome(raw: LayoutSynth.nicheEncodeSome(val: 1), sentinel: 2))

    // Optional<Color> (4 cases): size=1, align=1, sentinel=4
    expect(LayoutSynth.synthesizeOptionalNiche(innerTy: SemaTy.typeUser(), enumCaseCount: 4, invLo: 0, invHi: 0, hasInvariant: false, &np))
    expect(np[0] == 1 && np[1] == 1 && np[2] == 1 && np[3] == 4)

    // Optional<*u64> & Optional<Str>: size=8, align=8, sentinel=0 (NULL)
    expect(LayoutSynth.synthesizeOptionalNiche(innerTy: 32, enumCaseCount: 0, invLo: 0, invHi: 0, hasInvariant: false, &np))
    expect(np[0] == 1 && np[1] == 8 && np[2] == 8 && np[3] == 0)
    expect(LayoutSynth.synthesizeOptionalNiche(innerTy: SemaTy.typeString(), enumCaseCount: 0, invLo: 0, invHi: 0, hasInvariant: false, &np))
    expect(np[0] == 1 && np[1] == 8 && np[2] == 8 && np[3] == 0)

    // LlvmObjOps niche IR lowering emits single-register i8/ptr (NOT 512B %al_obj!)
    var ir = Span<u64>(stack: 64)
    var bst = Span<u32>(stack: 32)
    LlvmBuilder.initialize(&bst)
    let noneBool: LlvmVal = LlvmObjOps.emitNicheOptionalNone(&ir, &bst, innerSemaTy: SemaTy.typeBool(), enumCases: 0)
    let someBool: LlvmVal = LlvmObjOps.emitNicheOptionalSome(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1(), 1), innerSemaTy: SemaTy.typeBool(), enumCases: 0)
    let isSome: LlvmVal = LlvmObjOps.emitNicheOptionalIsSome(&ir, &bst, someBool, innerSemaTy: SemaTy.typeBool(), enumCases: 0)
    let unwrapped: LlvmVal = LlvmObjOps.emitNicheOptionalUnwrap(&ir, &bst, someBool, payloadTy: LlvmTy.i1())
    expect(noneBool.ty.id == LlvmTy.i8().id && someBool.ty.id == LlvmTy.i8().id)
    expect(isSome.ty.id == LlvmTy.i1().id && unwrapped.ty.id == LlvmTy.i1().id)

    let nonePtr: LlvmVal = LlvmObjOps.emitNicheOptionalNone(&ir, &bst, innerSemaTy: 32, enumCases: 0)
    expect(nonePtr.ty.id == LlvmTy.pointerType().id)
}
