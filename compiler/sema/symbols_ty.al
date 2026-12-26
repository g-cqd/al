/// Primitive and built-in semantic type IDs for Stage-1 (`bootstrap/sema/symbols_ty.al`).
proven mod compiler.sema.symbols_ty

pub struct SemaTy {
    pub static fun typeVoid() -> u32 { 0 }
    pub static fun typeBool() -> u32 { 1 }
    pub static fun typeU8() -> u32 { 2 }
    pub static fun typeU16() -> u32 { 3 }
    pub static fun typeI8() -> u32 { 40 }
    pub static fun typeI16() -> u32 { 41 }
    pub static fun typeU32() -> u32 { 4 }
    pub static fun typeU64() -> u32 { 5 }
    pub static fun typeI32() -> u32 { 6 }
    pub static fun typeI64() -> u32 { 7 }
    pub static fun typeUsize() -> u32 { 8 }
    pub static fun typeString() -> u32 { 9 }
    pub static fun typeSpanU8() -> u32 { 10 }
    pub static fun typeSpanU32() -> u32 { 11 }
    pub static fun typeSpanU64() -> u32 { 12 }
    pub static fun typeSpanI32() -> u32 { 28 }
    pub static fun typeSpanI64() -> u32 { 23 }
    pub static fun typeSpanUsize() -> u32 { 24 }
    pub static fun typeU128() -> u32 { 17 }
    pub static fun typeI128() -> u32 { 18 }
    pub static fun typeF32() -> u32 { 19 }
    pub static fun typeF64() -> u32 { 20 }
    pub static fun typeSpanF32() -> u32 { 21 }
    pub static fun typeSpanF64() -> u32 { 22 }
    pub static fun typeSpanObj() -> u32 { 29 }
    pub static fun typeSimd16() -> u32 { 25 }
    pub static fun typeSimd4() -> u32 { 26 }
    pub static fun typeSimd2() -> u32 { 27 }
    pub static fun typeSimd4F32() -> u32 { 42 }
    pub static fun typeSimd2F64() -> u32 { 50 }
    pub static fun typeSimd8U16() -> u32 { 51 }
    pub static fun typeSpanU16() -> u32 { 43 }
    pub static fun typeSpanI16() -> u32 { 44 }
    pub static fun typeSpanI8() -> u32 { 45 }
    pub static fun typeUser() -> u32 { 16 }
}

test "SemaTy assigns distinct type IDs across scalars, signed/unsigned spans, and SIMD vectors" {
    expect(SemaTy.typeVoid() == 0 && SemaTy.typeBool() != SemaTy.typeU8())
    expect(SemaTy.typeI8() != SemaTy.typeU8() && SemaTy.typeI16() != SemaTy.typeU16())
    expect(SemaTy.typeI32() != SemaTy.typeU32() && SemaTy.typeI64() != SemaTy.typeU64())
    expect(SemaTy.typeSpanU8() != SemaTy.typeSpanI8() && SemaTy.typeSpanU16() != SemaTy.typeSpanI16())
    expect(SemaTy.typeSpanU32() != SemaTy.typeSpanI32() && SemaTy.typeSpanU64() != SemaTy.typeSpanI64())
    expect(SemaTy.typeSimd16() != SemaTy.typeSimd4() && SemaTy.typeSimd4() != SemaTy.typeSimd4F32())
}

/// Flat stride-4 symbol & type table operating over `AstArena` nodes.
