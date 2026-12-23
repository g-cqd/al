/// `al.std.encoding.json.jsonpath_steps` — Selector expansion primitives for RFC 9535 `JSONPath`
/// (`proven`, `no_alloc`, `no_recursion`): wildcards, recursive descendants, member lookup, and array slicing.
///
/// ```al
/// let src: Span<u8> = "-12"
/// var outVal = Span<i64>(stack: 1)
/// let next: usize = JSONPathSteps.parseSigned(src, from: 0, end: src.count, &outVal)
/// expect(next == 3 && outVal[0] == -12)
/// ```
proven mod al.std.encoding.json.jsonpath_steps

use al.std.core.tape
use al.std.encoding.json.query

/// Low-level selector step helpers shared by `JSONPath`.
pub struct JSONPathSteps: Sendable {
    /// Appends `nodeIdx` into `dst[0..dstCount[0])`, failing closed on overflow.
    pub static fun pushMatch(dst: inout Span<u32>, dstCount: inout Span<usize>, nodeIdx: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        requires dstCount.count >= 1
    } {
        let c: usize = dstCount[0]
        if c >= dst.count {
            return false
        }
        dst[c] = nodeIdx
        dstCount[0] = c +% 1
        true
    }

    /// Emits all object values of object `node` into `dst`.
    private static fun expandObjectValues(
        _ tape: Span<u64>,
        node: usize,
        dst: inout Span<u32>,
        dstCount: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires node < tape.count && tape.count <= 1_000_000 && dstCount.count >= 1
    } {
        let n = TapeSlot.aux(tape[node]) as usize
        var pos: usize = node +% 1
        for _ in 0..n invariant pos <= tape.count {
            if pos +% 1 >= tape.count {
                return true
            }
            if !JSONPathSteps.pushMatch(&dst, &dstCount, (pos +% 1) as u32) {
                return false
            }
            let nxt = TapeSlot.next(after: (pos +% 1) as u64, tape[pos +% 1]) as usize
            if nxt <= pos || nxt > tape.count {
                return true
            }
            pos = nxt
        }
        true
    }

    /// Emits all direct children (object values or array elements) of container `node` into `dst`.
    pub static fun expandWildcard(
        _ tape: Span<u64>,
        node: usize,
        dst: inout Span<u32>,
        dstCount: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires tape.count <= 1_000_000 && dstCount.count >= 1
    } {
        if node >= tape.count {
            return true
        }
        let head: u64 = tape[node]
        let tag: u64 = TapeSlot.tag(head)
        if tag == 5 {
            return JSONPathSteps.expandObjectValues(tape, node: node, &dst, &dstCount)
        }
        if tag != 6 {
            return true
        }
        let n = TapeSlot.aux(head) as usize
        var pos: usize = node +% 1
        for _ in 0..n invariant pos <= tape.count {
            if pos >= tape.count {
                return true
            }
            if !JSONPathSteps.pushMatch(&dst, &dstCount, pos as u32) {
                return false
            }
            let nxt = TapeSlot.next(after: pos as u64, tape[pos]) as usize
            if nxt <= pos || nxt > tape.count {
                return true
            }
            pos = nxt
        }
        true
    }

    /// Collects every node in the subtree rooted at `root` in `O(subtree)` using flat tape end bounds.
    pub static fun collectDescendants(
        _ tape: Span<u64>,
        root: usize,
        dst: inout Span<u32>,
        dstCount: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires tape.count <= 1_000_000 && dstCount.count >= 1
    } {
        if root >= tape.count {
            return true
        }
        let endIdx = TapeSlot.next(after: root as u64, tape[root]) as usize
        let limit: usize = endIdx <= tape.count ? endIdx : tape.count
        var i: usize = root
        for i < limit invariant i >= root && i <= limit limit (limit -% i) +% 1 {
            if !JSONPathSteps.pushMatch(&dst, &dstCount, i as u32) {
                return false
            }
            i +%= 1
        }
        true
    }

    /// Applies member name `key[0..keyLen)` across all candidate object nodes in `src[0..srcCount)`.
    pub static fun stepMember(
        _ doc: Span<u8>,
        _ tape: Span<u64>,
        _ src: Span<u32>,
        srcCount: usize,
        _ key: Span<u8>,
        keyLen: usize,
        scratch: inout Span<u8>,
        dst: inout Span<u32>,
        dstCount: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires srcCount <= src.count && keyLen <= key.count && doc.count <= 1_000_000_000
        requires tape.count <= 1_000_000 && scratch.count <= 1_000_000_000 && dstCount.count >= 1
    } {
        for i in 0..srcCount {
            let node = src[i] as usize
            if node < tape.count && TapeSlot.tag(tape[node]) == 5 {
                let hit: usize = JSONQuery.member(doc, tape, object: node, key, length: keyLen, &scratch)
                if hit != JSONQuery.none && !JSONPathSteps.pushMatch(&dst, &dstCount, hit as u32) {
                    return false
                }
            }
        }
        true
    }

    /// Parses an optional signed integer from `path[pos..end)` into `outVal[0]`, returning new cursor.
    pub static fun parseSigned(_ path: Span<u8>, from pos: usize, end: usize, outVal: inout Span<i64>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pos <= end && end <= path.count && end <= 1_000_000 && outVal.count >= 1
        ensures result >= pos && result <= end
    } {
        var p: usize = pos
        var neg = false
        if p < end && path[p] == '-' {
            neg = true
            p +%= 1
        }
        let dStart: usize = p
        var mag: i64 = 0
        for p < end && path[p] >= '0' && path[p] <= '9' invariant p >= dStart && p <= end limit (end -% p) +% 1 {
            if mag < 1_000_000_000 {
                mag = mag *% 10 +% ((path[p] -% '0') as i64)
            }
            p +%= 1
        }
        if p == dStart {
            return pos
        }
        outVal[0] = neg ? (0 -% mag) : mag
        p
    }

    /// Applies a single numeric index `[lo]` (including negative indices) across array nodes in `src`.
    pub static fun stepIndex(
        _ tape: Span<u64>,
        _ src: Span<u32>,
        srcCount: usize,
        lo: i64,
        dst: inout Span<u32>,
        dstCount: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires srcCount <= src.count && tape.count <= 1_000_000 && dstCount.count >= 1
    } {
        for i in 0..srcCount {
            let node = src[i] as usize
            if node < tape.count && TapeSlot.tag(tape[node]) == 6 {
                let len = TapeSlot.aux(tape[node]) as i64
                let idx: i64 = lo < 0 ? (len +% lo) : lo
                if idx >= 0 && idx < len {
                    let hit: usize = JSONQuery.element(tape, array: node, index: idx as usize)
                    if hit != JSONQuery.none && !JSONPathSteps.pushMatch(&dst, &dstCount, hit as u32) {
                        return false
                    }
                }
            }
        }
        true
    }

    /// Emits elements in index range `[s, e)` of array `node` into `dst`.
    private static fun emitArrayRange(
        _ tape: Span<u64>,
        node: usize,
        len: usize,
        s: i64,
        e: i64,
        dst: inout Span<u32>,
        dstCount: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires node < tape.count && tape.count <= 1_000_000 && dstCount.count >= 1
    } {
        for k in 0..len {
            let ki = k as i64
            if ki >= s && ki < e {
                let hit: usize = JSONQuery.element(tape, array: node, index: k)
                if hit != JSONQuery.none && !JSONPathSteps.pushMatch(&dst, &dstCount, hit as u32) {
                    return false
                }
            }
        }
        true
    }

    /// Applies an array slice `[lo:hi]` across array nodes in `src`.
    pub static fun stepSlice(
        _ tape: Span<u64>,
        _ src: Span<u32>,
        srcCount: usize,
        lo: i64,
        hasHi: bool,
        hi: i64,
        dst: inout Span<u32>,
        dstCount: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires srcCount <= src.count && tape.count <= 1_000_000 && dstCount.count >= 1
    } {
        for i in 0..srcCount {
            let node = src[i] as usize
            if node < tape.count && TapeSlot.tag(tape[node]) == 6 {
                let len = TapeSlot.aux(tape[node]) as i64
                let s0: i64 = lo < 0 ? (len +% lo) : lo
                let e0: i64 = hasHi ? (hi < 0 ? (len +% hi) : hi) : len
                let s: i64 = s0 < 0 ? 0 : s0
                let e: i64 = e0 > len ? len : e0
                if !JSONPathSteps.emitArrayRange(tape, node: node, len: len as usize, s: s, e: e, &dst, &dstCount) {
                    return false
                }
            }
        }
        true
    }
}
