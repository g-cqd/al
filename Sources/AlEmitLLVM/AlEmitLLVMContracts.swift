internal import Contracts

/// Formally verified ABI layout, alignment, coercion, saturating-bound, slice-range, and
/// tagged-enum discriminant invariants for `AlEmitLLVM`.
///
/// Every kernel is verified with `fcheck verify` (`AemiFormal` QF_ABV SMT) and executed directly
/// on the live LLVM IR codegen paths in `LLVMEmitter+Struct`, `LLVMEmitter+Arithmetic`,
/// `LLVMEmitter+RawBuf`, `LLVMEmitter+Slices`, and `LLVMEmitter+Enum`.
public enum AlEmitLLVMContracts {
    /// Maps a scalar LLVM integer/float bit width (`1`, `8`, `16`, `32`, `64`, `128`) to its ABI byte stride/alignment.
    @Pure
    @Proof(.realizes, .smt2("scalarByteStride"))
    @Spec(
        requires: [
            "bitWidth == 1 || bitWidth == 8 || bitWidth == 16 || bitWidth == 32 || bitWidth == 64 || bitWidth == 128"
        ],
        ensures: [
            "result == 1 || result == 2 || result == 4 || result == 8 || result == 16",
            "implies(bitWidth <= 8, result == 1)",
            "implies(bitWidth == 16, result == 2)",
            "implies(bitWidth == 32, result == 4)",
            "implies(bitWidth == 64, result == 8)",
            "implies(bitWidth == 128, result == 16)"
        ]
    )
    public static func scalarByteStride(bitWidth: Int) -> Int {
        if bitWidth <= 8 { return 1 }
        if bitWidth == 16 { return 2 }
        if bitWidth == 32 { return 4 }
        if bitWidth == 64 { return 8 }
        return 16
    }

    /// Rounds `offset` up to the next multiple of power-of-two `alignment` (`1`, `2`, `4`, `8`, or `16`).
    @Pure
    @Proof(.realizes, .smt2("alignUp"))
    @Spec(
        requires: [
            "offset >= 0",
            "offset <= 1073741824",
            "alignment == 1 || alignment == 2 || alignment == 4 || alignment == 8 || alignment == 16"
        ],
        ensures: [
            "result >= offset",
            "result - offset < alignment",
            "(result & (alignment - 1)) == 0"
        ]
    )
    public static func alignUp(offset: Int, alignment: Int) -> Int {
        let mask = alignment - 1
        return (offset + mask) & ~mask
    }

    /// Advances a struct byte offset by one field, respecting `@packed` vs natural ABI alignment.
    @Pure
    @Proof(.realizes, .smt2("nextStructFieldOffset"))
    @Spec(
        requires: [
            "currentOffset >= 0",
            "currentOffset <= 536870912",
            "fieldSize >= 1",
            "fieldSize <= 65536",
            "fieldAlign == 1 || fieldAlign == 2 || fieldAlign == 4 || fieldAlign == 8 || fieldAlign == 16"
        ],
        ensures: [
            "result >= currentOffset + fieldSize",
            "implies(isPacked, result == currentOffset + fieldSize)",
            "implies(!isPacked, result - (currentOffset + fieldSize) < fieldAlign)"
        ]
    )
    public static func nextStructFieldOffset(
        currentOffset: Int,
        fieldSize: Int,
        fieldAlign: Int,
        isPacked: Bool
    ) -> Int {
        let start = isPacked ? currentOffset : alignUp(offset: currentOffset, alignment: fieldAlign)
        return start + fieldSize
    }

    /// Selects the exact LLVM IR integer coercion opcode between `(srcBits, srcSigned)` and `dstBits`:
    /// `0 = noop`, `1 = zext`, `2 = sext`, `3 = trunc`.
    @Pure
    @Proof(.realizes, .smt2("selectIntCoercionKind"))
    @Spec(
        requires: [
            "srcBits == 1 || srcBits == 8 || srcBits == 16 || srcBits == 32 || srcBits == 64 || srcBits == 128",
            "dstBits == 1 || dstBits == 8 || dstBits == 16 || dstBits == 32 || dstBits == 64 || dstBits == 128"
        ],
        ensures: [
            "result >= 0 && result <= 3",
            "implies(srcBits == dstBits, result == 0)",
            "implies(srcBits < dstBits && !srcSigned, result == 1)",
            "implies(srcBits < dstBits && srcSigned, result == 2)",
            "implies(srcBits > dstBits, result == 3)"
        ]
    )
    public static func selectIntCoercionKind(srcBits: Int, dstBits: Int, srcSigned: Bool) -> Int {
        if srcBits == dstBits { return 0 }
        if srcBits < dstBits { return srcSigned ? 2 : 1 }
        return 3
    }

    /// Exact two's-complement maximum signed value for `bits` in `{8, 16, 32, 64}` (`emitSaturatingMul`).
    @Pure
    @Proof(.realizes, .smt2("signedMaxForBits"))
    @Spec(
        requires: ["bits == 8 || bits == 16 || bits == 32 || bits == 64"],
        ensures: [
            "result > 0",
            "implies(bits == 8, result == 127)",
            "implies(bits == 16, result == 32767)",
            "implies(bits == 32, result == 2147483647)"
        ]
    )
    public static func signedMaxForBits(_ bits: Int) -> Int64 {
        if bits == 8 { return 127 }
        if bits == 16 { return 32_767 }
        if bits == 32 { return 2_147_483_647 }
        return Int64.max
    }

    /// Exact two's-complement minimum signed value for `bits` in `{8, 16, 32, 64}` (`emitSaturatingMul`).
    @Pure
    @Proof(.realizes, .smt2("signedMinForBits"))
    @Spec(
        requires: ["bits == 8 || bits == 16 || bits == 32 || bits == 64"],
        ensures: [
            "result < 0",
            "implies(bits == 8, result == -128)",
            "implies(bits == 16, result == -32768)",
            "implies(bits == 32, result == -2147483648)"
        ]
    )
    public static func signedMinForBits(_ bits: Int) -> Int64 {
        if bits == 8 { return -128 }
        if bits == 16 { return -32_768 }
        if bits == 32 { return -2_147_483_648 }
        return Int64.min
    }

    /// Exact unsigned truncation bitmask for constant `.rodata` scalar array interning (`1`, `8`, `16`, `32`).
    @Pure
    @Proof(.realizes, .smt2("scalarValueMask"))
    @Spec(
        requires: ["bitWidth == 1 || bitWidth == 8 || bitWidth == 16 || bitWidth == 32"],
        ensures: [
            "result >= 1",
            "implies(bitWidth == 1, result == 1)",
            "implies(bitWidth == 8, result == 255)",
            "implies(bitWidth == 16, result == 65535)",
            "implies(bitWidth == 32, result == 4294967295)"
        ]
    )
    public static func scalarValueMask(bitWidth: Int) -> UInt64 {
        if bitWidth == 1 { return 0x1 }
        if bitWidth == 8 { return 0xFF }
        if bitWidth == 16 { return 0xFFFF }
        return 0xFFFF_FFFF
    }

    /// Validates a span slice range (`lo..hi` or `lo..=hi`) against `baseLen` without overflow.
    @Pure
    @Proof(.realizes, .smt2("isValidSliceRange"))
    @Spec(
        requires: ["baseLen >= 0", "baseLen <= 1073741824"],
        ensures: [
            "implies(result, start >= 0 && start <= end)",
            "implies(result && !inclusive, end <= baseLen)",
            "implies(result && inclusive, end < baseLen)"
        ]
    )
    public static func isValidSliceRange(start: Int, end: Int, baseLen: Int, inclusive: Bool) -> Bool {
        if start < 0 || end < start { return false }
        return inclusive ? end < baseLen : end <= baseLen
    }

    /// Exact resulting element count of a validated span slice (`lo..hi` or `lo..=hi`).
    @Pure
    @Proof(.realizes, .smt2("sliceLength"))
    @Spec(
        requires: [
            "baseLen >= 0",
            "baseLen <= 1073741824",
            "start >= 0",
            "start <= end",
            "implies(!inclusive, end <= baseLen)",
            "implies(inclusive, end < baseLen)"
        ],
        ensures: [
            "result >= 0",
            "result <= baseLen",
            "implies(!inclusive, result == end - start)",
            "implies(inclusive, result == end - start + 1)"
        ]
    )
    public static func sliceLength(start: Int, end: Int, baseLen: Int, inclusive: Bool) -> Int {
        inclusive ? (end - start + 1) : (end - start)
    }

    /// Validates that an LLVM `%enum.Name` `i8` discriminant tag fits cleanly without truncation (`0 ..< min(caseCount, 256)`).
    @Pure
    @Proof(.realizes, .smt2("isValidEnumTag"))
    @Spec(
        requires: ["caseCount >= 1", "caseCount <= 256"],
        ensures: [
            "result == (tag >= 0 && tag < caseCount)",
            "implies(result, tag >= 0 && tag <= 255)"
        ]
    )
    public static func isValidEnumTag(tag: Int64, caseCount: Int64) -> Bool {
        tag >= 0 && tag < caseCount
    }

    /// **Short-Circuit Checked-Expression Lowering Safety (`6120623`):**
    /// A ternary `cond ? a : b` or switch arm may use branchless LLVM `select` ONLY when neither arm
    /// can trap (checked `+`/`-`/`*` with runtime checks enabled, div/mod, or calls must branch instead!).
    @Pure
    @Proof(.realizes, .smt2("canUseBranchlessSelect"))
    @Spec(
        ensures: [
            "implies(runtimeChecksEnabled && hasCheckedArith, !result)",
            "implies(hasSideEffectsOrTrap, !result)",
            "implies(!hasSideEffectsOrTrap && (!runtimeChecksEnabled || !hasCheckedArith), result)"
        ]
    )
    public static func canUseBranchlessSelect(
        runtimeChecksEnabled: Bool,
        hasCheckedArith: Bool,
        hasSideEffectsOrTrap: Bool
    ) -> Bool {
        !hasSideEffectsOrTrap && (!runtimeChecksEnabled || !hasCheckedArith)
    }

    /// **Signed Saturating Multiplication Overflow Sign Theorem (`emitSaturatingMul`):**
    /// When `lhs * rhs` overflows signed 64-bit arithmetic, the exact mathematical sign of the product is
    /// negative iff `(lhs ^ rhs) < 0`, so clamping to `Int64.min` when `(lhs ^ rhs) < 0` and `Int64.max`
    /// otherwise is exact for all non-zero operands!
    @Pure
    @Proof(.realizes, .smt2("signedMulSignBitMatchesProduct"))
    @Spec(
        requires: ["lhs != 0", "rhs != 0"],
        ensures: ["result == ((lhs < 0) != (rhs < 0))"]
    )
    public static func signedMulSignBitMatchesProduct(lhs: Int64, rhs: Int64) -> Bool {
        (lhs ^ rhs) < 0
    }

    /// **Target CPU Feature Baseline Theorem (`InProcessLLVM` / `PureLlvm`):**
    /// Maps `(isMacOSArm64, isX86_64, isPortable)` to a baseline CPU tier that guarantees
    /// hardware LSE atomics + SHA3 (`XAR`/`EOR3`) on macOS ARM64 (`apple-m1`) and AVX2/BMI2/FMA
    /// on x86-64 (`x86-64-v3`). Returns: `0 = generic`, `1 = apple-m1`, `2 = x86-64-v3`.
    @Pure
    @Proof(.realizes, .smt2("portableTargetCPUTier"))
    @Spec(
        ensures: [
            "result >= 0 && result <= 2",
            "implies(isMacOSArm64, result == 1)",
            "implies(!isMacOSArm64 && isX86_64, result == 2)",
            "implies(!isMacOSArm64 && !isX86_64, result == 0)"
        ]
    )
    public static func portableTargetCPUTier(isMacOSArm64: Bool, isX86_64: Bool) -> Int {
        if isMacOSArm64 { return 1 }
        if isX86_64 { return 2 }
        return 0
    }

    /// **Unsigned Checked-Add Wrap-Detection Theorem (`llvm.uadd.with.overflow`):**
    /// `(a &+ b) < a` holds iff the exact mathematical sum `a + b` exceeds `UInt64.max`.
    @Pure
    @Proof(.realizes, .smt2("uaddWrapDetectsOverflow"))
    @Spec(
        ensures: [
            "result == ((a &+ b) < a)",
            "implies(result, (a &+ b) < b)",
            "implies(!result, (a &+ b) >= a && (a &+ b) >= b)"
        ]
    )
    public static func uaddWrapDetectsOverflow(a: UInt64, b: UInt64) -> Bool {
        (a &+ b) < a
    }
}
