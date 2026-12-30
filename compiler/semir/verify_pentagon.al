/// Formally verified Tier-1 Pentagon relational graph over `SemInst` SSA IDs (`proven`).
///
/// Tracks `strictLess` (`a < b`) and `lessOrEqual` (`a <= b`) over up to 64 SSA nodes per function
/// in two flat 64-word bitmatrices (`ltRows[64]`, `leRows[64]` — only 1 KB total stack footprint).
/// Transitive reachability executes bit-parallel BFS in O(V) 64-bit word operations.
proven mod compiler.semir.verify_pentagon

/// Bit-parallel Tier-1 Pentagon relational domain (`strictLess` & `lessOrEqual`, `proven`, zero alloc).
pub struct SemPentagon {
    /// Clears both 64×64 relational bitmatrices (`ltRows[0..64]`, `leRows[0..64]`).
    pub static fun clear(ltRows: inout Span<u64>, leRows: inout Span<u64>)
    spec {
        effects no_alloc, no_recursion
        requires ltRows.count >= 64 && leRows.count >= 64
    } {
        for i in 0..64 {
            ltRows[i] = 0
            leRows[i] = (1 as u64) << (i as u64)
        }
    }

    /// Records `a < b` (which also implies `a <= b`) when `a < 64 && b < 64 && a != b`.
    pub static fun addLt(ltRows: inout Span<u64>, leRows: inout Span<u64>, a: usize, b: usize)
    spec {
        effects no_alloc, no_recursion
        requires ltRows.count >= 64 && leRows.count >= 64
    } {
        if a >= 64 || b >= 64 || a == b {
            return
        }
        let bit: u64 = (1 as u64) << (b as u64)
        ltRows[a] |= bit
        leRows[a] |= bit
    }

    /// Records `a <= b` when `a < 64 && b < 64`.
    pub static fun addLe(leRows: inout Span<u64>, a: usize, b: usize)
    spec {
        effects no_alloc, no_recursion
        requires leRows.count >= 64
    } {
        if a >= 64 || b >= 64 {
            return
        }
        leRows[a] = leRows[a] | ((1 as u64) << (b as u64))
    }

    /// Computes the set of all nodes `u` reachable from `start` via `<=` edges (`start <= u`).
    pub static fun reachableLe(_ leRows: Span<u64>, from start: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires leRows.count >= 64
    } {
        if start >= 64 {
            return 0
        }
        var reached: u64 = ((1 as u64) << (start as u64)) | leRows[start]
        for _step in 0..64 {
            var next: u64 = reached
            for u in 0..64 {
                if (reached & ((1 as u64) << (u as u64))) != 0 {
                    next |= leRows[u]
                }
            }
            if next == reached {
                return reached
            }
            reached = next
        }
        reached
    }

    /// Returns `true` iff `a <= b` is provable via transitive `<=` reachability (`a <= ... <= b`).
    pub static fun provesLe(_ leRows: Span<u64>, a: usize, b: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires leRows.count >= 64
    } {
        if a >= 64 || b >= 64 {
            return false
        }
        if a == b {
            return true
        }
        let reached: u64 = SemPentagon.reachableLe(leRows, from: a)
        let targetBit: u64 = (1 as u64) << (b as u64)
        let masked: u64 = reached & targetBit
        masked != 0
    }

    /// Returns `true` iff `a < b` is provable via `(a <= u) ∧ (u < v) ∧ (v <= b)`!
    /// Soundness follows directly from `AlVerifyContracts.pentagonTransitivityIsSound`.
    pub static fun provesLt(_ ltRows: Span<u64>, _ leRows: Span<u64>, a: usize, b: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires ltRows.count >= 64 && leRows.count >= 64
    } {
        if a >= 64 || b >= 64 || a == b {
            return false
        }
        let targetBit: u64 = (1 as u64) << (b as u64)
        let pre: u64 = SemPentagon.reachableLe(leRows, from: a)
        var strictlyAfter: u64 = 0
        for u in 0..64 {
            if (pre & ((1 as u64) << (u as u64))) != 0 {
                strictlyAfter |= ltRows[u]
            }
        }
        if (strictlyAfter & targetBit) != 0 {
            return true
        }
        // Close strictlyAfter under <= edges: (a <= u < v <= b) ==> a < b
        for _step in 0..64 {
            var next: u64 = strictlyAfter
            for v in 0..64 {
                if (strictlyAfter & ((1 as u64) << (v as u64))) != 0 {
                    next |= leRows[v]
                }
            }
            if (next & targetBit) != 0 {
                return true
            }
            if next == strictlyAfter {
                return false
            }
            strictlyAfter = next
        }
        false
    }

    /// Clears 256×256 bit-parallel Pentagon bitmatrices (`lt256`, `le256`: 256 rows × 4 `u64` words = 1024 words each).
    pub static fun clear256(lt256: inout Span<u64>, le256: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires lt256.count >= 1024 && le256.count >= 1024 } {
        for i in 0..1024 { lt256[i] = 0
            le256[i] = 0 }
        for r in 0..256 { le256[(r << 2) +% (r >> 6)] = (1 as u64) << ((r & 63) as u64) }
    }

    /// Records `a < b` (and `a <= b`) in the 256-node Pentagon relational domain (`a < 256 && b < 256 && a != b`).
    pub static fun addLt256(lt256: inout Span<u64>, le256: inout Span<u64>, a: usize, b: usize)
    spec { effects no_alloc, no_recursion; requires lt256.count >= 1024 && le256.count >= 1024 } {
        if a >= 256 || b >= 256 || a == b { return }
        let bit: u64 = (1 as u64) << ((b & 63) as u64)
        let idx: usize = (a << 2) +% (b >> 6)
        lt256[idx] |= bit
        le256[idx] |= bit
    }

    /// Records `a <= b` in the 256-node Pentagon relational domain (`a < 256 && b < 256`).
    pub static fun addLe256(le256: inout Span<u64>, a: usize, b: usize)
    spec { effects no_alloc, no_recursion; requires le256.count >= 1024 } {
        if a >= 256 || b >= 256 { return }
        le256[(a << 2) +% (b >> 6)] |= (1 as u64) << ((b & 63) as u64)
    }

    private static fun closeUnderLe256(_ le256: Span<u64>, cur: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires le256.count >= 1024 && cur.count >= 4 } {
        for _step in 0..256 {
            var changed = false
            for u in 0..256 {
                if (cur[u >> 6] & ((1 as u64) << ((u & 63) as u64))) != 0 {
                    let row: usize = u << 2
                    for w in 0..4 {
                        let nv: u64 = cur[w] | le256[row +% w]
                        if nv != cur[w] { cur[w] = nv
                            changed = true }
                    }
                }
            }
            if !changed { return }
        }
    }

    /// Returns `true` iff `a <= b` is provable via transitive `<=` reachability over `0..255`.
    pub static fun provesLe256(_ le256: Span<u64>, a: usize, b: usize) -> bool
    spec { effects no_alloc, no_recursion; requires le256.count >= 1024 } {
        if a >= 256 || b >= 256 { return false }
        if a == b { return true }
        var cur = Span<u64>(stack: 4)
        for w in 0..4 { cur[w] = le256[(a << 2) +% w] }
        cur[a >> 6] |= (1 as u64) << ((a & 63) as u64)
        SemPentagon.closeUnderLe256(le256, &cur)
        (cur[b >> 6] & ((1 as u64) << ((b & 63) as u64))) != 0
    }

    /// Returns `true` iff `a < b` is provable via `(a <= u) ∧ (u < v) ∧ (v <= b)` over `0..255`.
    pub static fun provesLt256(_ lt256: Span<u64>, _ le256: Span<u64>, a: usize, b: usize) -> bool
    spec { effects no_alloc, no_recursion; requires lt256.count >= 1024 && le256.count >= 1024 } {
        if a >= 256 || b >= 256 || a == b { return false }
        var pre = Span<u64>(stack: 4)
        for w in 0..4 { pre[w] = le256[(a << 2) +% w] }
        pre[a >> 6] |= (1 as u64) << ((a & 63) as u64)
        SemPentagon.closeUnderLe256(le256, &pre)
        var after = Span<u64>(stack: 4)
        for u in 0..256 {
            if (pre[u >> 6] & ((1 as u64) << ((u & 63) as u64))) != 0 {
                let row: usize = u << 2
                for w in 0..4 { after[w] |= lt256[row +% w] }
            }
        }
        SemPentagon.closeUnderLe256(le256, &after)
        (after[b >> 6] & ((1 as u64) << ((b & 63) as u64))) != 0
    }
}

test "SemPentagon proves transitive a <= b < c <= d ==> a < d and rejects reverse/self strict bounds" {
    var lt = Span<u64>(stack: 64)
    var le = Span<u64>(stack: 64)
    SemPentagon.clear(&lt, &le)
    SemPentagon.addLe(&le, a: 1, b: 2)
    SemPentagon.addLt(&lt, &le, a: 2, b: 3)
    SemPentagon.addLe(&le, a: 3, b: 4)
    expect(SemPentagon.provesLe(le, a: 1, b: 1))
    expect(SemPentagon.provesLe(le, a: 1, b: 4))
    expect(SemPentagon.provesLt(lt, le, a: 1, b: 4))
    expect(SemPentagon.provesLt(lt, le, a: 1, b: 3))
    expect(!SemPentagon.provesLt(lt, le, a: 1, b: 2))
    expect(!SemPentagon.provesLt(lt, le, a: 4, b: 1))
    expect(!SemPentagon.provesLt(lt, le, a: 2, b: 2))
}
