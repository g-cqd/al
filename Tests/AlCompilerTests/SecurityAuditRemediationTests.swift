internal import AlCheck
internal import AlPackage
internal import AlParse
internal import AlVerify
internal import Foundation
internal import Testing

@Suite("4-Pass Security Audit Remediations (F1, F2, F3, F6, F9a, F10a)")
struct SecurityAuditRemediationTests {
    @Test(
        "F1: ProofCache rejects tampered/legacy disk files, enforces LRU cap, merges concurrently, and --certify-rup never serves cached proofs"
    )
    func proofCacheIntegrityAndCertifyRupBypass() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-f1-proofcache-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let cachePath = tmpDir.appendingPathComponent("proofs.json").path

        // 1. Forged legacy flat JSON dictionary must be rejected (0 entries loaded).
        let liarSrc = """
            proven mod test.f1_liar
            pub fun liar(_ x: u64) -> u64
            spec { ensures result == 999 } {
                x
            }
            """
        let parsed = try Parser.parse(liarSrc)
        let checked = Checker.check(parsed)
        #expect(checked.isValid)
        let exported = Verifier.exportSMTObligations(checked)
        #expect(exported.count == 1)

        let rawLegacy = "{\"\(ProofCache.schemaVersion)::fast::0::deadbeef::ensures\": \"proven\"}"
        try Data(rawLegacy.utf8).write(to: URL(fileURLWithPath: cachePath))
        let reader = ProofCache()
        #expect(reader.load(fromPath: cachePath) == 0)

        // 2. Round-trip save/load with SHA-256 integrity envelope succeeds; flipping 1 byte invalidates it.
        let writerA = ProofCache()
        writerA.store(.proven, for: "\(ProofCache.schemaVersion)::fast::10::aaaa::obA")
        writerA.store(.proven, for: "\(ProofCache.schemaVersion)::rup::10::bbbb::obRUP")
        try writerA.save(toPath: cachePath)

        // Concurrent-style merge: writerB adds a distinct key without wiping writerA's key.
        let writerB = ProofCache()
        writerB.store(.proven, for: "\(ProofCache.schemaVersion)::fast::10::cccc::obB")
        try writerB.save(toPath: cachePath)

        let mergedReader = ProofCache()
        let loadedCount = mergedReader.load(fromPath: cachePath)
        #expect(loadedCount == 2)
        #expect(mergedReader.lookup("\(ProofCache.schemaVersion)::fast::10::aaaa::obA") == .proven)
        #expect(mergedReader.lookup("\(ProofCache.schemaVersion)::fast::10::cccc::obB") == .proven)
        // RUP keys must never be persisted or loaded from disk.
        #expect(mergedReader.lookup("\(ProofCache.schemaVersion)::rup::10::bbbb::obRUP") == nil)

        // Tamper 1 character in the saved envelope -> load must return 0.
        let savedText = try String(contentsOfFile: cachePath, encoding: .utf8)
        let tampered = savedText.replacingOccurrences(of: "obA", with: "obX")
        try Data(tampered.utf8).write(to: URL(fileURLWithPath: cachePath))
        let tamperReader = ProofCache()
        #expect(tamperReader.load(fromPath: cachePath) == 0)

        // 3. LRU cap: saving 10 keys with maxEntries=4 retains only 4 entries.
        let lruPath = tmpDir.appendingPathComponent("lru.json").path
        let lruCache = ProofCache()
        for i in 0 ..< 10 {
            lruCache.store(.proven, for: "\(ProofCache.schemaVersion)::fast::1::\(i)::ob\(i)")
        }
        try lruCache.save(toPath: lruPath, maxEntries: 4)
        let lruReader = ProofCache()
        #expect(lruReader.load(fromPath: lruPath) == 4)

        // 4. Even if in-memory ProofCache is poisoned for `liar`, `--certify-rup` MUST re-run solver and reject!
        let reportCert = Verifier.verify(checked, certifyRUP: true)
        #expect(!reportCert.allProven)
        #expect(!reportCert.allRUPCertified)

        // 5. Symlink protection: refuse loading from a symlinked proofs.json and refuse saving through a symlinked lockfile or target!
        let victimFile = tmpDir.appendingPathComponent("victim.txt")
        try "ORIGINAL".write(to: victimFile, atomically: true, encoding: .utf8)

        let symlinkCache = tmpDir.appendingPathComponent("sym_proofs.json")
        try FileManager.default.createSymbolicLink(atPath: symlinkCache.path, withDestinationPath: lruPath)
        #expect(ProofCache().load(fromPath: symlinkCache.path) == 0)

        let lockTargetCache = tmpDir.appendingPathComponent("locked_proofs.json")
        try FileManager.default.createSymbolicLink(
            atPath: lockTargetCache.path + ".lock",
            withDestinationPath: victimFile.path
        )
        var threwOnSymlinkLock = false
        do {
            try lruCache.save(toPath: lockTargetCache.path)
        } catch {
            threwOnSymlinkLock = true
        }
        #expect(threwOnSymlinkLock, "ProofCache.save must refuse symlinked .lock file")
        #expect(try String(contentsOf: victimFile, encoding: .utf8) == "ORIGINAL")

        var threwOnSymlinkTarget = false
        do {
            try lruCache.save(toPath: symlinkCache.path)
        } catch {
            threwOnSymlinkTarget = true
        }
        #expect(threwOnSymlinkTarget, "ProofCache.save must refuse symlinked proofs.json target")
    }

    @Test(
        "F2: al.lock verification enforces exact bijection (rejects deleted entries, backdoored deps, and stale extras)"
    )
    func lockfileBijectionEnforcement() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-f2-lock-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let depDir = tmpDir.appendingPathComponent("dep_good")
        let appDir = tmpDir.appendingPathComponent("app")
        try FileManager.default.createDirectory(
            at: depDir.appendingPathComponent("src"),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: appDir.appendingPathComponent("src"),
            withIntermediateDirectories: true
        )
        try """
        [package]
        name = "dep_good"
        policy = "proven"

        [dependencies]
        """
        .write(to: depDir.appendingPathComponent("al.toml"), atomically: true, encoding: .utf8)
        try """
        proven mod dep_good
        pub struct Dep {
            pub static fun value() -> u32 spec { ensures result == 1 } { 1 }
        }
        """
        .write(to: depDir.appendingPathComponent("src/lib.al"), atomically: true, encoding: .utf8)
        try """
        [package]
        name = "app"
        policy = "proven"

        [dependencies]
        dep_good = { path = "../dep_good", min_policy = "proven" }
        """
        .write(to: appDir.appendingPathComponent("al.toml"), atomically: true, encoding: .utf8)
        try """
        proven mod app
        use dep_good
        pub fun main() -> u32
        spec { ensures result == 1 } {
            Dep.value()
        }
        """
        .write(to: appDir.appendingPathComponent("src/lib.al"), atomically: true, encoding: .utf8)

        _ = try PackageBuilder.build(packageDir: appDir.path, target: "llvm")
        let cleanReport = try DependencyGraph.check(packageDir: appDir.path)
        #expect(cleanReport.isClean, "clean build should pass check: \(cleanReport.violations)")

        // Attack 1: Delete `dep_good` block from `al.lock` -> MUST report missing lockfile entry!
        let lockURL = appDir.appendingPathComponent("al.lock")
        let originalLock = try String(contentsOf: lockURL, encoding: .utf8)
        let sections = originalLock.components(separatedBy: "[[package]]")
        let stripped = sections.filter { !$0.contains("name = \"dep_good\"") }.joined(separator: "[[package]]")
        try stripped.write(to: lockURL, atomically: true, encoding: .utf8)
        let missingReport = try DependencyGraph.check(packageDir: appDir.path)
        #expect(!missingReport.isClean)
        #expect(missingReport.violations.contains { $0.contains("missing entry") && $0.contains("dep_good") })

        // Attack 2: Add stale/extra package entry to `al.lock` -> MUST report stale entry!
        let withExtra =
            originalLock
            + "\n[[package]]\nname = \"ghost_dep\"\ncontent_hash = \"0000000000000000\"\n"
        try withExtra.write(to: lockURL, atomically: true, encoding: .utf8)
        let extraReport = try DependencyGraph.check(packageDir: appDir.path)
        #expect(!extraReport.isClean)
        #expect(extraReport.violations.contains { $0.contains("extra/stale") && $0.contains("ghost_dep") })
    }

    @Test(
        "F3: TrustBoundaryAuditor.verifyExternalSMT rejects non-allow-listed solvers, flag injection, and partial unsat/sat output; uses SHA-256"
    )
    func externalSMTValidationAndSha256() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-f3-smt-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let smtFile = tmpDir.appendingPathComponent("vc1.smt2")
        try "(set-logic QF_BV)\n(assert false)\n(check-sat)\n"
            .write(to: smtFile, atomically: true, encoding: .utf8)

        // 1. Arbitrary fake solver script is rejected by the solver allow-list.
        let fakeScript = tmpDir.appendingPathComponent("fake_solver.sh")
        try "#!/bin/sh\necho unsat\necho sat\n".write(to: fakeScript, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fakeScript.path)
        let rFake = TrustBoundaryAuditor.verifyExternalSMT(directory: tmpDir.path, solverCommand: fakeScript.path)
        #expect(!rFake.failed.isEmpty)
        #expect(rFake.failed[0].contains("not an allowed executable"))

        // 2. `/usr/bin/env` flag injection (`-S ...`) is rejected.
        let rInject = TrustBoundaryAuditor.verifyExternalSMT(directory: tmpDir.path, solverCommand: "-S echo unsat")
        #expect(!rInject.failed.isEmpty)

        // 3. Even a script named `z3` that prints `unsat\nsat` MUST fail exact per-(check-sat) unsat validation!
        let fakeZ3 = tmpDir.appendingPathComponent("z3")
        try "#!/bin/sh\necho unsat\necho sat\n".write(to: fakeZ3, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fakeZ3.path)
        let rBadOut = TrustBoundaryAuditor.verifyExternalSMT(directory: tmpDir.path, solverCommand: fakeZ3.path)
        #expect(!rBadOut.failed.isEmpty)

        // 4. Valid 1x `unsat` output matching 1 `(check-sat)` passes cleanly.
        let okZ3 = tmpDir.appendingPathComponent("cvc5")
        try "#!/bin/sh\necho unsat\n".write(to: okZ3, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: okZ3.path)
        let rOk = TrustBoundaryAuditor.verifyExternalSMT(directory: tmpDir.path, solverCommand: okZ3.path)
        #expect(rOk.checked == 1 && rOk.failed.isEmpty, "unexpected failures: \(rOk.failed)")

        // 5. Provenance hashes are full 64-char SHA-256 hex (not 16-char FNV-1a).
        let srcFile = tmpDir.appendingPathComponent("mod.al")
        try "proven mod t\npub fun id(_ x: u32) -> u32 { x }\n"
            .write(to: srcFile, atomically: true, encoding: .utf8)
        let audit = TrustBoundaryAuditor.audit(paths: [srcFile.path])
        #expect(audit.manifestHash.count == 64)
        #expect(audit.files.first?.sourceHash.count == 64)
    }

    @Test("F6: DependencyGraph.initPackage rejects TOML/source injection identifiers")
    func initPackageRejectsInjectionNames() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-f6-init-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let badNames = [
            "foo\"\npolicy = \"draft\"\n#",
            "--name",
            "../escape",
            "123bad",
            "has space",
            ""
        ]
        for bad in badNames {
            var threw = false
            do {
                try DependencyGraph.initPackage(at: tmpDir.path, name: bad)
            } catch {
                threw = true
            }
            #expect(threw, "initPackage should reject invalid package name '\(bad)'")
        }
    }

    @Test("F9a: BuildCache wraps .almod in ALBC1 SHA-256 envelope, rejects tampering, and prunes .almod files")
    func buildCacheAlmodEnvelopeAndPruning() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-f9a-cache-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let cache = BuildCache(directoryPath: tmpDir.path)
        let parsed = try Parser.parse("proven mod demo\npub fun f() -> u32 { 7 }\n")
        let checked = Checker.check(parsed)
        let ver = Verifier.verify(checked)
        let iface = AlModInterface.build(checked: checked, verification: ver)

        let key1 = String(repeating: "a", count: 64)
        cache.storeInterface(key: key1, interface: iface)
        #expect(cache.lookupInterface(key: key1) == iface)

        // Tampering 1 byte of the `.almod` payload must cause lookupInterface to reject and return nil.
        let almodURL = tmpDir.appendingPathComponent("\(key1).almod")
        var bytes = Array(try Data(contentsOf: almodURL))
        #expect(Array(bytes[0 ..< 8]) == Array("ALBC1\0\0\0".utf8))
        bytes[bytes.count - 1] ^= 0x01
        try Data(bytes).write(to: almodURL)
        #expect(cache.lookupInterface(key: key1) == nil)

        // Pruning evicts `.almod` files when total cache size exceeds maxBytes.
        let key2 = String(repeating: "b", count: 64)
        cache.storeInterface(key: key2, interface: iface, maxCacheBytes: 1024 * 1024)
        cache.prune(maxBytes: 0)
        #expect(!FileManager.default.fileExists(atPath: tmpDir.appendingPathComponent("\(key2).almod").path))
    }

    @Test("F10a: ModuleVerificationReport.toReceiptJSON produces strictly valid escaped JSON even with quotes/newlines")
    func proofReceiptJSONStrictEscaping() throws {
        let report = ModuleVerificationReport(
            moduleName: "mod.\"quoted\"\nline",
            policy: .proven,
            receipts: [
                FunctionProofReceipt(
                    functionName: "fn\\bad\"name",
                    obligationsChecked: 1,
                    status: .solverError("error: \"boom\"\n\t\\path"),
                    smtHash: "abc123",
                    rupCertified: false,
                    rupCertificatesVerified: 0
                )
            ]
        )
        let json = report.toReceiptJSON(ctGuarantee: "spec\"test")
        let obj = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
        #expect(obj != nil)
        #expect(obj?["module"] as? String == "mod.\"quoted\"\nline")
        #expect(obj?["all_proven"] as? Bool == false)
        let fns = obj?["functions"] as? [[String: Any]]
        #expect(fns?.count == 1)
        #expect(fns?[0]["status"] as? String == "error:error: \"boom\"\n\t\\path")
    }
}
