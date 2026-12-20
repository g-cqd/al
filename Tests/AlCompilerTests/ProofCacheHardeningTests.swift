internal import AlVerify
internal import Foundation
internal import Testing

#if canImport(Darwin)
    internal import Darwin
#elseif canImport(Glibc)
    internal import Glibc
#elseif canImport(Musl)
    internal import Musl
#endif

@Suite("ProofCache build-stamp & POSIX atomic hardening (t248)")
struct ProofCacheHardeningTests {
    @Test("Cross-build stamp mismatch rejects stale proofs and mode is strictly 0600")
    func buildStampInvalidationAndPosixPermissions() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-t248-proofcache-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let cachePath = tmpDir.appendingPathComponent("proofs.json").path
        let keyA = "\(ProofCache.schemaVersion)::fast::42::aaaa::ensures_0"
        let writer = ProofCache()
        writer.store(.proven, for: keyA)
        try writer.save(toPath: cachePath, buildStamp: "build-stamp-A")

        // Verify strict 0600 POSIX permissions and zero leftover .tmp siblings.
        var st = stat()
        #expect(lstat(cachePath, &st) == 0)
        #expect((st.st_mode & 0o777) == 0o600)
        let children = try FileManager.default.contentsOfDirectory(atPath: tmpDir.path)
        #expect(children.allSatisfy { !$0.contains(".tmp.") })

        // Same build stamp loads cleanly.
        let sameBuildReader = ProofCache()
        #expect(sameBuildReader.load(fromPath: cachePath, buildStamp: "build-stamp-A") == 1)
        #expect(sameBuildReader.lookup(keyA) == .proven)

        // Different compiler build stamp rejects stale on-disk entries cleanly.
        let newBuildReader = ProofCache()
        #expect(newBuildReader.load(fromPath: cachePath, buildStamp: "build-stamp-B") == 0)
        #expect(newBuildReader.lookup(keyA) == nil)

        // Saving under a new build stamp drops stale old-build keys instead of merging them.
        let keyB = "\(ProofCache.schemaVersion)::fast::42::bbbb::ensures_1"
        let writerB = ProofCache()
        writerB.store(.proven, for: keyB)
        try writerB.save(toPath: cachePath, buildStamp: "build-stamp-B")

        let verifyB = ProofCache()
        #expect(verifyB.load(fromPath: cachePath, buildStamp: "build-stamp-B") == 1)
        #expect(verifyB.lookup(keyB) == .proven)
        #expect(verifyB.lookup(keyA) == nil)

        // Current executable build stamp is a valid 64-char SHA-256 hex digest.
        #expect(ProofCache.currentBuildStamp.count == 64)
    }
}
