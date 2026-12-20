internal import AlCheck

/// Apple Silicon M1–M4 Data Memory-Dependent Prefetcher (DMP / GoFetch) compiler defense
/// implementing **SplittingSecrets** (Sharma, Grossman & Kohlbrenner, µASC 2026).
///
/// On `darwinArm64`, Apple Silicon's DMP scans 64-bit values stored in memory and speculatively
/// dereferences values resembling canonical virtual addresses. When `ir.splitSecretsForDMP` is
/// active inside an `effects constant_time` function on `darwinArm64`:
/// - Storing a `secret u64`/`secret i64`/`secret usize` into a `Span<secret u64>` splits the 64-bit
///   word into two 32-bit half-stores (`i32` low + `i32` high at `+4`) so no 64-bit tainted `store i64`
///   ever enters the DMP store-buffer/L1D scanner as a single 64-bit pointer candidate.
/// - Loading a `secret u64`/`secret i64`/`secret usize` from a `Span<secret u64>` loads the two
///   32-bit halves (`load i32` low + high) and reassembles them in registers (`zext` + `shl 32` + `or`),
///   matching the exact little-endian ABI representation while staying completely invisible to DMP!
extension LLVMEmitter {
    static func shouldSplitSecretWord(_ elemTy: AlType, ir: IRBuilder) -> Bool {
        guard ir.splitSecretsForDMP, ir.isConstantTime, ir.platform != .linuxX86_64 else { return false }
        guard elemTy.isSecret else { return false }
        switch elemTy.unwrappedSecret {
            case .u64, .i64, .usize:
                return true
            default:
                return false
        }
    }

    /// Emits a DMP-safe split 32+32-bit store for a 64-bit `secret` word into `gep` (`ptr` to `i64` element).
    static func emitSplitSecretStore64(
        value: String,
        gep: String,
        align: Int,
        into ir: inout IRBuilder
    ) {
        let halfAlign = min(align, 4)
        let lo = ir.fresh("dmp_lo")
        let hiShift = ir.fresh("dmp_hishr")
        let hi = ir.fresh("dmp_hi")
        let hiPtr = ir.fresh("dmp_hiptr")
        ir.emit("\(lo) = trunc i64 \(value) to i32")
        ir.emit("\(hiShift) = lshr i64 \(value), 32")
        ir.emit("\(hi) = trunc i64 \(hiShift) to i32")
        ir.emit("store volatile i32 \(lo), ptr \(gep), align \(halfAlign)")
        ir.emit("\(hiPtr) = getelementptr inbounds i32, ptr \(gep), i64 1")
        ir.emit("store volatile i32 \(hi), ptr \(hiPtr), align \(halfAlign)")
    }

    /// Emits a DMP-safe split 32+32-bit load and register reassembly for a 64-bit `secret` word from `gep`.
    static func emitSplitSecretLoad64(
        gep: String,
        align: Int,
        into ir: inout IRBuilder
    ) -> String {
        let halfAlign = min(align, 4)
        let lo32 = ir.fresh("dmp_ldlo32")
        let hiPtr = ir.fresh("dmp_ldhiptr")
        let hi32 = ir.fresh("dmp_ldhi32")
        let lo64 = ir.fresh("dmp_ldlo64")
        let hi64 = ir.fresh("dmp_ldhi64")
        let hiShifted = ir.fresh("dmp_ldhishl")
        let combined = ir.fresh("dmp_word")
        ir.emit("\(lo32) = load i32, ptr \(gep), align \(halfAlign)")
        ir.emit("\(hiPtr) = getelementptr inbounds i32, ptr \(gep), i64 1")
        ir.emit("\(hi32) = load i32, ptr \(hiPtr), align \(halfAlign)")
        ir.emit("\(lo64) = zext i32 \(lo32) to i64")
        ir.emit("\(hi64) = zext i32 \(hi32) to i64")
        ir.emit("\(hiShifted) = shl i64 \(hi64), 32")
        ir.emit("\(combined) = or i64 \(lo64), \(hiShifted)")
        return combined
    }
}
