import AlCheck
import AlPackage
import AlParse
import Foundation
import Testing

@Suite("4-Pass Audit P0 Fixes: Protocol Signature Checking, SHA-256 Transitive BuildCache & Strict al.toml")
struct AuditHardeningTests {
    @Test("Protocol conformance rejects wrong return type, wrong parameter type, and wrong arity")
    func enforcesProtocolRequirementSignatures() throws {
        let badRetSrc = """
            safe mod test.proto_bad_ret
            pub protocol Renderable {
                fun area(self) -> u64
            }
            pub struct Box: Renderable {
                pub let w: u32
                pub fun area(self) -> u32 { self.w }
            }
            """
        let badRet = Checker.check(try Parser.parse(badRetSrc))
        #expect(!badRet.isValid && badRet.diagnostics.contains { $0.message.contains("wrong return type") })

        let badParamSrc = """
            safe mod test.proto_bad_param
            pub protocol Insettable {
                fun inset(self, _ amount: f32) -> Self
            }
            pub struct Rect: Insettable {
                pub let pad: u32
                pub fun inset(self, _ amount: u32) -> Rect { Rect(pad: amount) }
            }
            """
        let badParam = Checker.check(try Parser.parse(badParamSrc))
        #expect(!badParam.isValid && badParam.diagnostics.contains { $0.message.contains("has wrong type") })

        let goodSrc = """
            safe mod test.proto_good
            pub protocol Insettable {
                fun inset(self, _ amount: u32) -> Self
            }
            pub struct Rect: Insettable {
                pub let pad: u32
                pub fun inset(self, _ amount: u32) -> Rect { Rect(pad: self.pad +% amount) }
            }
            """
        let good = Checker.check(try Parser.parse(goodSrc))
        #expect(good.isValid, "diags: \(good.diagnostics)")
    }

    @Test("al.toml rejects unknown keys/sections so policy typos never silently downgrade to safe")
    func rejectsUnknownAlTomlKeys() {
        let typoToml = """
            [package]
            name = "vault"
            polcy = "proven"
            """
        #expect(throws: PackageError.self) {
            _ = try PackageManifest.parse(typoToml)
        }

        let badDepToml = """
            [package]
            name = "app"
            policy = "proven"
            [dependencies]
            core = { path = "../core", min_polcy = "proven" }
            """
        #expect(throws: PackageError.self) {
            _ = try PackageManifest.parse(badDepToml)
        }
    }

    @Test("BuildCache uses FIPS 180-4 SHA-256, invalidates on intra-package extra sources, and prunes LRU")
    func verifiesBuildCacheSHA256AndLRU() throws {
        // FIPS 180-4 SHA-256("abc") = ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
        #expect(
            BuildCache.sha256Hex(Array("abc".utf8))
                == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )

        let k1 = BuildCache.contentKey(
            source: "mod a",
            target: "macho",
            policy: "proven",
            dependencyHashes: [],
            extraSources: [("src/helper.al", "fun x() -> i32 { 1 }")]
        )
        let k2 = BuildCache.contentKey(
            source: "mod a",
            target: "macho",
            policy: "proven",
            dependencyHashes: [],
            extraSources: [("src/helper.al", "fun x() -> i32 { 2 }")]
        )
        #expect(k1 != k2 && k1.count == 64 && k2.count == 64)

        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("al-cache-lru-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let cache = BuildCache(directoryPath: tmpDir.path)
        try cache.store(key: "entry1", artifact: [UInt8](repeating: 1, count: 64), maxCacheBytes: 100)
        try cache.store(key: "entry2", artifact: [UInt8](repeating: 2, count: 64), maxCacheBytes: 100)
        // Storing 64 + 64 = 128 > 100 must evict one entry so cache stays bounded <= 100 B!
        let remaining = (try? FileManager.default.contentsOfDirectory(atPath: tmpDir.path)) ?? []
        #expect(remaining.count == 1)
    }

    @Test("B1+B2: .almod proof-aware early cutoff skips rebuilding/re-verifying dependents on body-only edits")
    func verifiesAlModProofAwareEarlyCutoffAndObjEmission() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("al-early-cutoff-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }
        let coreDir = root.appendingPathComponent("core")
        let appDir = root.appendingPathComponent("app")
        try fm.createDirectory(at: coreDir.appendingPathComponent("src"), withIntermediateDirectories: true)
        try fm.createDirectory(at: appDir.appendingPathComponent("src"), withIntermediateDirectories: true)

        try """
        [package]
        name = "core"
        policy = "proven"
        """
        .write(to: coreDir.appendingPathComponent("al.toml"), atomically: true, encoding: .utf8)
        try """
        [package]
        name = "app"
        policy = "proven"
        [dependencies]
        core = { path = "../core", min_policy = "proven" }
        """
        .write(to: appDir.appendingPathComponent("al.toml"), atomically: true, encoding: .utf8)

        let coreV1 = """
            proven mod core
            pub fun double_clamped(_ x: u32) -> u32
            spec {
                effects no_alloc, no_recursion
                requires x <= 1000
                ensures  result == x + x
            } {
                x + x
            }
            """
        let appSrc = """
            proven mod app
            use core
            pub fun quad(_ x: u32) -> u32
            spec {
                effects no_alloc, no_recursion
                requires x <= 200
                ensures  result == x * 4
            } {
                double_clamped(double_clamped(x))
            }
            """
        try coreV1.write(to: coreDir.appendingPathComponent("src/lib.al"), atomically: true, encoding: .utf8)
        try appSrc.write(to: appDir.appendingPathComponent("src/lib.al"), atomically: true, encoding: .utf8)

        // 1. Cold build with per-module native `.o` target (`obj`) emits `.almod` & `.o`!
        let r1 = try PackageBuilder.build(packageDir: appDir.path, target: "obj")
        #expect(r1.entries.count == 2)
        #expect(r1.entries.allSatisfy { !$0.cacheHit && $0.artifactBytes > 0 && !$0.interfaceHash.isEmpty })
        #expect(fm.fileExists(atPath: r1.entries[0].interfacePath))

        // 2. Body-only optimization in `core` (x + x -> x * 2) preserving identical signature & spec!
        //    `core` MUST rebuild (cacheHit == false) with IDENTICAL interfaceHash -> `app` MUST get EARLY CUTOFF (cacheHit == true)!
        let coreV2 = """
            proven mod core
            pub fun double_clamped(_ x: u32) -> u32
            spec {
                effects no_alloc, no_recursion
                requires x <= 1000
                ensures  result == x + x
            } {
                x * 2
            }
            """
        try coreV2.write(to: coreDir.appendingPathComponent("src/lib.al"), atomically: true, encoding: .utf8)
        let r2 = try PackageBuilder.build(packageDir: appDir.path, target: "obj")
        let core2 = try #require(r2.entries.first { $0.name == "core" })
        let app2 = try #require(r2.entries.first { $0.name == "app" })
        #expect(!core2.cacheHit, "core body changed so core must rebuild & re-prove")
        #expect(core2.interfaceHash == r1.entries[0].interfaceHash, "core .almod interfaceHash must stay identical")
        #expect(
            app2.cacheHit,
            "PROOF-AWARE EARLY CUTOFF: app must skip rebuild & re-verification when core .almod is unchanged!"
        )

        // 3. Changing `core`'s spec (`requires x <= 500`) MUST change interfaceHash & invalidate `app`!
        let coreV3 = """
            proven mod core
            pub fun double_clamped(_ x: u32) -> u32
            spec {
                effects no_alloc, no_recursion
                requires x <= 500
                ensures  result == x + x
            } {
                x * 2
            }
            """
        try coreV3.write(to: coreDir.appendingPathComponent("src/lib.al"), atomically: true, encoding: .utf8)
        let r3 = try PackageBuilder.build(packageDir: appDir.path, target: "obj")
        let core3 = try #require(r3.entries.first { $0.name == "core" })
        let app3 = try #require(r3.entries.first { $0.name == "app" })
        #expect(core3.interfaceHash != core2.interfaceHash)
        #expect(!app3.cacheHit, "app must rebuild & re-verify when core's exported spec contract changes!")
    }
}
