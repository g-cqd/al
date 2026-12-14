import AlCheck
import AlEmitLLVM
import AlLink
import AlParse
import Testing

/// Regressions for code that used to fail only at link time.
@Suite("Compiler fixes: native declarations, conditional types, struct field layouts")
struct CompilerFixesTests {
    @Test("Two imported modules declaring the same native function link it once, unmangled")
    func repeatedNativeDeclarationsAreMerged() throws {
        let src = "safe mod probe.both\nuse al.std.net.tcp\nuse al.std.net.udp\npub fun f() -> i32 { 0 }\n"
        let resolved = ModuleLoader.resolve(try Parser.parse(src), filePath: "stdlib/net/probe_both.al")
        let checked = Checker.check(resolved)
        #expect(checked.isValid, "diags: \(checked.diagnostics)")
        let ir = LLVMEmitter.emit(checked)
        let socketDecls = ir.split(separator: "\n").filter { $0.hasPrefix("declare") && $0.contains("@socket") }
        #expect(socketDecls.count == 1, "got \(socketDecls)")
        #expect(socketDecls.first?.contains("@socket(") == true)
    }

    @Test("A conditional inside a cast is lowered at its own type, not the cast's target type")
    func conditionalInsideCastKeepsItsType() throws {
        let src = """
            safe mod probe.cast
            pub fun weekday(_ days: i64) -> u32 {
                let r: i64 = (days + 3) % 7
                ((r < 0 ? r +% 7 : r) +% 1) as u32
            }
            """
        let ir = LLVMEmitter.emit(Checker.check(try Parser.parse(src)))
        let selects = ir.split(separator: "\n").filter { $0.contains("= select i1") }
        #expect(!selects.isEmpty && selects.allSatisfy { $0.contains(", i64 ") }, "got \(selects)")
    }

    @Test("Struct fields the code generator cannot lay out are rejected at check time")
    func unsupportedFieldTypesAreRejected() throws {
        let src = """
            safe mod probe.fields
            enum Color {
                case red
                case blue
            }
            struct Pixel {
                let x: u32
                let c: Color
            }
            struct Named {
                let id: i32
                let name: Str
            }
            struct Ok {
                let p: u64
                let inner: Nested
            }
            struct Nested {
                let a: u8
            }
            struct Wrap<T> {
                let v: T
            }
            struct Outer {
                let w: Wrap<Nested>
            }
            pub fun mk(_ s: Str) -> u32 {
                let bad: Wrap<Str> = Wrap<Str>(v: s)
                0
            }
            """
        let diags = Checker.check(try Parser.parse(src)).diagnostics
        let flagged = Set(diags.filter { $0.code == "unsupported-field-type" }.compactMap(\.functionName))
        // `Pixel` with `enum Color` is now layoutable (`%enum.Color`); `Named` (`Str`) and `Wrap<Str>` stay rejected.
        #expect(flagged == ["Named", "Wrap__Str"], "got \(diags.map(\.message))")
    }

    @Test("Ternaries and switches producing enums or structs, and enum ==/!= (tag and payload), link and run")
    func aggregateConditionalsAndEnumEquality() throws {
        let src = """
            mod probe.aggregates
            pub enum R {
                case ok(i64)
                case failed(i64)
                case empty
            }
            pub struct P {
                let x: u32
                let y: u32
            }
            pub fun mk(_ x: i64) -> R { x > 0 ? R.ok(x) : (x < 0 ? R.failed(x) : R.empty) }
            pub fun pick(_ x: u8) -> P { x == 0 ? P(x: 1, y: 2) : P(x: 3, y: 4) }
            pub fun sw(_ x: u8) -> R {
                switch x {
                    case 0 { R.empty }
                    default { R.ok(7) }
                }
            }
            test "aggregates" {
                mk(5) == R.ok(5) && mk(5) != R.ok(6) && mk(5) != R.failed(5) && mk(0) == R.empty
                    && pick(0).y == 2 && pick(1).x == 3 && sw(0) == R.empty && sw(1) == R.ok(7)
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diags: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes.allSatisfy(\.passed))
    }

    @Test("With runtime checks on, a ternary or switch arm that would trap is not evaluated when not taken")
    func guardedArmsDoNotTrap() throws {
        let src = """
            mod probe.guarded_arms
            pub fun dec(_ x: u32) -> u32 { x == 0 ? 0 : x - 1 }
            pub fun dec2(_ x: u32) -> u32 {
                switch x {
                    case 0 { 0 }
                    default { x - 1 }
                }
            }
            test "ternary" { dec(0) == 0 && dec(5) == 4 }
            test "switch" { dec2(0) == 0 && dec2(3) == 2 }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diags: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 2 && outcomes.allSatisfy(\.passed))
    }

    @Test("Unknown type names in signatures, fields and payloads are rejected; generics and imports are not")
    func unknownTypeNames() throws {
        let src = """
            safe mod probe.types
            pub struct Box<T> {
                let v: T
                let n: Quux
            }
            pub enum E {
                case some(Zork)
            }
            pub fun f(_ a: i8, _ s: Span<Spam>) -> u32 { 1 }
            pub fun g<U>(_ x: U, _ b: Box<U>) -> U { x }
            pub fun h(_ t: Str, _ k: u64) -> bool { true }
            """
        let flagged = Checker.check(try Parser.parse(src)).diagnostics
            .filter { $0.code == "unknown-type" }
            .map(\.message)
            .sorted()
        #expect(
            flagged == [
                "unknown type 'Quux' in field 'Box.n'",
                "unknown type 'Spam' in parameter 's' of 'f'",
                "unknown type 'Zork' in case 'E.some'",
                "unknown type 'i8' in parameter 'a' of 'f'"
            ],
            "got \(flagged)"
        )
    }
}
