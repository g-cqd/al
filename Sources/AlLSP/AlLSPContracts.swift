internal import Contracts

/// Formally verified LSP `textDocument/semanticTokens/full` delta-encoding invariants for `AlLSP`.
public enum AlLSPContracts {
    /// Computes LSP `deltaLine` (`line - prevLine >= 0`) for monotonically ordered tokens.
    @Pure
    @Proof(.realizes, .smt2("semanticDeltaLine"))
    @Spec(
        requires: ["prevLine >= 0", "line >= prevLine", "line <= 10000000"],
        ensures: ["result == line - prevLine", "result >= 0"]
    )
    public static func semanticDeltaLine(line: Int, prevLine: Int) -> Int {
        line - prevLine
    }

    /// Computes LSP `deltaStartChar`: `col - prevCol` on the same line, or absolute `col` on a new line.
    @Pure
    @Proof(.realizes, .smt2("semanticDeltaColumn"))
    @Spec(
        requires: [
            "deltaLine >= 0",
            "col >= 0", "col <= 10000000",
            "prevCol >= 0", "prevCol <= 10000000",
            "implies(deltaLine == 0, col >= prevCol)"
        ],
        ensures: [
            "result >= 0",
            "implies(deltaLine == 0, result == col - prevCol)",
            "implies(deltaLine > 0, result == col)"
        ]
    )
    public static func semanticDeltaColumn(deltaLine: Int, col: Int, prevCol: Int) -> Int {
        deltaLine == 0 ? (col - prevCol) : col
    }

    /// Validates that a semantic token type index falls inside the 8-entry `AlSemanticTokens.tokenTypes` legend.
    @Pure
    @Proof(.realizes, .smt2("isValidSemanticTokenType"))
    @Spec(ensures: ["result == (typeIndex >= 0 && typeIndex < 8)"])
    public static func isValidSemanticTokenType(_ typeIndex: Int) -> Bool {
        typeIndex >= 0 && typeIndex < 8
    }
}
