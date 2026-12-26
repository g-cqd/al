/// `al.std.encoding.json.jsonpath` — Zero-allocation RFC 9535 JSONPath evaluator over `JSONTape`
/// (`proven`, `no_alloc`, `no_recursion`), providing `AemiJSON` JSONPath parity.
///
/// Supports root `$`, dot/bracket member selectors (`.name`, `['name']`), array indices (`[i]` and
/// negative `[-1]`), wildcard (`[*]`, `.*`), array slices (`[start:end]`), and recursive descent
/// (`..name`, `..[*]`) into a caller-owned `Span<u32>` of matching tape indices.
///
/// ```al
/// let doc: Span<u8> = "[10,20]"
/// var tape = Span<u64>(stack: 16)
/// var stk = Span<u32>(stack: 16)
/// let _r: u64 = JSONTape.parse(doc, length: doc.count, &tape, &stk, maxDepth: 8)
/// var scratch = Span<u8>(stack: 32)
/// var out = Span<u32>(stack: 8)
/// let path: Span<u8> = "$[1]"
/// let res: JSONPathResult = JSONPath.select(doc, tape, path, pathLen: path.count, &scratch, &out)
/// expect(res.status == JSONPathStatus.ok && res.count == 1)
/// ```
proven mod al.std.encoding.json.jsonpath

use al.std.encoding.json.json
use al.std.encoding.json.json_string
use al.std.encoding.json.jsonpath_steps
use al.std.encoding.json.query

/// Evaluation outcome codes returned by `JSONPath.select`.
pub struct JSONPathStatus: Sendable {
    /// Query evaluated cleanly (`0`).
    pub static let ok: u8 = 0
    /// Query violated RFC 9535 syntax (e.g., missing leading `$` or unclosed `[`) (`1`).
    pub static let invalidSyntax: u8 = 1
    /// Output or intermediate working set exceeded capacity (`2`).
    pub static let overflow: u8 = 2
}

/// Result summary returned by `JSONPath.select`.
pub struct JSONPathResult: Sendable {
    /// Evaluation status (`JSONPathStatus.*`).
    pub let status: u8
    /// Number of matching `JSONTape` node indices written into `outMatches[0..count)`.
    pub let count: usize

    /// `true` iff evaluation succeeded cleanly.
    pub var isOk: bool { self.status == JSONPathStatus.ok }
}

/// Zero-allocation RFC 9535 JSONPath query evaluator over a parsed `JSONTape` (`proven`).
pub struct JSONPath: Sendable {
    /// Maximum intermediate match set size held in stack working buffers (`128`).
    pub static let maxWorkingSet: usize = 128

    /// Maximum selector steps per query (`64`, defending against `$..a..a..a` exponential expansion DoS).
    pub static let maxSelectorSteps: usize = 64

    /// Normalizes one escape sequence at `path[p..]` into `norm[nLen..]`; returns `0` = invalid, `1` = ok, `2` = overflow.
    private static fun pushQuotedEscape(
        _ path: Span<u8>, at p: usize, end: usize, quote: u8, norm: inout Span<u8>, nLen: inout Span<usize>
    ) -> u8
    spec { effects no_alloc, no_recursion; requires p < end && end <= path.count && norm.count >= 256 && nLen.count >= 1 } {
        if p +% 1 >= end { return 0 }
        let esc: u8 = path[p +% 1]
        if quote == '\'' && esc == '\'' {
            if nLen[0] >= 256 { return 2 }
            norm[nLen[0]] = '\''
            nLen[0] +%= 1
            return 1
        }
        if (quote == '\'' && esc == '"') || (quote == '"' && esc == '\'') { return 0 }
        if nLen[0] +% 2 > 256 { return 2 }
        norm[nLen[0]] = '\\'
        norm[nLen[0] +% 1] = esc
        nLen[0] +%= 2
        1
    }

    /// Unescapes an RFC 9535 single- or double-quoted selector key `path[start..end)` into `keyOut`.
    private static fun unescapeQuotedKey(
        _ path: Span<u8>, start: usize, end: usize, quote: u8, keyOut: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= path.count && path.count <= 1_000_000 && keyOut.count <= 1_000_000
        ensures result <= keyOut.count +% 2
    } {
        var norm = Span<u8>(stack: 256)
        var nLen: Span<usize> = [0]
        var p: usize = start
        while p < end invariant p >= start && p <= end && nLen[0] <= 256 limit (end -% p) +% 1 {
            let c: u8 = path[p]
            if c == '\\' {
                let st: u8 = JSONPath.pushQuotedEscape(path, at: p, end: end, quote: quote, &norm, &nLen)
                if st != 1 { return st == 0 ? (keyOut.count +% 1) : (keyOut.count +% 2) }
                p +%= 2
            } else if c < 0x20 {
                return keyOut.count +% 1
            } else {
                if nLen[0] >= 256 { return keyOut.count +% 2 }
                norm[nLen[0]] = c
                nLen[0] +%= 1
                p +%= 1
            }
        }
        let decoded: usize = JSONString.unescape(norm, start: 0, end: nLen[0], &keyOut)
        decoded > keyOut.count ? (keyOut.count +% 1) : decoded
    }

    /// Scans the closing quote of a bracketed string starting at `p` (`path[p] == q`); sets `hasEscape[0]`.
    /// Returns closing quote index, or `pathLen` on syntax error/unterminated string.
    private static fun scanQuotedEnd(_ path: Span<u8>, from p: usize, pathLen: usize, hasEscape: inout Span<bool>) -> usize
    spec { effects no_alloc, no_recursion; requires p < pathLen && pathLen <= path.count && pathLen <= 1_000_000 && hasEscape.count >= 1; ensures result <= pathLen } {
        let q: u8 = path[p]
        var kEnd: usize = p +% 1
        while kEnd < pathLen invariant kEnd >= p +% 1 && kEnd <= pathLen limit (pathLen -% kEnd) +% 1 {
            let c: u8 = path[kEnd]
            if c == q { return kEnd }
            if c == '\\' {
                hasEscape[0] = true
                if kEnd +% 1 >= pathLen { return pathLen }
                kEnd +%= 2
            } else if c < 0x20 {
                return pathLen
            } else {
                kEnd +%= 1
            }
        }
        pathLen
    }

    /// Parses and applies a quoted member selector `['name']` or `["name"]` (with escapes) starting at `p`.
    private static fun applyQuotedBracket(
        _ doc: Span<u8>, _ tape: Span<u64>, _ path: Span<u8>, at p: usize, pathLen: usize,
        _ src: Span<u32>, srcCount: usize, scratch: inout Span<u8>, dst: inout Span<u32>, dstCount: inout Span<usize>
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires p < pathLen && pathLen <= path.count && pathLen <= 1_000_000
        requires doc.count <= 1_000_000_000 && tape.count <= 1_000_000 && srcCount <= src.count
        requires scratch.count <= 1_000_000_000 && dstCount.count >= 1
    } {
        var hasEsc: Span<bool> = [false]
        let kEnd: usize = JSONPath.scanQuotedEnd(path, from: p, pathLen: pathLen, &hasEsc)
        if kEnd +% 1 >= pathLen || path[kEnd +% 1] != ']' {
            return (JSONPathStatus.invalidSyntax as u64) << 32
        }
        if !hasEsc[0] {
            let ok: bool = JSONPathSteps.stepMember(doc, tape, src, srcCount: srcCount, path[(p +% 1)..kEnd], keyLen: kEnd -% (p +% 1), &scratch, &dst, &dstCount)
            return ok ? ((kEnd +% 2) as u64) : ((JSONPathStatus.overflow as u64) << 32)
        }
        var keyBuf = Span<u8>(stack: 256)
        let decLen: usize = JSONPath.unescapeQuotedKey(path, start: p +% 1, end: kEnd, quote: path[p], &keyBuf)
        if decLen == keyBuf.count +% 1 { return (JSONPathStatus.invalidSyntax as u64) << 32 }
        if decLen > keyBuf.count { return (JSONPathStatus.overflow as u64) << 32 }
        let ok: bool = JSONPathSteps.stepMember(doc, tape, src, srcCount: srcCount, keyBuf, keyLen: decLen, &scratch, &dst, &dstCount)
        ok ? ((kEnd +% 2) as u64) : ((JSONPathStatus.overflow as u64) << 32)
    }

    /// Parses and applies an RFC 9535 slice `[lo:hi]` or `[lo:hi:step]` starting at the first `:` (`c`).
    private static fun applySliceBracket(
        _ tape: Span<u64>, _ path: Span<u8>, firstColon c: usize, pathLen: usize, hasLo: bool, lo: i64,
        _ src: Span<u32>, srcCount: usize, dst: inout Span<u32>, dstCount: inout Span<usize>
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires c < pathLen && pathLen <= path.count && pathLen <= 1_000_000
        requires tape.count <= 1_000_000 && srcCount <= src.count && dstCount.count >= 1
    } {
        var v2 = Span<i64>(stack: 1)
        v2[0] = 0
        let c2: usize = JSONPathSteps.parseSigned(path, from: c +% 1, end: pathLen, &v2)
        var stepVal: i64 = 1
        var closePos: usize = c2
        if c2 < pathLen && path[c2] == ':' {
            var v3 = Span<i64>(stack: 1)
            v3[0] = 1
            let c3: usize = JSONPathSteps.parseSigned(path, from: c2 +% 1, end: pathLen, &v3)
            if c3 > c2 +% 1 { stepVal = v3[0] }
            closePos = c3
        }
        if closePos >= pathLen || path[closePos] != ']' { return (JSONPathStatus.invalidSyntax as u64) << 32 }
        let ok: bool = JSONPathSteps.stepSlice(
            tape, src, srcCount: srcCount, lo: lo, hasHi: c2 > c +% 1, hi: v2[0],
            &dst, &dstCount, hasLo: hasLo, step: stepVal
        )
        ok ? ((closePos +% 1) as u64) : ((JSONPathStatus.overflow as u64) << 32)
    }

    /// Parses and applies a numeric index `[i]` or 2/3-part slice `[lo:hi]` / `[lo:hi:step]` starting at `p`.
    private static fun applyNumericBracket(
        _ tape: Span<u64>, _ path: Span<u8>, at p: usize, pathLen: usize,
        _ src: Span<u32>, srcCount: usize, dst: inout Span<u32>, dstCount: inout Span<usize>
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires p < pathLen && pathLen <= path.count && pathLen <= 1_000_000
        requires tape.count <= 1_000_000 && srcCount <= src.count && dstCount.count >= 1
    } {
        var v1 = Span<i64>(stack: 1)
        v1[0] = 0
        let c: usize = JSONPathSteps.parseSigned(path, from: p, end: pathLen, &v1)
        if c < pathLen && path[c] == ']' && c > p {
            let ok: bool = JSONPathSteps.stepIndex(tape, src, srcCount: srcCount, lo: v1[0], &dst, &dstCount)
            return ok ? ((c +% 1) as u64) : ((JSONPathStatus.overflow as u64) << 32)
        }
        if c >= pathLen || path[c] != ':' { return (JSONPathStatus.invalidSyntax as u64) << 32 }
        JSONPath.applySliceBracket(tape, path, firstColon: c, pathLen: pathLen, hasLo: c > p, lo: v1[0], src, srcCount: srcCount, &dst, &dstCount)
    }

    /// Parses and applies one bracket selector `[ ... ]` starting at `path[pos] == '['`.
    private static fun applyBracket(
        _ doc: Span<u8>,
        _ tape: Span<u64>,
        _ path: Span<u8>,
        at pos: usize,
        pathLen: usize,
        _ src: Span<u32>,
        srcCount: usize,
        scratch: inout Span<u8>,
        dst: inout Span<u32>,
        dstCount: inout Span<usize>
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires pos < pathLen && pathLen <= path.count && pathLen <= 1_000_000
        requires doc.count <= 1_000_000_000 && tape.count <= 1_000_000 && srcCount <= src.count
        requires scratch.count <= 1_000_000_000 && dstCount.count >= 1
    } {
        let p: usize = pos +% 1
        if p >= pathLen {
            return (JSONPathStatus.invalidSyntax as u64) << 32
        }
        if path[p] == '*' && p +% 1 < pathLen && path[p +% 1] == ']' {
            for i in 0..srcCount {
                if !JSONPathSteps.expandWildcard(tape, node: src[i] as usize, &dst, &dstCount) {
                    return (JSONPathStatus.overflow as u64) << 32
                }
            }
            return (p +% 2) as u64
        }
        if path[p] == '\'' || path[p] == '"' {
            return JSONPath.applyQuotedBracket(doc, tape, path, at: p, pathLen: pathLen, src, srcCount: srcCount, &scratch, &dst, &dstCount)
        }
        JSONPath.applyNumericBracket(tape, path, at: p, pathLen: pathLen, src, srcCount: srcCount, &dst, &dstCount)
    }

    /// Copies `nxt[0..count)` back into `cur[0..count)` and returns `count`.
    private static fun copyWorkingSet(_ nxt: Span<u32>, count: usize, cur: inout Span<u32>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires count <= nxt.count && count <= cur.count && count <= 128
        ensures result == count
    } {
        for i in 0..count {
            cur[i] = nxt[i]
        }
        count
    }

    /// Applies `.*` or `..` expansion across `src[0..srcCount)`.
    private static fun expandAll(
        _ tape: Span<u64>,
        _ src: Span<u32>,
        srcCount: usize,
        descendants: bool,
        dst: inout Span<u32>,
        dstCount: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires srcCount <= src.count && tape.count <= 1_000_000 && dstCount.count >= 1
    } {
        for i in 0..srcCount {
            let ok: bool = descendants
                ? JSONPathSteps.collectDescendants(tape, root: src[i] as usize, &dst, &dstCount)
                : JSONPathSteps.expandWildcard(tape, node: src[i] as usize, &dst, &dstCount)
            if !ok {
                return false
            }
        }
        true
    }

    /// Scans the end of an unquoted dot-member identifier starting at `p`.
    private static fun scanMemberEnd(_ path: Span<u8>, from p: usize, pathLen: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires p <= pathLen && pathLen <= path.count && pathLen <= 1_000_000
        ensures result >= p && result <= pathLen
    } {
        var kEnd: usize = p
        while kEnd < pathLen && path[kEnd] != '.' && path[kEnd] != '[' invariant kEnd >= p && kEnd <= pathLen limit (pathLen -% kEnd) +% 1 {
            kEnd +%= 1
        }
        kEnd
    }

    /// Parses and applies one dot selector (`.name`, `.*`) or recursive descent prefix (`..`) starting at `path[pos] == '.'`.
    private static fun applyDot(
        _ doc: Span<u8>,
        _ tape: Span<u64>,
        _ path: Span<u8>,
        at pos: usize,
        pathLen: usize,
        _ src: Span<u32>,
        srcCount: usize,
        scratch: inout Span<u8>,
        dst: inout Span<u32>,
        dstCount: inout Span<usize>
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires pos < pathLen && pathLen <= path.count && pathLen <= 1_000_000
        requires doc.count <= 1_000_000_000 && tape.count <= 1_000_000 && srcCount <= src.count
        requires scratch.count <= 1_000_000_000 && dstCount.count >= 1
    } {
        let p: usize = pos +% 1
        if p >= pathLen {
            return (JSONPathStatus.invalidSyntax as u64) << 32
        }
        if path[p] == '.' {
            // RFC 9535 §2.5.2.1: `..` MUST be followed by `[`, `*`, or member-name-shorthand (NEVER `...` or EOF!).
            let afterDesc: usize = p +% 1
            if afterDesc >= pathLen || path[afterDesc] == '.' {
                return (JSONPathStatus.invalidSyntax as u64) << 32
            }
            if !JSONPath.expandAll(tape, src, srcCount: srcCount, descendants: true, &dst, &dstCount) {
                return (JSONPathStatus.overflow as u64) << 32
            }
            return path[afterDesc] == '[' ? (afterDesc as u64) : (p as u64)
        }
        if path[p] == '*' {
            if !JSONPath.expandAll(tape, src, srcCount: srcCount, descendants: false, &dst, &dstCount) {
                return (JSONPathStatus.overflow as u64) << 32
            }
            return (p +% 1) as u64
        }
        let kEnd: usize = JSONPath.scanMemberEnd(path, from: p, pathLen: pathLen)
        if kEnd == p {
            return (JSONPathStatus.invalidSyntax as u64) << 32
        }
        let keySlice: Span<u8> = path[p..kEnd]
        let ok: bool = JSONPathSteps.stepMember(doc, tape, src, srcCount: srcCount, keySlice, keyLen: kEnd -% p, &scratch, &dst, &dstCount)
        ok ? (kEnd as u64) : ((JSONPathStatus.overflow as u64) << 32)
    }

    /// Dispatches one selector step at `path[p]` (`.` or `[`), returning `(status << 32) | nextPos`.
    private static fun stepSelector(
        _ doc: Span<u8>,
        _ tape: Span<u64>,
        _ path: Span<u8>,
        at p: usize,
        pathLen: usize,
        _ cur: Span<u32>,
        curCnt: usize,
        scratch: inout Span<u8>,
        nxt: inout Span<u32>,
        nxtCntBuf: inout Span<usize>
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires p < pathLen && pathLen <= path.count && pathLen <= 1_000_000 && curCnt <= cur.count
        requires doc.count <= 1_000_000_000 && tape.count <= 1_000_000 && scratch.count <= 1_000_000_000 && nxtCntBuf.count >= 1
    } {
        if path[p] == '.' {
            return JSONPath.applyDot(doc, tape, path, at: p, pathLen: pathLen, cur, srcCount: curCnt, &scratch, &nxt, &nxtCntBuf)
        }
        if path[p] == '[' {
            return JSONPath.applyBracket(doc, tape, path, at: p, pathLen: pathLen, cur, srcCount: curCnt, &scratch, &nxt, &nxtCntBuf)
        }
        (JSONPathStatus.invalidSyntax as u64) << 32
    }

    /// Evaluates RFC 9535 JSONPath `path[0..pathLen)` against parsed `(doc, tape)`, writing matching
    /// tape node indices into `outMatches`. Zero heap allocations.
    pub static fun select(
        _ doc: Span<u8>,
        _ tape: Span<u64>,
        _ path: Span<u8>,
        pathLen: usize,
        scratch: inout Span<u8>,
        outMatches: inout Span<u32>
    ) -> JSONPathResult
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && tape.count <= 1_000_000 && pathLen <= path.count && pathLen <= 1_000_000
        requires scratch.count <= 1_000_000_000
    } {
        if pathLen == 0 || path[0] != '$' {
            return JSONPathResult(status: JSONPathStatus.invalidSyntax, count: 0)
        }
        if tape.count == 0 {
            return JSONPathResult(status: JSONPathStatus.ok, count: 0)
        }
        var cur = Span<u32>(stack: 128)
        var nxt = Span<u32>(stack: 128)
        var curCnt: usize = 1
        cur[0] = 0
        var p: usize = 1
        var stepsUsed: usize = 0
        for _ in 0..JSONPath.maxSelectorSteps invariant p >= 1 && p <= pathLen && curCnt <= 128 {
            if p >= pathLen {
                break
            }
            stepsUsed +%= 1
            var nxtCntBuf = Span<usize>(stack: 1)
            nxtCntBuf[0] = 0
            let res: u64 = JSONPath.stepSelector(doc, tape, path, at: p, pathLen: pathLen, cur, curCnt: curCnt, &scratch, &nxt, &nxtCntBuf)
            let st = (res >> 32) as u8
            if st != JSONPathStatus.ok {
                return JSONPathResult(status: st, count: 0)
            }
            p = (res & 0xFFFF_FFFF) as usize
            curCnt = JSONPath.copyWorkingSet(nxt, count: nxtCntBuf[0], &cur)
        }
        if p < pathLen {
            return JSONPathResult(status: JSONPathStatus.overflow, count: 0)
        }
        if curCnt > outMatches.count {
            return JSONPathResult(status: JSONPathStatus.overflow, count: 0)
        }
        for i in 0..curCnt {
            outMatches[i] = cur[i]
        }
        JSONPathResult(status: JSONPathStatus.ok, count: curCnt)
    }
}

suite "al.std.encoding.json.jsonpath — RFC 9535 JSONPath Evaluator" {
    test "evaluates dot members, wildcards, slices, negative indices & recursive descent" {
        let doc: Span<u8> = #"{"store":{"books":[{"price":10},{"price":20},{"price":30}],"extra":{"price":99}}}"#
        var tape = Span<u64>(stack: 64)
        var stack = Span<u32>(stack: 16)
        var scratch = Span<u8>(stack: 64)
        var out = Span<u32>(stack: 32)
        let _p: u64 = JSONTape.parse(doc, length: doc.count, &tape, &stack, maxDepth: 8)
        let q1: Span<u8> = "$.store.books[*].price"
        let r1: JSONPathResult = JSONPath.select(doc, tape, q1, pathLen: q1.count, &scratch, &out)
        expect(r1.isOk && r1.count == 3 && JSONQuery.integerValue(doc, tape, index: out[0] as usize) == 10 && JSONQuery.integerValue(doc, tape, index: out[2] as usize) == 30)
        let qNeg: Span<u8> = "$.store.books[-1]['price']"
        let rNeg: JSONPathResult = JSONPath.select(doc, tape, qNeg, pathLen: qNeg.count, &scratch, &out)
        expect(rNeg.isOk && rNeg.count == 1 && JSONQuery.integerValue(doc, tape, index: out[0] as usize) == 30)
        let qSlice: Span<u8> = "$.store.books[0:2].price"
        let rSlice: JSONPathResult = JSONPath.select(doc, tape, qSlice, pathLen: qSlice.count, &scratch, &out)
        expect(rSlice.isOk && rSlice.count == 2 && JSONQuery.integerValue(doc, tape, index: out[1] as usize) == 20)
        let qDesc: Span<u8> = "$..price"
        let rDesc: JSONPathResult = JSONPath.select(doc, tape, qDesc, pathLen: qDesc.count, &scratch, &out)
        expect(rDesc.isOk && rDesc.count == 4 && JSONQuery.integerValue(doc, tape, index: out[3] as usize) == 99)
    }

    test "rejects invalid JSONPath syntax and output buffer overflow fail-closed" {
        let doc: Span<u8> = "[1,2,3]"
        var tape = Span<u64>(stack: 16)
        var stack = Span<u32>(stack: 8)
        var scratch = Span<u8>(stack: 32)
        var out = Span<u32>(stack: 2)
        let _p: u64 = JSONTape.parse(doc, length: doc.count, &tape, &stack, maxDepth: 4)
        let noRoot: Span<u8> = "a.b"
        let unclosed: Span<u8> = "$[0"
        let allItems: Span<u8> = "$[*]"
        expect(JSONPath.select(doc, tape, noRoot, pathLen: noRoot.count, &scratch, &out).status == JSONPathStatus.invalidSyntax)
        expect(JSONPath.select(doc, tape, unclosed, pathLen: unclosed.count, &scratch, &out).status == JSONPathStatus.invalidSyntax)
        expect(JSONPath.select(doc, tape, allItems, pathLen: allItems.count, &scratch, &out).status == JSONPathStatus.overflow)

        // Regression: reject `$...a`, support 3-part slices `[0:3:2]` & `[::-1]`, quoted escapes `\'`/`\uXXXX`, and exclude key slots in `$..*`
        let tripleDot: Span<u8> = "$...a"
        expect(JSONPath.select(doc, tape, tripleDot, pathLen: tripleDot.count, &scratch, &out).status == JSONPathStatus.invalidSyntax)
        let stepSlice: Span<u8> = "$[0:3:2]"
        let rs: JSONPathResult = JSONPath.select(doc, tape, stepSlice, pathLen: stepSlice.count, &scratch, &out)
        expect(rs.isOk && rs.count == 2 && JSONQuery.integerValue(doc, tape, index: out[0] as usize) == 1 && JSONQuery.integerValue(doc, tape, index: out[1] as usize) == 3)
        var out3 = Span<u32>(stack: 8)
        let revSlice: Span<u8> = "$[::-1]"
        let rr: JSONPathResult = JSONPath.select(doc, tape, revSlice, pathLen: revSlice.count, &scratch, &out3)
        expect(rr.isOk && rr.count == 3 && JSONQuery.integerValue(doc, tape, index: out3[0] as usize) == 3 && JSONQuery.integerValue(doc, tape, index: out3[2] as usize) == 1)

        let escDoc: Span<u8> = #"{"a'b":42,"x":1}"#
        var t2 = Span<u64>(stack: 16)
        let _p2: u64 = JSONTape.parse(escDoc, length: escDoc.count, &t2, &stack, maxDepth: 4)
        let escQ: Span<u8> = #"$['a\'b']"#
        let re: JSONPathResult = JSONPath.select(escDoc, t2, escQ, pathLen: escQ.count, &scratch, &out3)
        expect(re.isOk && re.count == 1 && JSONQuery.integerValue(escDoc, t2, index: out3[0] as usize) == 42)
        // `$..*` on {"a'b":42,"x":1} MUST return only the 2 value nodes (42 and 1), NOT the 2 key string slots!
        let descStar: Span<u8> = "$..*"
        let rd: JSONPathResult = JSONPath.select(escDoc, t2, descStar, pathLen: descStar.count, &scratch, &out3)
        expect(rd.isOk && rd.count == 2)
    }
}
