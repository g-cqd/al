import AlCheck
import AlEmitLLVM
import AlLink
import AlParse
import AlVerify
import Foundation
import Testing

@Suite(
    "t212 Constant-Time & Crypto Hardening: Transitive CT (C-6), DMP/VellSSLH Auditor (H-2) & ChaCha20/Poly1305 (H-5)"
)
struct ConstantTimeAuditHardeningTests {
    @Test("C-6: Transitive effects constant_time rejects calling non-CT helper (including hardware udiv)")
    func testTransitiveConstantTimeEnforcement() throws {
        let badSrc = """
            proven mod probe.ct_bypass
            pub fun variableTimeDiv(_ a: u64, _ b: u64) -> u64
            spec { effects no_alloc, no_recursion
                requires b > 0 } { a / b }
            pub fun claimedCT(_ a: u64, _ b: u64) -> u64
            spec { effects constant_time, no_alloc, no_recursion
                requires b > 0 } {
                variableTimeDiv(a, b)
            }
            """
        let badChecked = Checker.check(try Parser.parse(badSrc))
        #expect(!badChecked.isValid)
        #expect(
            badChecked.diagnostics.contains {
                $0.functionName == "claimedCT" && $0.message.contains("calls non-constant-time function")
            }
        )
    }

    @Test(
        "H-2: ConstantTimeIRAuditor catches renamed/derived secret DMP store into Span<u64> & allows <52-bit masked store"
    )
    func testHardenedDmpAuditOnSpanStores() throws {
        // Renamed parameter `_ k: secret u64` transformed via `k ^ 1` and stored into `Span<u64>` MUST be caught!
        let badDmpSrc = """
            proven mod probe.dmp_bad
            pub fun storeRawSecret(_ k: secret u64, out: inout Span<u64>)
            spec {
                effects constant_time, no_alloc, no_recursion
                requires out.count >= 1
            } {
                let derived: secret u64 = k ^ 1
                out[0] = derived as u64
            }
            """
        // Wait: `derived as u64` is rejected by IFC (`secret` -> `public`), so test `out: Span<secret u64>`!
        let badSecretSpanSrc = """
            proven mod probe.dmp_secret_span
            pub fun storeRawSecret(_ k: secret u64, out: inout Span<secret u64>)
            spec {
                effects constant_time, no_alloc, no_recursion
                requires out.count >= 1
            } {
                let derived: secret u64 = k ^ 1
                out[0] = derived
            }
            """
        _ = badDmpSrc
        let badChecked = Checker.check(try Parser.parse(badSecretSpanSrc))
        #expect(badChecked.isValid, "unexpected errors: \(badChecked.diagnostics)")
        let badViols = ConstantTimeIRAuditor.audit(checked: badChecked, platform: .darwinArm64)
        #expect(badViols.contains { $0.reason.contains("DMP (GoFetch)") })

        // Masking to `< (1 << 52)` (`& 0x000F_FFFF_FFFF_FFFF`) MUST pass the DMP auditor!
        let goodSecretSpanSrc = """
            proven mod probe.dmp_masked
            pub fun storeSafeSecret(_ k: secret u64, out: inout Span<secret u64>)
            spec {
                effects constant_time, no_alloc, no_recursion
                requires out.count >= 1
            } {
                let masked: secret u64 = (k ^ 1) & 0x000F_FFFF_FFFF_FFFF
                out[0] = masked
            }
            """
        let goodChecked = Checker.check(try Parser.parse(goodSecretSpanSrc))
        #expect(goodChecked.isValid, "unexpected errors: \(goodChecked.diagnostics)")
        let goodViols = ConstantTimeIRAuditor.audit(checked: goodChecked, platform: .darwinArm64)
        #expect(goodViols.isEmpty, "unexpected violations: \(goodViols)")
    }

    @Test("H-5: ChaCha20 counter-wrap to 0 is rejected by FormalSAT & ChaCha20Poly1305 passes CT IR audit")
    func testChaCha20CounterWrapRejectionAndPoly1305Audit() throws {
        let root = TestSupport.repoRoot
        let wrapSrc = """
            proven mod probe.chacha_wrap
            use al.std.crypto.chacha20
            pub fun badWrap(_ key: Span<u8>, _ nonce: Span<u8>, _ inp: Span<u8>, out: inout Span<u8>)
            spec {
                effects constant_time, no_alloc, no_recursion
                requires key.count >= 32 && nonce.count >= 12 && inp.count >= 128 && out.count >= 128
            } {
                ChaCha20.xorStream(key, counter: 0xFFFF_FFFF, nonce, inp, len: 128, inout out)
            }
            """
        let wrapChecked = Checker.check(ModuleLoader.resolve(try Parser.parse(wrapSrc), searchRoots: [root.path]))
        #expect(wrapChecked.isValid, "unexpected errors: \(wrapChecked.diagnostics)")
        let report = Verifier.verify(wrapChecked)
        #expect(!report.allProven, "FormalSAT must reject ChaCha20 32-bit counter wrap to 0!")

        // Both chacha20.al and poly1305.al must pass Checker + ConstantTimeIRAuditor cleanly!
        for rel in ["std/crypto/chacha20.al", "std/crypto/poly1305.al"] {
            let url = root.appendingPathComponent(rel)
            let src = try String(contentsOf: url, encoding: .utf8)
            let resolved = ModuleLoader.resolve(try Parser.parse(src), filePath: url.path, searchRoots: [root.path])
            let checked = Checker.check(resolved)
            #expect(checked.isValid, "\(rel) errors: \(checked.diagnostics)")
            let viols = ConstantTimeIRAuditor.audit(checked: checked, platform: .darwinArm64)
            #expect(viols.isEmpty, "\(rel) CT violations: \(viols)")
        }
    }
}
