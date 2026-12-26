/// Math Intrinsic Type Classifier for `LlvmRtHeader` (Wave 44 `t808`).
///
/// Pure `Math.*` parameter/return type classification; LLVM text IR runtime helpers were retired
/// when `al emit-llvm` unified onto `DriverEmitLlvm` (`LLVMPrintModuleToString`).
proven mod compiler.emit.llvm_rt_neon

use compiler.parser.cursor

/// Pure `Math.*` intrinsic type-id classifier.
pub struct LlvmRtNeon {
    private static fun isMath64(_ src: Span<u8>, mo: usize, ml: usize) -> bool {
        if ml < 2 || mo +% ml > src.count { return false }
        (src[mo +% ml -% 2] == 54 && src[mo +% ml -% 1] == 52)
            || (ml >= 3 && src[mo] == 'f' && src[mo +% 1] == 54 && src[mo +% 2] == 52)
    }

    private static fun isMathF16(_ src: Span<u8>, mo: usize, ml: usize, isRet: bool) -> bool {
        ml == 12 && mo +% 3 <= src.count && src[mo] == 'f' && src[mo +% 1] == (isRet ? '3' : '1') && src[mo +% 2] == (isRet ? '2' : '6')
    }

    private static fun isMathBitcastInt(_ src: Span<u8>, mo: usize, ml: usize, isRet: bool) -> bool {
        if ml != 9 || mo +% 7 > src.count { return false }
        isRet ? (src[mo] == 'f' && src[mo +% 5] == 'B') : (src[mo] == 'b' && src[mo +% 6] == 'F')
    }

    /// Returns the LLVM type ID (`3=i16`, `4=i32`, `5=i64`, `18=f32`, `19=f64`) for a `Math.*` intrinsic param or return.
    pub static fun mathTypeId(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32, isRet: bool) -> u32 {
        let mt: u64 = (mtok as usize) < tokens.count ? tokens[mtok as usize] : 0
        let mo: usize = tokenOffset(mt)
        let ml: usize = tokenLength(mt)
        if LlvmRtNeon.isMathF16(src, mo: mo, ml: ml, isRet: isRet) { return 3 }
        let is64: bool = LlvmRtNeon.isMath64(src, mo: mo, ml: ml)
        if LlvmRtNeon.isMathBitcastInt(src, mo: mo, ml: ml, isRet: isRet) { return is64 ? 5 : 4 }
        is64 ? 19 : 18
    }
}
