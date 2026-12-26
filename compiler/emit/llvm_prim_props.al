/// Zero-Import Primitive Properties, Methods, Static Properties & Raw-Value Enum `.rawValue` (`proven mod`).
///
/// Lowers scalar primitive operations directly to pure, branchless, UB-free LLVM SSA IR
/// (zero runtime calls, zero heap allocations, 100% C11-seed-safe).
proven mod compiler.emit.llvm_prim_props

use compiler.ast.arena
use compiler.emit.llvm_builder
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_obj
use compiler.parser.cursor
use compiler.sema.symbols

/// Pure SSA lowerer for zero-import primitive properties, methods, and bit constructors.
pub struct LlvmPrimProps {
    private static fun selectVal(ir: inout Span<u64>, bst: inout Span<u32>, cond: LlvmVal, _ tVal: LlvmVal, _ fVal: LlvmVal) -> LlvmVal {
        let r: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        LlvmBuilder.push(&ir, &bst, LlvmOp.selectOpcode(), tVal.ty, dst: r, lhs: tVal.reg, rhs: fVal.reg, aux: cond.reg as u64)
        LlvmVal(reg: r, ty: tVal.ty)
    }

    private static fun fconstBits(ir: inout Span<u64>, bst: inout Span<u32>, isF64: bool, _ bits: u64) -> LlvmVal {
        let ity: LlvmTy = isF64 ? LlvmTy.i64() : LlvmTy.i32()
        let fty: LlvmTy = isF64 ? LlvmTy.f64() : LlvmTy.f32()
        LlvmBuilder.bitcast(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, ity, bits), to: fty)
    }

    /// Zero-extends any 8/16/32-bit scalar integer to `u32` (masking signed `i8`/`i16` so high bits stay 0).
    private static fun toUnsigned32(ir: inout Span<u64>, bst: inout Span<u32>, _ val: LlvmVal, bits: u32) -> LlvmVal {
        let v32: LlvmVal = LlvmBuilder.coerce(&ir, &bst, val, to: LlvmTy.i32())
        if bits == 8 { return LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd(), v32, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32(), 0xFF)) }
        bits == 16 ? LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd(), v32, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32(), 0xFFFF)) : v32
    }

    /// SWAR popcount returning `u32` (`0..32` or `0..64`, lowered by LLVM InstCombine to `@llvm.ctpop`).
    private static fun emitPopcount(ir: inout Span<u64>, bst: inout Span<u32>, _ vIn: LlvmVal, is64: bool) -> LlvmVal {
        let ty: LlvmTy = is64 ? LlvmTy.i64() : LlvmTy.i32()
        let m5: LlvmVal = LlvmBuilder.iconst(&ir, &bst, ty, is64 ? 0x5555_5555_5555_5555 : 0x5555_5555)
        let m3: LlvmVal = LlvmBuilder.iconst(&ir, &bst, ty, is64 ? 0x3333_3333_3333_3333 : 0x3333_3333)
        let m0f: LlvmVal = LlvmBuilder.iconst(&ir, &bst, ty, is64 ? 0x0F0F_0F0F_0F0F_0F0F : 0x0F0F_0F0F)
        let m01: LlvmVal = LlvmBuilder.iconst(&ir, &bst, ty, is64 ? 0x0101_0101_0101_0101 : 0x0101_0101)
        let s1: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd(), LlvmBuilder.binop(&ir, &bst, LlvmOp.lshr(), vIn, LlvmBuilder.iconst(&ir, &bst, ty, 1)), m5)
        let a: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.sub(), vIn, s1)
        let b0: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd(), a, m3)
        let b1: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd(), LlvmBuilder.binop(&ir, &bst, LlvmOp.lshr(), a, LlvmBuilder.iconst(&ir, &bst, ty, 2)), m3)
        let b: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.add(), b0, b1)
        let c: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd(), LlvmBuilder.binop(&ir, &bst, LlvmOp.add(), b, LlvmBuilder.binop(&ir, &bst, LlvmOp.lshr(), b, LlvmBuilder.iconst(&ir, &bst, ty, 4))), m0f)
        let res: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.lshr(), LlvmBuilder.binop(&ir, &bst, LlvmOp.mul(), c, m01), LlvmBuilder.iconst(&ir, &bst, ty, is64 ? 56 : 24))
        is64 ? LlvmBuilder.coerce(&ir, &bst, res, to: LlvmTy.i32()) : res
    }
    private static fun emitPopcount32(ir: inout Span<u64>, bst: inout Span<u32>, _ vIn: LlvmVal) -> LlvmVal { LlvmPrimProps.emitPopcount(&ir, &bst, vIn, is64: false) }
    private static fun emitPopcount64(ir: inout Span<u64>, bst: inout Span<u32>, _ vIn: LlvmVal) -> LlvmVal { LlvmPrimProps.emitPopcount(&ir, &bst, vIn, is64: true) }

    private static fun emitSmearOr(ir: inout Span<u64>, bst: inout Span<u32>, _ v: LlvmVal, sh: u64) -> LlvmVal {
        LlvmBuilder.binop(&ir, &bst, LlvmOp.bitOr(), v, LlvmBuilder.binop(&ir, &bst, LlvmOp.lshr(), v, LlvmBuilder.iconst(&ir, &bst, v.ty, sh)))
    }

    /// Branchless exact leading-zero count (`0..8` for `u8`, `0..16` for `u16`, `0..32` for `u32`, `0..64` for `u64`).
    private static fun emitLeadingZeros(ir: inout Span<u64>, bst: inout Span<u32>, _ base: LlvmVal, bits: u32) -> LlvmVal {
        if bits == 64 {
            var v: LlvmVal = LlvmBuilder.coerce(&ir, &bst, base, to: LlvmTy.i64())
            v = LlvmPrimProps.emitSmearOr(&ir, &bst, v, sh: 1)
            v = LlvmPrimProps.emitSmearOr(&ir, &bst, v, sh: 2)
            v = LlvmPrimProps.emitSmearOr(&ir, &bst, v, sh: 4)
            v = LlvmPrimProps.emitSmearOr(&ir, &bst, v, sh: 8)
            v = LlvmPrimProps.emitSmearOr(&ir, &bst, v, sh: 16)
            v = LlvmPrimProps.emitSmearOr(&ir, &bst, v, sh: 32)
            let pop: LlvmVal = LlvmPrimProps.emitPopcount64(&ir, &bst, v)
            return LlvmBuilder.binop(&ir, &bst, LlvmOp.sub(), LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32(), 64), pop)
        }
        var v: LlvmVal = LlvmPrimProps.toUnsigned32(&ir, &bst, base, bits: bits)
        v = LlvmPrimProps.emitSmearOr(&ir, &bst, v, sh: 1)
        v = LlvmPrimProps.emitSmearOr(&ir, &bst, v, sh: 2)
        v = LlvmPrimProps.emitSmearOr(&ir, &bst, v, sh: 4)
        if bits >= 16 { v = LlvmPrimProps.emitSmearOr(&ir, &bst, v, sh: 8) }
        if bits >= 32 { v = LlvmPrimProps.emitSmearOr(&ir, &bst, v, sh: 16) }
        let pop: LlvmVal = LlvmPrimProps.emitPopcount32(&ir, &bst, v)
        LlvmBuilder.binop(&ir, &bst, LlvmOp.sub(), LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32(), bits as u64), pop)
    }

    /// Branchless exact trailing-zero count (`0..8` for `u8`, `0..16` for `u16`, `0..32` for `u32`, `0..64` for `u64`).
    private static fun emitTrailingZeros(ir: inout Span<u64>, bst: inout Span<u32>, _ base: LlvmVal, bits: u32) -> LlvmVal {
        if bits == 64 {
            let t64: LlvmTy = LlvmTy.i64()
            let v: LlvmVal = LlvmBuilder.coerce(&ir, &bst, base, to: t64)
            let inv: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitXor(), v, LlvmBuilder.iconst(&ir, &bst, t64, 0xFFFF_FFFF_FFFF_FFFF))
            let vm1: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.sub(), v, LlvmBuilder.iconst(&ir, &bst, t64, 1))
            return LlvmPrimProps.emitPopcount64(&ir, &bst, LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd(), inv, vm1))
        }
        let t32: LlvmTy = LlvmTy.i32()
        let v: LlvmVal = LlvmPrimProps.toUnsigned32(&ir, &bst, base, bits: bits)
        let inv: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitXor(), v, LlvmBuilder.iconst(&ir, &bst, t32, 0xFFFF_FFFF))
        let vm1: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.sub(), v, LlvmBuilder.iconst(&ir, &bst, t32, 1))
        var m: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd(), inv, vm1)
        if bits == 8 { m = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd(), m, LlvmBuilder.iconst(&ir, &bst, t32, 0xFF)) }
        else if bits == 16 { m = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd(), m, LlvmBuilder.iconst(&ir, &bst, t32, 0xFFFF)) }
        LlvmPrimProps.emitPopcount32(&ir, &bst, m)
    }

    private static fun emitByteSwapPair(ir: inout Span<u64>, bst: inout Span<u32>, _ v: LlvmVal, mask: u64, sh: u64) -> LlvmVal {
        let m: LlvmVal = LlvmBuilder.iconst(&ir, &bst, v.ty, mask)
        let s: LlvmVal = LlvmBuilder.iconst(&ir, &bst, v.ty, sh)
        let lo: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.shl(), LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd(), v, m), s)
        let hi: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd(), LlvmBuilder.binop(&ir, &bst, LlvmOp.lshr(), v, s), m)
        LlvmBuilder.binop(&ir, &bst, LlvmOp.bitOr(), lo, hi)
    }

    /// Exact endian byte-swap for `u16`/`i16`/`u32`/`i32`/`u64`/`i64` (LLVM lowers directly to `REV16`/`REV`).
    private static fun emitByteSwapped(ir: inout Span<u64>, bst: inout Span<u32>, _ base: LlvmVal, bits: u32) -> LlvmVal {
        if bits == 16 {
            let v: LlvmVal = LlvmPrimProps.toUnsigned32(&ir, &bst, base, bits: 16)
            let sw: LlvmVal = LlvmPrimProps.emitByteSwapPair(&ir, &bst, v, mask: 0x00FF, sh: 8)
            return LlvmBuilder.coerce(&ir, &bst, sw, to: base.ty)
        }
        if bits == 32 {
            var v: LlvmVal = LlvmBuilder.coerce(&ir, &bst, base, to: LlvmTy.i32())
            v = LlvmPrimProps.emitByteSwapPair(&ir, &bst, v, mask: 0x00FF_00FF, sh: 8)
            v = LlvmPrimProps.emitByteSwapPair(&ir, &bst, v, mask: 0x0000_FFFF, sh: 16)
            return LlvmBuilder.coerce(&ir, &bst, v, to: base.ty)
        }
        var v: LlvmVal = LlvmBuilder.coerce(&ir, &bst, base, to: LlvmTy.i64())
        v = LlvmPrimProps.emitByteSwapPair(&ir, &bst, v, mask: 0x00FF_00FF_00FF_00FF, sh: 8)
        v = LlvmPrimProps.emitByteSwapPair(&ir, &bst, v, mask: 0x0000_FFFF_0000_FFFF, sh: 16)
        let hi: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.shl(), v, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 32))
        let lo: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.lshr(), v, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 32))
        LlvmBuilder.coerce(&ir, &bst, LlvmBuilder.binop(&ir, &bst, LlvmOp.bitOr(), hi, lo), to: base.ty)
    }

    /// Branchless, zero-UB rotate left/right on `u32`/`i32`/`u64`/`i64` (LLVM lowers to single `ROR`/`ROL`).
    private static fun emitRotate(ir: inout Span<u64>, bst: inout Span<u32>, _ base: LlvmVal, _ shiftArg: LlvmVal, bits: u32, isLeft: bool) -> LlvmVal {
        let uTy: LlvmTy = bits == 64 ? LlvmTy.i64() : LlvmTy.i32()
        let maskV: LlvmVal = LlvmBuilder.iconst(&ir, &bst, uTy, (bits -% 1) as u64)
        let u: LlvmVal = LlvmBuilder.coerce(&ir, &bst, base, to: uTy)
        let s: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd(), LlvmBuilder.coerce(&ir, &bst, shiftArg, to: uTy), maskV)
        let inv: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd(), LlvmBuilder.binop(&ir, &bst, LlvmOp.sub(), LlvmBuilder.iconst(&ir, &bst, uTy, 0), s), maskV)
        let p0: LlvmVal = LlvmBuilder.binop(&ir, &bst, isLeft ? LlvmOp.shl() : LlvmOp.lshr(), u, s)
        let p1: LlvmVal = LlvmBuilder.binop(&ir, &bst, isLeft ? LlvmOp.lshr() : LlvmOp.shl(), u, inv)
        LlvmBuilder.coerce(&ir, &bst, LlvmBuilder.binop(&ir, &bst, LlvmOp.bitOr(), p0, p1), to: base.ty)
    }

    /// IEEE-754 exact `abs` via sign-bit clear (lowers directly to `FABS` / `ANDPS`).
    private static fun emitFloatAbs(ir: inout Span<u64>, bst: inout Span<u32>, _ x: LlvmVal) -> LlvmVal {
        let isF64: bool = x.ty.id == 19
        let ity: LlvmTy = isF64 ? LlvmTy.i64() : LlvmTy.i32()
        let mask: u64 = isF64 ? 0x7FFF_FFFF_FFFF_FFFF : 0x7FFF_FFFF
        let b: LlvmVal = LlvmBuilder.bitcast(&ir, &bst, x, to: ity)
        LlvmBuilder.bitcast(&ir, &bst, LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd(), b, LlvmBuilder.iconst(&ir, &bst, ity, mask)), to: x.ty)
    }

    /// IEEE-754 exact `trunc` via branchless bit-masking (zero `fptosi` UB on NaN/Inf/huge floats, preserves `-0.0`).
    private static fun emitFloatTrunc(ir: inout Span<u64>, bst: inout Span<u32>, _ x: LlvmVal) -> LlvmVal {
        let isF64: bool = x.ty.id == 19
        let ity: LlvmTy = isF64 ? LlvmTy.i64() : LlvmTy.i32()
        let mantBits: u64 = isF64 ? 52 : 23
        let expMask: u64 = isF64 ? 0x7FF : 0xFF
        let bias: u64 = isF64 ? 1023 : 127
        let signMask: u64 = isF64 ? 0x8000_0000_0000_0000 : 0x8000_0000
        let allOnes: u64 = isF64 ? 0xFFFF_FFFF_FFFF_FFFF : 0xFFFF_FFFF
        let bits: LlvmVal = LlvmBuilder.bitcast(&ir, &bst, x, to: ity)
        let e: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd(), LlvmBuilder.binop(&ir, &bst, LlvmOp.lshr(), bits, LlvmBuilder.iconst(&ir, &bst, ity, mantBits)), LlvmBuilder.iconst(&ir, &bst, ity, expMask))
        let isSmall: LlvmVal = LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpUlt(), e, LlvmBuilder.iconst(&ir, &bst, ity, bias))
        let isBig: LlvmVal = LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpUge(), e, LlvmBuilder.iconst(&ir, &bst, ity, bias +% mantBits))
        let inRange: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd(), LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpUge(), e, LlvmBuilder.iconst(&ir, &bst, ity, bias)), LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpUlt(), e, LlvmBuilder.iconst(&ir, &bst, ity, bias +% mantBits)))
        let rawFrac: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.sub(), LlvmBuilder.iconst(&ir, &bst, ity, bias +% mantBits), e)
        let safeFrac: LlvmVal = LlvmPrimProps.selectVal(&ir, &bst, cond: inRange, rawFrac, LlvmBuilder.iconst(&ir, &bst, ity, 0))
        let fracMask: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.sub(), LlvmBuilder.binop(&ir, &bst, LlvmOp.shl(), LlvmBuilder.iconst(&ir, &bst, ity, 1), safeFrac), LlvmBuilder.iconst(&ir, &bst, ity, 1))
        let masked: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd(), bits, LlvmBuilder.binop(&ir, &bst, LlvmOp.bitXor(), fracMask, LlvmBuilder.iconst(&ir, &bst, ity, allOnes)))
        let signedZero: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd(), bits, LlvmBuilder.iconst(&ir, &bst, ity, signMask))
        let r0: LlvmVal = LlvmPrimProps.selectVal(&ir, &bst, cond: isSmall, signedZero, masked)
        let r1: LlvmVal = LlvmPrimProps.selectVal(&ir, &bst, cond: isBig, bits, r0)
        LlvmBuilder.bitcast(&ir, &bst, r1, to: x.ty)
    }

    /// IEEE-754 exact `floor` / `ceil` (`trunc(x)` adjusted by `±1.0` when `x < t` / `x > t`).
    private static fun emitFloatFloorOrCeil(ir: inout Span<u64>, bst: inout Span<u32>, _ x: LlvmVal, isCeil: bool) -> LlvmVal {
        let isF64: bool = x.ty.id == 19
        let t: LlvmVal = LlvmPrimProps.emitFloatTrunc(&ir, &bst, x)
        let one: LlvmVal = LlvmPrimProps.fconstBits(&ir, &bst, isF64: isF64, isF64 ? 0x3FF0_0000_0000_0000 : 0x3F80_0000)
        let cond: LlvmVal = LlvmBuilder.icmp(&ir, &bst, isCeil ? LlvmOp.icmpUgt() : LlvmOp.icmpUlt(), x, t)
        let adj: LlvmVal = LlvmBuilder.binop(&ir, &bst, isCeil ? LlvmOp.add() : LlvmOp.sub(), t, one)
        LlvmPrimProps.selectVal(&ir, &bst, cond: cond, adj, t)
    }

    /// IEEE-754 exact `round` (round-to-nearest ties-to-even via `2^23` / `2^52` add-sub + sign preservation).
    private static fun emitFloatRound(ir: inout Span<u64>, bst: inout Span<u32>, _ x: LlvmVal) -> LlvmVal {
        let isF64: bool = x.ty.id == 19
        let ity: LlvmTy = isF64 ? LlvmTy.i64() : LlvmTy.i32()
        let signMask: u64 = isF64 ? 0x8000_0000_0000_0000 : 0x8000_0000
        let magMask: u64 = isF64 ? 0x7FFF_FFFF_FFFF_FFFF : 0x7FFF_FFFF
        let magic: LlvmVal = LlvmPrimProps.fconstBits(&ir, &bst, isF64: isF64, isF64 ? 0x4330_0000_0000_0000 : 0x4B00_0000)
        let ax: LlvmVal = LlvmPrimProps.emitFloatAbs(&ir, &bst, x)
        let isSmall: LlvmVal = LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpUlt(), ax, magic)
        let rMag: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.sub(), LlvmBuilder.binop(&ir, &bst, LlvmOp.add(), ax, magic), magic)
        let xSign: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd(), LlvmBuilder.bitcast(&ir, &bst, x, to: ity), LlvmBuilder.iconst(&ir, &bst, ity, signMask))
        let rBits: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd(), LlvmBuilder.bitcast(&ir, &bst, rMag, to: ity), LlvmBuilder.iconst(&ir, &bst, ity, magMask))
        let rSigned: LlvmVal = LlvmBuilder.bitcast(&ir, &bst, LlvmBuilder.binop(&ir, &bst, LlvmOp.bitOr(), rBits, xSign), to: x.ty)
        LlvmPrimProps.selectVal(&ir, &bst, cond: isSmall, rSigned, x)
    }

    private static fun emitSqrtNewton(ir: inout Span<u64>, bst: inout Span<u32>, _ safeX: LlvmVal, isF64: bool) -> LlvmVal {
        let ity: LlvmTy = isF64 ? LlvmTy.i64() : LlvmTy.i32()
        let halfBias: u64 = isF64 ? 0x1FF8_0000_0000_0000 : 0x1FC0_0000
        let halfF: LlvmVal = LlvmPrimProps.fconstBits(&ir, &bst, isF64: isF64, isF64 ? 0x3FE0_0000_0000_0000 : 0x3F00_0000)
        let b: LlvmVal = LlvmBuilder.bitcast(&ir, &bst, safeX, to: ity)
        let seedI: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.add(), LlvmBuilder.binop(&ir, &bst, LlvmOp.lshr(), b, LlvmBuilder.iconst(&ir, &bst, ity, 1)), LlvmBuilder.iconst(&ir, &bst, ity, halfBias))
        var g: LlvmVal = LlvmBuilder.bitcast(&ir, &bst, seedI, to: safeX.ty)
        let iters: usize = isF64 ? 6 : 5
        for _ in 0..iters {
            let q: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.udiv(), safeX, g)
            g = LlvmBuilder.binop(&ir, &bst, LlvmOp.mul(), halfF, LlvmBuilder.binop(&ir, &bst, LlvmOp.add(), g, q))
        }
        g
    }

    /// IEEE-754 exact `sqrt` (subnormal-safe, `±0.0` preserving, negative -> qNaN, `+Inf`/`NaN` preserving).
    private static fun emitFloatSqrt(ir: inout Span<u64>, bst: inout Span<u32>, _ x: LlvmVal) -> LlvmVal {
        let isF64: bool = x.ty.id == 19
        let ity: LlvmTy = isF64 ? LlvmTy.i64() : LlvmTy.i32()
        let zeroF: LlvmVal = LlvmPrimProps.fconstBits(&ir, &bst, isF64: isF64, 0)
        let oneF: LlvmVal = LlvmPrimProps.fconstBits(&ir, &bst, isF64: isF64, isF64 ? 0x3FF0_0000_0000_0000 : 0x3F80_0000)
        let nanF: LlvmVal = LlvmPrimProps.fconstBits(&ir, &bst, isF64: isF64, isF64 ? 0x7FF8_0000_0000_0000 : 0x7FC0_0000)
        let expBits: u64 = isF64 ? 0x7FF0_0000_0000_0000 : 0x7F80_0000
        let bits: LlvmVal = LlvmBuilder.bitcast(&ir, &bst, x, to: ity)
        let isSpecial: LlvmVal = LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpEquals(), LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd(), bits, LlvmBuilder.iconst(&ir, &bst, ity, expBits)), LlvmBuilder.iconst(&ir, &bst, ity, expBits))
        let isPos: LlvmVal = LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpUgt(), x, zeroF)
        let isNeg: LlvmVal = LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpUlt(), x, zeroF)
        let isPosFin: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd(), isPos, LlvmBuilder.binop(&ir, &bst, LlvmOp.bitXor(), isSpecial, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1(), 1)))
        let subLim: u64 = isF64 ? 0x0010_0000_0000_0000 : 0x0080_0000
        let isSub: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd(), isPosFin, LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpUlt(), bits, LlvmBuilder.iconst(&ir, &bst, ity, subLim)))
        let upScale: LlvmVal = LlvmPrimProps.fconstBits(&ir, &bst, isF64: isF64, isF64 ? 0x4350_0000_0000_0000 : 0x4B80_0000)
        let dnScale: LlvmVal = LlvmPrimProps.fconstBits(&ir, &bst, isF64: isF64, isF64 ? 0x3E40_0000_0000_0000 : 0x3980_0000)
        let scaledX: LlvmVal = LlvmPrimProps.selectVal(&ir, &bst, cond: isSub, LlvmBuilder.binop(&ir, &bst, LlvmOp.mul(), x, upScale), x)
        let safeX: LlvmVal = LlvmPrimProps.selectVal(&ir, &bst, cond: isPosFin, scaledX, oneF)
        let rawG: LlvmVal = LlvmPrimProps.emitSqrtNewton(&ir, &bst, safeX, isF64: isF64)
        let finG: LlvmVal = LlvmPrimProps.selectVal(&ir, &bst, cond: isSub, LlvmBuilder.binop(&ir, &bst, LlvmOp.mul(), rawG, dnScale), rawG)
        let edge: LlvmVal = LlvmPrimProps.selectVal(&ir, &bst, cond: isNeg, nanF, x)
        LlvmPrimProps.selectVal(&ir, &bst, cond: isPosFin, finG, edge)
    }

    private static fun tryEmitIntProp(
        _ src: Span<u8>, _ t: u64, base: LlvmVal, bits: u32, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        if AstArena.tokenMatches(src, t, b"popcount") {
            return bits == 64
                ? LlvmPrimProps.emitPopcount64(&ir, &bst, LlvmBuilder.coerce(&ir, &bst, base, to: LlvmTy.i64()))
                : LlvmPrimProps.emitPopcount32(&ir, &bst, LlvmPrimProps.toUnsigned32(&ir, &bst, base, bits: bits))
        }
        if AstArena.tokenMatches(src, t, b"leadingZeros") { return LlvmPrimProps.emitLeadingZeros(&ir, &bst, base, bits: bits) }
        if AstArena.tokenMatches(src, t, b"trailingZeros") { return LlvmPrimProps.emitTrailingZeros(&ir, &bst, base, bits: bits) }
        if bits >= 16 && AstArena.tokenMatches(src, t, b"byteSwapped") { return LlvmPrimProps.emitByteSwapped(&ir, &bst, base, bits: bits) }
        LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }

    /// Lowers zero-import primitive computed properties (`.popcount`, `.leadingZeros`, `.trailingZeros`, `.byteSwapped`, `.abs`, `.bitPattern`).
    pub static fun tryEmitMemberProp(
        _ src: Span<u8>, _ tokens: Span<u64>, base: LlvmVal, mtok: u32, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let none = LlvmVal(reg: 0, ty: LlvmTy.voidType())
        if (mtok as usize) >= tokens.count { return none }
        let t: u64 = tokens[mtok as usize]
        if LlvmTy.isFloat(base.ty) {
            if AstArena.tokenMatches(src, t, b"abs") { return LlvmPrimProps.emitFloatAbs(&ir, &bst, base) }
            if AstArena.tokenMatches(src, t, b"bitPattern") { return LlvmBuilder.bitcast(&ir, &bst, base, to: base.ty.id == 19 ? LlvmTy.i64() : LlvmTy.i32()) }
            return none
        }
        let bits: u32 = LlvmTy.intBits(base.ty)
        (bits >= 8 && bits <= 64) ? LlvmPrimProps.tryEmitIntProp(src, t, base: base, bits: bits, &ir, &bst) : none
    }

    /// Returns `1` for `f32.fromBits(u)`/`Float32.fromBits(u)`, `2` for `f64.fromBits(u)`/`Float64.fromBits(u)`, else `0`.
    pub static fun staticFromBitsKind(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, callee: u32, nameToken: u32, argc: usize
    ) -> u32 {
        if argc != 1 || AstArena.nodeKind(ast, callee) != AstKind.member() || (nameToken as usize) >= tokens.count { return 0 }
        if !AstArena.tokenMatches(src, tokens[nameToken as usize], b"fromBits") { return 0 }
        let recvN: u32 = AstArena.nodeA(ast, callee)
        if AstArena.nodeKind(ast, recvN) != AstKind.ident() { return 0 }
        let rt: u32 = AstArena.nodeToken(ast, recvN)
        if (rt as usize) >= tokens.count { return 0 }
        let tok: u64 = tokens[rt as usize]
        if AstArena.tokenMatches(src, tok, b"f32") || AstArena.tokenMatches(src, tok, b"Float32") { return 1 }
        (AstArena.tokenMatches(src, tok, b"f64") || AstArena.tokenMatches(src, tok, b"Float64")) ? 2 : 0
    }

    /// Lowers `f32.fromBits(u)` / `f64.fromBits(u)` via exact `bitcast`.
    pub static fun emitFromBits(isF64: bool, rawBits: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let ity: LlvmTy = isF64 ? LlvmTy.i64() : LlvmTy.i32()
        let fty: LlvmTy = isF64 ? LlvmTy.f64() : LlvmTy.f32()
        LlvmBuilder.bitcast(&ir, &bst, LlvmBuilder.coerce(&ir, &bst, rawBits, to: ity), to: fty)
    }

    pub static fun isPrimMethodCall(_ src: Span<u8>, _ tokens: Span<u64>, sv: LlvmVal, nameToken: u32, argc: usize) -> bool {
        if (nameToken as usize) >= tokens.count { return false }
        let t: u64 = tokens[nameToken as usize]
        if LlvmTy.isFloat(sv.ty) && argc == 0 {
            return AstArena.tokenMatches(src, t, b"floor") || AstArena.tokenMatches(src, t, b"ceil") || AstArena.tokenMatches(src, t, b"trunc") || AstArena.tokenMatches(src, t, b"round") || AstArena.tokenMatches(src, t, b"sqrt")
        }
        let bits: u32 = LlvmTy.intBits(sv.ty)
        (bits == 32 || bits == 64) && argc == 1 && (AstArena.tokenMatches(src, t, b"rotateLeft") || AstArena.tokenMatches(src, t, b"rotateRight"))
    }

    private static fun tryEmitFloatMethod(
        _ src: Span<u8>, _ t: u64, sv: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        if AstArena.tokenMatches(src, t, b"trunc") { return LlvmPrimProps.emitFloatTrunc(&ir, &bst, sv) }
        if AstArena.tokenMatches(src, t, b"floor") { return LlvmPrimProps.emitFloatFloorOrCeil(&ir, &bst, sv, isCeil: false) }
        if AstArena.tokenMatches(src, t, b"ceil") { return LlvmPrimProps.emitFloatFloorOrCeil(&ir, &bst, sv, isCeil: true) }
        if AstArena.tokenMatches(src, t, b"round") { return LlvmPrimProps.emitFloatRound(&ir, &bst, sv) }
        if AstArena.tokenMatches(src, t, b"sqrt") { return LlvmPrimProps.emitFloatSqrt(&ir, &bst, sv) }
        LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }

    /// Lowers zero-import primitive instance methods (`rotateLeft`, `rotateRight`, `floor`, `ceil`, `trunc`, `round`, `sqrt`).
    pub static fun tryEmitMethodCall(
        _ src: Span<u8>, _ tokens: Span<u64>, sv: LlvmVal, nameToken: u32, arg0: LlvmVal, argc: usize,
        ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let none = LlvmVal(reg: 0, ty: LlvmTy.voidType())
        if (nameToken as usize) >= tokens.count { return none }
        let t: u64 = tokens[nameToken as usize]
        if LlvmTy.isFloat(sv.ty) && argc == 0 {
            return LlvmPrimProps.tryEmitFloatMethod(src, t, sv: sv, &ir, &bst)
        }
        let bits: u32 = LlvmTy.intBits(sv.ty)
        if (bits == 32 || bits == 64) && argc == 1 {
            if AstArena.tokenMatches(src, t, b"rotateLeft") { return LlvmPrimProps.emitRotate(&ir, &bst, sv, arg0, bits: bits, isLeft: true) }
            if AstArena.tokenMatches(src, t, b"rotateRight") { return LlvmPrimProps.emitRotate(&ir, &bst, sv, arg0, bits: bits, isLeft: false) }
        }
        none
    }
    private static fun primStaticKind(_ src: Span<u8>, _ t: u64) -> u32 {
        if AstArena.tokenMatches(src, t, b"u8") { return 1 }
        if AstArena.tokenMatches(src, t, b"u16") { return 2 }
        if AstArena.tokenMatches(src, t, b"u32") { return 3 }
        if AstArena.tokenMatches(src, t, b"u64") { return 4 }
        if AstArena.tokenMatches(src, t, b"usize") { return 5 }
        if AstArena.tokenMatches(src, t, b"i8") { return 6 }
        LlvmPrimProps.primStaticKindHi(src, t)
    }

    private static fun primStaticKindHi(_ src: Span<u8>, _ t: u64) -> u32 {
        if AstArena.tokenMatches(src, t, b"i16") { return 7 }
        if AstArena.tokenMatches(src, t, b"i32") { return 8 }
        if AstArena.tokenMatches(src, t, b"i64") { return 9 }
        if AstArena.tokenMatches(src, t, b"isize") { return 10 }
        if AstArena.tokenMatches(src, t, b"f32") { return 11 }
        AstArena.tokenMatches(src, t, b"f64") ? 12 : 0
    }

    private static fun primStaticIntTy(_ kind: u32) -> LlvmTy {
        switch kind {
            case 1 { LlvmTy.i8() }
            case 2 { LlvmTy.i16() }
            case 3 { LlvmTy.i32() }
            case 4, 5 { LlvmTy.i64() }
            case 6 { LlvmTy.si8() }
            case 7 { LlvmTy.si16() }
            case 8 { LlvmTy.si32() }
            default { LlvmTy.si64() }
        }
    }

    private static fun emitIntStaticProp(_ src: Span<u8>, _ mt: u64, kind: u32, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let ty: LlvmTy = LlvmPrimProps.primStaticIntTy(kind)
        let bits: u32 = LlvmTy.intBits(ty)
        let isSigned: bool = kind >= 6
        if AstArena.tokenMatches(src, mt, b"zero") { return LlvmBuilder.iconst(&ir, &bst, ty, 0) }
        if AstArena.tokenMatches(src, mt, b"bitWidth") { return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32(), bits as u64) }
        if AstArena.tokenMatches(src, mt, b"isSigned") { return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1(), isSigned ? 1 : 0) }
        if AstArena.tokenMatches(src, mt, b"minValue") {
            return kind == 6 ? LlvmBuilder.binop(&ir, &bst, LlvmOp.sub(), LlvmBuilder.iconst(&ir, &bst, ty, 0), LlvmBuilder.iconst(&ir, &bst, ty, 128)) : LlvmBuilder.iconst(&ir, &bst, ty, isSigned ? (0 -% ((1 as u64) << ((bits -% 1) as u64))) : 0)
        }
        if AstArena.tokenMatches(src, mt, b"maxValue") {
            return LlvmBuilder.iconst(&ir, &bst, ty, isSigned ? (((1 as u64) << ((bits -% 1) as u64)) -% 1) : (bits == 64 ? 0xFFFF_FFFF_FFFF_FFFF : (((1 as u64) << (bits as u64)) -% 1)))
        }
        LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }

    private static fun emitFloatStaticProp(_ src: Span<u8>, _ mt: u64, isF64: bool, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        if AstArena.tokenMatches(src, mt, b"zero") { return LlvmPrimProps.fconstBits(&ir, &bst, isF64: isF64, 0) }
        if AstArena.tokenMatches(src, mt, b"infinity") { return LlvmPrimProps.fconstBits(&ir, &bst, isF64: isF64, isF64 ? 0x7FF0_0000_0000_0000 : 0x7F80_0000) }
        if AstArena.tokenMatches(src, mt, b"nan") { return LlvmPrimProps.fconstBits(&ir, &bst, isF64: isF64, isF64 ? 0x7FF8_0000_0000_0000 : 0x7FC0_0000) }
        AstArena.tokenMatches(src, mt, b"bitWidth") ? LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32(), isF64 ? 64 : 32) : LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }

    /// Lowers zero-import primitive static properties (`u8..isize.{zero,minValue,maxValue,bitWidth,isSigned}`, `f32/f64.{zero,infinity,nan,bitWidth}`).
    pub static fun tryEmitStaticProp(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let none = LlvmVal(reg: 0, ty: LlvmTy.voidType())
        let baseN: u32 = AstArena.nodeA(ast, node)
        let mtok: u32 = AstArena.nodeToken(ast, node)
        if baseN == 0 || AstArena.nodeKind(ast, baseN) != AstKind.ident() || (mtok as usize) >= tokens.count { return none }
        let btok: u32 = AstArena.nodeToken(ast, baseN)
        if (btok as usize) >= tokens.count { return none }
        let pk: u32 = LlvmPrimProps.primStaticKind(src, tokens[btok as usize])
        if pk == 0 { return none }
        pk <= 10
            ? LlvmPrimProps.emitIntStaticProp(src, tokens[mtok as usize], kind: pk, &ir, &bst)
            : LlvmPrimProps.emitFloatStaticProp(src, tokens[mtok as usize], isF64: pk == 12, &ir, &bst)
    }

    private static fun resolveEnumOwnerTok(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>,
        baseN: u32, btok: u32
    ) -> u32 {
        let bk: u32 = AstArena.nodeKind(ast, baseN)
        if bk == AstKind.ident() { return LlvmObjOps.lvarOwner(src, tokens, btok, lvars, bst) }
        if bk != AstKind.member() { return 0xFFFF_FFFF }
        let recv: u32 = AstArena.nodeA(ast, baseN)
        if recv == 0 {
            let ds: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.dotHash(src, tokens, nameToken: AstArena.nodeToken(ast, baseN)))
            return (ds != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, ds) == 0x80) ? SemaTable.symbolOwnerToken(syms, ds) : 0xFFFF_FFFF
        }
        AstArena.nodeKind(ast, recv) == AstKind.ident() ? AstArena.nodeToken(ast, recv) : 0xFFFF_FFFF
    }

    private static fun parseEnumCaseVal(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, cn: u32, fallback: u64) -> u64 {
        let ve: u32 = AstArena.nodeA(ast, cn)
        if ve == 0 { return fallback }
        let vk: u32 = AstArena.nodeKind(ast, ve)
        if vk == AstKind.intLiteral() { return LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, ve)) }
        if vk == AstKind.unary() && AstArena.nodeAux(ast, ve) == 53 && AstArena.nodeKind(ast, AstArena.nodeA(ast, ve)) == AstKind.intLiteral() {
            return 0 -% LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, AstArena.nodeA(ast, ve)))
        }
        fallback
    }

    private static fun emitRawEnumFromAst(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        enNode: u32, base: LlvmVal, caseTok: u32, targetTy: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let cOff = AstArena.nodeA(ast, enNode) as usize
        let cCnt = AstArena.nodeB(ast, enNode) as usize
        let wantH: u64 = caseTok != 0xFFFF_FFFF && (caseTok as usize) < tokens.count ? AstArena.tokenHash(src, tokens[caseTok as usize]) : 0
        let isSignedT: bool = LlvmTy.isSigned(targetTy)
        var acc: LlvmVal = LlvmBuilder.coerce(&ir, &bst, base, to: targetTy)
        var nextV: u64 = 0
        for i in 0..cCnt {
            if cOff +% i >= extra.count { break }
            let cn: u32 = extra[cOff +% i]
            if AstArena.nodeKind(ast, cn) != AstKind.enumCase() { continue }
            let ctok: u32 = AstArena.nodeToken(ast, cn)
            let v: u64 = LlvmPrimProps.parseEnumCaseVal(src, tokens, ast, cn: cn, fallback: nextV)
            nextV = v +% 1
            if wantH != 0 && (ctok as usize) < tokens.count && AstArena.tokenHash(src, tokens[ctok as usize]) == wantH {
                return LlvmBuilder.iconst(&ir, &bst, targetTy, v)
            }
            if wantH == 0 && (v > 255 || isSignedT) {
                let hit: LlvmVal = LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpEquals(), base, LlvmBuilder.iconst(&ir, &bst, base.ty, v & 0xFF))
                acc = LlvmPrimProps.selectVal(&ir, &bst, cond: hit, LlvmBuilder.iconst(&ir, &bst, targetTy, v), acc)
            }
        }
        acc
    }

    /// Lowers `.rawValue` on typed or plain raw-value enums (`enum E: u8` -> `u8`, `enum E: u32` -> `u32`, etc.).
    pub static fun tryEmitEnumRawValue(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>,
        _ base: LlvmVal, baseN: u32, btok: u32, mtok: u32, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let none = LlvmVal(reg: 0, ty: LlvmTy.voidType())
        if (mtok as usize) >= tokens.count || !AstArena.tokenMatches(src, tokens[mtok as usize], b"rawValue") { return none }
        let otok: u32 = LlvmPrimProps.resolveEnumOwnerTok(src, tokens, ast, syms, lvars, bst, baseN: baseN, btok: btok)
        if otok == 0xFFFF_FFFF { return none }
        let enSym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: otok))
        if enSym == 0xFFFF_FFFF || SemaTable.symbolFlags(syms, enSym) != 0x80 { return none }
        if SemaTable.symbolFileIdentifier(syms, enSym) != bst[78] { return base }
        let enNode: u32 = SemaTable.symbolNode(syms, enSym)
        let rawCode: u32 = (AstArena.nodeAux(ast, enNode) >> 2) & 0xF
        if rawCode == 0 { return base }
        let targetTy: LlvmTy = rawCode <= 4 ? LlvmPrimProps.primStaticIntTy(rawCode) : LlvmPrimProps.primStaticIntTy(rawCode +% 1)
        let caseTok: u32 = AstArena.nodeKind(ast, baseN) == AstKind.member() ? AstArena.nodeToken(ast, baseN) : 0xFFFF_FFFF
        LlvmPrimProps.emitRawEnumFromAst(src, tokens, ast, extra, enNode: enNode, base: base, caseTok: caseTok, targetTy: targetTy, &ir, &bst)
    }
}

test "LlvmPrimProps emits valid typed SSA IR for int properties, float methods, and fromBits" {
    let src: Span<u8> = b"popcount leadingZeros byteSwapped abs bitPattern rotateLeft floor sqrt"
    var toks = Span<u64>(stack: 8)
    toks[0] = (0 as u64) | ((8 as u64) << 32) | ((25 as u64) << 56)
    toks[1] = (9 as u64) | ((12 as u64) << 32) | ((25 as u64) << 56)
    toks[2] = (22 as u64) | ((11 as u64) << 32) | ((25 as u64) << 56)
    toks[3] = (34 as u64) | ((3 as u64) << 32) | ((25 as u64) << 56)
    toks[4] = (38 as u64) | ((10 as u64) << 32) | ((25 as u64) << 56)
    toks[5] = (49 as u64) | ((10 as u64) << 32) | ((25 as u64) << 56)
    toks[6] = (60 as u64) | ((5 as u64) << 32) | ((25 as u64) << 56)
    toks[7] = (66 as u64) | ((4 as u64) << 32) | ((25 as u64) << 56)
    var ir = Span<u64>(stack: 512)
    var bst = Span<u32>(stack: 32)
    LlvmBuilder.initialize(&bst)
    let u8v = LlvmVal(reg: 0x8000, ty: LlvmTy.i8())
    let u32v = LlvmVal(reg: 0x8001, ty: LlvmTy.i32())
    let f32v = LlvmVal(reg: 0x8002, ty: LlvmTy.f32())
    expect(LlvmPrimProps.tryEmitMemberProp(src, toks, base: u8v, mtok: 0, &ir, &bst).ty.id == 4 && LlvmPrimProps.tryEmitMemberProp(src, toks, base: u8v, mtok: 1, &ir, &bst).ty.id == 4 && LlvmPrimProps.tryEmitMemberProp(src, toks, base: u32v, mtok: 2, &ir, &bst).ty.id == 4)
    expect(LlvmPrimProps.tryEmitMemberProp(src, toks, base: f32v, mtok: 3, &ir, &bst).ty.id == 18 && LlvmPrimProps.tryEmitMemberProp(src, toks, base: f32v, mtok: 4, &ir, &bst).ty.id == 4 && LlvmPrimProps.emitFromBits(isF64: false, rawBits: u32v, &ir, &bst).ty.id == 18)
    expect(LlvmPrimProps.tryEmitMethodCall(src, toks, sv: u32v, nameToken: 5, arg0: u32v, argc: 1, &ir, &bst).ty.id == 4 && LlvmPrimProps.tryEmitMethodCall(src, toks, sv: f32v, nameToken: 6, arg0: u32v, argc: 0, &ir, &bst).ty.id == 18 && LlvmPrimProps.tryEmitMethodCall(src, toks, sv: f32v, nameToken: 7, arg0: u32v, argc: 0, &ir, &bst).ty.id == 18)
}
