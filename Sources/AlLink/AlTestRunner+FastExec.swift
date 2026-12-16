internal import AlParse
internal import Foundation

#if canImport(CryptoKit)
    internal import CryptoKit
#endif
#if canImport(Darwin)
    internal import Darwin
#elseif canImport(Glibc)
    internal import Glibc
#endif

extension AlTestRunner {
    private static let maxCachedTestBinaries = 512

    #if os(macOS)
        /// Appends a pure-LLVM `@main` harness calling each `zeroext i1 @__al_test_<i>()` with per-test `fflush(NULL)`
        /// and runs via `lli --jit-kind=orc`.
        /// - Returns `nil` ONLY when ORC JIT cannot resolve an external symbol (caller falls back to AOT binary).
        /// - If a test traps/crashes (`SIGTRAP`/`SIGSEGV`/etc.), identifies the exact crashing test & signal
        ///   without double-running it and continues executing any remaining tests in fresh `lli` invocations!
        static func tryRunViaOrcJIT(
            lliPath: String,
            llvmIR: String,
            cases: [(origIndex: Int, item: FlattenedCase)],
            sentinel: String
        ) -> [AlTestOutcome]? {
            guard !llvmIR.contains("define i32 @main("),
                !llvmIR.contains("define void @main(")
            else { return nil }

            var results: [Int: AlTestOutcome] = [:]
            var startSlot = 0
            while startSlot < cases.count {
                let slice = Array(cases[startSlot...])
                guard
                    let (status, output) = runOrcSlice(
                        lliPath: lliPath,
                        llvmIR: llvmIR,
                        slice: slice,
                        slotOffset: startSlot,
                        sentinel: sentinel
                    )
                else { return nil }

                let prefix = "\(sentinel) "
                let taggedLines = output.split(separator: "\n").filter { $0.hasPrefix(prefix) }

                // JIT compilation / symbol-resolution failure before running tests: fall back cleanly to AOT binary.
                if status != 0,
                    taggedLines.isEmpty,
                    output.contains("Symbols not found") || output.contains("Program used external function")
                        || output.contains("JIT session error") || output.contains("LLVM ERROR:")
                        || output.contains("Cannot select") || output.contains("UNREACHABLE executed")
                        || output.contains("Assertion failed")
                {
                    return nil
                }

                // Parse all tests that completed before any crash.
                for line in taggedLines {
                    let parts = line.dropFirst(prefix.count).split(separator: " ", maxSplits: 3)
                    guard parts.count >= 3, let idx = Int(parts[0]), idx >= startSlot, idx < cases.count else {
                        continue
                    }
                    let item = cases[idx].item
                    let msgRaw =
                        parts.count >= 4 ? String(parts[3]).trimmingCharacters(in: .whitespacesAndNewlines) : ""
                    results[idx] = AlTestOutcome(
                        name: item.displayName,
                        passed: parts[1] == "PASS",
                        isSerialized: item.isSerialized,
                        isAsync: item.isAsync,
                        isThrows: item.isThrows,
                        durationMicros: UInt64(parts[2]) ?? 0,
                        failureMessage: msgRaw.isEmpty ? nil : msgRaw
                    )
                }

                if status == 0 && taggedLines.count == slice.count {
                    break
                }

                // A test crashed (or exited abruptly): the first slot without a sentinel line is the culprit!
                let crashedSlot = (startSlot ..< cases.count).first { results[$0] == nil } ?? startSlot
                let crashedItem = cases[crashedSlot].item
                let reason: String =
                    if status < 0 {
                        "crashed with \(signalDescription(-status))"
                    } else if status > 128 {
                        "crashed with \(signalDescription(status - 128))"
                    } else {
                        "exited abnormally (status \(status))"
                    }
                results[crashedSlot] = AlTestOutcome(
                    name: crashedItem.displayName,
                    passed: false,
                    isSerialized: crashedItem.isSerialized,
                    isAsync: crashedItem.isAsync,
                    isThrows: crashedItem.isThrows,
                    durationMicros: 0,
                    failureMessage: reason
                )
                startSlot = crashedSlot + 1
            }

            return cases.enumerated()
                .map { idx, entry in
                    results[idx]
                        ?? AlTestOutcome(
                            name: entry.item.displayName,
                            passed: false,
                            isSerialized: entry.item.isSerialized,
                            isAsync: entry.item.isAsync,
                            isThrows: entry.item.isThrows
                        )
                }
        }

        private static func runOrcSlice(
            lliPath: String,
            llvmIR: String,
            slice: [(origIndex: Int, item: FlattenedCase)],
            slotOffset: Int,
            sentinel: String
        ) -> (Int32, String)? {
            let needsPrintf = !llvmIR.contains("@printf(")
            let needsFflush = !llvmIR.contains("@fflush(")
            let hasFailureMsgFn = llvmIR.contains("define ptr @__al_test_failure_message()")
            let passText = "\n\(sentinel) %d PASS %llu\n"
            let failText = hasFailureMsgFn ? "\n\(sentinel) %d FAIL %llu %s\n" : "\n\(sentinel) %d FAIL %llu\n"
            let passBytes = passText.utf8.count + 1
            let failBytes = failText.utf8.count + 1
            let passIR = "\\0A\(sentinel) %d PASS %llu\\0A\\00"
            let failIR =
                hasFailureMsgFn ? "\\0A\(sentinel) %d FAIL %llu %s\\0A\\00" : "\\0A\(sentinel) %d FAIL %llu\\0A\\00"
            var harness = "\n@.al_orc_pass = private unnamed_addr constant [\(passBytes) x i8] c\"\(passIR)\"\n"
            harness += "@.al_orc_fail = private unnamed_addr constant [\(failBytes) x i8] c\"\(failIR)\"\n"
            if needsPrintf {
                harness += "declare i32 @printf(ptr, ...)\n"
            }
            if needsFflush {
                harness += "declare i32 @fflush(ptr)\n"
            }
            if !llvmIR.contains("@clock_gettime_nsec_np(") {
                harness += "declare i64 @clock_gettime_nsec_np(i32)\n"
            }
            harness += "\ndefine i32 @main() {\nentry:\n"
            for (localIdx, entry) in slice.enumerated() {
                let slotIdx = slotOffset + localIdx
                let i = entry.origIndex
                harness += "  %t0_\(i) = call i64 @clock_gettime_nsec_np(i32 6)\n"
                harness += "  %ok_\(i) = call zeroext i1 @__al_test_\(i)()\n"
                harness += "  %t1_\(i) = call i64 @clock_gettime_nsec_np(i32 6)\n"
                harness += "  %dt_\(i) = sub i64 %t1_\(i), %t0_\(i)\n"
                harness += "  %us_\(i) = udiv i64 %dt_\(i), 1000\n"
                if hasFailureMsgFn {
                    harness += "  %msg_\(i) = call ptr @__al_test_failure_message()\n"
                    harness += "  br i1 %ok_\(i), label %pass_\(i), label %fail_\(i)\n"
                    harness += "pass_\(i):\n"
                    harness +=
                        "  %_pp_\(i) = call i32 (ptr, ...) @printf(ptr @.al_orc_pass, i32 \(slotIdx), i64 %us_\(i))\n"
                    harness += "  br label %after_\(i)\n"
                    harness += "fail_\(i):\n"
                    harness +=
                        "  %_pf_\(i) = call i32 (ptr, ...) @printf(ptr @.al_orc_fail, i32 \(slotIdx), i64 %us_\(i), ptr %msg_\(i))\n"
                    harness += "  br label %after_\(i)\n"
                    harness += "after_\(i):\n"
                } else {
                    harness += "  %fmt_\(i) = select i1 %ok_\(i), ptr @.al_orc_pass, ptr @.al_orc_fail\n"
                    harness += "  %_p_\(i) = call i32 (ptr, ...) @printf(ptr %fmt_\(i), i32 \(slotIdx), i64 %us_\(i))\n"
                }
                harness += "  %_f_\(i) = call i32 @fflush(ptr null)\n"
            }
            harness += "  ret i32 0\n}\n"

            let tmpFile = FileManager.default.temporaryDirectory
                .appendingPathComponent("al-orc-\(UUID().uuidString).ll").path
            defer { try? FileManager.default.removeItem(atPath: tmpFile) }
            do {
                try (llvmIR + harness).write(toFile: tmpFile, atomically: true, encoding: .utf8)
            } catch {
                return nil
            }
            return LinkerDriver.runTool(lliPath, ["--jit-kind=orc", tmpFile])
        }
    #endif

    static func testBinCacheDir() -> String {
        if let env = ProcessInfo.processInfo.environment["AL_TEST_BIN_CACHE"], !env.isEmpty {
            return env
        }
        return "\(FileManager.default.homeDirectoryForCurrentUser.path)/.cache/al/test-bins"
    }

    static func sidecarPath(for binPath: String) -> String {
        "\(binPath).sha256"
    }

    /// Returns `true` iff `path` is a symlink (`lstat`), refusing to traverse symlinked cache targets.
    static func isSymbolicLink(atPath path: String) -> Bool {
        var st = stat()
        guard lstat(path, &st) == 0 else { return false }
        return (st.st_mode & S_IFMT) == S_IFLNK
    }

    /// Returns `true` iff `path` exists as a regular non-symlink file owned by the current user.
    private static func isRegularOwnedFile(atPath path: String) -> Bool {
        var st = stat()
        guard lstat(path, &st) == 0 else { return false }
        return (st.st_mode & S_IFMT) == S_IFREG && st.st_uid == geteuid()
    }

    /// Verifies that `cacheDir` is not a symlink and that `cachedBin` + `<cachedBin>.sha256` are regular
    /// user-owned files whose authenticated digest `SHA-256(suiteDigest || 0x00 || binaryBytes)` matches
    /// in constant time. Rejects tampered, unsigned, or symlinked cache entries before `exec`.
    static func verifyCachedBinary(cacheDir: String, binPath: String, suiteDigest: String) -> Bool {
        guard !isSymbolicLink(atPath: cacheDir),
            isRegularOwnedFile(atPath: binPath),
            FileManager.default.isExecutableFile(atPath: binPath)
        else { return false }
        let sidecar = sidecarPath(for: binPath)
        guard isRegularOwnedFile(atPath: sidecar),
            let expectedHex = try? String(contentsOfFile: sidecar, encoding: .utf8)
                .trimmingCharacters(in: .whitespacesAndNewlines),
            expectedHex.utf8.count == 64,
            let binBytes = try? Data(contentsOf: URL(fileURLWithPath: binPath))
        else { return false }
        let actualHex = computeAuthenticatedBinaryDigest(suiteDigest: suiteDigest, binaryBytes: binBytes)
        return constantTimeEqualHex(expectedHex, actualHex)
    }

    /// Removes a cached runner binary and its `.sha256` sidecar (never following symlinks).
    static func removeCachedBinary(atPath binPath: String) {
        let fm = FileManager.default
        try? fm.removeItem(atPath: binPath)
        try? fm.removeItem(atPath: sidecarPath(for: binPath))
    }

    static func persistToCache(srcBin: String, cacheDir: String, dstBin: String, suiteDigest: String) -> Bool {
        let fm = FileManager.default
        guard !isSymbolicLink(atPath: cacheDir),
            !isSymbolicLink(atPath: dstBin),
            !isSymbolicLink(atPath: sidecarPath(for: dstBin))
        else { return false }
        do {
            try fm.createDirectory(
                atPath: cacheDir,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cacheDir)
            guard !isSymbolicLink(atPath: cacheDir) else { return false }

            let binBytes = try Data(contentsOf: URL(fileURLWithPath: srcBin))
            let digestHex = computeAuthenticatedBinaryDigest(suiteDigest: suiteDigest, binaryBytes: binBytes)

            let stageBin = "\(dstBin).tmp.\(UUID().uuidString)"
            let stageSidecar = "\(sidecarPath(for: dstBin)).tmp.\(UUID().uuidString)"
            defer {
                try? fm.removeItem(atPath: stageBin)
                try? fm.removeItem(atPath: stageSidecar)
            }
            try fm.copyItem(atPath: srcBin, toPath: stageBin)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: stageBin)
            try (digestHex + "\n").write(toFile: stageSidecar, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: stageSidecar)

            // Replace stale/unverified entries atomically without following symlinks.
            if fm.fileExists(atPath: dstBin) || isSymbolicLink(atPath: dstBin) {
                guard !isSymbolicLink(atPath: dstBin) else { return false }
                try fm.removeItem(atPath: dstBin)
            }
            if fm.fileExists(atPath: sidecarPath(for: dstBin)) || isSymbolicLink(atPath: sidecarPath(for: dstBin)) {
                guard !isSymbolicLink(atPath: sidecarPath(for: dstBin)) else { return false }
                try fm.removeItem(atPath: sidecarPath(for: dstBin))
            }
            try fm.moveItem(atPath: stageBin, toPath: dstBin)
            try fm.moveItem(atPath: stageSidecar, toPath: sidecarPath(for: dstBin))
            pruneTestBinCache(cacheDir: cacheDir)
            return verifyCachedBinary(cacheDir: cacheDir, binPath: dstBin, suiteDigest: suiteDigest)
        } catch {
            return false
        }
    }

    private static func pruneTestBinCache(cacheDir: String) {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(atPath: cacheDir) else { return }
        let dated: [(path: String, mtime: Date)] = entries.compactMap { name in
            guard name.hasPrefix("al-test-"), !name.contains(".tmp."), !name.hasSuffix(".sha256") else { return nil }
            let full = "\(cacheDir)/\(name)"
            let mtime = (try? fm.attributesOfItem(atPath: full))?[.modificationDate] as? Date ?? .distantPast
            return (full, mtime)
        }
        let sorted = dated.sorted { $0.mtime < $1.mtime }
        let excess = sorted.count - maxCachedTestBinaries
        if excess > 0 {
            for item in sorted.prefix(excess) {
                removeCachedBinary(atPath: item.path)
            }
        }
        // Also prune orphaned `.sha256` sidecars whose binary was already removed.
        for name in entries where name.hasPrefix("al-test-") && name.hasSuffix(".sha256") && !name.contains(".tmp.") {
            let binName = String(name.dropLast(".sha256".count))
            let binFull = "\(cacheDir)/\(binName)"
            if !fm.fileExists(atPath: binFull) {
                try? fm.removeItem(atPath: "\(cacheDir)/\(name)")
            }
        }
    }

    /// FIPS 180-4 SHA-256 suite fingerprint over domain-separated `(llvmIR, driverC)` bytes.
    static func computeSuiteDigest(llvmIR: String, driverC: String) -> String {
        var payload = Data()
        payload.reserveCapacity(llvmIR.utf8.count + driverC.utf8.count + 32)
        payload.append(contentsOf: "al-test-suite-v2\0".utf8)
        payload.append(contentsOf: "\(llvmIR.utf8.count):".utf8)
        payload.append(contentsOf: llvmIR.utf8)
        payload.append(0)
        payload.append(contentsOf: "\(driverC.utf8.count):".utf8)
        payload.append(contentsOf: driverC.utf8)
        return sha256Hex(payload)
    }

    static func computeAuthenticatedBinaryDigest(suiteDigest: String, binaryBytes: Data) -> String {
        var payload = Data()
        payload.reserveCapacity(suiteDigest.utf8.count + binaryBytes.count + 24)
        payload.append(contentsOf: "al-test-bin-v2\0".utf8)
        payload.append(contentsOf: suiteDigest.utf8)
        payload.append(0)
        payload.append(binaryBytes)
        return sha256Hex(payload)
    }

    private static func constantTimeEqualHex(_ a: String, _ b: String) -> Bool {
        let aBytes = Array(a.utf8)
        let bBytes = Array(b.utf8)
        guard aBytes.count == bBytes.count else { return false }
        var diff: UInt8 = 0
        for i in 0 ..< aBytes.count {
            diff |= aBytes[i] ^ bBytes[i]
        }
        return diff == 0
    }

    static func sha256Hex(_ data: Data) -> String {
        #if canImport(CryptoKit)
            let digest = SHA256.hash(data: data)
            return digest.map { String(format: "%02x", $0) }.joined()
        #else
            return pureSwiftSHA256Hex(data)
        #endif
    }

    #if !canImport(CryptoKit)
        /// Portable FIPS 180-4 SHA-256 fallback for Linux builds where Apple CryptoKit is absent.
        private static func pureSwiftSHA256Hex(_ data: Data) -> String {
            let k: [UInt32] = [
                0x428a_2f98, 0x7137_4491, 0xb5c0_fbcf, 0xe9b5_dba5, 0x3956_c25b, 0x59f1_11f1, 0x923f_82a4, 0xab1c_5ed5,
                0xd807_aa98, 0x1283_5b01, 0x2431_85be, 0x550c_7dc3, 0x72be_5d74, 0x80de_b1fe, 0x9bdc_06a7, 0xc19b_f174,
                0xe49b_69c1, 0xefbe_4786, 0x0fc1_9dc6, 0x240c_a1cc, 0x2de9_2c6f, 0x4a74_84aa, 0x5cb0_a9dc, 0x76f9_88da,
                0x983e_5152, 0xa831_c66d, 0xb003_27c8, 0xbf59_7fc7, 0xc6e0_0bf3, 0xd5a7_9147, 0x06ca_6351, 0x1429_2967,
                0x27b7_0a85, 0x2e1b_2138, 0x4d2c_6dfc, 0x5338_0d13, 0x650a_7354, 0x766a_0abb, 0x81c2_c92e, 0x9272_2c85,
                0xa2bf_e8a1, 0xa81a_664b, 0xc24b_8b70, 0xc76c_51a3, 0xd192_e819, 0xd699_0624, 0xf40e_3585, 0x106a_a070,
                0x19a4_c116, 0x1e37_6c08, 0x2748_774c, 0x34b0_bcb5, 0x391c_0cb3, 0x4ed8_aa4a, 0x5b9c_ca4f, 0x682e_6ff3,
                0x748f_82ee, 0x78a5_636f, 0x84c8_7814, 0x8cc7_0208, 0x90be_fffa, 0xa450_6ceb, 0xbef9_a3f7, 0xc671_78f2
            ]
            var h: [UInt32] = [
                0x6a09_e667, 0xbb67_ae85, 0x3c6e_f372, 0xa54f_f53a,
                0x510e_527f, 0x9b05_688c, 0x1f83_d9ab, 0x5be0_cd19
            ]
            var bytes = [UInt8](data)
            let bitLen = UInt64(bytes.count) &* 8
            bytes.append(0x80)
            while (bytes.count % 64) != 56 { bytes.append(0) }
            for shift in stride(from: 56, through: 0, by: -8) { bytes.append(UInt8((bitLen >> shift) & 0xFF)) }
            func rotr(_ x: UInt32, _ n: UInt32) -> UInt32 { (x >> n) | (x << (32 - n)) }
            var w = [UInt32](repeating: 0, count: 64)
            for chunkStart in stride(from: 0, to: bytes.count, by: 64) {
                for i in 0 ..< 16 {
                    let j = chunkStart + i * 4
                    w[i] =
                        (UInt32(bytes[j]) << 24) | (UInt32(bytes[j + 1]) << 16)
                        | (UInt32(bytes[j + 2]) << 8) | UInt32(bytes[j + 3])
                }
                for i in 16 ..< 64 {
                    let s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3)
                    let s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10)
                    w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
                }
                var (a, b, c, d, e, f, g, hh) = (h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7])
                for i in 0 ..< 64 {
                    let s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)
                    let ch = (e & f) ^ ((~e) & g)
                    let t1 = hh &+ s1 &+ ch &+ k[i] &+ w[i]
                    let s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)
                    let maj = (a & b) ^ (a & c) ^ (b & c)
                    let t2 = s0 &+ maj
                    (hh, g, f, e, d, c, b, a) = (g, f, e, d &+ t1, c, b, a, t1 &+ t2)
                }
                h[0] &+= a
                h[1] &+= b
                h[2] &+= c
                h[3] &+= d
                h[4] &+= e
                h[5] &+= f
                h[6] &+= g
                h[7] &+= hh
            }
            return h.map { String(format: "%08x", $0) }.joined()
        }
    #endif
}
