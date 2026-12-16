import AlCheck
import AlEmitLLVM
import AlParse
import AlVerify
import Foundation
import Testing

@Suite("Proof Coverage, P0 Hardening & Expanded FormalSAT")
struct CoverageAndHardeningTests {
    @Test("Non-escaping closures cannot be returned or stored in struct fields")
    func rejectsEscapingClosures() throws {
        let returnClosureSrc = """
            mod test.escape_ret
            pub fun make_adder(_ k: u64) -> (u64) -> u64 {
                { x in x +% k }
            }
            """
        let retChecked = Checker.check(try Parser.parse(returnClosureSrc))
        #expect(retChecked.diagnostics.contains { $0.message.contains("non-escaping closure") })

        let fieldClosureSrc = """
            mod test.escape_field
            pub struct CallbackBox {
                let cb: (u64) -> u64
            }
            """
        let fieldChecked = Checker.check(try Parser.parse(fieldClosureSrc))
        #expect(fieldChecked.diagnostics.contains { $0.message.contains("non-escaping closure") })
    }

    @Test("Linear handles are rejected on early return and throw unless an enclosing defer consumes them")
    func enforcesLinearExitSafety() throws {
        let earlyReturnLeak = """
            mod test.lin_ret_leak
            pub linear struct Handle {
                let fd: i32
                pub consuming fun close() {}
            }
            pub fun leaky(flag: bool) -> i32 {
                let h: Handle = Handle(fd: 3)
                if flag { return 1 }
                h.close()
                0
            }
            """
        let leakChecked = Checker.check(try Parser.parse(earlyReturnLeak))
        #expect(leakChecked.diagnostics.contains { $0.message.contains("leaked on early return") })

        let throwLeak = """
            mod test.lin_throw_leak
            pub linear struct Handle {
                let fd: i32
                pub consuming fun close() {}
            }
            pub fun leaky_throw(flag: bool) throws(i32) -> i32 {
                let h: Handle = Handle(fd: 3)
                if flag { throw 7 }
                h.close()
                0
            }
            """
        let throwChecked = Checker.check(try Parser.parse(throwLeak))
        #expect(throwChecked.diagnostics.contains { $0.message.contains("leaked on throw") })

        let safeWithDefer = """
            mod test.lin_defer_safe
            pub linear struct Handle {
                let fd: i32
                pub consuming fun close() {}
            }
            pub fun safe_fn(flag: bool) throws(i32) -> i32 {
                let h: Handle = Handle(fd: 3)
                defer { h.close() }
                if flag { throw 7 }
                0
            }
            """
        let safeChecked = Checker.check(try Parser.parse(safeWithDefer))
        #expect(safeChecked.diagnostics.isEmpty)

        let loopConsumeLeak = """
            mod test.lin_loop
            pub linear struct Handle {
                let fd: i32
                pub consuming fun close() {}
            }
            pub fun bad_loop(_ n: usize) {
                let h: Handle = Handle(fd: 3)
                for _i in 0..n { h.close() }
            }
            """
        let loopChecked = Checker.check(try Parser.parse(loopConsumeLeak))
        #expect(loopChecked.diagnostics.contains { $0.message.contains("cannot be consumed inside a loop") })
    }

    @Test("Inter-procedural secret taint forbids passing secret to non-constant_time functions")
    func rejectsSecretPassingToNonCT() throws {
        let src = """
            mod test.secret_interproc
            pub fun non_ct(_ x: u64) -> u64 { x +% 1 }
            pub fun ct_helper(_ x: secret u64) -> secret u64
            spec { effects constant_time } {
                x
            }
            pub fun bad_caller(_ k: secret u64) -> u64
            spec { effects constant_time } {
                non_ct(k)
            }
            pub fun good_caller(_ k: secret u64) -> secret u64
            spec { effects constant_time } {
                ct_helper(k)
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(
            checked.diagnostics.contains {
                $0.functionName == "bad_caller" && $0.message.contains("without 'effects constant_time'")
            }
        )
        #expect(!checked.diagnostics.contains { $0.functionName == "good_caller" })
    }

    @Test("effects constant_time emits speculative_load_hardening + platform-appropriate barriers")
    func emitsSLHAndPlatformCTBarriers() throws {
        let src = """
            mod test.ct_slh
            pub fun ct_xor(_ a: secret u64, _ b: secret u64) -> secret u64
            spec { effects constant_time } {
                a ^ b
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.diagnostics.isEmpty)

        let darwinIR = LLVMEmitter.emit(checked, platform: .darwinArm64)
        #expect(darwinIR.contains("speculative_load_hardening"))
        #expect(darwinIR.contains("@timingsafe_enable_if_supported"))
        #expect(darwinIR.contains("csdb"))

        let linuxIR = LLVMEmitter.emit(checked, platform: .linuxX86_64)
        #expect(linuxIR.contains("speculative_load_hardening"))
        #expect(linuxIR.contains("lfence"))
        #expect(!linuxIR.contains("@timingsafe_enable_if_supported"))
    }

    @Test("FormalSAT proves struct self methods, struct constructors, and switch expressions")
    func provesStructSelfAndSwitch() throws {
        let src = """
            mod test.verify_expanded
            pub struct Counter {
                var value: u32
                let limit: u32

                pub static fun create(limit: u32) -> Counter
                spec {
                    ensures result.value == 0
                    ensures result.limit == limit
                } {
                    Counter(value: 0, limit: limit)
                }

                pub fun remaining() -> u32
                spec {
                    requires self.value <= self.limit
                    ensures  result == self.limit - self.value
                } {
                    self.limit - self.value
                }

                pub static fun classify(_ code: u32) -> u32
                spec {
                    requires code <= 2
                    ensures  result >= 10 && result <= 30
                } {
                    switch code {
                        case 0 { 10 }
                        case 1 { 20 }
                        default { 30 }
                    }
                }
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.diagnostics.isEmpty)
        let report = Verifier.verify(checked)
        #expect(report.allProven)
        let byName = Dictionary(uniqueKeysWithValues: report.receipts.map { ($0.functionName, $0) })
        #expect((byName["Counter.create"]?.obligationsChecked ?? 0) >= 2)
        #expect((byName["Counter.remaining"]?.obligationsChecked ?? 0) >= 2)
        #expect((byName["Counter.classify"]?.obligationsChecked ?? 0) >= 1)
    }

    @Test("CoverageAnalyzer honestly separates formally proven from deferred and tracks test reachability")
    func reportsHonestCoverage() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("al-cov-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let fileURL = tmpDir.appendingPathComponent("sample.al")
        let src = """
            mod test.cov_sample
            pub fun proven_add(_ a: u32, _ b: u32) -> u32
            spec {
                requires a <= 1000 && b <= 1000
                ensures  result == a + b
            } {
                a + b
            }
            pub fun untested_helper(_ x: u32) -> u32 { x +% 1 }
            test "exercises proven_add" {
                proven_add(2, 3) == 5
            }
            """
        try src.write(to: fileURL, atomically: true, encoding: .utf8)

        let report = CoverageAnalyzer.analyze(paths: [fileURL.path], baseDir: tmpDir.path)
        #expect(report.totalPublicFunctions == 2)
        #expect(report.publicWithSpec == 1)
        #expect(report.formallyProvenFunctions == 1)
        #expect(report.testedPublicFunctions == 1)
        #expect(report.totalTestCases == 1)
        #expect(report.files.first?.untestedPublicSymbols == ["untested_helper"])
        let json = try report.encodeJSON()
        #expect(json.contains("\"formallyProvenFunctions\" : 1"))
    }
}
