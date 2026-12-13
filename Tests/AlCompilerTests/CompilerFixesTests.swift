import AlCheck
import AlEmitLLVM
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
                ((r < 0 ? r + 7 : r) + 1) as u32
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
        #expect(flagged == ["Pixel", "Named", "Wrap__Str"], "got \(diags.map(\.message))")
    }
}
