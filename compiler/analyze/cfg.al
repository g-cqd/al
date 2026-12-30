/// `al` shared compiler Control-Flow Graph (CFG) & bitvector dataflow engine (`proven`).
///
/// Single flat CSR substrate powering:
/// - Cooper–Harvey–Kennedy iterative dominators (`compute_idom`) — SSA phi placement & loop detection
/// - Backward 64-slot bitvector liveness (`compute_liveness`) — `deadwood` `dead-store` detection
/// - Forward 64-slot `HeldBitSet` may-hold dataflow (`compute_held_exits`) — `arcleak` `native-handle-leak`
proven mod al.compiler.analyze.cfg

/// Shared zero-allocation CFG dominators, liveness, and obligation dataflow (`proven`, `no_alloc`, `no_recursion`).
pub struct CfgAnalysis {
    pub static fun undef() -> u32 spec { ensures result == 0xFFFF_FFFF } { 0xFFFF_FFFF }
    /// Maximum supported basic-block count (`16,384`, 4× raised).
    pub static fun maxBlocks() -> usize spec { effects no_alloc, no_recursion; ensures result == 16_384 } { 16_384 }
    /// Maximum fixpoint iterations (`256`, 4× raised).
    pub static fun maxIterations() -> u32 spec { effects no_alloc, no_recursion; ensures result == 256 } { 256 }

    /// Intersects two nodes in the Cooper–Harvey–Kennedy dominator tree using RPO numbers.
    private static fun intersect(_ firstInput: u32, _ secondInput: u32, _ idom: Span<u32>, _ rpoPositions: Span<u32>, n: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires n <= 16_384 && n <= idom.count && n <= rpoPositions.count
    } {
        var f1: u32 = firstInput
        var f2: u32 = secondInput
        for _ in 0..16_384 {
            if f1 == f2 || (f1 as usize) >= n || (f2 as usize) >= n {
                break
            }
            let p1: u32 = rpoPositions[f1 as usize]
            let p2: u32 = rpoPositions[f2 as usize]
            if p1 > p2 {
                let nxt: u32 = idom[f1 as usize]
                if nxt == f1 || (nxt as usize) >= n {
                    break
                }
                f1 = nxt
            } else if p2 > p1 {
                let nxt: u32 = idom[f2 as usize]
                if nxt == f2 || (nxt as usize) >= n {
                    break
                }
                f2 = nxt
            } else {
                break
            }
        }
        f1
    }

    private static fun joinPredecessorDominators(
        b: usize, blockCount: usize, _ predecessorOffsets: Span<u32>, _ predecessorColumns: Span<u32>, _ idom: Span<u32>, _ rpoPositions: Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires b < blockCount && blockCount <= 16_384 && blockCount + 1 <= predecessorOffsets.count
        requires blockCount <= idom.count && blockCount <= rpoPositions.count
    } {
        let undefId: u32 = CfgAnalysis.undef()
        let lo = predecessorOffsets[b] as usize
        let hi = predecessorOffsets[b + 1] as usize
        if lo > hi || hi > predecessorColumns.count {
            return undefId
        }
        var newDominator: u32 = undefId
        for e in lo..hi {
            let p: u32 = predecessorColumns[e]
            if (p as usize) < blockCount && idom[p as usize] != undefId {
                newDominator = newDominator == undefId
                ? p
                : CfgAnalysis.intersect(p, newDominator, idom, rpoPositions, n: blockCount)
            }
        }
        newDominator
    }

    /// Computes Cooper–Harvey–Kennedy immediate dominators `idom[0..bb_count)` from CSR predecessor lists.
    /// `rpo_order[0..bb_count)` lists basic blocks in reverse postorder (`rpo_order[0]` = entry block);
    /// `rpo_pos[bb]` is `bb`'s index in `rpo_order`. Returns number of fixpoint iterations.
    pub static fun computeImmediateDominators(
        blockCount: usize,
        _ predecessorOffsets: Span<u32>,
        _ predecessorColumns: Span<u32>,
        _ rpoOrder: Span<u32>,
        _ rpoPositions: Span<u32>,
        idom: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires blockCount <= 16_384 && blockCount + 1 <= predecessorOffsets.count
        requires blockCount <= rpoOrder.count && blockCount <= rpoPositions.count && blockCount <= idom.count
    } {
        if blockCount == 0 {
            return 0
        }
        let undefId: u32 = CfgAnalysis.undef()
        for i in 0..blockCount {
            idom[i] = undefId
        }
        let entry: u32 = rpoOrder[0]
        if (entry as usize) < blockCount {
            idom[entry as usize] = entry
        }

        var iters: u32 = 0
        for _ in 0..256 {
            var changed = false
            iters +%= 1
            for ri in 1..blockCount {
                let b: u32 = rpoOrder[ri]
                if (b as usize) >= blockCount {
                    continue
                }
                let newDominator: u32 = CfgAnalysis.joinPredecessorDominators(
                    b: b as usize, blockCount: blockCount, predecessorOffsets, predecessorColumns, idom, rpoPositions
                )
                if newDominator != undefId && idom[b as usize] != newDominator {
                    idom[b as usize] = newDominator
                    changed = true
                }
            }
            if !changed {
                break
            }
        }
        iters
    }

    /// Backward 64-variable bitvector liveness fixpoint over CSR successor lists (`deadwood` `dead-store`).
    ///
    /// Equations:
    /// - `live_out[b] = OR_{s in succ(b)} live_in[s]`
    /// - `live_in[b]  = use_mask[b] | (live_out[b] & ~def_mask[b])`
    pub static fun computeLiveness(
        blockCount: usize,
        _ successorOffsets: Span<u32>,
        _ successorColumns: Span<u32>,
        _ useMasks: Span<u64>,
        _ definitionMasks: Span<u64>,
        liveIn: inout Span<u64>,
        liveOut: inout Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires blockCount <= 16_384 && blockCount + 1 <= successorOffsets.count
        requires blockCount <= useMasks.count && blockCount <= definitionMasks.count
        requires blockCount <= liveIn.count && blockCount <= liveOut.count
    } {
        for b in 0..blockCount {
            liveIn[b] = useMasks[b]
            liveOut[b] = 0
        }
        var iters: u32 = 0
        for _ in 0..256 {
            var changed = false
            iters +%= 1
            for k in 0..blockCount {
                let b: usize = (blockCount - 1) - k
                let lo = successorOffsets[b] as usize
                let hi = successorOffsets[b + 1] as usize
                var outMask: u64 = 0
                if lo <= hi && hi <= successorColumns.count {
                    for e in lo..hi {
                        let s = successorColumns[e] as usize
                        if s < blockCount {
                            outMask |= liveIn[s]
                        }
                    }
                }
                let inMask: u64 = useMasks[b] | (outMask & (definitionMasks[b] ^ 0xFFFF_FFFF_FFFF_FFFF))
                if outMask != liveOut[b] || inMask != liveIn[b] {
                    liveOut[b] = outMask
                    liveIn[b] = inMask
                    changed = true
                }
            }
            if !changed {
                break
            }
        }
        iters
    }

    private static fun propagateHeldSuccessors(
        b: usize, blockCount: usize, heldOutValue: u64, _ successorOffsets: Span<u32>, _ successorColumns: Span<u32>, heldIn: inout Span<u64>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires b < blockCount && blockCount <= 16_384 && blockCount + 1 <= successorOffsets.count && blockCount <= heldIn.count
    } {
        let lo = successorOffsets[b] as usize
        let hi = successorOffsets[b + 1] as usize
        if lo > hi || hi > successorColumns.count {
            return false
        }
        var changed = false
        for e in lo..hi {
            let s = successorColumns[e] as usize
            if s < blockCount {
                let nextIn: u64 = heldIn[s] | heldOutValue
                if nextIn != heldIn[s] {
                    heldIn[s] = nextIn
                    changed = true
                }
            }
        }
        changed
    }

    /// Forward 64-handle `HeldBitSet` may-hold dataflow fixpoint (`arcleak` `ResourceRule` / `leak-on-exit`).
    pub static fun computeHeldExits(
        blockCount: usize,
        _ successorOffsets: Span<u32>,
        _ successorColumns: Span<u32>,
        _ generateMasks: Span<u64>,
        _ killMasks: Span<u64>,
        _ exitFlags: Span<u8>,
        heldIn: inout Span<u64>,
        heldOut: inout Span<u64>
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires blockCount <= 16_384 && blockCount + 1 <= successorOffsets.count
        requires blockCount <= generateMasks.count && blockCount <= killMasks.count && blockCount <= exitFlags.count
        requires blockCount <= heldIn.count && blockCount <= heldOut.count
    } {
        for b in 0..blockCount {
            heldIn[b] = 0
            heldOut[b] = generateMasks[b]
        }
        for _ in 0..256 {
            var changed = false
            for b in 0..blockCount {
                let heldOutValue: u64 = (heldIn[b] & (killMasks[b] ^ 0xFFFF_FFFF_FFFF_FFFF)) | generateMasks[b]
                if heldOutValue != heldOut[b] {
                    heldOut[b] = heldOutValue
                    changed = true
                }
                if CfgAnalysis.propagateHeldSuccessors(b: b, blockCount: blockCount, heldOutValue: heldOutValue, successorOffsets, successorColumns, &heldIn) {
                    changed = true
                }
            }
            if !changed {
                break
            }
        }
        var leaked: u64 = 0
        for b in 0..blockCount {
            if exitFlags[b] != 0 {
                leaked |= heldOut[b]
            }
        }
        leaked
    }
}

/// C-ABI entry point: Cooper–Harvey–Kennedy iterative dominators over CSR predecessor lists.
pub fun cfgDominators(
    blockCount: usize,
    _ predecessorOffsets: Span<u32>,
    _ predecessorColumns: Span<u32>,
    _ rpoOrder: Span<u32>,
    _ rpoPositions: Span<u32>,
    idom: inout Span<u32>
) -> u32
spec {
    effects no_alloc, no_recursion
    requires blockCount <= 16_384 && blockCount + 1 <= predecessorOffsets.count
    requires blockCount <= rpoOrder.count && blockCount <= rpoPositions.count && blockCount <= idom.count
} {
    CfgAnalysis.computeImmediateDominators(blockCount: blockCount, predecessorOffsets, predecessorColumns, rpoOrder, rpoPositions, &idom)
}

/// C-ABI entry point: backward 64-slot bitvector liveness for `dead-store` analysis.
pub fun cfgLiveness(
    blockCount: usize,
    _ successorOffsets: Span<u32>,
    _ successorColumns: Span<u32>,
    _ useMasks: Span<u64>,
    _ definitionMasks: Span<u64>,
    liveIn: inout Span<u64>,
    liveOut: inout Span<u64>
) -> u32
spec {
    effects no_alloc, no_recursion
    requires blockCount <= 16_384 && blockCount + 1 <= successorOffsets.count
    requires blockCount <= useMasks.count && blockCount <= definitionMasks.count
    requires blockCount <= liveIn.count && blockCount <= liveOut.count
} {
    CfgAnalysis.computeLiveness(blockCount: blockCount, successorOffsets, successorColumns, useMasks, definitionMasks, &liveIn, &liveOut)
}

/// C-ABI entry point: forward 64-slot `HeldBitSet` may-hold dataflow for `native-handle-leak`.
pub fun cfgHeldExits(
    blockCount: usize,
    _ successorOffsets: Span<u32>,
    _ successorColumns: Span<u32>,
    _ generateMasks: Span<u64>,
    _ killMasks: Span<u64>,
    _ exitFlags: Span<u8>,
    heldIn: inout Span<u64>,
    heldOut: inout Span<u64>
) -> u64
spec {
    effects no_alloc, no_recursion
    requires blockCount <= 16_384 && blockCount + 1 <= successorOffsets.count
    requires blockCount <= generateMasks.count && blockCount <= killMasks.count && blockCount <= exitFlags.count
    requires blockCount <= heldIn.count && blockCount <= heldOut.count
} {
    CfgAnalysis.computeHeldExits(blockCount: blockCount, successorOffsets, successorColumns, generateMasks, killMasks, exitFlags, &heldIn, &heldOut)
}

test "CfgAnalysis computes diamond dominators, backward liveness & HeldBitSet leak-on-exit" {
    // Diamond CFG: 0 -> {1, 2}, 1 -> 3, 2 -> 3 (exit at 3)
    var successorOffsets: Span<u32> = [0, 2, 3, 4, 4]
    var successorColumns: Span<u32> = [1, 2, 3, 3]
    var predecessorOffsets: Span<u32> = [0, 0, 1, 2, 4]
    var predecessorColumns: Span<u32> = [0, 0, 1, 2]
    var rpoOrder: Span<u32> = [0, 1, 2, 3]
    var rpoPositions: Span<u32> = [0, 1, 2, 3]
    var idom = Span<u32>(stack: 4)
    let _di: u32 = cfgDominators(blockCount: 4, predecessorOffsets, predecessorColumns, rpoOrder, rpoPositions, &idom)
    let dominatorsValid: bool = idom[0] == 0 && idom[1] == 0 && idom[2] == 0 && idom[3] == 0

    // Liveness: bb0 defs var0 (bit 1) & var1 (bit 2); bb1 uses var0; bb3 uses nothing -> var1 is dead.
    var useMasks: Span<u64> = [0, 1, 0, 0]
    var definitionMasks: Span<u64> = [3, 0, 0, 0]
    var lin = Span<u64>(stack: 4)
    var lout = Span<u64>(stack: 4)
    let _li: u32 = cfgLiveness(blockCount: 4, successorOffsets, successorColumns, useMasks, definitionMasks, &lin, &lout)
    let livenessValid: bool = lout[0] == 1 && lin[1] == 1 && lout[1] == 0

    // HeldBitSet: bb0 acquires fd0 (bit 1) & fd1 (bit 2); bb1 closes both (kill=3); bb2 closes only fd0 (kill=1)
    // -> fd1 (bit 2) leaks along 0 -> 2 -> 3.
    var generateMasks: Span<u64> = [3, 0, 0, 0]
    var killMasks: Span<u64> = [0, 3, 1, 0]
    var exits: Span<u8> = [0, 0, 0, 1]
    var hin = Span<u64>(stack: 4)
    var hout = Span<u64>(stack: 4)
    let leaked: u64 = cfgHeldExits(blockCount: 4, successorOffsets, successorColumns, generateMasks, killMasks, exits, &hin, &hout)
    expect(dominatorsValid)
    expect(livenessValid)
    expect(leaked == 2)
}
