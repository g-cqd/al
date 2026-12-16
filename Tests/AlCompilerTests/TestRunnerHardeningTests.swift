import AlCheck
import AlEmitLLVM
import AlLink
import AlParse
import Foundation
import Testing

@Suite("Test Runner & Checker Hardening (T1)")
struct TestRunnerHardeningTests {
    private func checkSource(_ source: String) throws -> CheckedModule {
        let mod = try Parser.parse(source)
        return Checker.check(mod)
    }

    // MARK: - CRITICAL-1: Parameterized float / string / enum / struct cases (no silent i64 truncation)

    @Test("parameterized float cases preserve fractional f64 values without truncating to i64")
    func parameterizedFloatCasesPreserveFractions() throws {
        let src = """
            mod test_float_param

            test "float halves" for x in [0.5, 1.5, 2.5] {
                x * 2.0 == 1.0 || x * 2.0 == 3.0 || x * 2.0 == 5.0
            }

            test "float reject truncation" for x in [1.5] {
                x == 1.5 && x != 1.0
            }
            """
        let checked = try checkSource(src)
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 4)
        let allPassed = outcomes.allSatisfy(\.passed)
        #expect(allPassed, "outcomes: \(outcomes)")
        #expect(outcomes[0].name == "float halves [x=0.5]")
        #expect(outcomes[1].name == "float halves [x=1.5]")
        #expect(outcomes[2].name == "float halves [x=2.5]")
        #expect(outcomes[3].name == "float reject truncation [x=1.5]")
    }

    @Test("parameterized Str, enum, and struct cases type-check and run cleanly with readable labels")
    func parameterizedEnumStructStringCases() throws {
        let src = """
            mod test_rich_params

            enum Mode {
                case a
                case b
            }

            struct Pair {
                let x: i64
                let y: i64
            }

            test "mode cases" for m in [Mode.a, Mode.b] {
                m == .a || m == .b
            }

            test "struct cases" for p in [Pair(x: 2, y: 3), Pair(x: 4, y: 1)] {
                p.x + p.y == 5
            }

            test "string cases" for s in ["alpha", "beta"] {
                unsafe {
                    UnsafeRawBuffer.stringByte(s, at: 0) == 97 || UnsafeRawBuffer.stringByte(s, at: 0) == 98
                }
            }
            """
        let checked = try checkSource(src)
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 6)
        let allPassed = outcomes.allSatisfy(\.passed)
        #expect(allPassed, "outcomes: \(outcomes)")
        #expect(outcomes[0].name == "mode cases [m=Mode.a]")
        #expect(outcomes[1].name == "mode cases [m=Mode.b]")
        #expect(outcomes[2].name == "struct cases [p=Pair(...)]")
        #expect(outcomes[4].name == "string cases [s=\"alpha\"]")
        #expect(outcomes[5].name == "string cases [s=\"beta\"]")
    }

    // MARK: - CRITICAL-2: Test body type-checking & strict bool return enforcement

    @Test("checker rejects non-bool and void test bodies instead of silently passing or crashing clang")
    func rejectsInvalidTestReturnTypes() throws {
        let intBody = """
            mod bad_int_test
            test "returns int" { 43 }
            """
        let intChecked = try checkSource(intBody)
        #expect(!intChecked.isValid)
        #expect(intChecked.diagnostics.contains { $0.code == "invalid-test-return-type" })

        let strBody = """
            mod bad_str_test
            test "returns str" { "false" }
            """
        let strChecked = try checkSource(strBody)
        #expect(!strChecked.isValid)
        #expect(strChecked.diagnostics.contains { $0.code == "invalid-test-return-type" })

        let voidBody = """
            mod bad_void_test
            test "returns void" {
                let x: i64 = 1
            }
            """
        let voidChecked = try checkSource(voidBody)
        #expect(!voidChecked.isValid)
        #expect(voidChecked.diagnostics.contains { $0.code == "invalid-test-return-type" })

        let explicitReturn = """
            mod explicit_return_test
            test "explicit bool return" {
                let x: i64 = 7
                return x == 7
            }
            """
        let okChecked = try checkSource(explicitReturn)
        #expect(okChecked.isValid, "diagnostics: \(okChecked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(okChecked)
        #expect(outcomes.count == 1 && outcomes[0].passed)
    }

    // MARK: - HIGH-2 & MEDIUM-1: Empty cases, heterogeneous cases, and duplicate test names

    @Test("checker rejects empty parameterized cases, heterogeneous case types, and duplicate test names")
    func rejectsEmptyHeterogeneousAndDuplicateTests() throws {
        let emptyCases = """
            mod bad_empty_cases
            test "empty" for x in [] { x == 0 }
            """
        let emptyChecked = try checkSource(emptyCases)
        #expect(!emptyChecked.isValid)
        #expect(emptyChecked.diagnostics.contains { $0.code == "empty-test-cases" })

        let mixedCases = """
            mod bad_mixed_cases
            test "mixed" for x in [1, "two"] { true }
            """
        let mixedChecked = try checkSource(mixedCases)
        #expect(!mixedChecked.isValid)
        #expect(mixedChecked.diagnostics.contains { $0.code == "incompatible-test-case-type" })

        let dupNames = """
            mod dup_tests
            test "same" { true }
            test "same" { true }
            """
        let dupChecked = try checkSource(dupNames)
        #expect(!dupChecked.isValid)
        #expect(dupChecked.diagnostics.contains { $0.code == "duplicate-test-name" })
    }

    // MARK: - HIGH-3: Crash isolation (ORC JIT + fork-isolated AOT) and per-test --timeout enforcement

    @Test("crash in one test pinpoints exact culprit and preserves passing siblings under ORC JIT and fork AOT")
    func crashIsolationPinpointsCulpritAndPreservesSiblings() throws {
        let src = """
            mod crash_isolation_test

            fun triggerTrap() -> bool {
                let p: Span<u8> = Span<u8>.allocate(count: 1)
                let _v: u8 = p[99]
                p.deallocate()
                true
            }

            test "first passes" { 1 + 1 == 2 }
            test "middle traps" { triggerTrap() }
            test "last passes" { 2 + 2 == 4 }
            """
        let checked = try checkSource(src)
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")

        // Path 1: Default ORC JIT crash pinpointing + continuation
        let jitOutcomes = try AlTestRunner.runTests(checked)
        #expect(jitOutcomes.count == 3)
        #expect(jitOutcomes[0].passed == true)
        #expect(jitOutcomes[1].passed == false)
        #expect(jitOutcomes[1].failureMessage?.contains("crashed") == true)
        #expect(jitOutcomes[2].passed == true)

        // Path 2: Fork-isolated AOT runner (triggered via explicit timeoutMs)
        let forkOutcomes = try AlTestRunner.runTests(checked, timeoutMs: 5000)
        #expect(forkOutcomes.count == 3)
        #expect(forkOutcomes[0].passed == true)
        #expect(forkOutcomes[1].passed == false)
        #expect(forkOutcomes[1].failureMessage?.contains("crashed") == true)
        #expect(forkOutcomes[2].passed == true)
    }

    @Test("per-test timeout kills hung test without hanging suite and preserves passing siblings")
    func perTestTimeoutKillsHungTest() throws {
        let src = """
            mod timeout_isolation_test

            fun spinForever() -> bool
            spec {
                effects div
            } {
                var i: i64 = 0
                while i >= 0 {
                    i = i + 1
                    if i > 1000000000 {
                        i = 0
                    }
                }
                true
            }

            test "fast passes" { 3 * 3 == 9 }
            test "infinite spin" { spinForever() }
            test "fast after hang" { 4 * 4 == 16 }
            """
        let checked = try checkSource(src)
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")

        let outcomes = try AlTestRunner.runTests(checked, timeoutMs: 150)
        #expect(outcomes.count == 3)
        #expect(outcomes[0].passed == true)
        #expect(outcomes[1].passed == false)
        #expect(outcomes[1].failureMessage?.contains("timed out after 150 ms") == true)
        #expect(outcomes[2].passed == true)
    }

    // MARK: - MEDIUM-1: CLI --filter miss fails non-zero

    @Test("CLI al test --filter with zero matches exits non-zero")
    func cliFilterMissExitsNonZero() throws {
        let tmpFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-filter-miss-\(UUID().uuidString).al")
        defer { try? FileManager.default.removeItem(at: tmpFile) }
        let src = """
            mod filter_miss_mod
            test "actual test" { true }
            """
        try src.write(to: tmpFile, atomically: true, encoding: .utf8)

        var candidates: [String] = []
        if let idx = CommandLine.arguments.firstIndex(of: "--test-bundle-path"),
            idx + 1 < CommandLine.arguments.count
        {
            var dir = URL(fileURLWithPath: CommandLine.arguments[idx + 1]).deletingLastPathComponent()
            for _ in 0 ..< 5 {
                candidates.append(dir.appendingPathComponent("al").path)
                dir = dir.deletingLastPathComponent()
            }
        }
        candidates.append(
            URL(fileURLWithPath: CommandLine.arguments[0])
                .deletingLastPathComponent()
                .appendingPathComponent("al").path
        )
        guard let builtAl = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            Issue.record("could not locate built 'al' binary among \(candidates)")
            return
        }

        let (status, output) = LinkerDriver.runTool(builtAl, ["test", tmpFile.path, "--filter", "NON_EXISTENT_TYPO"])
        #expect(status != 0, "expected non-zero exit when --filter matches 0 tests, output: \(output)")
        #expect(output.contains("no tests matched filter"))
    }
}
