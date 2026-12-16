import AlCheck
import AlParse
import Testing

/// Target conditions: facts of the target are decided before type checking, both branches of a decided
/// condition are checked, and only the chosen one is left in the checked module.
@Suite("Target facts")
struct TargetFactsTests {
    private static let source = """
        mod probe.target_facts
        pub struct Config {
            pub static let wide: bool = Target.pointerBits == 64
        }
        pub fun pageSize() -> usize {
            if Target.os == .macOS && Target.arch == .arm64 { 16384 } else { 4096 }
        }
        pub fun rank() -> u64 {
            switch Target.os {
                case .macOS { 1 }
                case .iOS { 2 }
                case .linux { 3 }
            }
        }
        pub fun family() -> u64 {
            switch Target.os {
                case .linux { 1 }
                default { 2 }
            }
        }
        pub fun traced(_ x: u64) -> u64 {
            if Target.isDebug && x > 3 { x +% 1 } else { x }
        }
        """

    private func body(of name: String, on target: TargetFacts) throws -> Expr? {
        let checked = Checker.check(try Parser.parse(Self.source), target: target)
        #expect(checked.isValid, "\(checked.diagnostics)")
        #expect(checked.readsTarget && checked.target == target)
        for case .function(let function) in checked.module.declarations where function.name == name {
            #expect(function.body.statements.isEmpty)
            return function.body.trailingExpr
        }
        return nil
    }

    @Test("A condition on target facts leaves only the branch of the target being compiled")
    func branchIsSelectedPerTarget() throws {
        let mac = TargetFacts(os: .macOS, arch: .arm64)
        let linux = TargetFacts(os: .linux, arch: .x86_64)
        let phone = TargetFacts(os: .iOS, arch: .arm64, environment: .simulator)
        #expect(try body(of: "pageSize", on: mac) == .intLit(16384))
        #expect(try body(of: "pageSize", on: linux) == .intLit(4096))
        #expect(try body(of: "rank", on: mac) == .intLit(1))
        #expect(try body(of: "rank", on: phone) == .intLit(2))
        #expect(try body(of: "rank", on: linux) == .intLit(3))
        #expect(try body(of: "family", on: linux) == .intLit(1))
        #expect(try body(of: "family", on: phone) == .intLit(2))
        // Not a debug build: the condition is decided although its second operand is a run-time value.
        #expect(try body(of: "traced", on: mac) == .ident("x"))
        let debug = TargetFacts(os: .macOS, arch: .arm64, isDebug: true)
        guard case .ifExpr(let condition, _, _)? = try body(of: "traced", on: debug) else {
            Issue.record("a debug build keeps the run-time half of the condition")
            return
        }
        #expect(condition == .binary(.gt, .ident("x"), .intLit(3)))
    }

    @Test("The branch that is not chosen is still type-checked")
    func otherBranchIsChecked() throws {
        let source = """
            mod probe.other_branch
            pub fun pick() -> u64 {
                if Target.os == .linux { missingOnEveryTarget() } else { 1 }
            }
            pub fun both() -> bool { Target.os == .linux && alsoMissing() }
            """
        let found = Checker.check(try Parser.parse(source), target: TargetFacts(os: .macOS, arch: .arm64))
            .diagnostics.map(\.message)
        #expect(found.contains { $0.contains("undeclared function 'missingOnEveryTarget'") }, "\(found)")
        #expect(found.contains { $0.contains("undeclared function 'alsoMissing'") }, "\(found)")
    }

    @Test("Misused target facts are reported")
    func misuseIsReported() throws {
        let source = """
            mod probe.misuse
            pub struct Target { pub let x: u64 }
            pub fun unknownCase() -> bool { Target.os == .windows }
            pub fun partial() -> u64 {
                switch Target.os {
                    case .macOS { 1 }
                    case .linux { 3 }
                }
            }
            pub fun unknownFact() -> bool { Target.cpu == 3 }
            pub fun asValue() -> bool {
                let os = Target.os
                true
            }
            pub fun notYet() -> bool { Target.minimumOS == 3 }
            """
        let diagnostics = Checker.check(try Parser.parse(source)).diagnostics.filter { $0.code == "target" }
        let byFunction = Dictionary(grouping: diagnostics, by: { $0.functionName ?? "" })
            .mapValues { $0.map(\.message) }
        #expect(byFunction["Target"]?.first?.contains("'Target' is reserved") == true, "\(diagnostics)")
        #expect(byFunction["unknownCase"]?.first?.contains("has no case '.windows'") == true, "\(diagnostics)")
        #expect(byFunction["partial"]?.first?.contains("missing .iOS") == true, "\(diagnostics)")
        #expect(byFunction["unknownFact"]?.first?.contains("has no fact 'cpu'") == true, "\(diagnostics)")
        #expect(byFunction["asValue"]?.first?.contains("it has no run-time value") == true, "\(diagnostics)")
        #expect(byFunction["notYet"]?.first?.contains("not available yet") == true, "\(diagnostics)")
    }

    @Test("A module that reads target facts cannot be emitted for another target")
    func emittingForAnotherTargetIsRefused() throws {
        let mac = TargetFacts(os: .macOS, arch: .arm64)
        let linux = TargetFacts(os: .linux, arch: .x86_64)
        let reads = Checker.check(try Parser.parse(Self.source), target: mac)
        #expect(reads.targetMismatch(with: mac) == nil)
        #expect(reads.targetMismatch(with: linux)?.contains("was checked for macOS/arm64/device") == true)
        let plain = Checker.check(try Parser.parse("mod probe.plain\npub fun one() -> u64 { 1 }\n"), target: mac)
        #expect(!plain.readsTarget && plain.targetMismatch(with: linux) == nil)
    }
}
