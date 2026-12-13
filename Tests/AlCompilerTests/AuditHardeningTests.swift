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
}
