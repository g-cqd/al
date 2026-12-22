/// Native AOT showcase exercising Study 29 & Study 30 frontier performance primitives end-to-end:
/// MSHR 8-way `BatchLookup`, cache-optimal `EytzingerSearch`, 4-byte `NichePackedU32`,
/// dual-verified `Simd16` `LogScan`, and `PcoLower` (4-way monoid + zero-div Barrett Sudoku).
proven mod examples.frontier_perf_demo

use al.std.compiler.pco_lower
use al.std.compiler.proof_opt
use al.std.core.batch_lookup
use al.std.core.eytzinger
use al.std.core.niche_pack
use al.std.io.stdio
use al.std.text.log_scan

/// End-to-end verification helpers for Study 29 & Study 30 frontier primitives (`proven`).
pub struct FrontierChecks: Sendable {
    /// Verifies MSHR 8-way `BatchLookup` and Eytzinger BFS `lowerBoundBatch8` bit-exact equivalence.
    pub static fun checkSearchMLP() -> bool
    spec { effects no_alloc, no_recursion } {
        var sorted = Span<u64>(stack: 31)
        for i in 0..31 {
            sorted[i] = ((i as u64) +% 1) *% 100
        }
        var eytz = Span<u64>(stack: 32)
        if !EytzingerSearch.build(sorted, len: 31, &eytz) {
            return false
        }
        let keys: Span<u64> = [50, 100, 1550, 1600, 3099, 3100, 3101, 750]
        var idxB = Span<usize>(stack: 8)
        var nodeE = Span<usize>(stack: 8)
        BatchLookup.lowerBoundBatch8(sorted, len: 31, keys, &idxB)
        EytzingerSearch.lowerBoundBatch8(eytz, len: 31, keys, &nodeE)
        for k in 0..8 {
            let bVal: u64 = idxB[k] < 31 ? sorted[idxB[k]] : 0
            let eVal: u64 = nodeE[k] > 0 ? eytz[nodeE[k]] : 0
            if bVal != eVal {
                return false
            }
        }
        true
    }

    /// Verifies 4-byte `NichePackedU32`, `LogScan` SIMD == scalar equivalence, and `PcoLower` kernels.
    pub static fun checkCompressionAndPco() -> bool
    spec { effects unsafe, no_alloc, no_recursion } {
        let nl: NicheLayout = ProofOpt.nicheSentinel(minVal: 0, maxVal: 3328, bitWidth: 32)
        if !nl.hasNiche || nl.compactBytes != 4 {
            return false
        }
        let sent = nl.sentinel as u32
        var packed = Span<u32>(stack: 8)
        NichePackedU32.fillNone(&packed, len: 8, sentinel: sent)
        let ok0: bool = NichePackedU32.setSome(&packed, index: 1, value: 1200, minVal: 0, maxVal: 3328, sentinel: sent)
        let ok1: bool = NichePackedU32.setSome(&packed, index: 5, value: 2128, minVal: 0, maxVal: 3328, sentinel: sent)
        let sumOk: bool = ok0 && ok1 && NichePackedU32.sumPresent(packed, len: 8, sentinel: sent) == 3328

        let log: Span<u8> = "INFO start\nWARN retry\nERROR fail\nINFO end\n"
        let sc: usize = LogScan.countByteScalar(log, length: log.count, '\n')
        let sv: usize = LogScan.countByteSimd(log, length: log.count, '\n')
        let tc: LogTriageCounts = LogScan.triageLines(log, length: log.count)

        let xs: Span<u64> = [100, 200, 300, 400, 500, 600, 700, 800]
        let r4: u64 = PcoLower.reduceAddModQ(xs, len: 8, modQ: 3329, hasAssocAxiom: true, hasIdAxiom: true, isSecret: false)
        let r1: u64 = PcoLower.reduceAddModQ(xs, len: 8, modQ: 3329, hasAssocAxiom: false, hasIdAxiom: true, isSecret: false)
        let p80: u32 = PcoLower.sudokuRowColPacked(80)
        sumOk && sc == sv && sc == 4 && tc.errorLines == 1 && tc.warnLines == 1 && r4 == r1 && p80 == 0x88
    }
}

/// Executes all frontier performance correctness checks natively and prints `frontier_perf_demo: ALL PASS`.
pub fun main() -> i32 {
    let ok1: bool = FrontierChecks.checkSearchMLP()
    let ok2: bool = unsafe { FrontierChecks.checkCompressionAndPco() }
    if ok1 && ok2 {
        let msg: Span<u8> = "frontier_perf_demo: ALL PASS (Batch8 + Eytzinger + Niche4B + Simd16 + PcoLower)"
        Console.println(msg)
        return 0
    }
    let failMsg: Span<u8> = "frontier_perf_demo: FAIL"
    Console.println(failMsg)
    1
}
