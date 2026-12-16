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
                pub static fun own() -> u8 {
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

    /// Round 43: the fold runs before type checking and access control, so it must not decide what they decide.
    @Test("Folding a count does not hide a type error, another type's initializer, or a sibling's parameter")
    func foldingStaysInItsLane() throws {
        let found = try messages(
            """
            let signed: i64 = 8
            let unsigned: u64 = 8
            let perTarget: usize = if Target.os == .linux { 16 } else { 32 }
            pub struct Sized {
                pub static let count: usize = 16
                pub fun make() -> usize {
                    var buffer = Span<u8>(stack: count)
                    buffer.count
                }
                pub fun other(_ count: usize) -> usize { count }
            }
            pub struct NotASpan {
                pub let stack: u64
                pub init(stack: u64) { self.stack = stack }
            }
            pub fun mixedTypes() -> u8 {
                var s = Span<u8>(stack: signed + unsigned)
                s[0]
            }
            pub fun otherInitializer() -> u64 {
                let x: NotASpan = .(stack: signed + unsigned)
                x.stack
            }
            pub fun decidedForTheTarget() -> usize {
                var s = Span<u8>(stack: perTarget)
                s.count
            }
            """
        )
        #expect(found["mixedTypes"]?.contains { $0.contains("needs a constant element count") } == true, "\(found)")
        #expect(found["otherInitializer"]?.contains { $0.contains("cannot implicitly convert 'i64' to 'u64'") } == true)
        #expect(found["Sized.make"] == nil && found["Sized.other"] == nil, "\(found)")
        #expect(found["decidedForTheTarget"] == nil, "\(found)")
    }
}
