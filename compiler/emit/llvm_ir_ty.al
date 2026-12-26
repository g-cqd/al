/// Strongly-Typed LLVM IR Data Model: nominal `LlvmTy`, `LlvmOp`, `LlvmVal`.
///
/// Zero string concatenation and zero untyped magic integers in IR construction:
/// `LlvmTy`, `LlvmOp`, and `LlvmVal` are distinct nominal value types checked by the compiler.
/// Every instruction packs losslessly into a flat L1-resident SoA `Span<u64>` (stride-2).
proven mod compiler.emit.llvm_ir_ty

/// Nominal strongly-typed LLVM IR value type (cannot be confused with `LlvmOp` or raw `u32`).
pub struct LlvmTy {
    pub let id: u32

    pub static var voidType: LlvmTy { LlvmTy(id: 0) }
    pub static var i1: LlvmTy { LlvmTy(id: 1) }
    pub static var i8: LlvmTy { LlvmTy(id: 2) }
    pub static var i16: LlvmTy { LlvmTy(id: 3) }
    pub static var i32: LlvmTy { LlvmTy(id: 4) }
    pub static var i64: LlvmTy { LlvmTy(id: 5) }
    pub static var pointerType: LlvmTy { LlvmTy(id: 6) }
    pub static var spanU8: LlvmTy { LlvmTy(id: 7) }
    pub static var spanU32: LlvmTy { LlvmTy(id: 8) }
    pub static var spanU64: LlvmTy { LlvmTy(id: 9) }
    pub static var llvmType: LlvmTy { LlvmTy(id: 10) }
    pub static var llvmOpcode: LlvmTy { LlvmTy(id: 11) }
    pub static var llvmValue: LlvmTy { LlvmTy(id: 12) }
    pub static var userObject: LlvmTy { LlvmTy(id: 13) }
    pub static var si32: LlvmTy { LlvmTy(id: 14) }
    pub static var si64: LlvmTy { LlvmTy(id: 15) }
    pub static var i128: LlvmTy { LlvmTy(id: 16) }
    pub static var si128: LlvmTy { LlvmTy(id: 17) }
    pub static var f32: LlvmTy { LlvmTy(id: 18) }
    pub static var f64: LlvmTy { LlvmTy(id: 19) }
    pub static var simd16: LlvmTy { LlvmTy(id: 20) }
    pub static var simd4: LlvmTy { LlvmTy(id: 21) }
    pub static var simd2: LlvmTy { LlvmTy(id: 22) }
    pub static var simd4F32: LlvmTy { LlvmTy(id: 40) }
    /// Non-colliding 128-bit `Simd2<f64>` (`<2 x double>`), `Simd8<u16>` (`<8 x i16>`), and 256-bit `Simd8<f32>` (`<8 x float>`), `Simd8<u32>` (`<8 x i32>`).
    pub static var simd2F64: LlvmTy { LlvmTy(id: 50) }
    pub static var simd8U16: LlvmTy { LlvmTy(id: 51) }
    pub static var simd8F32: LlvmTy { LlvmTy(id: 52) }
    pub static var simd8U32: LlvmTy { LlvmTy(id: 53) }
    /// Zero-global register `throws(E)` return aggregate `{ i64, i64, i1 }` (`val, err, isErr`).
    pub static var regThrow: LlvmTy { LlvmTy(id: 44) }
    /// Compact exact-size register struct `[1 x i64]` (`8 B`, W7).
    pub static var obj1: LlvmTy { LlvmTy(id: 45) }
    /// Compact exact-size register struct `[2 x i64]` (`16 B`, W4).
    pub static var obj2: LlvmTy { LlvmTy(id: 46) }
    /// Compact exact-size register struct `[3 x i64]` (`24 B`).
    pub static var obj3: LlvmTy { LlvmTy(id: 47) }
    /// Compact exact-size register struct `[4 x i64]` (`32 B`).
    pub static var obj4: LlvmTy { LlvmTy(id: 48) }

    /// Idiomatic computed properties (nominal `%LlvmTy` self receiver resolved properly!).
    pub var isSignedType: bool { self.id == 14 || self.id == 15 || self.id == 17 || self.id == 28 || self.id == 29 }
    pub var isFloatType: bool { self.id == 18 || self.id == 19 }
    pub var isSpanType: bool { (self.id >= 7 && self.id <= 9) || (self.id >= 23 && self.id <= 27) || (self.id >= 41 && self.id <= 43) }
    pub var bitWidth: u32 {
        switch self.id {
            case 1 { 1 }
            case 2, 28 { 8 }
            case 3, 29 { 16 }
            case 4, 14 { 32 }
            case 16, 17 { 128 }
            default { 64 }
        }
    }

    /// Canonical `static var` constants enabling `.i64Ty`, `.i32Ty`, `.byteTy`, `.ptrTy`, `.void` dot-shorthand (C11-seed-safe)!
    pub static var void: LlvmTy { LlvmTy(id: 0) }
    pub static var boolTy: LlvmTy { LlvmTy(id: 1) }
    pub static var byteTy: LlvmTy { LlvmTy(id: 2) }
    pub static var i32Ty: LlvmTy { LlvmTy(id: 4) }
    pub static var i64Ty: LlvmTy { LlvmTy(id: 5) }
    pub static var ptrTy: LlvmTy { LlvmTy(id: 6) }
    pub static var f64Ty: LlvmTy { LlvmTy(id: 19) }

    pub static fun fromIdentifier(_ raw: u32) -> LlvmTy { LlvmTy(id: raw) }
    pub static fun isEquals(_ a: LlvmTy, _ b: LlvmTy) -> bool { a.id == b.id }
    pub static var si8: LlvmTy { LlvmTy(id: 28) }
    pub static var si16: LlvmTy { LlvmTy(id: 29) }
    pub static fun isSigned(_ ty: LlvmTy) -> bool { ty.id == 14 || ty.id == 15 || ty.id == 17 || ty.id == 28 || ty.id == 29 }
    pub static var spanF32: LlvmTy { LlvmTy(id: 23) }
    pub static var spanF64: LlvmTy { LlvmTy(id: 24) }
    pub static var spanI32: LlvmTy { LlvmTy(id: 25) }
    pub static var spanI64: LlvmTy { LlvmTy(id: 26) }
    pub static var spanObj: LlvmTy { LlvmTy(id: 27) }
    pub static var spanU16: LlvmTy { LlvmTy(id: 41) }
    pub static var spanI16: LlvmTy { LlvmTy(id: 42) }
    pub static var spanI8: LlvmTy { LlvmTy(id: 43) }
    pub static fun isTypedPtr(_ ty: LlvmTy) -> bool {
        ty.id >= 30 && ty.id <= 39
    }
    pub static fun isAnyPtr(_ ty: LlvmTy) -> bool {
        ty.id == 6 || LlvmTy.isTypedPtr(ty)
    }
    /// Returns the pointee `LlvmTy` of a typed pointer (`*T`), or `i8` for `*void`/`*u8`.
    pub static fun ptrElement(_ ty: LlvmTy) -> LlvmTy {
        let off: u32 = ty.id >= 30 ? (ty.id -% 30) : 0
        switch off {
            case 1 { LlvmTy.i32 }
            case 2 { LlvmTy.i64 }
            case 3 { LlvmTy.si32 }
            case 4 { LlvmTy.si64 }
            case 5 { LlvmTy.f32 }
            case 6 { LlvmTy.f64 }
            case 7 { LlvmTy.i16 }
            case 8 { LlvmTy.si16 }
            case 9 { LlvmTy.si8 }
            default { LlvmTy.i8 }
        }
    }
    /// Maps a `Span<T>` type to its matching typed pointer `*T` (for `span.rawPtr`).
    pub static fun spanToPtr(_ ty: LlvmTy) -> LlvmTy {
        switch ty.id {
            case 8 { LlvmTy(id: 31) }
            case 9 { LlvmTy(id: 32) }
            case 25 { LlvmTy(id: 33) }
            case 26 { LlvmTy(id: 34) }
            case 23 { LlvmTy(id: 35) }
            case 24 { LlvmTy(id: 36) }
            case 41 { LlvmTy(id: 37) }
            case 42 { LlvmTy(id: 38) }
            case 43 { LlvmTy(id: 39) }
            default { LlvmTy(id: 30) }
        }
    }
    pub static fun isSpan(_ ty: LlvmTy) -> bool {
        (ty.id >= 7 && ty.id <= 9) || (ty.id >= 23 && ty.id <= 27) || (ty.id >= 41 && ty.id <= 43)
    }
    pub static fun isFloat(_ ty: LlvmTy) -> bool { ty.id == 18 || ty.id == 19 }

    private static fun widerPick(_ base: LlvmTy, bits: u32, isSigned: bool) -> LlvmTy {
        if bits == 128 {
            return isSigned ? LlvmTy.si128 : LlvmTy.i128
        }
        if isSigned && bits == 64 {
            return LlvmTy.si64
        }
        if isSigned && bits == 32 {
            return LlvmTy.si32
        }
        base
    }

    pub static fun wider(_ a: LlvmTy, _ b: LlvmTy) -> LlvmTy {
        if a.id == 19 || b.id == 19 {
            return LlvmTy.f64
        }
        if a.id == 18 || b.id == 18 {
            return LlvmTy.f32
        }
        let ba: u32 = LlvmTy.intBits(a)
        let bb: u32 = LlvmTy.intBits(b)
        let sgn: bool = LlvmTy.isSigned(a) || LlvmTy.isSigned(b)
        ba >= bb ? LlvmTy.widerPick(a, bits: ba, isSigned: sgn) : LlvmTy.widerPick(b, bits: bb, isSigned: sgn)
    }

    /// Maps compact `SemaTy` code (`0..41`) to nominal `LlvmTy` (preserving signedness, `i8`/`i16`, `u128`/`i128`, `f32`/`f64`, `*T`).
    pub static fun fromSema(_ st: u32) -> LlvmTy {
        if st >= 30 && st <= 39 {
            return LlvmTy(id: st)
        }
        switch st {
            case 0 { return LlvmTy.voidType }
            case 1 { return LlvmTy.i1 }
            case 2 { return LlvmTy.i8 }
            case 3 { return LlvmTy.i16 }
            case 40 { return LlvmTy.si8 }
            case 41 { return LlvmTy.si16 }
            case 4 { return LlvmTy.i32 }
            case 6 { return LlvmTy.si32 }
            case 5, 8 { return LlvmTy.i64 }
            case 7 { return LlvmTy.si64 }
            case 9 { return LlvmTy.pointerType }
            case 10 { return LlvmTy.spanU8 }
            case 11 { return LlvmTy.spanU32 }
            case 28 { return LlvmTy.spanI32 }
            case 12, 24 { return LlvmTy.spanU64 }
            case 23 { return LlvmTy.spanI64 }
            case 21 { return LlvmTy.spanF32 }
            case 22 { return LlvmTy.spanF64 }
            case 29 { return LlvmTy.spanObj }
            case 13 { return LlvmTy.llvmType }
            case 14 { return LlvmTy.llvmOpcode }
            case 15 { return LlvmTy.llvmValue }
            case 16 { return LlvmTy.userObject }
            case 17 { return LlvmTy.i128 }
            case 18 { return LlvmTy.si128 }
            case 19 { return LlvmTy.f32 }
            case 20 { return LlvmTy.f64 }
            case 25 { return LlvmTy.simd16 }
            case 26 { return LlvmTy.simd4 }
            case 27 { return LlvmTy.simd2 }
            case 42 { return LlvmTy.simd4F32 }
            case 43 { return LlvmTy.spanU16 }
            case 44 { return LlvmTy.spanI16 }
            case 45 { return LlvmTy.spanI8 }
            case 50 { return LlvmTy.simd2F64 }
            case 51 { return LlvmTy.simd8U16 }
            case 52 { return LlvmTy.simd8F32 }
            case 53 { return LlvmTy.simd8U32 }
            default { return LlvmTy.i64 }
        }
        LlvmTy.i64
    }

    /// Returns bit width of scalar integer types (`1`, `8`, `16`, `32`, `64`, `128`), or `0` for non-integers.
    pub static fun intBits(_ ty: LlvmTy) -> u32 {
        switch ty.id {
            case 1 { 1 }
            case 2, 28 { 8 }
            case 3, 29 { 16 }
            case 4, 14 { 32 }
            case 5, 15 { 64 }
            case 16, 17 { 128 }
            default { 0 }
        }
    }

    /// Returns the element `LlvmTy` of a `Span<T>`, or `LlvmTy.void_ty()` if not a span.
    pub static fun spanElement(_ ty: LlvmTy) -> LlvmTy {
        switch ty.id {
            case 7 { LlvmTy.i8 }
            case 8 { LlvmTy.i32 }
            case 9 { LlvmTy.i64 }
            case 23 { LlvmTy.f32 }
            case 24 { LlvmTy.f64 }
            case 25 { LlvmTy.si32 }
            case 26 { LlvmTy.si64 }
            case 27 { LlvmTy.userObject }
            case 41 { LlvmTy.i16 }
            case 42 { LlvmTy.si16 }
            case 43 { LlvmTy.si8 }
            default { LlvmTy.voidType }
        }
    }

    /// Returns element byte size (`1`, `2`, `4`, `8`, `512`) for a `Span<T>`, or `0`.
    pub static fun spanElementBytes(_ ty: LlvmTy) -> u64 {
        switch ty.id {
            case 7, 43 { 1 }
            case 41, 42 { 2 }
            case 8, 23, 25 { 4 }
            case 9, 24, 26 { 8 }
            case 27 { 512 }
            default { 0 }
        }
    }
}

/// Nominal strongly-typed LLVM IR SSA instruction opcode.
pub struct LlvmOp {
    pub let code: u32

    pub static var nop: LlvmOp { LlvmOp(code: 0) }
    pub static var iconst: LlvmOp { LlvmOp(code: 1) }
    pub static var alloca: LlvmOp { LlvmOp(code: 2) }
    pub static var load: LlvmOp { LlvmOp(code: 3) }
    pub static var store: LlvmOp { LlvmOp(code: 4) }
    pub static var add: LlvmOp { LlvmOp(code: 5) }
    pub static var sub: LlvmOp { LlvmOp(code: 6) }
    pub static var mul: LlvmOp { LlvmOp(code: 7) }
    pub static var udiv: LlvmOp { LlvmOp(code: 8) }
    pub static var urem: LlvmOp { LlvmOp(code: 9) }
    pub static var bitAnd: LlvmOp { LlvmOp(code: 10) }
    pub static var bitOr: LlvmOp { LlvmOp(code: 11) }
    pub static var bitXor: LlvmOp { LlvmOp(code: 12) }
    pub static var shl: LlvmOp { LlvmOp(code: 13) }
    pub static var lshr: LlvmOp { LlvmOp(code: 14) }
    pub static var icmpEquals: LlvmOp { LlvmOp(code: 15) }
    pub static var icmpNotEquals: LlvmOp { LlvmOp(code: 16) }
    pub static var icmpUlt: LlvmOp { LlvmOp(code: 17) }
    pub static var icmpUle: LlvmOp { LlvmOp(code: 18) }
    pub static var icmpUgt: LlvmOp { LlvmOp(code: 19) }
    pub static var icmpUge: LlvmOp { LlvmOp(code: 20) }
    pub static var zext: LlvmOp { LlvmOp(code: 21) }
    pub static var trunc: LlvmOp { LlvmOp(code: 22) }
    pub static var selectOpcode: LlvmOp { LlvmOp(code: 23) }
    pub static var gep: LlvmOp { LlvmOp(code: 24) }
    pub static var extractValue: LlvmOp { LlvmOp(code: 25) }
    pub static var stackSpan: LlvmOp { LlvmOp(code: 27) }
    pub static var br: LlvmOp { LlvmOp(code: 28) }
    pub static var conditionBranch: LlvmOp { LlvmOp(code: 29) }
    pub static var label: LlvmOp { LlvmOp(code: 30) }
    pub static var ret: LlvmOp { LlvmOp(code: 31) }
    pub static var returnVoid: LlvmOp { LlvmOp(code: 32) }
    pub static var parameterBind: LlvmOp { LlvmOp(code: 33) }
    pub static var callOpcode: LlvmOp { LlvmOp(code: 34) }
    pub static var stringLiteral: LlvmOp { LlvmOp(code: 35) }
    pub static var structNew1: LlvmOp { LlvmOp(code: 36) }
    pub static var structNew2: LlvmOp { LlvmOp(code: 37) }
    pub static var fieldGet: LlvmOp { LlvmOp(code: 38) }
    pub static var returnZero: LlvmOp { LlvmOp(code: 39) }
    pub static var phi2: LlvmOp { LlvmOp(code: 40) }
    pub static var objectZero: LlvmOp { LlvmOp(code: 41) }
    pub static var objectSet: LlvmOp { LlvmOp(code: 42) }
    pub static var objectGet: LlvmOp { LlvmOp(code: 43) }
    pub static var errorOpcode: LlvmOp { LlvmOp(code: 44) }
    pub static var stringSpan: LlvmOp { LlvmOp(code: 45) }
    pub static var spanSlice: LlvmOp { LlvmOp(code: 46) }
    pub static var sdiv: LlvmOp { LlvmOp(code: 47) }
    pub static var srem: LlvmOp { LlvmOp(code: 48) }
    pub static var ashr: LlvmOp { LlvmOp(code: 49) }
    pub static var icmpSlt: LlvmOp { LlvmOp(code: 50) }
    pub static var icmpSle: LlvmOp { LlvmOp(code: 51) }
    pub static var icmpSgt: LlvmOp { LlvmOp(code: 52) }
    pub static var icmpSge: LlvmOp { LlvmOp(code: 53) }
    pub static var sext: LlvmOp { LlvmOp(code: 54) }
    pub static var fconst: LlvmOp { LlvmOp(code: 55) }
    pub static var fadd: LlvmOp { LlvmOp(code: 56) }
    pub static var fsub: LlvmOp { LlvmOp(code: 57) }
    pub static var fmul: LlvmOp { LlvmOp(code: 58) }
    pub static var fdiv: LlvmOp { LlvmOp(code: 59) }
    pub static var frem: LlvmOp { LlvmOp(code: 60) }
    pub static var fcmpOeq: LlvmOp { LlvmOp(code: 61) }
    pub static var fcmpUne: LlvmOp { LlvmOp(code: 62) }
    pub static var fcmpOlt: LlvmOp { LlvmOp(code: 63) }
    pub static var fcmpOle: LlvmOp { LlvmOp(code: 64) }
    pub static var fcmpOgt: LlvmOp { LlvmOp(code: 65) }
    pub static var fcmpOge: LlvmOp { LlvmOp(code: 66) }
    pub static var fpCast: LlvmOp { LlvmOp(code: 67) }
    pub static var bitcast: LlvmOp { LlvmOp(code: 68) }
    pub static var fnRef: LlvmOp { LlvmOp(code: 69) }
    pub static var fneg: LlvmOp { LlvmOp(code: 70) }

    /// Maps an integer binary/compare op to its IEEE-754 floating-point counterpart (`56..66`).
    pub static fun floatVariant(_ op: LlvmOp) -> LlvmOp {
        switch op.code {
            case 5 { LlvmOp.fadd }
            case 6 { LlvmOp.fsub }
            case 7 { LlvmOp.fmul }
            case 8 { LlvmOp.fdiv }
            case 9 { LlvmOp.frem }
            case 15 { LlvmOp.fcmpOeq }
            case 16 { LlvmOp.fcmpUne }
            case 17 { LlvmOp.fcmpOlt }
            case 18 { LlvmOp.fcmpOle }
            case 19 { LlvmOp.fcmpOgt }
            default { LlvmOp.fcmpOge }
        }
    }

    /// Idiomatic computed property (`op.isComparison`) & canonical `static var` dot-shorthand constants (C11-seed-safe).
    pub var isComparison: bool { (self.code >= 15 && self.code <= 20) || (self.code >= 50 && self.code <= 53) }
    pub static var nopOp: LlvmOp { LlvmOp(code: 0) }
    pub static var iconstOp: LlvmOp { LlvmOp(code: 1) }
    pub static var loadOp: LlvmOp { LlvmOp(code: 3) }
    pub static var storeOp: LlvmOp { LlvmOp(code: 4) }
    pub static var addOp: LlvmOp { LlvmOp(code: 5) }
    pub static var subOp: LlvmOp { LlvmOp(code: 6) }
    pub static var mulOp: LlvmOp { LlvmOp(code: 7) }
    pub static var icmpEqOp: LlvmOp { LlvmOp(code: 15) }
    pub static var icmpNeOp: LlvmOp { LlvmOp(code: 16) }

    pub static fun fromCode(_ raw: u32) -> LlvmOp { LlvmOp(code: raw) }
    pub static fun isCmp(_ op: LlvmOp) -> bool {
        (op.code >= 15 && op.code <= 20) || (op.code >= 50 && op.code <= 53)
    }

    /// Upgrades unsigned division/remainder/shift/comparison opcodes to signed variants for `i32`/`i64`.
    pub static fun signedVariant(_ op: LlvmOp) -> LlvmOp {
        switch op.code {
            case 8 { LlvmOp.sdiv }
            case 9 { LlvmOp.srem }
            case 14 { LlvmOp.ashr }
            case 17 { LlvmOp.icmpSlt }
            case 18 { LlvmOp.icmpSle }
            case 19 { LlvmOp.icmpSgt }
            case 20 { LlvmOp.icmpSge }
            default { op }
        }
    }

    /// Maps token operator code to nominal `LlvmOp`.
    pub static fun fromTokenOpcode(_ tokenOpcode: u32) -> LlvmOp {
        switch tokenOpcode {
            case 52, 57 { return LlvmOp.add }
            case 53, 58 { return LlvmOp.sub }
            case 54, 59 { return LlvmOp.mul }
            case 55 { return LlvmOp.udiv }
            case 56 { return LlvmOp.urem }
            case 65, 66 { return LlvmOp.bitAnd }
            case 67, 68 { return LlvmOp.bitOr }
            case 69 { return LlvmOp.bitXor }
            case 90 { return LlvmOp.shl }
            case 91 { return LlvmOp.lshr }
            case 48 { return LlvmOp.icmpEquals }
            case 49 { return LlvmOp.icmpNotEquals }
            case 45 { return LlvmOp.icmpUlt }
            case 50 { return LlvmOp.icmpUle }
            case 46 { return LlvmOp.icmpUgt }
            case 51 { return LlvmOp.icmpUge }
            default { return LlvmOp.add }
        }
        LlvmOp.add
    }
}

/// A strongly-typed SSA value handle pairing virtual register ID with its verified `LlvmTy`.
pub struct LlvmVal {
    pub let reg: u32
    pub let ty: LlvmTy
}

/// Lossless stride-2 packing/unpacking for typed `LlvmInst` records.
pub struct LlvmInstPack {
    pub static fun packW0(_ op: LlvmOp, _ ty: LlvmTy, dst: u32, lhs: u32, rhs: u32) -> u64 {
        ((op.code as u64) & 0xFF) |
        (((ty.id as u64) & 0xFF) << 8) |
        (((dst as u64) & 0xFFFF) << 16) |
        (((lhs as u64) & 0xFFFF) << 32) |
        (((rhs as u64) & 0xFFFF) << 48)
    }

    pub static fun instructionOpcode(_ w0: u64) -> LlvmOp { LlvmOp.fromCode((w0 & 0xFF) as u32) }
    pub static fun instructionType(_ w0: u64) -> LlvmTy {
        LlvmTy.fromIdentifier(((w0 >> 8) & 0xFF) as u32)
    }
    pub static fun instructionDestination(_ w0: u64) -> u32 { ((w0 >> 16) & 0xFFFF) as u32 }
    pub static fun instructionLeft(_ w0: u64) -> u32 { ((w0 >> 32) & 0xFFFF) as u32 }
    pub static fun instructionRight(_ w0: u64) -> u32 { ((w0 >> 48) & 0xFFFF) as u32 }
}

test "LlvmInstPack encodes and decodes strongly-typed LlvmOp and LlvmTy with dot-shorthand & computed properties" {
    let w0: u64 = LlvmInstPack.packW0(.addOp, .i32Ty, dst: 7, lhs: 3, rhs: 4)
    let op: LlvmOp = LlvmInstPack.instructionOpcode(w0)
    let ty: LlvmTy = LlvmInstPack.instructionType(w0)
    let eqOp: LlvmOp = .icmpEqOp
    let validOpcode: bool = op.code == LlvmOp.addOp.code && !op.isComparison && eqOp.isComparison
    let validType: bool = LlvmTy.isEquals(ty, .i32Ty) && ty.bitWidth == 32 && !ty.isFloatType && !ty.isSignedType
    let validRegisters: bool = LlvmInstPack.instructionDestination(w0) == 7 && LlvmInstPack.instructionLeft(w0) == 3 && LlvmInstPack.instructionRight(w0) == 4
    let sp32: LlvmTy = LlvmTy.spanU32
    let validSpan: bool = LlvmTy.isEquals(LlvmTy.spanElement(sp32), .i32Ty)
        && sp32.isSpanType
        && LlvmTy.spanElementBytes(LlvmTy.spanU64) == 8
    expect(validOpcode)
    expect(validType)
    expect(validRegisters)
    expect(validSpan)
}
