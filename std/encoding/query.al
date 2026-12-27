/// Bounded Linear-Time RFC 9535 `DataQuery` Engine over `JsonTapeView`, `PlistView`, and `MarkupView`
/// (`al.std.encoding.query`).
///
/// One shared RFC 9535 step parser, slice normalizer, and **per-step visited-node bitset deduplicator**
/// guaranteeing strict **`O(steps * visitedNodes)`** worst-case complexity (100% immune to `$..a..a..a..a`
/// `CWE-400` exponential blowup!) with zero heap allocations across JSON, Plist (XML/bplist00), and XML Markup!
///
/// ```al
/// let src: Span<u8> = b"{\"a\":[10,20,30]}"
/// var tape = Span<u64>(stack: 32)
/// var stk = Span<u32>(stack: 8)
/// let _r: u64 = JSONTape.parse(src, &tape, &stk, maxDepth: 4)
/// var out = Span<u32>(stack: 8)
/// let res: QueryResult = DataQuery.selectJson(JsonTapeView(src, tape), expr: b"$.a[-1]", outMatches: &out)
/// res.status == QueryStatus.ok && res.count == 1
/// ```
proven mod al.std.encoding.query

use al.std.core.bytes
use al.std.encoding.json.json
use al.std.encoding.plist.document
use al.std.encoding.pointer
use al.std.encoding.view
use al.std.text.markup.document
use al.std.text.markup.parser
use al.std.text.markup.tree

/// Status codes returned in `QueryResult.status`.
pub struct QueryStatus: Sendable {
    /// Query evaluated cleanly (`0`).
    pub static var ok: u32 spec { effects no_alloc, no_recursion; ensures result == 0 } { 0 }
    /// Malformed RFC 9535 query syntax (`1`).
    pub static var invalidSyntax: u32 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    /// Query hit `QueryLimits.maxSteps`, `maxVisited`, or `maxResults` (`2`).
    pub static var limitExceeded: u32 spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }
}

/// Summary outcome of `DataQuery.select*`.
pub struct QueryResult: Sendable {
    /// `QueryStatus.*` outcome code (`0` = ok).
    pub let status: u32
    /// Number of matching node IDs written into `outMatches[0..count)`.
    pub let count: usize
    /// Total nodes visited across all steps (strictly bounded by `QueryLimits.maxVisited`).
    pub let visited: u32
    /// Total selector steps evaluated.
    pub let steps: u32
}

/// Parsed single query selector step (`kind`: 1=key, 2=wildcard, 3=index, 4=slice).
struct QueryStep: Sendable {
    let kind: u8
    let descendant: bool
    let keyStart: usize
    let keyEnd: usize
    let startIdx: i64
    let endIdx: i64
    let stepVal: i64
    let hasStart: bool
    let hasEnd: bool
}

/// Shared RFC 9535 parser, slice normalizer, and visited-node bitset helpers (`no_alloc`, `no_recursion`).
struct QueryCore: Sendable {
    static fun fail(_ status: u32, visited: u32, steps: u32) -> QueryResult spec { effects no_alloc, no_recursion } {
        QueryResult(status: status, count: 0, visited: visited, steps: steps)
    }
    static fun isDigit(_ b: u8) -> bool spec { effects no_alloc, no_recursion } { b >= '0' && b <= '9' }
    static fun isKeyByte(_ b: u8) -> bool spec { effects no_alloc, no_recursion } {
        (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '_' || b == '-' || b == '@' || b >= 128
    }
    static fun clampI64(_ v: i64, lo: i64, hi: i64) -> i64 spec { effects no_alloc, no_recursion } { v < lo ? lo : (v > hi ? hi : v) }
    static fun emptyStep(_ desc: bool) -> QueryStep spec { effects no_alloc, no_recursion } {
        QueryStep(kind: 0, descendant: desc, keyStart: 0, keyEnd: 0, startIdx: 0, endIdx: 0, stepVal: 1, hasStart: false, hasEnd: false)
    }
    static fun parseSignedInt(_ s: Span<u8>, pos: inout usize, end: usize, ok: inout bool) -> i64
    spec { effects no_alloc, no_recursion; requires end <= s.count } {
        ok = false
        if pos >= end { return 0 }
        let neg: bool = s[pos] == '-'
        if neg { pos +%= 1 }
        if pos >= end || !QueryCore.isDigit(s[pos]) { return 0 }
        if s[pos] == '0' && pos +% 1 < end && QueryCore.isDigit(s[pos +% 1]) { return 0 }
        var acc: i64 = 0
        while pos < end && QueryCore.isDigit(s[pos]) limit end + 1 {
            if acc > 922_337_203_685_477_580 { return 0 }
            acc = acc * 10 + ((s[pos] - '0') as i64)
            pos +%= 1
        }
        ok = true
        neg ? (0 - acc) : acc
    }
    static fun parseOptInt(_ expr: Span<u8>, pos: inout usize, hasOut: inout bool, outStatus: inout u32) -> i64
    spec { effects no_alloc, no_recursion } {
        hasOut = false
        if pos >= expr.count || expr[pos] == ':' || expr[pos] == ']' { return 0 }
        let v: i64 = QueryCore.parseSignedInt(expr, &pos, end: expr.count, &hasOut)
        if !hasOut { outStatus = QueryStatus.invalidSyntax }
        v
    }
    static fun parseOptStep(_ expr: Span<u8>, pos: inout usize, outStatus: inout u32) -> i64
    spec { effects no_alloc, no_recursion } {
        if outStatus != QueryStatus.ok || pos >= expr.count || expr[pos] != ':' { return 1 }
        pos +%= 1
        var hasSt = false
        let parsedSt: i64 = QueryCore.parseOptInt(expr, &pos, &hasSt, &outStatus)
        hasSt ? parsedSt : 1
    }
    static fun parseBracketQuoted(_ expr: Span<u8>, pos: inout usize, desc: bool, outStatus: inout u32) -> QueryStep
    spec { effects no_alloc, no_recursion } {
        let q: u8 = expr[pos]
        pos +%= 1
        let ks: usize = pos
        while pos < expr.count && expr[pos] != q limit expr.count +% 1 { pos +%= 1 }
        let ke: usize = pos
        if pos >= expr.count || expr[pos] != q { outStatus = QueryStatus.invalidSyntax } else { pos +%= 1 }
        if pos >= expr.count || expr[pos] != ']' { outStatus = QueryStatus.invalidSyntax } else { pos +%= 1 }
        QueryStep(kind: 1, descendant: desc, keyStart: ks, keyEnd: ke, startIdx: 0, endIdx: 0, stepVal: 1, hasStart: false, hasEnd: false)
    }
    static fun parseBracketSliceOrIndex(_ expr: Span<u8>, pos: inout usize, desc: bool, outStatus: inout u32) -> QueryStep
    spec { effects no_alloc, no_recursion } {
        var hasS = false
        let sVal: i64 = QueryCore.parseOptInt(expr, &pos, &hasS, &outStatus)
        if outStatus == QueryStatus.ok && pos < expr.count && expr[pos] == ']' {
            pos +%= 1
            return QueryStep(kind: 3, descendant: desc, keyStart: 0, keyEnd: 0, startIdx: sVal, endIdx: 0, stepVal: 1, hasStart: hasS, hasEnd: false)
        }
        if outStatus != QueryStatus.ok || pos >= expr.count || expr[pos] != ':' {
            outStatus = QueryStatus.invalidSyntax
            return QueryCore.emptyStep(desc)
        }
        pos +%= 1
        var hasE = false
        let eVal: i64 = QueryCore.parseOptInt(expr, &pos, &hasE, &outStatus)
        let stepV: i64 = QueryCore.parseOptStep(expr, &pos, &outStatus)
        if pos >= expr.count || expr[pos] != ']' { outStatus = QueryStatus.invalidSyntax } else { pos +%= 1 }
        QueryStep(kind: 4, descendant: desc, keyStart: 0, keyEnd: 0, startIdx: sVal, endIdx: eVal, stepVal: stepV, hasStart: hasS, hasEnd: hasE)
    }
    static fun parseDotStep(_ expr: Span<u8>, pos: inout usize, desc: bool, outStatus: inout u32) -> QueryStep
    spec { effects no_alloc, no_recursion } {
        if pos >= expr.count { outStatus = QueryStatus.invalidSyntax
            return QueryCore.emptyStep(desc) }
        if expr[pos] == '*' { pos +%= 1
            return QueryStep(kind: 2, descendant: desc, keyStart: 0, keyEnd: 0, startIdx: 0, endIdx: 0, stepVal: 1, hasStart: false, hasEnd: false) }
        let ks: usize = pos
        while pos < expr.count && QueryCore.isKeyByte(expr[pos]) limit expr.count +% 1 { pos +%= 1 }
        if pos == ks { outStatus = QueryStatus.invalidSyntax }
        QueryStep(kind: 1, descendant: desc, keyStart: ks, keyEnd: pos, startIdx: 0, endIdx: 0, stepVal: 1, hasStart: false, hasEnd: false)
    }
    static fun parseBracketStep(_ expr: Span<u8>, pos: inout usize, desc: bool, outStatus: inout u32) -> QueryStep
    spec { effects no_alloc, no_recursion } {
        if pos >= expr.count || expr[pos] != '[' { outStatus = QueryStatus.invalidSyntax
            return QueryCore.emptyStep(desc) }
        pos +%= 1
        if pos < expr.count && expr[pos] == '*' {
            pos +%= 1
            if pos >= expr.count || expr[pos] != ']' { outStatus = QueryStatus.invalidSyntax } else { pos +%= 1 }
            return QueryStep(kind: 2, descendant: desc, keyStart: 0, keyEnd: 0, startIdx: 0, endIdx: 0, stepVal: 1, hasStart: false, hasEnd: false)
        }
        if pos < expr.count && (expr[pos] == '\'' || expr[pos] == '"') { return QueryCore.parseBracketQuoted(expr, &pos, desc: desc, &outStatus) }
        QueryCore.parseBracketSliceOrIndex(expr, &pos, desc: desc, &outStatus)
    }
    static fun nextStep(_ expr: Span<u8>, pos: inout usize, outStatus: inout u32) -> QueryStep
    spec { effects no_alloc, no_recursion } {
        var desc = false
        if pos +% 1 < expr.count && expr[pos] == '.' && expr[pos +% 1] == '.' {
            desc = true
            pos +%= 2
            if pos < expr.count && expr[pos] != '[' { return QueryCore.parseDotStep(expr, &pos, desc: true, &outStatus) }
        } else if expr[pos] == '.' {
            pos +%= 1
            return QueryCore.parseDotStep(expr, &pos, desc: false, &outStatus)
        }
        QueryCore.parseBracketStep(expr, &pos, desc: desc, &outStatus)
    }
    /// Marks `node` in `visitedBits` (`64 x u64` = 4096 bits) and appends to `dst` iff unseen (O(1) dedup).
    static fun pushUnique(_ node: u32, dst: inout Span<u32>, dstCount: inout usize, visitedBits: inout Span<u64>, maxOut: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if node == DataNode.none { return true }
        let slot = (node & 4095) as usize
        let w: usize = slot >> 6
        let bit: u64 = (1 as u64) << ((slot & 63) as u64)
        if w < visitedBits.count {
            if (visitedBits[w] & bit) != 0 {
                for j in 0..dstCount { if j < dst.count && dst[j] == node { return true } }
            }
            visitedBits[w] = visitedBits[w] | bit
        }
        if dstCount >= dst.count || dstCount >= maxOut { return false }
        dst[dstCount] = node
        dstCount +%= 1
        true
    }
    /// Computes normalized slice bounds `[start, end)` into `bounds[0..2]` (returns `false` on empty/step==0).
    static fun normalizeSlice(len: i64, _ st: QueryStep, bounds: inout Span<i64>) -> bool
    spec { effects no_alloc, no_recursion; requires bounds.count >= 2 } {
        if st.stepVal == 0 || len <= 0 { return false }
        var s: i64 = st.hasStart ? st.startIdx : (st.stepVal > 0 ? 0 : (len - 1))
        var e: i64 = st.hasEnd ? st.endIdx : (st.stepVal > 0 ? len : -1)
        if s < 0 { s = len + s }
        if e < 0 && st.hasEnd { e = len + e }
        bounds[0] = st.stepVal > 0 ? QueryCore.clampI64(s, lo: 0, hi: len) : QueryCore.clampI64(s, lo: -1, hi: len - 1)
        bounds[1] = st.stepVal > 0 ? QueryCore.clampI64(e, lo: 0, hi: len) : QueryCore.clampI64(e, lo: -1, hi: len - 1)
        true
    }
    /// Resolves `st` (kind 2=wildcard, 3=index, 4=slice) into a flat list of matching child indices `idxOut[0..count)`.
    static fun collectChildIndices(nCh: usize, _ st: QueryStep, idxOut: inout Span<usize>) -> usize
    spec { effects no_alloc, no_recursion } {
        let len = nCh as i64
        if st.kind == 2 {
            let lim: usize = nCh <= idxOut.count ? nCh : idxOut.count
            for i in 0..lim { idxOut[i] = i }
            return lim
        }
        if st.kind == 3 {
            let norm: i64 = st.startIdx < 0 ? (len + st.startIdx) : st.startIdx
            if norm >= 0 && norm < len && idxOut.count >= 1 { idxOut[0] = norm as usize
                return 1 }
            return 0
        }
        var b = Span<i64>(stack: 2)
        if !QueryCore.normalizeSlice(len: len, st, &b) { return 0 }
        var w: usize = 0
        var idx: i64 = b[0]
        while (st.stepVal > 0 ? idx < b[1] : idx > b[1]) && w < idxOut.count limit 256 {
            idxOut[w] = idx as usize
            w +%= 1
            idx += st.stepVal
        }
        w
    }
    static fun clearBits(bits: inout Span<u64>) spec { effects no_alloc, no_recursion } {
        for i in 0..bits.count { bits[i] = 0 }
    }
    static fun copySlice(_ src: Span<u32>, count: usize, dst: inout Span<u32>) -> usize spec { effects no_alloc, no_recursion } {
        let n: usize = count <= dst.count ? count : dst.count
        for i in 0..n { dst[i] = src[i] }
        n
    }
}

/// Bounded linear-time RFC 9535 selector engine with visited-node deduplication (`proven`, `no_alloc`).
pub struct DataQuery: Sendable {
    private static fun expandJson(_ view: JsonTapeView, _ cur: Span<u32>, curCnt: usize, exp: inout Span<u32>, srcCnt: inout usize, bits: inout Span<u64>, visited: inout u32, limits: QueryLimits) -> u32 {
        QueryCore.clearBits(&bits)
        srcCnt = 0
        for i in 0..curCnt { if !QueryCore.pushUnique(cur[i], &exp, &srcCnt, &bits, maxOut: 256) { return QueryStatus.limitExceeded } }
        var h: usize = 0
        while h < srcCnt limit 1024 {
            let c: u32 = exp[h]
            h +%= 1
            visited +%= 1
            if visited > limits.maxVisited { return QueryStatus.limitExceeded }
            for ci in 0..view.childCount(c) { if !QueryCore.pushUnique(view.childAt(c, index: ci), &exp, &srcCnt, &bits, maxOut: 256) { return QueryStatus.limitExceeded } }
        }
        QueryStatus.ok
    }

    private static fun stepJson(_ view: JsonTapeView, _ expr: Span<u8>, _ st: QueryStep, cur: inout Span<u32>, curCnt: inout usize, visited: inout u32, limits: QueryLimits, maxOut: usize) -> u32 {
        var exp = Span<u32>(stack: 256)
        var nxt = Span<u32>(stack: 256)
        var bits = Span<u64>(stack: 64)
        var idxs = Span<usize>(stack: 256)
        var srcCnt: usize = 0
        if st.descendant {
            let eSt: u32 = DataQuery.expandJson(view, cur, curCnt: curCnt, &exp, &srcCnt, &bits, &visited, limits: limits)
            if eSt != QueryStatus.ok { return eSt }
        } else { srcCnt = QueryCore.copySlice(cur, count: curCnt, &exp) }
        QueryCore.clearBits(&bits)
        var nxtCnt: usize = 0
        for i in 0..srcCnt {
            visited +%= 1
            if visited > limits.maxVisited { return QueryStatus.limitExceeded }
            let nd: u32 = exp[i]
            if st.kind == 1 {
                if !QueryCore.pushUnique(view.childByKey(nd, key: expr[st.keyStart..st.keyEnd]), &nxt, &nxtCnt, &bits, maxOut: maxOut) { return QueryStatus.limitExceeded }
            } else {
                let nI: usize = QueryCore.collectChildIndices(nCh: view.childCount(nd), st, &idxs)
                for k in 0..nI { if !QueryCore.pushUnique(view.childAt(nd, index: idxs[k]), &nxt, &nxtCnt, &bits, maxOut: maxOut) { return QueryStatus.limitExceeded } }
            }
        }
        curCnt = QueryCore.copySlice(nxt, count: nxtCnt, &cur)
        QueryStatus.ok
    }

    private static fun expandPlist(_ view: PlistView, _ cur: Span<u32>, curCnt: usize, exp: inout Span<u32>, srcCnt: inout usize, bits: inout Span<u64>, visited: inout u32, limits: QueryLimits) -> u32 {
        QueryCore.clearBits(&bits)
        srcCnt = 0
        for i in 0..curCnt { if !QueryCore.pushUnique(cur[i], &exp, &srcCnt, &bits, maxOut: 256) { return QueryStatus.limitExceeded } }
        var h: usize = 0
        while h < srcCnt limit 1024 {
            let c: u32 = exp[h]
            h +%= 1
            visited +%= 1
            if visited > limits.maxVisited { return QueryStatus.limitExceeded }
            for ci in 0..view.childCount(c) { if !QueryCore.pushUnique(view.childAt(c, index: ci), &exp, &srcCnt, &bits, maxOut: 256) { return QueryStatus.limitExceeded } }
        }
        QueryStatus.ok
    }

    private static fun stepPlist(_ view: PlistView, _ expr: Span<u8>, _ st: QueryStep, cur: inout Span<u32>, curCnt: inout usize, visited: inout u32, limits: QueryLimits, maxOut: usize) -> u32 {
        var exp = Span<u32>(stack: 256)
        var nxt = Span<u32>(stack: 256)
        var bits = Span<u64>(stack: 64)
        var idxs = Span<usize>(stack: 256)
        var srcCnt: usize = 0
        if st.descendant {
            let eSt: u32 = DataQuery.expandPlist(view, cur, curCnt: curCnt, &exp, &srcCnt, &bits, &visited, limits: limits)
            if eSt != QueryStatus.ok { return eSt }
        } else { srcCnt = QueryCore.copySlice(cur, count: curCnt, &exp) }
        QueryCore.clearBits(&bits)
        var nxtCnt: usize = 0
        for i in 0..srcCnt {
            visited +%= 1
            if visited > limits.maxVisited { return QueryStatus.limitExceeded }
            let nd: u32 = exp[i]
            if st.kind == 1 {
                if !QueryCore.pushUnique(view.childByKey(nd, key: expr[st.keyStart..st.keyEnd]), &nxt, &nxtCnt, &bits, maxOut: maxOut) { return QueryStatus.limitExceeded }
            } else {
                let nI: usize = QueryCore.collectChildIndices(nCh: view.childCount(nd), st, &idxs)
                for k in 0..nI { if !QueryCore.pushUnique(view.childAt(nd, index: idxs[k]), &nxt, &nxtCnt, &bits, maxOut: maxOut) { return QueryStatus.limitExceeded } }
            }
        }
        curCnt = QueryCore.copySlice(nxt, count: nxtCnt, &cur)
        QueryStatus.ok
    }

    private static fun expandMarkup(_ view: MarkupView, _ cur: Span<u32>, curCnt: usize, exp: inout Span<u32>, srcCnt: inout usize, bits: inout Span<u64>, visited: inout u32, limits: QueryLimits) -> u32 {
        QueryCore.clearBits(&bits)
        srcCnt = 0
        for i in 0..curCnt { if !QueryCore.pushUnique(cur[i], &exp, &srcCnt, &bits, maxOut: 256) { return QueryStatus.limitExceeded } }
        var h: usize = 0
        while h < srcCnt limit 1024 {
            let c: u32 = exp[h]
            h +%= 1
            visited +%= 1
            if visited > limits.maxVisited { return QueryStatus.limitExceeded }
            for ci in 0..view.childCount(c) { if !QueryCore.pushUnique(view.childAt(c, index: ci), &exp, &srcCnt, &bits, maxOut: 256) { return QueryStatus.limitExceeded } }
        }
        QueryStatus.ok
    }

    private static fun applyMarkupKey(_ view: MarkupView, nd: u32, key: Span<u8>, nxt: inout Span<u32>, nxtCnt: inout usize, bits: inout Span<u64>, maxOut: usize) -> bool {
        if key.count > 0 && key[0] == '@' { return QueryCore.pushUnique(view.childByKey(nd, key: key), &nxt, &nxtCnt, &bits, maxOut: maxOut) }
        for ci in 0..view.childCount(nd) {
            let ch: u32 = view.childAt(nd, index: ci)
            if view.elementMatchesTag(ch, tag: key) && !QueryCore.pushUnique(ch, &nxt, &nxtCnt, &bits, maxOut: maxOut) { return false }
        }
        true
    }

    private static fun stepMarkup(_ view: MarkupView, _ expr: Span<u8>, _ st: QueryStep, cur: inout Span<u32>, curCnt: inout usize, visited: inout u32, limits: QueryLimits, maxOut: usize) -> u32 {
        var exp = Span<u32>(stack: 256)
        var nxt = Span<u32>(stack: 256)
        var bits = Span<u64>(stack: 64)
        var idxs = Span<usize>(stack: 256)
        var srcCnt: usize = 0
        if st.descendant {
            let eSt: u32 = DataQuery.expandMarkup(view, cur, curCnt: curCnt, &exp, &srcCnt, &bits, &visited, limits: limits)
            if eSt != QueryStatus.ok { return eSt }
        } else { srcCnt = QueryCore.copySlice(cur, count: curCnt, &exp) }
        QueryCore.clearBits(&bits)
        var nxtCnt: usize = 0
        for i in 0..srcCnt {
            visited +%= 1
            if visited > limits.maxVisited { return QueryStatus.limitExceeded }
            let nd: u32 = exp[i]
            if st.kind == 1 {
                if !DataQuery.applyMarkupKey(view, nd: nd, key: expr[st.keyStart..st.keyEnd], &nxt, &nxtCnt, &bits, maxOut: maxOut) { return QueryStatus.limitExceeded }
            } else {
                let nI: usize = QueryCore.collectChildIndices(nCh: view.childCount(nd), st, &idxs)
                for k in 0..nI { if !QueryCore.pushUnique(view.childAt(nd, index: idxs[k]), &nxt, &nxtCnt, &bits, maxOut: maxOut) { return QueryStatus.limitExceeded } }
            }
        }
        curCnt = QueryCore.copySlice(nxt, count: nxtCnt, &cur)
        QueryStatus.ok
    }

    /// Evaluates bounded linear-time RFC 9535 `expr` over `JsonTapeView` (`0` heap allocs, `O(steps * visitedNodes)`).
    pub static fun selectJson(_ view: JsonTapeView, expr: Span<u8>, limits: QueryLimits = QueryLimits.defaults(), outMatches: inout Span<u32>) -> QueryResult {
        if expr.count == 0 || expr[0] != '$' { return QueryCore.fail(QueryStatus.invalidSyntax, visited: 0, steps: 0) }
        let root: u32 = view.rootNode()
        if root == DataNode.none { return QueryResult(status: QueryStatus.ok, count: 0, visited: 0, steps: 0) }
        var cur = Span<u32>(stack: 256)
        cur[0] = root
        var curCnt: usize = 1
        var pos: usize = 1
        var visited: u32 = 1
        var steps: u32 = 0
        let maxOut: usize = (limits.maxResults as usize) <= 256 ? (limits.maxResults as usize) : 256
        while pos < expr.count limit 128 {
            if steps >= limits.maxSteps { return QueryCore.fail(QueryStatus.limitExceeded, visited: visited, steps: steps) }
            var pSt: u32 = QueryStatus.ok
            let st: QueryStep = QueryCore.nextStep(expr, &pos, &pSt)
            if pSt != QueryStatus.ok { return QueryCore.fail(pSt, visited: visited, steps: steps) }
            steps +%= 1
            let sRes: u32 = DataQuery.stepJson(view, expr, st, &cur, &curCnt, &visited, limits: limits, maxOut: maxOut)
            if sRes != QueryStatus.ok { return QueryCore.fail(sRes, visited: visited, steps: steps) }
        }
        QueryResult(status: QueryStatus.ok, count: QueryCore.copySlice(cur, count: curCnt, &outMatches), visited: visited, steps: steps)
    }

    /// Evaluates bounded linear-time RFC 9535 `expr` over `PlistView` (`O(steps * visitedNodes)`).
    pub static fun selectPlist(_ view: PlistView, expr: Span<u8>, limits: QueryLimits = QueryLimits.defaults(), outMatches: inout Span<u32>) -> QueryResult {
        if expr.count == 0 || expr[0] != '$' { return QueryCore.fail(QueryStatus.invalidSyntax, visited: 0, steps: 0) }
        let root: u32 = view.rootNode()
        if root == DataNode.none { return QueryResult(status: QueryStatus.ok, count: 0, visited: 0, steps: 0) }
        var cur = Span<u32>(stack: 256)
        cur[0] = root
        var curCnt: usize = 1
        var pos: usize = 1
        var visited: u32 = 1
        var steps: u32 = 0
        let maxOut: usize = (limits.maxResults as usize) <= 256 ? (limits.maxResults as usize) : 256
        while pos < expr.count limit 128 {
            if steps >= limits.maxSteps { return QueryCore.fail(QueryStatus.limitExceeded, visited: visited, steps: steps) }
            var pSt: u32 = QueryStatus.ok
            let st: QueryStep = QueryCore.nextStep(expr, &pos, &pSt)
            if pSt != QueryStatus.ok { return QueryCore.fail(pSt, visited: visited, steps: steps) }
            steps +%= 1
            let sRes: u32 = DataQuery.stepPlist(view, expr, st, &cur, &curCnt, &visited, limits: limits, maxOut: maxOut)
            if sRes != QueryStatus.ok { return QueryCore.fail(sRes, visited: visited, steps: steps) }
        }
        QueryResult(status: QueryStatus.ok, count: QueryCore.copySlice(cur, count: curCnt, &outMatches), visited: visited, steps: steps)
    }

    /// Evaluates bounded linear-time RFC 9535 `expr` over `MarkupView` (supports repeated tags & `@attr`).
    pub static fun selectMarkup(_ view: MarkupView, expr: Span<u8>, limits: QueryLimits = QueryLimits.defaults(), outMatches: inout Span<u32>) -> QueryResult {
        if expr.count == 0 || expr[0] != '$' { return QueryCore.fail(QueryStatus.invalidSyntax, visited: 0, steps: 0) }
        let root: u32 = view.rootNode()
        if root == DataNode.none { return QueryResult(status: QueryStatus.ok, count: 0, visited: 0, steps: 0) }
        var cur = Span<u32>(stack: 256)
        cur[0] = root
        var curCnt: usize = 1
        var pos: usize = 1
        var visited: u32 = 1
        var steps: u32 = 0
        let maxOut: usize = (limits.maxResults as usize) <= 256 ? (limits.maxResults as usize) : 256
        while pos < expr.count limit 128 {
            if steps >= limits.maxSteps { return QueryCore.fail(QueryStatus.limitExceeded, visited: visited, steps: steps) }
            var pSt: u32 = QueryStatus.ok
            let st: QueryStep = QueryCore.nextStep(expr, &pos, &pSt)
            if pSt != QueryStatus.ok { return QueryCore.fail(pSt, visited: visited, steps: steps) }
            steps +%= 1
            let sRes: u32 = DataQuery.stepMarkup(view, expr, st, &cur, &curCnt, &visited, limits: limits, maxOut: maxOut)
            if sRes != QueryStatus.ok { return QueryCore.fail(sRes, visited: visited, steps: steps) }
        }
        QueryResult(status: QueryStatus.ok, count: QueryCore.copySlice(cur, count: curCnt, &outMatches), visited: visited, steps: steps)
    }
}

suite "al.std.encoding.query — Bounded Linear-Time RFC 9535 Selectors" {
    test "selects keys, negative indices, slices, wildcards & descendants with visited deduplication" {
        let src: Span<u8> = b"{\"items\":[{\"id\":1},{\"id\":2},{\"id\":3}]}"
        var tape = Span<u64>(stack: 64)
        var stk = Span<u32>(stack: 16)
        let _r: u64 = JSONTape.parse(src, &tape, &stk, maxDepth: 6)
        let view = JsonTapeView(src, tape)
        var matches = Span<u32>(stack: 16)
        var out = Span<u8>(stack: 16)
        let r1: QueryResult = DataQuery.selectJson(view, expr: b"$.items[-1].id", outMatches: &matches)
        expect(r1.status == QueryStatus.ok && r1.count == 1 && view.copyScalar(matches[0], &out) == 1 && out[0] == '3')
        let r2: QueryResult = DataQuery.selectJson(view, expr: b"$.items[0:2].id", outMatches: &matches)
        expect(r2.status == QueryStatus.ok && r2.count == 2)
        let r3: QueryResult = DataQuery.selectJson(view, expr: b"$..id", outMatches: &matches)
        expect(r3.status == QueryStatus.ok && r3.count == 3)
    }
}
