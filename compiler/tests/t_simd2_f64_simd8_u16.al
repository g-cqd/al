/// End-to-end verification for `Simd2<f64>` (`LlvmTy 50`) & `Simd8<u16>` (`LlvmTy 51`, BSOTA-11 `IDX-C4` / `t611`)
/// and Acyclic Kahn-SCC `lemma` DAG verification (`R2` / `t656`).
proven mod t_simd2_f64_simd8_u16

use compiler.emit.llvm_builder
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_rt_neon
use compiler.emit.llvm_simd_ops
use compiler.sema.intrinsic_registry
use compiler.verify.lemma_dag

/// Valid acyclic lemma chain (`lemmaTop -> lemmaMid -> lemmaBase`).
pub fun lemmaBase(_ x: i64) -> i64
spec { effects no_alloc, no_recursion } { x }

pub fun lemmaMid(_ x: i64) -> i64
spec { effects no_alloc, no_recursion } { lemmaBase(x) +% 1 }

pub fun lemmaTop(_ x: i64) -> i64
spec { effects no_alloc, no_recursion } { lemmaMid(x) +% 1 }

test "LlvmTy allocates non-colliding IDs 50 (Simd2<f64>) and 51 (Simd8<u16>) clear of regThrow(44) & obj1..4(45..48)" {
    expect(LlvmTy.simd2F64.id == 50 && LlvmTy.simd8U16.id == 51)
    expect(LlvmTy.fromSema(50).id == 50 && LlvmTy.fromSema(51).id == 51)
    expect(LlvmTy.regThrow.id == 44 && LlvmTy.obj1.id == 45 && LlvmTy.obj4.id == 48)
    expect(LlvmSimdOps.isSimdTy(LlvmTy.simd2F64) && LlvmSimdOps.isSimdTy(LlvmTy.simd8U16))
    expect(LlvmSimdOps.isSimdFloatTy(LlvmTy.simd2F64) && !LlvmSimdOps.isSimdFloatTy(LlvmTy.simd8U16))
}

test "LlvmSimdOps lowers Simd2<f64> float ops (+,-,*,/,unary -,v[i]) and Simd8<u16> int ops (+%,-%,*%,&,|,^,~,<<,>>,v[i])" {
    var ir = Span<u64>(stack: 256)
    var bst = Span<u32>(stack: 32)
    var cpool = Span<u32>(stack: 32)
    LlvmBuilder.initialize(&bst)
    let idx = LlvmVal(reg: 0x8009, ty: LlvmTy.i32)

    let dA = LlvmVal(reg: 0x8001, ty: LlvmTy.simd2F64)
    let dB = LlvmVal(reg: 0x8002, ty: LlvmTy.simd2F64)
    let dAdd: LlvmVal = LlvmSimdOps.tryEmitBinop(op: 52, l: dA, r: dB, &ir, &bst, &cpool)
    let dSub: LlvmVal = LlvmSimdOps.tryEmitBinop(op: 53, l: dA, r: dB, &ir, &bst, &cpool)
    let dMul: LlvmVal = LlvmSimdOps.tryEmitBinop(op: 54, l: dA, r: dB, &ir, &bst, &cpool)
    let dDiv: LlvmVal = LlvmSimdOps.tryEmitBinop(op: 55, l: dA, r: dB, &ir, &bst, &cpool)
    let dNeg: LlvmVal = LlvmSimdOps.tryEmitUnary(op: 53, sub: dA, &ir, &bst, &cpool)
    let dLane: LlvmVal = LlvmSimdOps.tryEmitIndex(vec: dA, idx: idx, &ir, &bst, &cpool)
    expect(dAdd.ty.id == 50 && dSub.ty.id == 50 && dMul.ty.id == 50 && dDiv.ty.id == 50 && dNeg.ty.id == 50)
    expect(dLane.ty.id == LlvmTy.f64.id)

    let hA = LlvmVal(reg: 0x8003, ty: LlvmTy.simd8U16)
    let hB = LlvmVal(reg: 0x8004, ty: LlvmTy.simd8U16)
    let hAdd: LlvmVal = LlvmSimdOps.tryEmitBinop(op: 57, l: hA, r: hB, &ir, &bst, &cpool)
    let hSub: LlvmVal = LlvmSimdOps.tryEmitBinop(op: 58, l: hA, r: hB, &ir, &bst, &cpool)
    let hMul: LlvmVal = LlvmSimdOps.tryEmitBinop(op: 59, l: hA, r: hB, &ir, &bst, &cpool)
    let hAnd: LlvmVal = LlvmSimdOps.tryEmitBinop(op: 65, l: hA, r: hB, &ir, &bst, &cpool)
    let hOr: LlvmVal = LlvmSimdOps.tryEmitBinop(op: 67, l: hA, r: hB, &ir, &bst, &cpool)
    let hXor: LlvmVal = LlvmSimdOps.tryEmitBinop(op: 69, l: hA, r: hB, &ir, &bst, &cpool)
    let hShl: LlvmVal = LlvmSimdOps.tryEmitBinop(op: 90, l: hA, r: idx, &ir, &bst, &cpool)
    let hShr: LlvmVal = LlvmSimdOps.tryEmitBinop(op: 91, l: hA, r: idx, &ir, &bst, &cpool)
    let hNot: LlvmVal = LlvmSimdOps.tryEmitUnary(op: 70, sub: hA, &ir, &bst, &cpool)
    let hLane: LlvmVal = LlvmSimdOps.tryEmitIndex(vec: hA, idx: idx, &ir, &bst, &cpool)
    expect(hAdd.ty.id == 51 && hSub.ty.id == 51 && hMul.ty.id == 51 && hAnd.ty.id == 51 && hOr.ty.id == 51)
    expect(hXor.ty.id == 51 && hShl.ty.id == 51 && hShr.ty.id == 51 && hNot.ty.id == 51 && hLane.ty.id == LlvmTy.i16.id)
}

test "IntrinsicRegistry resolves Simd2<f64> (mul/div) and Simd8<u16> (make/splat/lane/add/sub/mul/and/or/xor) & LlvmRtNeon emits helpers" {
    let dMul: u64 = IntrinsicRegistry.lookupBytes(IntrinsicRegistry.ownerSimd2(), b"mul", nameOff: 0, nameLen: 3)
    let dDiv: u64 = IntrinsicRegistry.lookupBytes(IntrinsicRegistry.ownerSimd2(), b"div", nameOff: 0, nameLen: 3)
    expect(dMul != 0 && IntrinsicRegistry.descMinArity(dMul) == 1 && dDiv != 0 && IntrinsicRegistry.descMinArity(dDiv) == 1)

    let s8Make: u64 = IntrinsicRegistry.lookupBytes(IntrinsicRegistry.ownerSimd8(), b"make", nameOff: 0, nameLen: 4)
    let s8Splat: u64 = IntrinsicRegistry.lookupBytes(IntrinsicRegistry.ownerSimd8(), b"splat", nameOff: 0, nameLen: 5)
    let s8Lane: u64 = IntrinsicRegistry.lookupBytes(IntrinsicRegistry.ownerSimd8(), b"lane", nameOff: 0, nameLen: 4)
    let s8Xor: u64 = IntrinsicRegistry.lookupBytes(IntrinsicRegistry.ownerSimd8(), b"xor", nameOff: 0, nameLen: 3)
    expect(s8Make != 0 && IntrinsicRegistry.descMinArity(s8Make) == 8 && IntrinsicRegistry.descMaxArity(s8Make) == 8)
    expect(s8Splat != 0 && s8Lane != 0 && s8Xor != 0)
    expect(IntrinsicRegistry.isClosedIntrinsicOwner(IntrinsicRegistry.ownerSimd8()))

    let ms: Span<u8> = b"sqrt64 f16BitsToF32"
    var mt = Span<u64>(stack: 8)
    var msc = Span<u8>(stack: 8)
    let mtn: usize = lexTokenize(ms, &mt, &msc)
    expect(mtn >= 2 && LlvmRtNeon.mathTypeId(ms, mt[0..mtn], mtok: 0, isRet: true) == 19)
    expect(LlvmRtNeon.mathTypeId(ms, mt[0..mtn], mtok: 1, isRet: false) == 3)
    expect(lemmaTop(40) == 42)
}

test "Live surface-syntax Simd2<f64> (<2 x double>) and Simd8<u16> (<8 x i16>) make/splat/ops/subscripts (t668)" {
    let a: Simd2<f64> = Simd2<f64>.make(1.5, 2.5)
    let b: Simd2<f64> = a * a + a
    let c: Simd2<f64> = Simd2<f64>.splat(2.0)
    let d: Simd2<f64> = (b - a) / c
    let neg: Simd2<f64> = -a
    expect(b[0] == 3.75 && b[1] == 8.75)
    expect(d[0] == 1.125 && d[1] == 3.125)
    expect(neg[0] == -1.5 && neg[1] == -2.5)

    let v: Simd8<u16> = Simd8<u16>.splat(7)
    let w: Simd8<u16> = v +% v
    let m: Simd8<u16> = Simd8<u16>.make(1, 2, 3, 4, 5, 6, 7, 8)
    let sum: Simd8<u16> = m +% w
    let diff: Simd8<u16> = sum -% m
    let prod: Simd8<u16> = m *% v
    let xored: Simd8<u16> = (m ^ v) ^ v
    expect(w[0] == 14 && w[7] == 14)
    expect(sum[0] == 15 && sum[7] == 22)
    expect(diff[3] == 14 && prod[5] == 42 && xored[2] == 3)

    // Verify Simd2<f64> & Simd8<u16> method dispatch (.add/.sub/.mul/.div/.and/.or/.xor/.lane) alongside operators (`t676`)
    let dm: Simd2<f64> = a.mul(c).add(a).sub(c).div(c)
    expect(dm.lane(0) == 1.25 && dm.lane(1) == 2.75)
    let sm: Simd8<u16> = m.add(v).sub(v).mul(v).xor(v).xor(v)
    let sa: Simd8<u16> = m.and(v).or(v)
    expect(sm.lane(0) == 7 && sm.lane(7) == 56 && sa.lane(0) == 7)
}
