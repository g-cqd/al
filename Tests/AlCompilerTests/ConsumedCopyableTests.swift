import AlCheck
import AlParse
import Testing

/// A value that can be copied is gone after `consume`, as in Swift.
@Suite("Consuming a copyable value")
struct ConsumedCopyableTests {
    @Test("A consumed value cannot be used again, on any path or in a later iteration")
    func consumedValuesAreGone() throws {
        let source = """
            mod probe.consumed_copyable
            pub fun afterConsume() -> i64 {
                let x: i64 = 5
                let y: i64 = consume x
                x +% y
            }
            pub fun twice() -> i64 {
                let x: i64 = 5
                let y: i64 = consume x
                let z: i64 = consume x
                y +% z
            }
            pub fun onOnePath(_ flag: bool) -> i64 {
                let x: i64 = 5
                var y: i64 = 0
                if flag { y = consume x }
                x +% y
            }
            pub fun onBothPaths(_ flag: bool) -> i64 {
                let x: i64 = 5
                var y: i64 = 0
                if flag { y = consume x } else { y = consume x }
                y
            }
            pub fun inALoop() -> i64 {
                let x: i64 = 5
                var total: i64 = 0
                for i in 0..3 {
                    total = total +% (consume x)
                }
                total
            }
            pub fun oneBranchEachUse(_ flag: bool) -> i64 {
                let x: i64 = 5
                if flag {
                    let y: i64 = consume x
                    y
                } else {
                    x
                }
            }
            pub fun assignedAgain() -> i64 {
                var x: i64 = 5
                let y: i64 = consume x
                x = 7
                x +% y
            }
            pub fun justOnce() -> i64 {
                let x: i64 = 5
                consume x
            }
            """
        let diagnostics = Checker.check(try Parser.parse(source)).diagnostics
        func messages(_ name: String) -> [String] { diagnostics.filter { $0.functionName == name }.map(\.message) }
        for name in ["afterConsume", "twice", "onOnePath"] {
            #expect(
                messages(name).contains { $0.contains("use of 'x' after it was consumed") },
                "\(name): \(diagnostics)"
            )
        }
        #expect(messages("inALoop").contains { $0.contains("'x' is consumed in a loop") }, "\(diagnostics)")
        for name in ["onBothPaths", "oneBranchEachUse", "assignedAgain", "justOnce"] {
            #expect(messages(name).isEmpty, "\(name): \(diagnostics)")
        }
    }
}
