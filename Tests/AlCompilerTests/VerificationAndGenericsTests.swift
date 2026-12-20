internal import AlCheck
internal import AlEmitLLVM
internal import AlLink
internal import AlLint
internal import AlParse
internal import AlVerify
internal import Foundation
internal import Testing

@Suite("FormalSAT Bounds/Termination, IC3 Sessions, ProofCache & Comptime Generics")
struct VerificationAndGenericsTests {
    @Test("FormalSAT proves loop termination (`limit` strictly decreases) AND catches non-terminating loops")
    func formalLoopTerminationProof() throws {
        let goodLoop = """
            proven mod test.term
            pub fun countdown(_ n: u32) -> u32
            spec {
                requires n <= 100
                ensures  true
            } {
                var i: u32 = n
                for i > 0 limit i {
                    i = i - 1
                }
                i
            }
            """
        let goodReport = Verifier.verify(Checker.check(try Parser.parse(goodLoop)))
        #expect(goodReport.allProven)

        // Buggy loop increments `i` instead of decrementing -> FormalSAT catches `loop_limit_decreases`!
        let badLoop = """
            proven mod test.badterm
            pub fun diverge(_ n: u32) -> u32
            spec {
                requires n > 0 && n < 100
                ensures  true
            } {
                var i: u32 = n
                for i > 0 limit i {
                    i = i + 1
                }
                i
            }
            """
        let badReport = Verifier.verify(Checker.check(try Parser.parse(badLoop)))
        #expect(!badReport.allProven)
    }

    @Test("FormalSAT proves Span<T> bounds, catches out-of-bounds bugs, enforces protocol laws & hits ProofCache")
    func spanBoundsProtocolLawsAndProofCache() throws {
        // 1. Safe Span loop (`0..a.count` with `a.count == b.count`) -> FormalSAT proves `span_index_in_bounds`!
        let safeSpan = """
            proven mod test.spanok
            pub fun sum_xor(_ a: Span<u8>, _ b: Span<u8>) -> u8
            spec {
                requires a.count == b.count
                ensures  true
            } {
                var acc: u8 = 0
                for i in 0..a.count {
                    acc |= a[i] ^ b[i]
                }
                acc
            }
            """
        let safeChecked = Checker.check(try Parser.parse(safeSpan))
        let safeReport = Verifier.verify(safeChecked)
        #expect(safeReport.allProven, "expected safe Span loop to prove: \(safeReport.receipts)")
        #expect(safeReport.totalObligations >= 2)

        let satChecked = Checker.check(
            try Parser.parse(
                "proven mod test.satcache\npub fun xor_rt(_ a: u32, _ b: u32) -> u32 spec { ensures result == a } { (a ^ b) ^ b }\n"
            )
        )
        #expect(Verifier.verify(satChecked).allProven)
        let beforeHits = ProofCache.shared.stats.hits
        #expect(Verifier.verify(satChecked).allProven)
        #expect(ProofCache.shared.stats.hits > beforeHits)

        // 2. Buggy Span indexing (`a[i + 1]` inside `0..a.count`) -> FormalSAT catches `span_index_in_bounds`!
        let badSpan = """
            proven mod test.spanbad
            pub fun oob_read(_ a: Span<u8>) -> u8
            spec {
                requires a.count > 0 && a.count < 100
                ensures  true
            } {
                var acc: u8 = 0
                for i in 0..a.count {
                    acc |= a[i + 1]
                }
                acc
            }
            """
        let badSpanReport = Verifier.verify(Checker.check(try Parser.parse(badSpan)))
        #expect(!badSpanReport.allProven)

        // 3. Protocol behavioral law (`ensures result == 0` on `protocol Zeroable`) enforced on conforming struct!
        let badProtoLaw = """
            proven mod test.protolaw
            pub protocol Zeroable {
                static fun zero() -> u64
                spec { ensures result == 0 }
            }
            pub struct BrokenZero: Zeroable {
                let raw: u64
                pub static fun zero() -> u64
                spec { ensures true } { 1 }
            }
            """
        let lawReport = Verifier.verify(Checker.check(try Parser.parse(badProtoLaw)))
        #expect(!lawReport.allProven)
    }

    @Test(
        "AemiFormal.Symbolic IC3 proves safe sessions, catches reachable forbidden states, exhaustive enum switch & disk ProofCache"
    )
    func sessionIC3ExhaustiveEnumAndDiskProofCache() throws {
        // 1. Safe session proven unboundedly by AemiFormal.Symbolic IC3/PDR!
        let goodSession = """
            mod test.sessok
            pub session Handshake {
                state init -> hello | done
                state hello -> verified | done
                state verified -> done
                state done
                forbid compromised
            }
            """
        let goodReport = Verifier.verify(Checker.check(try Parser.parse(goodSession)))
        #expect(goodReport.allProven, "expected IC3 to prove safe session: \(goodReport.receipts)")
        #expect(goodReport.receipts.contains { $0.functionName == "session.Handshake" && $0.smtHash.hasPrefix("ic3:") })

        // 2. Buggy session where `forbid compromised` IS reachable -> IC3 catches counterexample!
        let badSession = """
            mod test.sessbad
            pub session LeakyHandshake {
                state init -> hello
                state hello -> compromised
                state compromised
                forbid compromised
            }
            """
        let badReport = Verifier.verify(Checker.check(try Parser.parse(badSession)))
        #expect(!badReport.allProven, "expected IC3 to find counterexample reaching 'compromised'")

        // 3. Non-exhaustive switch on an enum without `default` -> compile error listing missing case!
        let nonExhaustive = """
            mod test.nonex
            pub enum Color {
                case red
                case green
                case blue
            }
            pub fun to_code(_ c: Color) -> i32 {
                switch c {
                    case .red   { 1 }
                    case .green { 2 }
                }
            }
            """
        let nonExCheck = Checker.check(try Parser.parse(nonExhaustive))
        #expect(
            nonExCheck.diagnostics.contains {
                $0.message.contains("non-exhaustive switch") && $0.message.contains("blue")
            }
        )

        // 4. Disk-backed ProofCache persistence (.al-cache/proofs.json) round-trip!
        let cachePath = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-proof-cache-\(UUID().uuidString)/proofs.json").path
        defer { try? FileManager.default.removeItem(atPath: (cachePath as NSString).deletingLastPathComponent) }
        // A private cache: the shared one is cleared concurrently by other suites.
        let cache = ProofCache()
        cache.store(.proven, for: "\(ProofCache.schemaVersion)|round-trip-key")
        try cache.save(toPath: cachePath)
        cache.clear()
        let reloaded = cache.load(fromPath: cachePath)
        #expect(reloaded >= 1)
    }

    @Test("Cross-file `use` imports resolve transitive stdlib dependencies and enforce `private` isolation")
    func crossFileUseImportsAndPrivacy() throws {
        let src = """
            mod test.use_consumer

            use al.std.crypto.constant_time
            use al.std.crypto.blake2b

            pub fun hashes_equal() -> bool {
                var msg: Span<u8> = Span<u8>(stack: 3)
                msg[0] = 97
                msg[1] = 98
                msg[2] = 99
                var d1: Span<u8> = Span<u8>(stack: 32)
                var d2: Span<u8> = Span<u8>(stack: 32)
                Blake2b.hash(msg, count: 3, inout d1, digestLength: 32)
                Blake2b.hash(msg, count: 3, inout d2, digestLength: 32)
                ConstantTime.equalBytes(d1, d2)
            }

            test "imported Blake2b and ConstantTime compile and run across module boundary" {
                hashes_equal()
            }
            """
        let parsed = try Parser.parse(src)
        #expect(parsed.imports.map(\.qualifiedName) == ["al.std.crypto.constant_time", "al.std.crypto.blake2b"])
        let resolved = ModuleLoader.resolve(
            parsed,
            searchRoots: [TestSupport.repoRoot.appendingPathComponent("std").path]
        )
        let checked = Checker.check(resolved)
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed)
    }

    @Test("Comptime generic parameter (#W: usize) monomorphizes, verifies in FormalSAT, and folds constants in LLVM IR")
    func comptimeGenericSpecialization() throws {
        let src = """
            proven mod test.comptime_grid

            pub struct Grid<#W: usize> {
                pub static fun cell_count() -> usize
                spec { ensures result == #W * #W } {
                    #W * #W
                }

                pub static fun row_of(_ idx: usize) -> usize
                spec {
                    requires idx < #W * #W
                    ensures  result < #W
                } {
                    idx / #W
                }

                pub static fun col_of(_ idx: usize) -> usize
                spec {
                    requires idx < #W * #W
                    ensures  result < #W
                } {
                    idx % #W
                }
            }

            suite "Comptime Grid<3> & Grid<4>" {
                test "Grid<3> and Grid<4> specialize independently with exact bounds" {
                    Grid<3>.cell_count() == 9
                        && Grid<4>.cell_count() == 16
                        && Grid<3>.row_of(7) == 2
                        && Grid<3>.col_of(7) == 1
                        && Grid<4>.row_of(13) == 3
                        && Grid<4>.col_of(13) == 1
                }
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        let report = Verifier.verify(checked)
        #expect(report.allProven, "FormalSAT failed on comptime specializations: \(report.receipts)")
        #expect(report.receipts.contains { $0.functionName == "Grid__3.row_of" })
        #expect(report.receipts.contains { $0.functionName == "Grid__4.col_of" })

        let ir = LLVMEmitter.emit(checked)
        #expect(ir.contains("@Grid__3__row_of("))
        #expect(ir.contains("udiv i64 %idx, 3"))
        #expect(ir.contains("@Grid__4__col_of("))
        #expect(ir.contains("urem i64 %idx, 4"))
        // ComptimeFolder folds `#W * #W` -> constant `9` and `16`, total pure functions carry `memory(none)`,
        // and FormalSAT-proven `ensures result <= K` emits LLVM `range(iN 0, K+1)`!
        #expect(ir.contains("ret i64 9"))
        #expect(ir.contains("ret i64 16"))
        #expect(ir.contains("memory(none)"))
        #expect(ir.contains("noundef"))

        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed)
    }

    @Test("Pure protocol generics fold automatically and native 'al'/'C' ABI lowers Span<T> accurately")
    func pureProtocolGenericAndNativeABI() throws {
        // Pure protocol generics (`struct ProtoGrid<W: GridDim>`) WITHOUT any `#` annotation
        // ALSO automatically infer `Dim3.width() == 3` & `Dim4.width() == 4`, fold constants & prove in FormalSAT!
        let pureGenericSrc = """
            mod test.pure_generic_grid

            pub protocol GridDim {
                static fun width() -> usize
            }
            pub struct Dim3: GridDim { pub static fun width() -> usize { 3 } }
            pub struct Dim4: GridDim { pub static fun width() -> usize { 4 } }

            pub struct ProtoGrid<W: GridDim> {
                pub static fun cells() -> usize
                spec { ensures result == W.width() * W.width() } {
                    W.width() * W.width()
                }
                pub static fun is_odd_grid() -> bool {
                    if (W.width() & 1) == 1 { true } else { false }
                }
            }

            test "pure generic ProtoGrid<Dim3> and ProtoGrid<Dim4> fold automatically with zero # syntax" {
                ProtoGrid<Dim3>.cells() == 9
                    && ProtoGrid<Dim4>.cells() == 16
                    && ProtoGrid<Dim3>.is_odd_grid()
                    && !ProtoGrid<Dim4>.is_odd_grid()
            }
            """
        let pgChecked = Checker.check(try Parser.parse(pureGenericSrc))
        #expect(pgChecked.isValid, "unexpected errors: \(pgChecked.diagnostics)")
        let pgReport = Verifier.verify(pgChecked)
        #expect(pgReport.allProven, "FormalSAT failed on pure generic specializations: \(pgReport.receipts)")
        let pgIR = LLVMEmitter.emit(pgChecked)
        #expect(pgIR.contains("@ProtoGrid__Dim3__cells("))
        #expect(pgIR.contains("ret i64 9"))
        #expect(pgIR.contains("ret i64 16"))
        #expect(pgIR.contains("ret i1 true"))
        #expect(pgIR.contains("ret i1 false"))
        #expect(pgIR.contains("noundef zeroext i1 @ProtoGrid__Dim3__is_odd_grid("))
        let pgOutcomes = try AlTestRunner.runTests(pgChecked)
        #expect(pgOutcomes.count == 1 && pgOutcomes[0].passed)

        // Verify `native "al" fun` expands Span<T> to `(ptr, i64)` while `native "C" fun` uses single `ptr`!
        let abiSrc = """
            mod test.native_abi
            native "al" fun al_span_helper(_ buf: Span<u8>) -> bool
            native "C" fun c_buf_helper(_ buf: Span<u8>, _ len: usize) -> i32
            pub fun bridge(_ buf: Span<u8>) -> i32 {
                if al_span_helper(buf) { c_buf_helper(buf, buf.count) } else { 0 }
            }
            """
        let abiIR = LLVMEmitter.emit(Checker.check(try Parser.parse(abiSrc)))
        #expect(abiIR.contains("declare zeroext i1 @al_span_helper(ptr, i64)"))
        #expect(abiIR.contains("declare i32 @c_buf_helper(ptr, i64)"))
        #expect(abiIR.contains("call i1 @al_span_helper(ptr %buf.ptr, i64 %buf.count)"))
        #expect(abiIR.contains("call i32 @c_buf_helper(ptr %buf.ptr, i64 %buf.count)"))
    }
}
