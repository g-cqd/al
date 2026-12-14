internal import Contracts

/// Formally verified Apple Neural Engine (`weights/weight.bin`) binary container alignment
/// and Apple GPU Metal threadgroup grid-dispatch invariants for `AlEmitMetal`.
public enum AlEmitMetalContracts {
    /// Rounds a byte size up to the Apple Neural Engine 4096-byte page boundary without overflow.
    @Pure
    @Proof(.realizes, .smt2("aneAlignPage"))
    @Spec(
        requires: ["bytes >= 0", "bytes <= 1073741824"],
        ensures: [
            "result >= bytes",
            "result - bytes < 4096",
            "(result & 4095) == 0"
        ]
    )
    public static func aneAlignPage(_ bytes: Int) -> Int {
        let mask = 4095
        return (bytes + mask) & ~mask
    }

    /// Computes the exact 64-byte `0xDEAD_BEEF` tensor header offset (`64 + 64 * index`) inside `weight.bin`.
    @Pure
    @Proof(.realizes, .smt2("aneHeaderOffset"))
    @Spec(
        requires: ["index >= 0", "index < 65536"],
        ensures: [
            "result == 64 + 64 * index",
            "result >= 64",
            "(result & 63) == 0"
        ]
    )
    public static func aneHeaderOffset(index: Int) -> Int {
        64 + 64 * index
    }

    /// Computes the 4 KiB-aligned payload data start offset past all `tensorCount` 64-byte headers.
    @Pure
    @Proof(.realizes, .smt2("aneDataStartOffset"))
    @Spec(
        requires: ["tensorCount >= 0", "tensorCount <= 65536"],
        ensures: [
            "result >= 4096",
            "(result & 4095) == 0",
            "result >= 64 + 64 * (tensorCount > 0 ? tensorCount : 1)"
        ]
    )
    public static func aneDataStartOffset(tensorCount: Int) -> Int {
        let slots = tensorCount > 0 ? tensorCount : 1
        return aneAlignPage(64 + 64 * slots)
    }

    /// Computes the exact Metal 1D threadgroup dispatch count `ceil(totalWork / 2^threadsPerGroupShift)`
    /// for Apple AGX SIMD-group-aligned power-of-two threadgroup sizes (`32, 64, 128, 256, 512, 1024`).
    /// Guarantees full coverage (`(result << shift) >= totalWork`) with zero wasted threadgroups.
    @Pure
    @Proof(.realizes, .smt2("metalGridThreadgroups"))
    @Spec(
        requires: [
            "totalWork >= 1", "totalWork <= 1073741824",
            "threadsPerGroupShift >= 5", "threadsPerGroupShift <= 10"
        ],
        ensures: [
            "result >= 1",
            "(result << threadsPerGroupShift) >= totalWork",
            "((result - 1) << threadsPerGroupShift) < totalWork"
        ]
    )
    public static func metalGridThreadgroups(totalWork: Int, threadsPerGroupShift: Int) -> Int {
        let groupSize = 1 << threadsPerGroupShift
        return (totalWork + groupSize - 1) >> threadsPerGroupShift
    }

    /// CuTe XOR swizzling for bank-conflict-free threadgroup SRAM (`addrspace(3)`) tiling on Apple GPU:
    /// maps `(row, colChunk)` into a zero-padding bijective column chunk `colChunk ^ (row & mask)`
    /// (involution: `cuteXorSwizzle(row, cuteXorSwizzle(row, c, mask), mask) == c`, zero wasted SRAM!).
    @Pure
    @Proof(.realizes, .smt2("cuteXorSwizzle"))
    @Spec(
        requires: [
            "row >= 0", "row < 64",
            "colChunk >= 0", "colChunk <= mask",
            "mask == 3 || mask == 7"
        ],
        ensures: [
            "result >= 0",
            "result <= mask",
            "(result ^ (row & mask)) == colChunk"
        ]
    )
    public static func cuteXorSwizzle(row: Int, colChunk: Int, mask: Int) -> Int {
        colChunk ^ (row & mask)
    }
}
