/// Pure-`al` shared compiler Control-Flow Graph (CFG) & bitvector dataflow engine (`proven`).
///
/// Single flat CSR substrate powering:
/// - Cooper–Harvey–Kennedy iterative dominators (`compute_idom`) — SSA phi placement & loop detection
/// - Backward 64-slot bitvector liveness (`compute_liveness`) — `deadwood` `dead-store` detection
/// - Forward 64-slot `HeldBitSet` may-hold dataflow (`compute_held_exits`) — `arcleak` `native-handle-leak`
proven mod al.bootstrap.analyze.cfg

/// Shared zero-allocation CFG dominators, liveness, and obligation dataflow (`proven`, `no_alloc`, `no_recursion`).
pub struct CfgAnalysis {
    pub fun undef() -> u32 spec { ensures result == 0xFFFF_FFFF } { 0xFFFF_FFFF }

    /// Intersects two nodes in the Cooper–Harvey–Kennedy dominator tree using RPO numbers.
    private fun intersect(_ b1_in: u32, _ b2_in: u32, _ idom: Span<u32>, _ rpo_pos: Span<u32>, n: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires n <= 4_096 && n <= idom.count && n <= rpo_pos.count
    } {
        var f1: u32 = b1_in
        var f2: u32 = b2_in
        for _ in 0..4_096 {
            if f1 == f2 || (f1 as usize) >= n || (f2 as usize) >= n { break }
            let p1: u32 = rpo_pos[f1 as usize]
            let p2: u32 = rpo_pos[f2 as usize]
            if p1 > p2 {
                let nxt: u32 = idom[f1 as usize]
                if nxt == f1 || (nxt as usize) >= n { break }
                f1 = nxt
            } else if p2 > p1 {
                let nxt: u32 = idom[f2 as usize]
                if nxt == f2 || (nxt as usize) >= n { break }
                f2 = nxt
            } else {
                break
            }
        }
        f1
    }

    private fun join_pred_idom(
        b: usize, bb_count: usize, _ pred_off: Span<u32>, _ pred_col: Span<u32>, _ idom: Span<u32>, _ rpo_pos: Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires b < bb_count && bb_count <= 4_096 && bb_count + 1 <= pred_off.count
        requires bb_count <= idom.count && bb_count <= rpo_pos.count
    } {
        let nil: u32 = CfgAnalysis.undef()
        let lo: usize = pred_off[b] as usize
        let hi: usize = pred_off[b + 1] as usize
        if lo > hi || hi > pred_col.count { return nil }
        var new_idom: u32 = nil
        for e in lo..hi {
            let p: u32 = pred_col[e]
            if (p as usize) < bb_count && idom[p as usize] != nil {
                new_idom = new_idom == nil
                    ? p
                    : CfgAnalysis.intersect(p, new_idom, idom, rpo_pos, n: bb_count)
            }
        }
        new_idom
    }

    /// Computes Cooper–Harvey–Kennedy immediate dominators `idom[0..bb_count)` from CSR predecessor lists.
    /// `rpo_order[0..bb_count)` lists basic blocks in reverse postorder (`rpo_order[0]` = entry block);
    /// `rpo_pos[bb]` is `bb`'s index in `rpo_order`. Returns number of fixpoint iterations.
    pub fun compute_idom(
        bb_count: usize,
        _ pred_off: Span<u32>,
        _ pred_col: Span<u32>,
        _ rpo_order: Span<u32>,
        _ rpo_pos: Span<u32>,
        mut idom: Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires bb_count <= 4_096 && bb_count + 1 <= pred_off.count
        requires bb_count <= rpo_order.count && bb_count <= rpo_pos.count && bb_count <= idom.count
    } {
        if bb_count == 0 { return 0 }
        let nil: u32 = CfgAnalysis.undef()
        for i in 0..bb_count { idom[i] = nil }
        let entry: u32 = rpo_order[0]
        if (entry as usize) < bb_count { idom[entry as usize] = entry }

        var iters: u32 = 0
        for _ in 0..64 {
            var changed: bool = false
            iters = iters +% 1
            for ri in 1..bb_count {
                let b: u32 = rpo_order[ri]
                if (b as usize) >= bb_count { continue }
                let new_idom: u32 = CfgAnalysis.join_pred_idom(
                    b: b as usize, bb_count: bb_count, pred_off, pred_col, idom, rpo_pos
                )
                if new_idom != nil && idom[b as usize] != new_idom {
                    idom[b as usize] = new_idom
                    changed = true
                }
            }
            if !changed { break }
        }
        iters
    }

    /// Backward 64-variable bitvector liveness fixpoint over CSR successor lists (`deadwood` `dead-store`).
    ///
    /// Equations:
    /// - `live_out[b] = OR_{s in succ(b)} live_in[s]`
    /// - `live_in[b]  = use_mask[b] | (live_out[b] & ~def_mask[b])`
    pub fun compute_liveness(
        bb_count: usize,
        _ succ_off: Span<u32>,
        _ succ_col: Span<u32>,
        _ use_mask: Span<u64>,
        _ def_mask: Span<u64>,
        mut live_in: Span<u64>,
        mut live_out: Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires bb_count <= 4_096 && bb_count + 1 <= succ_off.count
        requires bb_count <= use_mask.count && bb_count <= def_mask.count
        requires bb_count <= live_in.count && bb_count <= live_out.count
    } {
        for b in 0..bb_count {
            live_in[b] = use_mask[b]
            live_out[b] = 0
        }
        var iters: u32 = 0
        for _ in 0..64 {
            var changed: bool = false
            iters = iters +% 1
            for k in 0..bb_count {
                let b: usize = (bb_count - 1) - k
                let lo: usize = succ_off[b] as usize
                let hi: usize = succ_off[b + 1] as usize
                var out_m: u64 = 0
                if lo <= hi && hi <= succ_col.count {
                    for e in lo..hi {
                        let s: usize = succ_col[e] as usize
                        if s < bb_count { out_m = out_m | live_in[s] }
                    }
                }
                let in_m: u64 = use_mask[b] | (out_m & (def_mask[b] ^ 0xFFFF_FFFF_FFFF_FFFF))
                if out_m != live_out[b] || in_m != live_in[b] {
                    live_out[b] = out_m
                    live_in[b] = in_m
                    changed = true
                }
            }
            if !changed { break }
        }
        iters
    }

    private fun propagate_held_succs(
        b: usize, bb_count: usize, h_out: u64, _ succ_off: Span<u32>, _ succ_col: Span<u32>, mut held_in: Span<u64>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires b < bb_count && bb_count <= 4_096 && bb_count + 1 <= succ_off.count && bb_count <= held_in.count
    } {
        let lo: usize = succ_off[b] as usize
        let hi: usize = succ_off[b + 1] as usize
        if lo > hi || hi > succ_col.count { return false }
        var changed: bool = false
        for e in lo..hi {
            let s: usize = succ_col[e] as usize
            if s < bb_count {
                let next_in: u64 = held_in[s] | h_out
                if next_in != held_in[s] {
                    held_in[s] = next_in
                    changed = true
                }
            }
        }
        changed
    }

    /// Forward 64-handle `HeldBitSet` may-hold dataflow fixpoint (`arcleak` `ResourceRule` / `leak-on-exit`).
    pub fun compute_held_exits(
        bb_count: usize,
        _ succ_off: Span<u32>,
        _ succ_col: Span<u32>,
        _ gen_mask: Span<u64>,
        _ kill_mask: Span<u64>,
        _ exit_flags: Span<u8>,
        mut held_in: Span<u64>,
        mut held_out: Span<u64>
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires bb_count <= 4_096 && bb_count + 1 <= succ_off.count
        requires bb_count <= gen_mask.count && bb_count <= kill_mask.count && bb_count <= exit_flags.count
        requires bb_count <= held_in.count && bb_count <= held_out.count
    } {
        for b in 0..bb_count {
            held_in[b] = 0
            held_out[b] = gen_mask[b]
        }
        for _ in 0..64 {
            var changed: bool = false
            for b in 0..bb_count {
                let h_out: u64 = (held_in[b] & (kill_mask[b] ^ 0xFFFF_FFFF_FFFF_FFFF)) | gen_mask[b]
                if h_out != held_out[b] { held_out[b] = h_out; changed = true }
                if CfgAnalysis.propagate_held_succs(b: b, bb_count: bb_count, h_out: h_out, succ_off, succ_col, mut held_in) {
                    changed = true
                }
            }
            if !changed { break }
        }
        var leaked: u64 = 0
        for b in 0..bb_count {
            if exit_flags[b] != 0 { leaked = leaked | held_out[b] }
        }
        leaked
    }
}

/// C-ABI entry point: Cooper–Harvey–Kennedy iterative dominators over CSR predecessor lists.
pub fun al_cfg_dominators(
    bb_count: usize,
    _ pred_off: Span<u32>,
    _ pred_col: Span<u32>,
    _ rpo_order: Span<u32>,
    _ rpo_pos: Span<u32>,
    mut idom: Span<u32>
) -> u32
spec {
    effects no_alloc, no_recursion
    requires bb_count <= 4_096 && bb_count + 1 <= pred_off.count
    requires bb_count <= rpo_order.count && bb_count <= rpo_pos.count && bb_count <= idom.count
} {
    CfgAnalysis.compute_idom(bb_count: bb_count, pred_off, pred_col, rpo_order, rpo_pos, mut idom)
}

/// C-ABI entry point: backward 64-slot bitvector liveness for `dead-store` analysis.
pub fun al_cfg_liveness(
    bb_count: usize,
    _ succ_off: Span<u32>,
    _ succ_col: Span<u32>,
    _ use_mask: Span<u64>,
    _ def_mask: Span<u64>,
    mut live_in: Span<u64>,
    mut live_out: Span<u64>
) -> u32
spec {
    effects no_alloc, no_recursion
    requires bb_count <= 4_096 && bb_count + 1 <= succ_off.count
    requires bb_count <= use_mask.count && bb_count <= def_mask.count
    requires bb_count <= live_in.count && bb_count <= live_out.count
} {
    CfgAnalysis.compute_liveness(bb_count: bb_count, succ_off, succ_col, use_mask, def_mask, mut live_in, mut live_out)
}

/// C-ABI entry point: forward 64-slot `HeldBitSet` may-hold dataflow for `native-handle-leak`.
pub fun al_cfg_held_exits(
    bb_count: usize,
    _ succ_off: Span<u32>,
    _ succ_col: Span<u32>,
    _ gen_mask: Span<u64>,
    _ kill_mask: Span<u64>,
    _ exit_flags: Span<u8>,
    mut held_in: Span<u64>,
    mut held_out: Span<u64>
) -> u64
spec {
    effects no_alloc, no_recursion
    requires bb_count <= 4_096 && bb_count + 1 <= succ_off.count
    requires bb_count <= gen_mask.count && bb_count <= kill_mask.count && bb_count <= exit_flags.count
    requires bb_count <= held_in.count && bb_count <= held_out.count
} {
    CfgAnalysis.compute_held_exits(bb_count: bb_count, succ_off, succ_col, gen_mask, kill_mask, exit_flags, mut held_in, mut held_out)
}

test "CfgAnalysis computes diamond dominators, backward liveness & HeldBitSet leak-on-exit" {
    // Diamond CFG: 0 -> {1, 2}, 1 -> 3, 2 -> 3 (exit at 3)
    var succ_off: Span<u32> = [0, 2, 3, 4, 4]
    var succ_col: Span<u32> = [1, 2, 3, 3]
    var pred_off: Span<u32> = [0, 0, 1, 2, 4]
    var pred_col: Span<u32> = [0, 0, 1, 2]
    var rpo_ord: Span<u32> = [0, 1, 2, 3]
    var rpo_pos: Span<u32> = [0, 1, 2, 3]
    var idom: Span<u32> = StackBuf.alloc_u32(4)
    let _di: u32 = al_cfg_dominators(bb_count: 4, pred_off, pred_col, rpo_ord, rpo_pos, mut idom)
    let dom_ok: bool = idom[0] == 0 && idom[1] == 0 && idom[2] == 0 && idom[3] == 0

    // Liveness: bb0 defs var0 (bit 1) & var1 (bit 2); bb1 uses var0; bb3 uses nothing -> var1 is dead!
    var use_m: Span<u64> = [0, 1, 0, 0]
    var def_m: Span<u64> = [3, 0, 0, 0]
    var lin: Span<u64> = StackBuf.alloc_u64(4)
    var lout: Span<u64> = StackBuf.alloc_u64(4)
    let _li: u32 = al_cfg_liveness(bb_count: 4, succ_off, succ_col, use_m, def_m, mut lin, mut lout)
    let live_ok: bool = lout[0] == 1 && lin[1] == 1 && lout[1] == 0

    // HeldBitSet: bb0 acquires fd0 (bit 1) & fd1 (bit 2); bb1 closes both (kill=3); bb2 closes only fd0 (kill=1)
    // -> fd1 (bit 2) leaks along 0 -> 2 -> 3!
    var gen_m: Span<u64> = [3, 0, 0, 0]
    var kill_m: Span<u64> = [0, 3, 1, 0]
    var exits: Span<u8> = [0, 0, 0, 1]
    var hin: Span<u64> = StackBuf.alloc_u64(4)
    var hout: Span<u64> = StackBuf.alloc_u64(4)
    let leaked: u64 = al_cfg_held_exits(bb_count: 4, succ_off, succ_col, gen_m, kill_m, exits, mut hin, mut hout)
    dom_ok && live_ok && leaked == 2
}
