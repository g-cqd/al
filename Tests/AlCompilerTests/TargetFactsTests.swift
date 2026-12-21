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
                case .wasm { 4 }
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

    /// Round 33: nothing may be simplified away before it is type-checked, and nothing a program relies on
    /// may sit in an operand that is then removed.
    @Test("Decided operands are checked before they are removed")
    func decidedOperandsAreCheckedFirst() throws {
        let source = """
            mod probe.decided
            pub linear struct Token {
                pub let id: u64
                pub consuming fun consume() -> bool { true }
            }
            pub fun leakAnd() -> bool {
                let t: Token = Token(id: 1)
                false && t.consume()
            }
            pub fun leakOr(_ flag: bool) -> bool {
                let t: Token = Token(id: 2)
                flag || t.consume()
            }
            pub fun consumedFirst(_ flag: bool) -> bool {
                let t: Token = Token(id: 3)
                t.consume() && flag
            }
            pub fun numberAnd() -> u64 { 42 && true }
            pub fun andNumber() -> u64 { true && 42 }
            pub fun plain(_ a: bool, _ b: bool) -> bool { a && true || b && false }
            """
        let checked = Checker.check(try Parser.parse(source))
        func messages(_ name: String) -> [String] {
            checked.diagnostics.filter { $0.functionName == name }.map(\.message)
        }
        #expect(messages("leakAnd").contains { $0.contains("cannot be consumed in the right operand of '&&'") })
        #expect(messages("leakOr").contains { $0.contains("cannot be consumed in the right operand of '||'") })
        #expect(messages("numberAnd").contains { $0.contains("needs 'bool' operands") })
        #expect(messages("andNumber").contains { $0.contains("needs 'bool' operands") })
        #expect(messages("consumedFirst").isEmpty && messages("plain").isEmpty, "\(checked.diagnostics)")
    }

    @Test("Target is reserved for every kind of name, and a switch on a fact is well formed")
    func reservedNameAndSwitchShape() throws {
        let source = """
            mod probe.reserved
            pub struct Host { pub let pointerBits: u64 }
            pub fun parameter(_ Target: Host) -> u64 { Target.pointerBits }
            pub fun local() -> u64 {
                let Target: Host = Host(pointerBits: 7)
                Target.pointerBits
            }
            pub fun closureParameter(_ f: (u64) -> u64) -> u64 { f(1) }
            pub fun usesClosure() -> u64 { closureParameter({ Target in Target }) }
            pub fun defaultFirst() -> i32 {
                switch Target.os {
                    default { 99 }
                    case .macOS { 1 }
                }
            }
            pub fun binding() -> i32 {
                switch Target.os {
                    case .macOS(x) { 1 }
                    default { 2 }
                }
            }
            """
        let diagnostics = Checker.check(try Parser.parse(source)).diagnostics.filter { $0.code == "target" }
        let reserved = Set(
            diagnostics.filter { $0.message.contains("'Target' is reserved") }.compactMap(\.functionName)
        )
        #expect(reserved == ["parameter", "local", "usesClosure"], "\(diagnostics)")
        #expect(
            diagnostics.contains { $0.functionName == "defaultFirst" && $0.message.contains("must be its last case") }
        )
        #expect(diagnostics.contains { $0.functionName == "binding" && $0.message.contains("binds nothing") })
    }

    @Test("A condition on boolean constants is decided like one that names the fact")
    func selectionThroughConstants() throws {
        let source = """
            mod probe.through_constants
            let isLinux: bool = Target.os == .linux
            pub struct Config {
                pub static let wide: bool = Target.pointerBits == 64
                pub static let wideLinux: bool = wide && isLinux
                pub static fun viaOwn() -> u64 {
                    if wide { 1 } else { 2 }
                }
                pub static fun viaDerived() -> u64 {
                    if wideLinux { 1 } else { 2 }
                }
            }
            pub fun viaModule() -> u64 {
                if isLinux { 1 } else { 2 }
            }
            pub fun viaQualified() -> u64 {
                if !Config.wide || isLinux { 1 } else { 2 }
            }
            pub fun shadowed(_ isLinux: bool) -> u64 {
                if isLinux { 1 } else { 2 }
            }
            pub fun shadowedLater() -> u64 {
                let first: u64 = if isLinux { 1 } else { 2 }
                let isLinux: bool = first == 7
                let second: u64 = if isLinux { 3 } else { 4 }
                first + second
            }
            """
        func bodies(on target: TargetFacts) throws -> [String: BlockExpr] {
            let checked = Checker.check(try Parser.parse(source), target: target)
            #expect(checked.isValid, "\(checked.diagnostics)")
            var found: [String: BlockExpr] = [:]
            for decl in checked.module.declarations {
                if case .function(let function) = decl { found[function.name] = function.body }
                if case .structDecl(let type) = decl {
                    for method in type.methods { found["\(type.name).\(method.name)"] = method.body }
                }
            }
            return found
        }
        let mac = try bodies(on: TargetFacts(os: .macOS, arch: .arm64))
        let linux = try bodies(on: TargetFacts(os: .linux, arch: .x86_64))
        #expect(mac["Config.viaOwn"]?.trailingExpr == .intLit(1))
        #expect(mac["Config.viaDerived"]?.trailingExpr == .intLit(2))
        #expect(linux["Config.viaDerived"]?.trailingExpr == .intLit(1))
        #expect(mac["viaModule"]?.trailingExpr == .intLit(2))
        #expect(linux["viaModule"]?.trailingExpr == .intLit(1))
        #expect(mac["viaQualified"]?.trailingExpr == .intLit(2))
        #expect(linux["viaQualified"]?.trailingExpr == .intLit(1))
        // A local of the same name is a run-time value: the branch stays, here and wherever the same
        // condition also names the constant in that function.
        for name in ["shadowed", "shadowedLater"] {
            var keepsBranch = false
            if let body = linux[name] {
                ExprWalker.visitAll(body, onStmt: { _ in }, onExpr: { if case .ifExpr = $0 { keepsBranch = true } })
            }
            #expect(keepsBranch, "\(name) must keep its run-time branch")
        }
    }
}
