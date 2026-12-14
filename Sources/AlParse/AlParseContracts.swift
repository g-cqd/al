internal import Contracts

/// Formally verified arithmetic, bounds, precedence, binary-search, and cursor invariants for `AlParse`.
///
/// Every function here is verified with `fcheck verify` (`AemiFormal` QF_ABV SMT) for both
/// trap-freedom (no overflow, underflow, division-by-zero, or out-of-bounds index) and
/// exact functional postconditions, and is executed directly by `Parser` and `AlSyntaxTable`.
public enum AlParseContracts {
    /// Clamps `end` to `>= start` so `SourceSpan` always satisfies `start <= end`.
    @Pure
    @Proof(.realizes, .smt2("normalizeSpanEnd"))
    @Spec(
        ensures: [
            "result >= start",
            "implies(end >= start, result == end)",
            "implies(end < start, result == start)"
        ]
    )
    public static func normalizeSpanEnd(start: UInt32, end: UInt32) -> UInt32 {
        end >= start ? end : start
    }

    /// Exact byte length of a normalized span `[start, end)`.
    @Pure
    @Proof(.realizes, .smt2("spanByteLength"))
    @Spec(
        requires: ["start <= end"],
        ensures: ["result == end - start", "start + result == end"]
    )
    public static func spanByteLength(start: UInt32, end: UInt32) -> UInt32 {
        end - start
    }

    /// Half-open membership predicate `offset in start ..< end` (empty span never contains any offset).
    @Pure
    @Proof(.realizes, .smt2("spanContains"))
    @Spec(
        requires: ["start <= end"],
        ensures: [
            "result == (offset >= start && offset < end)",
            "implies(start == end, !result)"
        ]
    )
    public static func spanContains(start: UInt32, end: UInt32, offset: UInt32) -> Bool {
        offset >= start && offset < end
    }

    /// Last byte inside `[start, end)` (`end - 1` when non-empty, `start` when empty) for `lineRange`.
    @Pure
    @Proof(.realizes, .smt2("inclusiveEndByte"))
    @Spec(
        requires: ["start <= end"],
        ensures: [
            "result >= start",
            "result <= end",
            "implies(end > start, result == end - 1)",
            "implies(end == start, result == start)"
        ]
    )
    public static func inclusiveEndByte(start: UInt32, end: UInt32) -> UInt32 {
        end > start ? end - 1 : start
    }

    /// Clamps a UTF-8 byte offset safely into `[0, byteCount]` for lossless source slicing.
    @Pure
    @Proof(.realizes, .smt2("clampSliceOffset"))
    @Spec(
        requires: ["byteCount >= 0"],
        ensures: [
            "result >= 0",
            "result <= byteCount",
            "implies(offset >= 0 && offset <= byteCount, result == offset)"
        ]
    )
    public static func clampSliceOffset(_ offset: Int, byteCount: Int) -> Int {
        if offset < 0 { return 0 }
        return offset <= byteCount ? offset : byteCount
    }

    /// Overflow-free upper-biased midpoint `lo + (hi - lo + 1) / 2` for `AlSyntaxTable.lineColumn` binary search.
    /// Guarantees strict progress (`lo < result <= hi`) whenever `lo < hi`.
    @Pure
    @Proof(.realizes, .smt2("upperMidpoint"))
    @Spec(
        requires: ["lo >= 0", "lo < hi", "hi <= 1073741824"],
        ensures: ["result > lo", "result <= hi"]
    )
    public static func upperMidpoint(lo: Int, hi: Int) -> Int {
        lo + (hi - lo + 1) / 2
    }

    /// Converts a 0-based line table index into a 1-based line number (`>= 1`).
    @Pure
    @Proof(.realizes, .smt2("resolvedLineNumber"))
    @Spec(
        requires: ["lineIndex >= 0", "lineIndex < 1073741824"],
        ensures: ["result == lineIndex + 1", "result >= 1"]
    )
    public static func resolvedLineNumber(lineIndex: Int) -> Int {
        lineIndex + 1
    }

    /// Converts a `(lineStart, byteOffset)` pair into a 1-based column number (`>= 1`).
    @Pure
    @Proof(.realizes, .smt2("resolvedColumnNumber"))
    @Spec(
        requires: ["byteOffset >= lineStart", "byteOffset - lineStart < 1073741824"],
        ensures: ["result >= 1", "result == Int(byteOffset - lineStart) + 1"]
    )
    public static func resolvedColumnNumber(lineStart: UInt32, byteOffset: UInt32) -> Int {
        Int(byteOffset - lineStart) + 1
    }

    /// Advances a parser token cursor monotonically while staying strictly inside `0 ..< tokenCount`.
    @Pure
    @Proof(.realizes, .smt2("advanceCursor"))
    @Spec(
        requires: ["tokenCount >= 1", "cursor >= 0", "cursor < tokenCount"],
        ensures: [
            "result >= cursor",
            "result < tokenCount",
            "implies(cursor + 1 < tokenCount, result == cursor + 1)",
            "implies(cursor + 1 == tokenCount, result == cursor)"
        ]
    )
    public static func advanceCursor(_ cursor: Int, tokenCount: Int) -> Int {
        cursor + 1 < tokenCount ? cursor + 1 : cursor
    }

    /// Computes a lookahead token index clamped safely to `0 ..< tokenCount` without integer overflow.
    @Pure
    @Proof(.realizes, .smt2("peekCursor"))
    @Spec(
        requires: [
            "tokenCount >= 1",
            "tokenCount <= 1073741824",
            "cursor >= 0",
            "cursor < tokenCount",
            "offset >= 0",
            "offset <= 1073741824"
        ],
        ensures: [
            "result >= 0",
            "result < tokenCount",
            "implies(cursor + offset < tokenCount, result == cursor + offset)",
            "implies(cursor + offset >= tokenCount, result == tokenCount - 1)"
        ]
    )
    public static func peekCursor(_ cursor: Int, offset: Int, tokenCount: Int) -> Int {
        let idx = cursor + offset
        return idx < tokenCount ? idx : tokenCount - 1
    }

    /// Saturating decrement for `Parser.leaveRecursion()` (`result >= 0`).
    @Pure
    @Proof(.realizes, .smt2("decrementDepth"))
    @Spec(
        requires: ["depth >= 0"],
        ensures: [
            "result >= 0",
            "implies(depth > 0, result == depth - 1)",
            "implies(depth == 0, result == 0)"
        ]
    )
    public static func decrementDepth(_ depth: Int) -> Int {
        depth > 0 ? depth - 1 : 0
    }

    /// Updates brace nesting depth on `{` / `}` while proving non-negativity and upper bound detection.
    @Pure
    @Proof(.realizes, .smt2("stepBraceDepth"))
    @Spec(
        requires: ["current >= 0", "maxDepth >= 1", "maxDepth <= 1024", "current <= maxDepth"],
        ensures: [
            "result >= 0",
            "result <= maxDepth + 1",
            "implies(isOpen && !isClose, result == current + 1)",
            "implies(!isOpen && isClose && current > 0, result == current - 1)",
            "implies(!isOpen && isClose && current == 0, result == 0)"
        ]
    )
    public static func stepBraceDepth(current: Int, isOpen: Bool, isClose: Bool, maxDepth: Int) -> Int {
        if isOpen && !isClose { return current + 1 }
        if !isOpen && isClose { return current > 0 ? current - 1 : 0 }
        return current
    }

    /// Left-associative Pratt operator folding predicate (`topPrec >= nextPrec && topPrec >= minPrec`).
    @Pure
    @Proof(.realizes, .smt2("shouldFoldBinaryOp"))
    @Spec(
        requires: ["topPrec >= 1", "topPrec <= 10", "nextPrec >= 0", "nextPrec <= 10", "minPrec >= 0", "minPrec <= 10"],
        ensures: [
            "result == (topPrec >= nextPrec && topPrec >= minPrec)",
            "implies(topPrec < minPrec, !result)",
            "implies(topPrec < nextPrec, !result)"
        ]
    )
    public static func shouldFoldBinaryOp(topPrec: Int, nextPrec: Int, minPrec: Int) -> Bool {
        topPrec >= nextPrec && topPrec >= minPrec
    }

    /// Computes the exact SoA byte footprint of `AlSyntaxTable` without integer overflow.
    @Pure
    @Proof(.realizes, .smt2("estimatedSyntaxMemoryBytes"))
    @Spec(
        requires: [
            "sourceBytes >= 0", "sourceBytes <= 100000000",
            "tokenCount >= 0", "tokenCount <= 10000000",
            "lineCount >= 0", "lineCount <= 10000000",
            "nodeCount >= 0", "nodeCount <= 10000000"
        ],
        ensures: [
            "result >= sourceBytes",
            "result == sourceBytes + tokenCount * 9 + lineCount * 4 + nodeCount * 21"
        ]
    )
    public static func estimatedSyntaxMemoryBytes(
        sourceBytes: Int,
        tokenCount: Int,
        lineCount: Int,
        nodeCount: Int
    ) -> Int {
        sourceBytes + tokenCount * 9 + lineCount * 4 + nodeCount * 21
    }
}
