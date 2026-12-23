/// `al.std.encoding.json.jsonpath_filter` — Zero-allocation RFC 9535 JSONPath filter predicate
/// evaluator (`[?@.field == val]`, `!=`, `<`, `<=`, `>`, `>=`, and existence `[?@.field]`) over
/// `JSONTape` (`proven`, `no_alloc`, `no_recursion`), completing `AemiJSON` JSONPath parity.
///
/// ```al
/// let doc: Span<u8> = #"[{"a":1},{"b":2}]"#
/// var tape = Span<u64>(stack: 32)
/// var stk = Span<u32>(stack: 16)
/// let _r: u64 = JSONTape.parse(doc, length: doc.count, &tape, &stk, maxDepth: 8)
/// var scratch = Span<u8>(stack: 32)
/// var out = Span<u32>(stack: 8)
/// let key: Span<u8> = "a"
/// expect(JSONPathFilter.filterExists(doc, tape, arrayNode: 0, key, fieldLen: 1, &scratch, &out) == 1)
/// ```
proven mod al.std.encoding.json.jsonpath_filter

use al.std.core.tape
use al.std.encoding.json.json
use al.std.encoding.json.jsonpath_steps
use al.std.encoding.json.query

/// Comparison operator codes supported by `JSONPathFilter.filterInt`.
pub struct FilterOp: Sendable {
    /// Equality `==` (`0`).
    pub static let eq: u8 = 0
    /// Inequality `!=` (`1`).
    pub static let neq: u8 = 1
    /// Strictly less than `<` (`2`).
    pub static let lt: u8 = 2
    /// Less than or equal `<=` (`3`).
    pub static let le: u8 = 3
    /// Strictly greater than `>` (`4`).
    pub static let gt: u8 = 4
    /// Greater than or equal `>=` (`5`).
    pub static let ge: u8 = 5
}

/// Zero-allocation RFC 9535 filter-predicate evaluator over `JSONTape` arrays (`proven`).
pub struct JSONPathFilter: Sendable {
    /// Compares two signed 64-bit integers according to `op` (`FilterOp.*`).
    pub static fun compareI64(_ lhs: i64, _ op: u8, _ rhs: i64) -> bool
    spec { effects no_alloc, no_recursion } {
        switch op {
            case 0 { lhs == rhs }
            case 1 { lhs != rhs }
            case 2 { lhs < rhs }
            case 3 { lhs <= rhs }
            case 4 { lhs > rhs }
            case 5 { lhs >= rhs }
            default { false }
        }
    }

    /// Evaluates `[?@.field <op> rhs]` across all object elements of the JSON array at `arrayNode`,
    /// writing matching object tape indices into `outMatches` and returning the match count.
    pub static fun filterInt(
        _ doc: Span<u8>,
        _ tape: Span<u64>,
        arrayNode: usize,
        _ field: Span<u8>,
        fieldLen: usize,
        op: u8,
        rhs: i64,
        scratch: inout Span<u8>,
        outMatches: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && tape.count <= 1_000_000 && fieldLen <= field.count
        requires scratch.count <= 1_000_000_000
        ensures result <= outMatches.count
    } {
        if arrayNode >= tape.count || TapeSlot.tag(tape[arrayNode]) != 6 {
            return 0
        }
        let n = TapeSlot.aux(tape[arrayNode]) as usize
        var pos: usize = arrayNode +% 1
        var outCount = Span<usize>(stack: 1)
        outCount[0] = 0
        for _ in 0..n invariant pos <= tape.count {
            if pos >= tape.count {
                break
            }
            if TapeSlot.tag(tape[pos]) == 5 {
                let memberIdx: usize = JSONQuery.member(doc, tape, object: pos, field, length: fieldLen, &scratch)
                if memberIdx != JSONQuery.none && JSONQuery.integerStatus(doc, tape, index: memberIdx) == 0 {
                    let v: i64 = JSONQuery.integerValue(doc, tape, index: memberIdx)
                    if JSONPathFilter.compareI64(v, op, rhs) {
                        let _ok: bool = JSONPathSteps.pushMatch(&outMatches, &outCount, pos as u32)
                    }
                }
            }
            let nxt = TapeSlot.next(after: pos as u64, tape[pos]) as usize
            if nxt <= pos || nxt > tape.count {
                break
            }
            pos = nxt
        }
        outCount[0] <= outMatches.count ? outCount[0] : outMatches.count
    }

    /// Evaluates existence predicate `[?@.field]` across all object elements of `arrayNode`,
    /// writing matching object tape indices into `outMatches`.
    pub static fun filterExists(
        _ doc: Span<u8>,
        _ tape: Span<u64>,
        arrayNode: usize,
        _ field: Span<u8>,
        fieldLen: usize,
        scratch: inout Span<u8>,
        outMatches: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires doc.count <= 1_000_000_000 && tape.count <= 1_000_000 && fieldLen <= field.count
        requires scratch.count <= 1_000_000_000
        ensures result <= outMatches.count
    } {
        if arrayNode >= tape.count || TapeSlot.tag(tape[arrayNode]) != 6 {
            return 0
        }
        let n = TapeSlot.aux(tape[arrayNode]) as usize
        var pos: usize = arrayNode +% 1
        var outCount = Span<usize>(stack: 1)
        outCount[0] = 0
        for _ in 0..n invariant pos <= tape.count {
            if pos >= tape.count {
                break
            }
            if TapeSlot.tag(tape[pos]) == 5 {
                let memberIdx: usize = JSONQuery.member(doc, tape, object: pos, field, length: fieldLen, &scratch)
                if memberIdx != JSONQuery.none {
                    let _ok: bool = JSONPathSteps.pushMatch(&outMatches, &outCount, pos as u32)
                }
            }
            let nxt = TapeSlot.next(after: pos as u64, tape[pos]) as usize
            if nxt <= pos || nxt > tape.count {
                break
            }
            pos = nxt
        }
        outCount[0] <= outMatches.count ? outCount[0] : outMatches.count
    }
}

suite "al.std.encoding.json.jsonpath_filter — RFC 9535 Filter Predicates" {
    test "filters array objects by numeric comparison [?@.price <= 20] and existence [?@.isbn]" {
        let doc: Span<u8> = #"[{"price":10,"isbn":"a"},{"price":25},{"price":15,"isbn":"b"}]"#
        var tape = Span<u64>(stack: 64)
        var stack = Span<u32>(stack: 16)
        var scratch = Span<u8>(stack: 64)
        var out = Span<u32>(stack: 16)
        let _r: u64 = JSONTape.parse(doc, length: doc.count, &tape, &stack, maxDepth: 8)
        let keyP: Span<u8> = "price"
        let keyI: Span<u8> = "isbn"
        let nCheap: usize = JSONPathFilter.filterInt(doc, tape, arrayNode: 0, keyP, fieldLen: keyP.count, op: FilterOp.le, rhs: 20, &scratch, &out)
        expect(nCheap == 2)
        let p0: usize = JSONQuery.member(doc, tape, object: out[0] as usize, keyP, length: keyP.count, &scratch)
        let p1: usize = JSONQuery.member(doc, tape, object: out[1] as usize, keyP, length: keyP.count, &scratch)
        expect(JSONQuery.integerValue(doc, tape, index: p0) == 10 && JSONQuery.integerValue(doc, tape, index: p1) == 15)

        let nIsbn: usize = JSONPathFilter.filterExists(doc, tape, arrayNode: 0, keyI, fieldLen: keyI.count, &scratch, &out)
        expect(nIsbn == 2)
    }
}
