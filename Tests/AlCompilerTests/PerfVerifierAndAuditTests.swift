import AlCheck
import AlPackage
import AlParse
import AlVerify
import Foundation
import Testing

@Suite("4-Pass Audit & Verifier Performance/Soundness: F4 Parallel Coverage, F8 Transitive Salsa & Instance Summaries")
struct PerfVerifierAndAuditTests {
    @Test("F8: IncrementalQueryDB invalidates transitively across 3-module chain C -> B -> A and handles cycles")
    func testIncrementalQueryDBTransitiveInvalidationAndCycles() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("al-iqdb-trans-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let aURL = root.appendingPathComponent("mod_a.al")
        let bURL = root.appendingPathComponent("mod_b.al")
        let cURL = root.appendingPathComponent("mod_c.al")
        let aSrc0 = """
            proven mod mod_a
            pub fun base(_ x: u64) -> u64 spec { effects no_alloc, no_recursion
                requires x <= 100 } { x +% 1 }
            """
        let bSrc = """
            proven mod mod_b
            use mod_a
            pub fun mid(_ x: u64) -> u64 spec { effects no_alloc, no_recursion
                requires x <= 100 } { base(x) }
            """
        let cSrc = """
            proven mod mod_c
            use mod_b
            pub fun top(_ x: u64) -> u64 spec { effects no_alloc, no_recursion
                requires x <= 100 } { mid(x) }
            """
        try aSrc0.write(to: aURL, atomically: true, encoding: .utf8)
        try bSrc.write(to: bURL, atomically: true, encoding: .utf8)
        try cSrc.write(to: cURL, atomically: true, encoding: .utf8)

        let db = IncrementalQueryDB(searchRoots: [root.path])
        let sA0 = db.query(path: aURL.path, source: aSrc0)
        let sB0 = db.query(path: bURL.path, source: bSrc)
        let sC0 = db.query(path: cURL.path, source: cSrc)
        #expect(sA0.valid && sB0.valid && sC0.valid)
        #expect(db.query(path: cURL.path, source: cSrc).cacheHit)

        // Mutate A's PUBLIC interface (`requires x <= 50`) WITHOUT re-querying B first!
        let aSrc1 = """
            proven mod mod_a
            pub fun base(_ x: u64) -> u64 spec { effects no_alloc, no_recursion
                requires x <= 50 } { x +% 1 }
            """
        try aSrc1.write(to: aURL, atomically: true, encoding: .utf8)
        let sA1 = db.query(path: aURL.path, source: aSrc1)
        #expect(!sA1.earlyCutoff, "Interface change in A must bump A.changedAt")

        // Query C directly: transitive check C -> B -> A MUST detect A.changedAt > C.verifiedAt!
        let sC1 = db.query(path: cURL.path, source: cSrc)
        #expect(!sC1.cacheHit, "Transitive upstream interface change in A MUST invalidate C even before B is queried!")

        // Cycle safety: A imports B and B imports A -> querying must terminate cleanly (no infinite loop).
        let cycA = root.appendingPathComponent("cyc_a.al")
        let cycB = root.appendingPathComponent("cyc_b.al")
        let cycASrc = "mod cyc_a\nuse cyc_b\npub fun fa() -> u64 { 1 }\n"
        let cycBSrc = "mod cyc_b\nuse cyc_a\npub fun fb() -> u64 { 2 }\n"
        try cycASrc.write(to: cycA, atomically: true, encoding: .utf8)
        try cycBSrc.write(to: cycB, atomically: true, encoding: .utf8)
        _ = db.query(path: cycA.path, source: cycASrc)
        _ = db.query(path: cycB.path, source: cycBSrc)
        _ = db.query(path: cycA.path, source: cycASrc)
    }

    @Test("Instance-method modular summary catches caller requires violation & havocs written self fields soundly")
    func testInstanceModularSummarySoundness() throws {
        // 1. Caller violates callee `requires` -> MUST fail verification (not silently pass!)
        let badCallerSrc = """
            proven mod probe.inst_sum_bad
            pub struct Counter {
                var value: u64
                let limit: u64

                pub mutating fun bumpLoop(steps: u64)
                spec { effects no_alloc, no_recursion
                    requires steps <= 10 && self.limit >= 1 } {
                    for _ in 0..steps {
                        self.value = self.value +% 1
                    }
                }

                pub mutating fun badCaller(steps: u64)
                spec { effects no_alloc, no_recursion
                    requires self.limit >= 1 } {
                    self.bumpLoop(steps: steps)
                }
            }
            """
        let badChecked = Checker.check(try Parser.parse(badCallerSrc))
        #expect(badChecked.isValid)
        let badRep = Verifier.verify(badChecked)
        #expect(
            !badRep.allProven,
            "Caller passing unconstrained `steps` to `bumpLoop(requires steps <= 10)` MUST fail!"
        )

        // 2. Caller assumes written field `self.value` did NOT change after `bumpLoop` -> MUST fail (written field havocked!)
        //    while unmodified field `self.limit` IS preserved!
        let staleFieldSrc = """
            proven mod probe.inst_sum_frame
            pub struct Counter2 {
                var value: u64
                let limit: u64

                pub mutating fun bumpLoop(steps: u64)
                spec { effects no_alloc, no_recursion
                    requires steps <= 10 && self.limit >= 1 } {
                    for _ in 0..steps {
                        self.value = self.value +% 1
                    }
                }

                pub mutating fun checkUntouchedField() -> u64
                spec { effects no_alloc, no_recursion
                    requires self.limit == 42
                    ensures result == 42 } {
                    self.bumpLoop(steps: 3)
                    self.limit
                }

                pub mutating fun falselyAssumesUnchangedValue() -> u64
                spec { effects no_alloc, no_recursion
                    requires self.limit == 42 && self.value == 0
                    ensures result == 0 } {
                    self.bumpLoop(steps: 3)
                    self.value
                }
            }
            """
        let frameChecked = Checker.check(try Parser.parse(staleFieldSrc))
        #expect(frameChecked.isValid)
        let frameRep = Verifier.verify(frameChecked)
        let untouched = frameRep.receipts.first(where: { $0.functionName == "Counter2.checkUntouchedField" })
        let changed = frameRep.receipts.first(where: { $0.functionName == "Counter2.falselyAssumesUnchangedValue" })
        #expect(untouched?.status == .proven, "Unmodified `self.limit` must remain proven after `bumpLoop`")
        #expect(changed?.status != .proven, "Written `self.value` MUST be havocked after `bumpLoop`!")
    }

    @Test(
        "RT-11 CRITICAL-1: Instance modular summary havocs fields mutated via `mut self.x` and nested `self`-rooted calls"
    )
    func testRT11MutSelfFieldArgAndNestedSelfCallsHavocked() throws {
        // 1. Exact RT-11 reproducer: `bump(mut self.x)` inside a looping `mut self` method MUST havoc `self.x`!
        let mutFieldSrc = """
            proven mod probe.t8_rt11_mf
            pub fun bump(v: inout u64) -> u64 spec { effects no_alloc, no_recursion } { v = 99
                v }
            pub struct Counter {
                pub var x: u64
                pub var y: u64
                pub var keep: u64
                pub mutating fun sneakMutate() -> u64 spec { effects no_alloc, no_recursion } {
                    var acc: u64 = 0
                    for i in 0..4 { acc = acc +% i }
                    let _r: u64 = bump(inout self.x)
                    self.y = acc
                    acc
                }
                pub mutating fun proveLie() -> u64
                spec { effects no_alloc, no_recursion
                    requires self.x == 1
                    ensures result == 1 } {
                    let _k: u64 = self.sneakMutate()
                    self.x
                }
                pub mutating fun keepPreserved() -> u64
                spec { effects no_alloc, no_recursion
                    requires self.keep == 7
                    ensures result == 7 } {
                    let _k: u64 = self.sneakMutate()
                    self.keep
                }
            }
            """
        let mfChecked = Checker.check(try Parser.parse(mutFieldSrc))
        #expect(mfChecked.isValid)
        let mfRep = Verifier.verify(mfChecked)
        let lie = mfRep.receipts.first(where: { $0.functionName == "Counter.proveLie" })
        let keep = mfRep.receipts.first(where: { $0.functionName == "Counter.keepPreserved" })
        #expect(
            lie?.status != .proven,
            "RT-11 CRITICAL-1: `proveLie` MUST FAIL because `bump(mut self.x)` mutates `self.x`!"
        )
        #expect(keep?.status == .proven, "Truly untouched `self.keep` should remain proven")

        // 2. Nested `self.sub.mutate()` inside a looping `mut self` method MUST conservatively havoc `self.*`!
        let nestedSrc = """
            proven mod probe.t8_rt11_nested
            pub struct Inner {
                pub var v: u64
                pub mutating fun mutate() spec { effects no_alloc, no_recursion } { self.v = 77 }
            }
            pub struct Outer {
                pub var sub: Inner
                pub mutating fun sneakNested() -> u64 spec { effects no_alloc, no_recursion } {
                    var acc: u64 = 0
                    for i in 0..4 { acc = acc +% i }
                    self.sub.mutate()
                    acc
                }
                pub mutating fun proveNestedLie() -> u64
                spec { effects no_alloc, no_recursion
                    requires self.sub.v == 1
                    ensures result == 1 } {
                    let _k: u64 = self.sneakNested()
                    self.sub.v
                }
            }
            """
        let nChecked = Checker.check(try Parser.parse(nestedSrc))
        #expect(nChecked.isValid)
        let nRep = Verifier.verify(nChecked)
        let nLie = nRep.receipts.first(where: { $0.functionName == "Outer.proveNestedLie" })
        #expect(nLie?.status != .proven, "Nested `self.sub.mutate()` MUST havoc `self.sub.v`!")
    }

    @Test("F4: Parallel CoverageAnalyzer returns deterministic sorted file order matching input files")
    func testParallelCoverageAnalyzerDeterministicOrder() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let cryptoDir = repoRoot.appendingPathComponent("std/crypto")
        let files = try FileManager.default.contentsOfDirectory(atPath: cryptoDir.path)
            .filter { $0.hasSuffix(".al") }
            .map { cryptoDir.appendingPathComponent($0).path }
        let r1 = CoverageAnalyzer.analyze(paths: files, baseDir: cryptoDir.path)
        let r2 = CoverageAnalyzer.analyze(paths: files, baseDir: cryptoDir.path)
        #expect(r1.files.count >= 4)
        #expect(r1.files.map(\.filePath) == r2.files.map(\.filePath))
        #expect(r1.files.map(\.filePath) == r1.files.map(\.filePath).sorted())
    }
}
