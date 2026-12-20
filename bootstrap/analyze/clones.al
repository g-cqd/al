// style:disable:file lint file_length -- one statement per line (no ';' separators); split into focused files is tracked
/// Pure-`al` `dolly` clone-detection engine tuned to `al`'s 8-byte packed tokens (`proven`).
///
/// Operates directly on `al`'s `Lexer` `u64` token stream `[kind:8 | flags:4 | len:20 | off:32]`:
/// - `normalize_tokens`: Type-1 exact (FNV-1a of kind+bytes) & Type-2 near/structural (`$ID`/`$NUM`/`$STR`
///   placeholders preserving all `al` keywords, operators, and built-in type names!)
/// - `find_clones`: exact Suffix Array (deterministic O(N log N) prefix doubling) + Kasai O(N) LCP array
///   + `RepetitionRatio` lookup-table noise filter + non-overlapping maximal clone pair extraction!
proven mod al.bootstrap.analyze.clones

/// Pure-`al` Suffix Array + Kasai LCP + `RepetitionRatio` clone detector (`proven`, `no_alloc`, `no_recursion`).
pub struct CloneKernel {
    pub static fun sentinelBase() -> u32 spec { ensures result == 0x7FFF_0000 } { 0x7FFF_0000 }
    pub static fun normalizedIdentifier() -> u32 spec { ensures result == 0x7000_0001 } {
        0x7000_0001
    }
    pub static fun normalizedNumber() -> u32 spec { ensures result == 0x7000_0002 } { 0x7000_0002 }
    pub static fun normalizedString() -> u32 spec { ensures result == 0x7000_0003 } { 0x7000_0003 }

    /// FNV-1a 32-bit hash of token `(kind, raw bytes)` masked below `0x6FFF_FFFF` (reserves sentinels & placeholders).
    private static fun hashToken(_ src: Span<u8>, kind: u8, off: usize, len n: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result <= 0x6FFF_FFFF
    } {
        var h: u32 = 0x811C_9DC5 ^ (kind as u32)
        h = h *% 0x0100_0193
        if off <= src.count && n <= src.count - off {
            let cap: usize = n <= 64 ? n : 64
            for i in 0..cap {
                h = (h ^ (src[off + i] as u32)) *% 0x0100_0193
            }
        }
        (h & 0x6FFF_FFFF) | 1
    }

    /// Preserves core `al` primitive/builtin identifiers during Type-2 normalization (`self`, `u8`..`u64`, `Span`, `StackBuf`).
    private static fun isPreservedIdentifier(_ src: Span<u8>, off: usize, len n: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if n < 2 || n > 8 || off > src.count || n > src.count - off {
            return false
        }
        var w: u64 = 0
        for k in 0..n {
            w = w | ((src[off + k] as u64) << ((k as u64) * 8))
        }
        switch w {
            case 0x3875, 0x363175, 0x323375, 0x343675 { true } // u8, u16, u32, u64
            case 0x3869, 0x363169, 0x323369, 0x343669 { true } // i8, i16, i32, i64
            case 0x657A697375, 0x6C6F6F62, 0x666C6573, 0x6E617053 { true } // usize, bool, self, Span
            case 0x6675426B63617453, 0x66754270616548 { true } // StackBuf, HeapBuf
            default { false }
        }
    }

    /// Normalizes `count` packed `al` `u64` tokens into `out_ids[0..count)`.
    /// `mode == 0`: Type-1 exact (raw token hash); `mode == 1`: Type-2 near/structural (`$ID`/`$NUM`/`$STR`).
    pub static fun normalizeTokens(_ src: Span<u8>, _ tokens: Span<u64>, count: usize, mode: u8, outputIdentifiers: inout Span<u32>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires count <= tokens.count && count <= outputIdentifiers.count && count <= 65_536
        ensures result == count
    } {
        for i in 0..count {
            let tok: u64 = tokens[i]
            let kind: u8 = ((tok >> 56) & 0xFF) as u8
            let tlen: usize = ((tok >> 32) & 0xFFFFF) as usize
            let toff: usize = (tok & 0xFFFF_FFFF) as usize
            if mode == 1 {
                if kind == 25 {
                    outputIdentifiers[i] = CloneKernel.isPreservedIdentifier(src, off: toff, len: tlen)
                    ? CloneKernel.hashToken(src, kind: kind, off: toff, len: tlen)
                    : CloneKernel.normalizedIdentifier()
                } else if kind == 26 || kind == 27 {
                    outputIdentifiers[i] = CloneKernel.normalizedNumber()
                } else if kind == 28 || kind == 29 {
                    outputIdentifiers[i] = CloneKernel.normalizedString()
                } else {
                    outputIdentifiers[i] = (kind as u32) +% 1
                }
            } else {
                outputIdentifiers[i] = CloneKernel.hashToken(src, kind: kind, off: toff, len: tlen)
            }
        }
        count
    }

    /// Compares suffix `a` vs suffix `b` at doubling step `step` using `(rank[p], rank[p + step])`.
    private static fun suffixLess(a: usize, b: usize, step: usize, n: usize, _ rank: Span<u32>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires a < n && b < n && n <= rank.count
    } {
        let ra: u32 = rank[a]
        let rb: u32 = rank[b]
        if ra != rb {
            return ra < rb
        }
        let a2: usize = a +% step
        let b2: usize = b +% step
        let ra2: u32 = a2 < n ? rank[a2] : 0
        let rb2: u32 = b2 < n ? rank[b2] : 0
        if ra2 != rb2 {
            return ra2 < rb2
        }
        a < b
    }

    private static fun isValidMaximalPair(_ ids: Span<u32>, n: usize, pa: usize, pb: usize, mlen: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires n <= 65_536 && n <= ids.count
    } {
        if pa > n || mlen > n || pa + mlen > n || pb < pa + mlen {
            return false
        }
        if pa > 0 && pb > 0 && pa < n && pb < n {
            if ids[pa - 1] == ids[pb - 1] && ids[pa - 1] < CloneKernel.sentinelBase() {
                return false
            }
        }
        !CloneKernel.isRepetitiveTable(ids, start: pa, len: mlen)
    }

    private static fun mergeRuns(lo: usize, mid: usize, hi: usize, step: usize, n: usize, _ rank: Span<u32>, sa: inout Span<u32>, tmp: inout Span<u32>)
    spec {
        effects no_alloc, no_recursion
        requires lo <= mid && mid <= hi && hi <= n && n <= 65_536 && n <= rank.count && n <= sa.count && n <= tmp.count
    } {
        var l: usize = lo
        var r: usize = mid
        for k in lo..hi {
            var takeLeft: bool = false
            if l < mid && r < hi {
                let a: usize = sa[l] as usize
                let b: usize = sa[r] as usize
                takeLeft = a < n && b < n && CloneKernel.suffixLess(a: a, b: b, step: step, n: n, rank)
            } else if l < mid {
                takeLeft = true
            }
            if takeLeft && l < mid {
                tmp[k] = sa[l]
                l = l +% 1
            } else if r < hi {
                tmp[k] = sa[r]
                r = r +% 1
            }
        }
        for m in lo..hi {
            sa[m] = tmp[m]
        }
    }

    /// Bottom-up iterative merge sort of `sa[0..n)` by `(rank[p], rank[p+step])` (O(N log N), 0 recursion!).
    private static fun mergeSortSuffixArray(n: usize, step: usize, _ rank: Span<u32>, sa: inout Span<u32>, tmp: inout Span<u32>)
    spec {
        effects no_alloc, no_recursion
        requires n <= 65_536 && n <= rank.count && n <= sa.count && n <= tmp.count
    } {
        var width: usize = 1
        for _ in 0..17 {
            if width >= n {
                break
            }
            var lo: usize = 0
            for _ in 0..65_536 {
                if lo >= n {
                    break
                }
                let mid: usize = lo +% width <= n ? (lo +% width) : n
                let hi: usize = mid +% width <= n ? (mid +% width) : n
                CloneKernel.mergeRuns(lo: lo, mid: mid, hi: hi, step: step, n: n, rank, inout sa, inout tmp)
                lo = hi
            }
            width = width *% 2
        }
    }

    private static fun rerankSuffixArray(n: usize, step: usize, _ sa: Span<u32>, rank: inout Span<u32>, tmp: inout Span<u32>) -> u32
    spec {
        effects no_alloc, no_recursion
        requires n >= 1 && n <= 65_536 && n <= sa.count && n <= rank.count && n <= tmp.count
    } {
        var classes: u32 = 1
        let s0: usize = sa[0] as usize
        if s0 < n {
            tmp[s0] = 1
        }
        for i in 1..n {
            let prev: usize = sa[i - 1] as usize
            let cur: usize = sa[i] as usize
            if prev < n && cur < n {
                let pa: usize = prev +% step
                let ca: usize = cur +% step
                let previousSecondRank: u32 = pa < n ? rank[pa] : 0
                let currentSecondRank: u32 = ca < n ? rank[ca] : 0
                if rank[prev] != rank[cur] || previousSecondRank != currentSecondRank {
                    classes = classes +% 1
                }
                tmp[cur] = classes
            }
        }
        for i in 0..n {
            rank[i] = tmp[i]
        }
        classes
    }

    /// Builds exact Suffix Array `sa[0..n)` via prefix doubling (O(N log^2 N), zero heap, deterministic).
    pub static fun buildSuffixArray(_ ids: Span<u32>, n: usize, sa: inout Span<u32>, rank: inout Span<u32>, tmp: inout Span<u32>)
    spec {
        effects no_alloc, no_recursion
        requires n <= 65_536 && n <= ids.count && n <= sa.count && n <= rank.count && n <= tmp.count
    } {
        if n == 0 {
            return
        }
        for i in 0..n {
            sa[i] = i as u32
            rank[i] = ids[i]
        }
        var step: usize = 1
        for _ in 0..17 {
            if step >= n {
                break
            }
            CloneKernel.mergeSortSuffixArray(n: n, step: step, rank, inout sa, inout tmp)
            let classes: u32 = CloneKernel.rerankSuffixArray(n: n, step: step, sa, inout rank, inout tmp)
            if (classes as usize) >= n {
                break
            }
            step = step *% 2
        }
    }

    private static fun extendLongestCommonPrefix(_ ids: Span<u32>, n: usize, i: usize, j: usize, matchLengthInput: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires n <= 65_536 && n <= ids.count && i < n && j < n && matchLengthInput <= n
        ensures result <= n
    } {
        var k: usize = matchLengthInput
        let sent: u32 = CloneKernel.sentinelBase()
        for _ in 0..65_536 {
            if k >= n {
                break
            }
            let pi: usize = i +% k
            let pj: usize = j +% k
            if pi >= n || pj >= n {
                break
            }
            let a: u32 = ids[pi]
            if a >= sent || a != ids[pj] {
                break
            }
            k = k +% 1
        }
        k <= n ? k : n
    }

    /// Kasai's O(N) LCP array (`lcp[i] = lcp(sa[i], sa[i+1])`), stopping at file sentinels (`>= sentinel_base()`).
    pub static fun buildLongestCommonPrefix(_ ids: Span<u32>, _ sa: Span<u32>, n: usize, inv: inout Span<u32>, lcp: inout Span<u32>)
    spec {
        effects no_alloc, no_recursion
        requires n <= 65_536 && n <= ids.count && n <= sa.count && n <= inv.count && n <= lcp.count
    } {
        for i in 0..n {
            lcp[i] = 0
            let p: usize = sa[i] as usize
            if p < n {
                inv[p] = i as u32
            }
        }
        var k: usize = 0
        for i in 0..n {
            let r: usize = inv[i] as usize
            if r + 1 >= n {
                k = 0
                continue
            }
            let j: usize = sa[r + 1] as usize
            if j >= n {
                k = 0
                continue
            }
            let clampedMatchLength: usize = k <= n ? k : n
            k = CloneKernel.extendLongestCommonPrefix(ids, n: n, i: i, j: j, matchLengthInput: clampedMatchLength)
            lcp[r] = k as u32
            if k > 0 {
                k = k -% 1
            }
        }
    }

    /// `dolly` `RepetitionRatio` filter: rejects low-entropy lookup tables / repeated byte-init sequences
    /// where `>= 62%` of consecutive token transitions repeat the same stride-1/2/3/4 pattern!
    private static fun isRepetitiveTable(_ ids: Span<u32>, start: usize, len n: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires start <= 65_536 && n <= 65_536 && start + n <= ids.count
    } {
        if n < 8 {
            return false
        }
        var repeats: usize = 0
        for i in 4..n {
            let cur: u32 = ids[start + i]
            if cur == ids[start + i - 1] || cur == ids[start + i - 2]
                || cur == ids[start + i - 3] || cur == ids[start + i - 4]
            {
                repeats = repeats +% 1
            }
        }
        (repeats *% 100) >= ((n - 4) *% 62)
    }

    /// Extracts maximal non-overlapping clone pairs `[pos_a, pos_b, match_len]` (`3` `u32` words each)
    /// into `out_triples`, returning number of clone pairs written (capped at `out_triples.count / 3`).
    pub static fun findClonePairs(
        _ ids: Span<u32>,
        n: usize,
        minimumTokens: usize,
        sa: inout Span<u32>,
        rank: inout Span<u32>,
        tmp: inout Span<u32>,
        lcp: inout Span<u32>,
        outputTriples: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires n <= 65_536 && n <= ids.count && n <= sa.count && n <= rank.count && n <= tmp.count && n <= lcp.count
        requires minimumTokens >= 4 && outputTriples.count >= 3
    } {
        if n < minimumTokens *% 2 {
            return 0
        }
        CloneKernel.buildSuffixArray(ids, n: n, inout sa, inout rank, inout tmp)
        CloneKernel.buildLongestCommonPrefix(ids, sa, n: n, inout rank, inout lcp)
        var outputPosition: usize = 0
        var outputCount: usize = 0
        for i in 0..n {
            if outputPosition > 196_608 || outputPosition + 3 > outputTriples.count || i + 1 >= n {
                break
            }
            let mlen: usize = lcp[i] as usize
            if mlen < minimumTokens {
                continue
            }
            let firstRawPosition: usize = sa[i] as usize
            let secondRawPosition: usize = sa[i + 1] as usize
            let pa: usize = firstRawPosition <= secondRawPosition ? firstRawPosition : secondRawPosition
            let pb: usize = firstRawPosition <= secondRawPosition ? secondRawPosition : firstRawPosition
            if !CloneKernel.isValidMaximalPair(ids, n: n, pa: pa, pb: pb, mlen: mlen) {
                continue
            }
            outputTriples[outputPosition] = pa as u32
            outputTriples[outputPosition + 1] = pb as u32
            outputTriples[outputPosition + 2] = mlen as u32
            outputPosition = outputPosition + 3
            outputCount = outputCount +% 1
        }
        outputCount
    }
}

/// C-ABI entry point: normalizes `al` packed tokens into Type-1 exact (`mode=0`) or Type-2 near (`mode=1`) IDs.
pub fun al_clone_normalize_tokens(_ src: Span<u8>, _ tokens: Span<u64>, count: usize, mode: u8, outputIdentifiers: inout Span<u32>) -> usize
spec {
    effects no_alloc, no_recursion
    requires count <= tokens.count && count <= outputIdentifiers.count && count <= 65_536
} {
    CloneKernel.normalizeTokens(src, tokens, count: count, mode: mode, inout outputIdentifiers)
}

/// C-ABI entry point: Suffix Array + Kasai LCP + `RepetitionRatio` maximal clone pair finder.
pub fun al_clone_find_pairs(
    _ ids: Span<u32>,
    n: usize,
    minimumTokens: usize,
    sa: inout Span<u32>,
    rank: inout Span<u32>,
    tmp: inout Span<u32>,
    lcp: inout Span<u32>,
    outputTriples: inout Span<u32>
) -> usize
spec {
    effects no_alloc, no_recursion
    requires n <= 65_536 && n <= ids.count && n <= sa.count && n <= rank.count && n <= tmp.count && n <= lcp.count
    requires minimumTokens >= 4 && outputTriples.count >= 3
} {
    CloneKernel.findClonePairs(ids, n: n, minimumTokens: minimumTokens, inout sa, inout rank, inout tmp, inout lcp, inout outputTriples)
}

test "CloneKernel finds exact & near clones via Suffix Array + Kasai LCP and filters repetitive tables" {
    // Pattern [10, 20, 30, 40, 50, 60, 70, 80] repeated across a file sentinel (0x7FFF0001)
    var ids: Span<u32> = [10, 20, 30, 40, 50, 60, 70, 80, 0x7FFF_0001, 99, 10, 20, 30, 40, 50, 60, 70, 80]
    var sa: Span<u32> = Span<u32>(stack: 18)
    var rank: Span<u32> = Span<u32>(stack: 18)
    var tmp: Span<u32> = Span<u32>(stack: 18)
    var lcp: Span<u32> = Span<u32>(stack: 18)
    var out: Span<u32> = Span<u32>(stack: 18)
    let cnt: usize = al_clone_find_pairs(ids, n: 18, minimumTokens: 8, inout sa, inout rank, inout tmp, inout lcp, inout out)
    cnt == 1 && out[0] == 0 && out[1] == 10 && out[2] == 8
}
