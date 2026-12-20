internal import AlAuditKernel
internal import AlCheck
internal import AlParse
internal import AlVerify
internal import Foundation
internal import Testing

@Suite("Standalone elaborator-free kernel auditor (t247)")
struct AlAuditKernelTests {
    @Test("AlAuditKernel independently RUP-certifies UNSAT SMT obligations and rejects SAT counterexamples")
    func verifiesExportedObligationsWithoutElaborator() throws {
        let okSrc = """
            proven mod probe.audit_ok
            pub fun add1(_ x: u64) -> u64
            spec {
                requires x < 100
                ensures result == x + 1
            } {
                x + 1
            }
            """
        let parsed = try Parser.parse(okSrc)
        let checked = Checker.check(parsed)
        #expect(checked.isValid)
        let obligations = Verifier.exportSMTObligations(checked)
        #expect(!obligations.isEmpty)
        for ob in obligations {
            let outcome = KernelAuditor.verifySMTObligation(source: ob.smtLib2, path: ob.obligationName)
            #expect(outcome.unsat, "expected UNSAT for \(ob.obligationName): \(outcome.detail)")
            #expect(outcome.rupVerified, "expected RUP verification for \(ob.obligationName): \(outcome.detail)")
        }

        let badSMT = """
            (set-logic QF_BV)
            (declare-const x (_ BitVec 8))
            (assert (= x #x2a))
            (check-sat)
            """
        let badOutcome = KernelAuditor.verifySMTObligation(source: badSMT, path: "sat_probe.smt2")
        #expect(!badOutcome.unsat)
        #expect(!badOutcome.rupVerified)
        #expect(badOutcome.detail.contains("counterexample_sat"))
    }

    @Test("Baseline diff catches policy downgrade, dropped obligations, spec hash drift, and new unsafe sites")
    func baselineCompletenessDiffCatchesWeakening() throws {
        let base = AuditManifest(
            module: "probe.mod",
            policy: "proven",
            ctGuarantee: "speculative_native",
            allProven: true,
            allRupCertified: true,
            totalObligations: 3,
            rupCertificatesVerified: 3,
            functions: [
                .init(name: "f", obligations: 3, status: "proven", rupCertified: true, smtHash: "aaaa111122223333")
            ],
            unsafeSites: ["std/a.al:10"],
            unsafeSendableTypes: []
        )
        let weakened = AuditManifest(
            module: "probe.mod",
            policy: "safe",
            ctGuarantee: "speculative_native",
            allProven: true,
            allRupCertified: false,
            totalObligations: 1,
            rupCertificatesVerified: 0,
            functions: [
                .init(name: "f", obligations: 1, status: "proven", rupCertified: false, smtHash: "bbbb444455556666")
            ],
            unsafeSites: ["std/a.al:10", "std/b.al:22"],
            unsafeSendableTypes: ["RawHandle"]
        )
        let findings = KernelAuditor.diffAgainstBaseline(baseline: base, candidate: weakened)
        #expect(findings.contains { $0.message.contains("policy downgraded") })
        #expect(findings.contains { $0.message.contains("obligation count dropped") })
        #expect(findings.contains { $0.message.contains("canonical SMT hash changed") })
        #expect(findings.contains { $0.message.contains("new unsafe site introduced: std/b.al:22") })
        #expect(findings.contains { $0.message.contains("new unsafe Sendable type introduced: RawHandle") })

        // Identical manifest produces zero findings.
        #expect(KernelAuditor.diffAgainstBaseline(baseline: base, candidate: base).isEmpty)
    }

    @Test("Package.swift enforces zero elaborator/compiler/cache linkage for AlAuditKernel and al-audit")
    func enforcesElaboratorFreeDependencyIsolation() throws {
        let pkgURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Package.swift")
        let pkgText = try String(contentsOf: pkgURL, encoding: .utf8)
        let forbidden = ["AlLex", "AlParse", "AlCheck", "AlVerify", "AlEmitLLVM", "AlEmitC", "AlPackage", "AlProcess"]
        guard let targetsStart = pkgText.range(of: "\n    targets: [")?.upperBound else {
            Issue.record("missing targets section in Package.swift")
            return
        }
        let targetsSection = pkgText[targetsStart...]
        for targetName in ["AlAuditKernel", "al-audit"] {
            guard let start = targetsSection.range(of: "name: \"\(targetName)\"")?.lowerBound else {
                Issue.record("missing target \(targetName) in Package.swift")
                return
            }
            let afterName = targetsSection[start...]
            guard let end = afterName.range(of: "swiftSettings:")?.lowerBound else {
                Issue.record("missing swiftSettings for \(targetName)")
                return
            }
            let slice = String(afterName[..<end])
            for bad in forbidden {
                #expect(!slice.contains("\"\(bad)\""), "\(targetName) must never depend on \(bad)")
            }
        }
    }
}
