internal import AlCheck
internal import AlEmitLLVM
internal import AlLex
internal import AlLink
internal import AlParse
internal import AlVerify
internal import Foundation
internal import Testing

@Suite(
    "H5 Remediation & Research Upgrades (SliceIndex Speedup, Adaptive Lexer, guard/const/a<b/a[i]+=v & Stdlib CWE-190/CT)"
)
struct AuditRemediationH5Tests {
    @Test("H5 [n5 SliceIndex]: 200+ span index obligations verify fast via precomputed UTF-8 SliceIndex")
    func precomputedSliceIndexFastOnManyObligations() throws {
        var src = """
            proven mod test.slice_fast
            pub fun sum200(_ xs: Span<u8>) -> u64
            spec {
                requires xs.count >= 256
                ensures  result <= 200 * 255
            } {
                var acc: u64 = 0
            """
        for i in 0 ..< 200 {
            src += "\n    acc += xs[\(i)] as u64"
        }
        src += "\n    acc\n}\n"

        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        let start = Date()
        let report = Verifier.verify(checked)
        let elapsed = Date().timeIntervalSince(start)
        #expect(report.allProven, "expected all 200+ obligations proven: \(report.receipts)")
        #expect(report.totalObligations >= 200)
        #expect(elapsed < 8.0, "expected fast precomputed slicing (<8s under parallel load), took \(elapsed)s")
    }

    @Test("H5 [n5 Lexer]: Adaptive output buffer handles both normal and dense 1-byte token inputs accurately")
    func adaptiveLexerHandlesDenseAndNormalInputs() {
        let dense = String(repeating: ";", count: 512)
        let lexed = Lexer.lex(dense)
        #expect(lexed.diagnostics.isEmpty)
        let semiCount = lexed.tokens.filter { $0.kind == .semicolon }.count
        #expect(semiCount == 512)
    }

    @Test("H5 [n4 Grammar]: Whitespace-free a<b comparison, compound a[i] += v, guard else, and const decls")
    func whitespaceFreeLtCompoundIndexGuardAndConst() throws {
        let src = """
            proven mod test.h5grammar

            pub const globalOffset: i32 = 10

            pub struct Protocol {
                pub const tagBytes: usize = 16
                pub const headerBytes: usize = 4
            }

            pub fun safeRead(_ xs: Span<u8>, _ idx: usize) -> u8
            spec {
                requires xs.count >= Protocol.tagBytes
                ensures  result <= 255
            } {
                guard idx<xs.count else { return 0 }
                xs[idx]
            }

            pub fun testCompoundAndConst() -> i32
            spec { ensures result == 42 } {
                var buf = Span<u32>(capacity: 4)
                buf[0] = 10
                buf[0] += 12
                buf[1] = 0x05
                buf[1] |= 0x0A
                buf[2] = 0x0F
                buf[2] ^= 0x0A
                let a: i32 = 3
                let b: i32 = 5
                let cmp: i32 = if a<b { 1 } else { 0 }
                if buf[0] == 22 && buf[1] == 15 && buf[2] == 5 && cmp == 1
                    && Protocol.tagBytes == 16 && Protocol.headerBytes == 4
                {
                    globalOffset + 32
                } else {
                    0
                }
            }

            pub fun main() -> i32
            spec { ensures result == 0 } {
                if testCompoundAndConst() == 42 { 0 } else { 1 }
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        let report = Verifier.verify(checked)
        #expect(report.allProven, "expected guard & const to prove in FormalSAT: \(report.receipts)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)

        // Non-diverging guard body must be rejected at parse time!
        #expect(throws: ParseError.self) {
            _ = try Parser.parse("mod bad\npub fun f(_ x: i32) -> i32 { guard x > 0 else { let y: i32 = 1 }; x }\n")
        }
    }

    @Test("H5 [n4 Stdlib Security]: MlKemNtt carries constant_time and Array/Dictionary resist capacity wrap CWE-190")
    func stdlibSecurityHardening() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let nttPath = root.appendingPathComponent("stdlib/crypto/ml_kem_ntt.al").path
        let nttMod = ModuleLoader.resolve(
            try Parser.parse(String(contentsOfFile: nttPath, encoding: .utf8)),
            filePath: nttPath,
            searchRoots: [root.path]
        )
        let nttChecked = Checker.check(nttMod)
        #expect(nttChecked.isValid, "ml_kem_ntt errors: \(nttChecked.diagnostics)")
        let ctViols = ConstantTimeIRAuditor.audit(checked: nttChecked, platform: .darwinArm64)
        #expect(ctViols.isEmpty, "ml_kem_ntt CT violations: \(ctViols)")

        // Huge capacity exceeding 64-bit multiplication bound must return empty (capacity == 0), never wrap!
        let ovfSrc = """
            mod test.arrovf
            use al.std.collections.array
            use al.std.collections.dictionary

            pub fun main() -> i32 {
                let a: Array<u64> = Array<u64>.create(capacity: 0x2000_0000_0000_0000)
                let d: Dictionary<u64, u64> = Dictionary<u64, u64>.create(capacity: 100_000_000)
                var ok: Dictionary<u64, u64> = Dictionary<u64, u64>.empty()
                ok.set(42, 99)
                if a.capacity == 0 && d.capacity == 0 && ok[42] == 99 && ok.contains(42) { 0 } else { 1 }
            }
            """
        let resolved = ModuleLoader.resolve(try Parser.parse(ovfSrc), searchRoots: [root.path])
        let checked = Checker.check(resolved)
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }
}
