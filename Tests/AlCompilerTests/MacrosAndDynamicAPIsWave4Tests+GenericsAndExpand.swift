import Foundation
import Testing

@testable import AlCheck
@testable import AlEmitLLVM
@testable import AlLink
@testable import AlParse

extension MacrosAndDynamicAPIsWave4Tests {
    @Test("8. Generic @propertyWrapper (@Boxed<T>), explicit KeyPath `lens[\\Point.x]` & MacroSandboxVM memoization")
    func genericPropertyWrapperKeyPathAndMemoization() throws {
        let src = """
            safe mod test.w4_p8b

            @propertyWrapper
            pub struct Boxed<T> {
                private var stored: T

                pub init(wrappedValue: T) {
                    Boxed<T>(stored: wrappedValue)
                }

                pub var wrappedValue: T {
                    get { self.stored }
                    set { self.stored = newValue }
                }

                pub var projectedValue: T {
                    get { self.stored }
                }
            }

            pub struct Holder {
                @Boxed<i64>
                pub var score: i64 = 40
            }

            pub struct Vec2 {
                pub let x: i64
                pub let y: i64
            }

            @dynamicMemberLookup
            pub struct Vec2Lens {
                pub let target: Vec2
            }

            macro fun ctDouble(_ n: i64) -> i64 { n *% 2 }

            pub fun main() -> i32 {
                var h = Holder()
                h.score = 42
                let proj: i64 = h.projected_score
                let lens = Vec2Lens(target: Vec2(x: 19, y: 23))
                let kpSum: i64 = lens[\\Vec2.x] +% lens[\\.y]
                let m1: i64 = @ctDouble(21)
                let m2: i64 = @ctDouble(21)
                if h.score == 42 && proj == 42 && kpSum == 42 && m1 == 42 && m2 == 42 { 0 } else { 1 }
            }
            """
        let beforeHits = MacroSandboxVM.cacheStats().hits
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
        #expect(
            MacroSandboxVM.cacheStats().hits > beforeHits,
            "expected second @ctDouble(21) to hit MacroSandboxVM memo cache"
        )
    }

    @Test(
        "9. Slice 9A Security: MacroSandboxVM Int64.min/-1 & memory caps, recursive macro bomb, @url smuggling & private KeyPath isolation"
    )
    func macroAndDynamicSecurityHardening() throws {
        // 1. Int64.min / -1 and Int64.min % -1 must throw .arithmeticOverflow (never SIGILL crash!).
        let divMinSrc = """
            safe mod test.s9a_div
            pub fun boom(_ a: i64, _ b: i64) -> i64 { a / b }
            """
        let divMod = try Parser.parse(divMinSrc)
        guard case .function(let divFn) = divMod.declarations.first else {
            Issue.record("expected function")
            return
        }
        #expect(throws: MacroSandboxVM.VMError.arithmeticOverflow("signed integer division overflow")) {
            _ = try MacroSandboxVM.evaluate(function: divFn, args: [.int(Int64.min), .int(-1)])
        }

        // 2. Oversized string argument (> 64 KiB) must be rejected by memoryLimitExceeded.
        let idSrc = """
            safe mod test.s9a_mem
            pub fun echo(_ s: Str) -> Str { s }
            """
        let idMod = try Parser.parse(idSrc)
        guard case .function(let idFn) = idMod.declarations.first else {
            Issue.record("expected function")
            return
        }
        let huge = String(repeating: "A", count: 70_000)
        do {
            _ = try MacroSandboxVM.evaluate(function: idFn, args: [.str(huge)])
            Issue.record("expected memoryLimitExceeded")
        } catch MacroSandboxVM.VMError.memoryLimitExceeded {
            // expected
        }

        // 3. Recursive declarative macro bomb must fail with expansion depth diagnostic (never stack overflow!).
        let bombSrc = """
            safe mod test.s9a_bomb
            macro a(x) = @b(x)
            macro b(x) = @a(x)
            pub fun main() -> i32 { @a(1) as i32 }
            """
        let bombChecked = Checker.check(try Parser.parse(bombSrc))
        #expect(!bombChecked.isValid)
        #expect(bombChecked.diagnostics.contains { $0.message.contains("maximum expansion depth") })

        // 4. @url rejects CRLF smuggling, userinfo '@', backslashes, and oversized URLs.
        for hostile in [
            "https://good.com@evil.com/path",
            "https://example.com/a\\r\\nX-Injected: 1",
            "https://example.com\\\\evil",
            "https://example.com/" + String(repeating: "a", count: 2100)
        ] {
            let uSrc = """
                safe mod test.s9a_url
                pub fun get() -> Str { @url("\(hostile)") }
                """
            let uChecked = Checker.check(try Parser.parse(uSrc))
            #expect(!uChecked.isValid, "hostile @url '\(hostile.prefix(40))' must be rejected")
            #expect(uChecked.diagnostics.contains { $0.message.contains("@url invalid URL literal") })
        }

        // 5. Cross-module private field access via KeyPath subscript `lens[\SecretBox.pin]` is blocked!
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("al-s9a-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        try """
        safe mod vault
        pub struct SecretBox {
            private let pin: i64
            pub let label: i64
            pub init(label: i64) { SecretBox(pin: 9999, label: label) }
        }
        """
        .write(to: tmpDir.appendingPathComponent("vault.al"), atomically: true, encoding: .utf8)
        let callerPath = tmpDir.appendingPathComponent("caller.al").path
        let callerSrc = """
            safe mod caller
            use vault
            @dynamicMemberLookup
            pub struct BoxLens { pub let target: SecretBox }
            pub fun leak() -> i64 {
                let lens = BoxLens(target: SecretBox(label: 1))
                lens[\\SecretBox.pin]
            }
            """
        let resolved = ModuleLoader.resolve(
            try Parser.parse(callerSrc),
            filePath: callerPath,
            searchRoots: [tmpDir.path]
        )
        let leakChecked = Checker.check(resolved)
        #expect(!leakChecked.isValid, "KeyPath subscript must not bypass cross-module private field visibility")
    }

    @Test("10. Slice 9E Convenience: native `h.$score` projected-value syntax & full readable `al expand` output")
    func nativeDollarProjectedValueAndPrettyExpand() throws {
        let src = """
            safe mod test.w4_p9e

            @propertyWrapper
            pub struct Boxed<T> {
                private var stored: T

                pub init(wrappedValue: T) {
                    Boxed<T>(stored: wrappedValue)
                }

                pub var wrappedValue: T {
                    get { self.stored }
                    set { self.stored = newValue }
                }

                pub var projectedValue: T {
                    get { self.stored }
                }
            }

            @Observable
            pub struct Counter {
                pub var count: i64 = 0
                @Boxed<i64>
                pub var score: i64 = 10
            }

            macro fun ctAnswer(_ n: i64) -> i64 { n *% 2 }

            pub fun main() -> i32 {
                var c = Counter()
                c.count = 1
                c.score = @ctAnswer(21)
                let viaDollar: i64 = c.$score
                if viaDollar == 42 && c.obs_revision > 0 { 0 } else { 1 }
            }
            """
        let parsed = try Parser.parse(src)
        var diags: [CheckDiagnostic] = []
        let expanded = Checker.expandMacros(in: parsed, diagnostics: &diags)
        #expect(diags.isEmpty, "expand diags: \(diags)")
        let pretty = MacroSandboxVM.renderExpandedSummary(expanded)
        #expect(pretty.contains("pub struct Counter"))
        #expect(pretty.contains("private var _score: Boxed<i64>"))
        #expect(pretty.contains("fun __get_projected_score"))
        #expect(pretty.contains("42"), "expected @ctAnswer(21) expanded to 42 in readable output:\n\(pretty)")

        let checked = Checker.check(parsed)
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }
}
