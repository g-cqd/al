import AlCheck
import AlParse
import Testing

/// A line break ends a statement unless the next line continues the expression. A binary operator followed by
/// whitespace at the start of a line continues it (Swift's rule for infix operators); two statements on one line
/// need a separator; and an effect-free expression statement is an error, so a mis-split line never compiles into
/// a silently discarded value.
@Suite("Statement boundaries and line continuation")
struct StatementBoundaryTests {
    private func body(_ text: String) -> String {
        "mod t\n\nfun f(_ a: i64, _ b: i64) -> i64 {\n\(text)\n}\n"
    }

    @Test(
        "A leading binary operator followed by a space continues the previous line",
        arguments: ["-%", "+%", "*%", "&", "|", "^"]
    )
    func leadingOperatorContinues(op: String) throws {
        let module = try Parser.parse(body("    let x: i64 = a\n        \(op) b\n    x"))
        guard case .function(let fn) = module.declarations.first else {
            Issue.record("no function")
            return
        }
        #expect(fn.body.statements.count == 1, "\(fn.body.statements)")
        guard case .letBind(_, _, .binary) = fn.body.statements.first else {
            Issue.record("expected a binary initializer, got \(fn.body.statements)")
            return
        }
    }

    @Test("Comparison and arithmetic operators at the start of a line continue too")
    func comparisonContinues() throws {
        for op in ["==", "-", "+", "<"] {
            let src =
                "mod t\n\nfun f(_ a: i64, _ b: i64) -> bool {\n    let x: bool = a\n        \(op) b\n    true\n}\n"
            #expect(throws: Never.self, "'\(op)' did not continue") { _ = try Parser.parse(src) }
        }
    }

    @Test("Two statements on one line without a separator are rejected")
    func statementsNeedSeparator() {
        #expect(throws: ParseError.self) {
            _ = try Parser.parse(self.body("    let x: i64 = a let y: i64 = b\n    x +% y"))
        }
    }

    @Test("An effect-free expression statement is an error")
    func discardedValueIsRejected() throws {
        let checked = Checker.check(try Parser.parse(body("    let x: i64 = a\n    -b\n    x")))
        #expect(checked.diagnostics.contains { $0.message.contains("expression result is unused") })
    }

    @Test("A prefix operator without a following space still starts the trailing expression")
    func prefixStartsNewExpression() throws {
        let checked = Checker.check(try Parser.parse(body("    let x: i64 = a\n    -x")))
        #expect(!checked.diagnostics.contains { $0.message.contains("expression result is unused") })
    }
}
