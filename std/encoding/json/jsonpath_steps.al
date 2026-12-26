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
use al.std.text.ascii_num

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

    /// Collects every VALUE node in the subtree rooted at `root` (skipping object KEY slots so `$..*` / `$..a`
    /// never pushes key strings into the working set!) in `O(subtree)` with explicit iterative stack (`no_recursion`).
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
        var work = Span<u32>(stack: 128)
        work[0] = root as u32
        var sp: usize = 1
        let maxOps: usize = 512
        for _ in 0..maxOps invariant sp <= 128 {
            if sp == 0 {
                return true
            }
            sp -%= 1
            let node = work[sp] as usize
            if node >= tape.count {
                continue
            }
            if !JSONPathSteps.pushMatch(&dst, &dstCount, node as u32) {
                return false
            }
            let head: u64 = tape[node]
            let tag: u64 = TapeSlot.tag(head)
            if tag == 5 || tag == 6 {
                var children = Span<u32>(stack: 128)
                var childCnt = Span<usize>(stack: 1)
                childCnt[0] = 0
                if !JSONPathSteps.expandWildcard(tape, node: node, &children, &childCnt) {
                    return false
                }
                let cnt: usize = childCnt[0]
                if sp +% cnt > 128 {
                    return false
                }
                for rev in 0..cnt {
                    work[sp] = children[cnt -% 1 -% rev]
                    sp +%= 1
                }
            }
        }
        sp == 0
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
        let neg: bool = p < end && path[p] == '-'
        if neg {
            p +%= 1
        }
        let dStart: usize = p
        while p < end && path[p] >= '0' && path[p] <= '9' invariant p >= dStart && p <= end limit (end -% p) +% 1 {
            p +%= 1
        }
        if p == dStart {
            return pos
        }
        let parsed: ParsedU64 = AsciiNum.parseU64Checked(path, start: dStart, end: p)
        let clamped: i64 = (parsed.valid && parsed.value <= 1_000_000_000) ? (parsed.value as i64) : 1_000_000_000
        outVal[0] = neg ? (0 -% clamped) : clamped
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

    private static fun clampI64(_ v: i64, lo: i64, hi: i64) -> i64
    spec { effects no_alloc, no_recursion } {
        v < lo ? lo : (v > hi ? hi : v)
    }

    private static fun normIndex(_ v: i64, len: i64) -> i64
    spec { effects no_alloc, no_recursion } {
        v < 0 ? (len +% v) : v
    }

    private static fun emitPositiveSlice(
        _ tape: Span<u64>, node: usize, len: usize, lower: i64, upper: i64, step: i64,
        dst: inout Span<u32>, dstCount: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires node < tape.count && tape.count <= 1_000_000 && dstCount.count >= 1 } {
        var idx: i64 = lower
        for _ in 0..len {
            if idx >= upper { break }
            let hit: usize = JSONQuery.element(tape, array: node, index: idx as usize)
            if hit != JSONQuery.none && !JSONPathSteps.pushMatch(&dst, &dstCount, hit as u32) { return false }
            idx = idx +% step
        }
        true
    }

    private static fun emitNegativeSlice(
        _ tape: Span<u64>, node: usize, len: usize, upper: i64, lower: i64, step: i64,
        dst: inout Span<u32>, dstCount: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires node < tape.count && tape.count <= 1_000_000 && dstCount.count >= 1 } {
        var idx: i64 = upper
        for _ in 0..len {
            if idx <= lower || idx < 0 { break }
            let hit: usize = JSONQuery.element(tape, array: node, index: idx as usize)
            if hit != JSONQuery.none && !JSONPathSteps.pushMatch(&dst, &dstCount, hit as u32) { return false }
            idx = idx +% step
        }
        true
    }

    /// Emits elements in slice `(start, end, step)` of array `node` into `dst` per RFC 9535 §2.3.4.2.2.
    private static fun emitArraySliceStep(
        _ tape: Span<u64>,
        node: usize,
        len: usize,
        hasLo: bool,
        lo: i64,
        hasHi: bool,
        hi: i64,
        step: i64,
        dst: inout Span<u32>,
        dstCount: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires node < tape.count && tape.count <= 1_000_000 && dstCount.count >= 1
    } {
        if step == 0 || len == 0 { return true }
        let nLen = len as i64
        if step > 0 {
            let lower: i64 = JSONPathSteps.clampI64(hasLo ? JSONPathSteps.normIndex(lo, len: nLen) : 0, lo: 0, hi: nLen)
            let upper: i64 = JSONPathSteps.clampI64(hasHi ? JSONPathSteps.normIndex(hi, len: nLen) : nLen, lo: 0, hi: nLen)
            return JSONPathSteps.emitPositiveSlice(tape, node: node, len: len, lower: lower, upper: upper, step: step, &dst, &dstCount)
        }
        let upper: i64 = JSONPathSteps.clampI64(hasLo ? JSONPathSteps.normIndex(lo, len: nLen) : (nLen -% 1), lo: -1, hi: nLen -% 1)
        let lower: i64 = JSONPathSteps.clampI64(hasHi ? JSONPathSteps.normIndex(hi, len: nLen) : -1, lo: -1, hi: nLen -% 1)
        JSONPathSteps.emitNegativeSlice(tape, node: node, len: len, upper: upper, lower: lower, step: step, &dst, &dstCount)
    }

    /// Applies an RFC 9535 array slice `[lo:hi:step]` across array nodes in `src`.
    pub static fun stepSlice(
        _ tape: Span<u64>,
        _ src: Span<u32>,
        srcCount: usize,
        lo: i64,
        hasHi: bool,
        hi: i64,
        dst: inout Span<u32>,
        dstCount: inout Span<usize>,
        hasLo: bool = true,
        step: i64 = 1
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires srcCount <= src.count && tape.count <= 1_000_000 && dstCount.count >= 1
    } {
        for i in 0..srcCount {
            let node = src[i] as usize
            if node < tape.count && TapeSlot.tag(tape[node]) == 6 {
                let len = TapeSlot.aux(tape[node]) as usize
                if !JSONPathSteps.emitArraySliceStep(
                    tape, node: node, len: len, hasLo: hasLo, lo: lo, hasHi: hasHi, hi: hi, step: step, &dst, &dstCount
                ) {
                    return false
                }
            }
        }
        true
    }
}

suite "al.std.encoding.json.jsonpath_steps — RFC 9535 Selector Primitives & Bounds" {
    test "parseSigned handles negatives, clamping, and non-digits; pushMatch fails closed when full" {
        var outVal = Span<i64>(stack: 1)
        let s1: Span<u8> = b"-42x"
        let s2: Span<u8> = b"999999999999"
        let s3: Span<u8> = b"-abc"
        expect(JSONPathSteps.parseSigned(s1, from: 0, end: 4, &outVal) == 3 && outVal[0] == -42)
        expect(JSONPathSteps.parseSigned(s2, from: 0, end: 12, &outVal) == 12 && outVal[0] == 1_000_000_000)
        expect(JSONPathSteps.parseSigned(s3, from: 0, end: 4, &outVal) == 0)

        var dst = Span<u32>(stack: 2)
        var cnt: Span<usize> = [0]
        expect(JSONPathSteps.pushMatch(&dst, &cnt, 7) && JSONPathSteps.pushMatch(&dst, &cnt, 9))
        expect(!JSONPathSteps.pushMatch(&dst, &cnt, 11) && cnt[0] == 2 && dst[0] == 7 && dst[1] == 9)
    }
}
