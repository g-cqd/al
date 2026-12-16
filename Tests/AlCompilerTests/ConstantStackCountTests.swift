import AlCheck
import AlParse
import Testing

/// A stack span's element count may be written with constants: it is replaced by its value before stack spans
/// are laid out.
@Suite("Constant stack span counts")
struct ConstantStackCountTests {
    private func messages(_ body: String) throws -> [String: [String]] {
        let source = """
            mod probe.stack_counts
            let size: usize = 64
            let narrow: u8 = 200
            pub struct Limits {
                pub static let small: usize = 16
                pub static let doubled: usize = small * 2
                pub fun own() -> u8 {
                    var s = Span<u8>(stack: small)
                    s[0] = 7
                    s[0]
                }
            }

            """
        let diagnostics = Checker.check(try Parser.parse(source + body)).diagnostics
        return Dictionary(grouping: diagnostics, by: { $0.functionName ?? "" }).mapValues { $0.map(\.message) }
    }

    @Test("A count over literals and constants is accepted")
    func constantCounts() throws {
        let found = try messages(
            """
            pub fun moduleConstant() -> u8 {
                var s = Span<u8>(stack: size)
                s[0] = 7
                s[0]
            }
            pub fun staticConstant() -> u8 {
                var s = Span<u8>(stack: Limits.small)
                s[0] = 7
                s[0]
            }
            pub fun derived() -> u8 {
                var s = Span<u8>(stack: Limits.doubled + size / 4)
                s[0] = 7
                s[0]
            }
            """
        )
        #expect(found.isEmpty, "\(found)")
    }

    @Test("A run-time count, a hidden name, or arithmetic that would trap is not a constant count")
    func notConstantCounts() throws {
        let found = try messages(
            """
            pub fun parameter(_ n: usize) -> u8 {
                var s = Span<u8>(stack: n + Limits.small)
                s[0]
            }
            pub fun hidden(_ size: usize) -> u8 {
                var s = Span<u8>(stack: size)
                s[0]
            }
            pub fun overflows() -> u8 {
                var s = Span<u8>(stack: narrow * 2)
                s[0]
            }
            pub fun negative() -> u8 {
                var s = Span<u8>(stack: Limits.small - size)
                s[0]
            }
            pub fun wraps() -> u8 {
                var s = Span<u8>(stack: Limits.small +% 1)
                s[0]
            }
            """
        )
        for name in ["parameter", "hidden", "overflows", "negative", "wraps"] {
            #expect(
                found[name]?.contains { $0.contains("a stack span needs a constant element count") } == true,
                "\(name): \(found)"
            )
        }
    }
}
