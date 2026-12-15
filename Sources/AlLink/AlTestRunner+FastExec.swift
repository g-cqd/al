internal import AlParse
internal import Foundation

extension AlTestRunner {
    private static let maxCachedTestBinaries = 64

    #if os(macOS)
        /// Appends a pure-LLVM `@main` harness calling each `zeroext i1 @__al_test_<i>()` and runs via `lli --jit-kind=orc`.
        /// Returns `nil` if ORC JIT cannot resolve an external symbol (caller seamlessly falls back to AOT binary).
        static func tryRunViaOrcJIT(
            lliPath: String,
            llvmIR: String,
            cases: [(origIndex: Int, item: FlattenedCase)],
            sentinel: String
        ) -> String? {
            guard !llvmIR.contains("define i32 @main("),
                !llvmIR.contains("define void @main(")
            else { return nil }

            let needsPrintf = !llvmIR.contains("@printf(")
            let passText = "\n\(sentinel) %d PASS %llu\n"
            let failText = "\n\(sentinel) %d FAIL %llu\n"
            let passBytes = passText.utf8.count + 1
            let failBytes = failText.utf8.count + 1
            let passIR = "\\0A\(sentinel) %d PASS %llu\\0A\\00"
            let failIR = "\\0A\(sentinel) %d FAIL %llu\\0A\\00"
            var harness = "\n@.al_orc_pass = private unnamed_addr constant [\(passBytes) x i8] c\"\(passIR)\"\n"
            harness += "@.al_orc_fail = private unnamed_addr constant [\(failBytes) x i8] c\"\(failIR)\"\n"
            if needsPrintf {
                harness += "declare i32 @printf(ptr, ...)\n"
            }
            if !llvmIR.contains("@clock_gettime_nsec_np(") {
                harness += "declare i64 @clock_gettime_nsec_np(i32)\n"
            }
            harness += "\ndefine i32 @main() {\nentry:\n"
            for (slotIdx, entry) in cases.enumerated() {
                let i = entry.origIndex
                harness += "  %t0_\(i) = call i64 @clock_gettime_nsec_np(i32 6)\n"
                harness += "  %ok_\(i) = call zeroext i1 @__al_test_\(i)()\n"
                harness += "  %t1_\(i) = call i64 @clock_gettime_nsec_np(i32 6)\n"
                harness += "  %dt_\(i) = sub i64 %t1_\(i), %t0_\(i)\n"
                harness += "  %us_\(i) = udiv i64 %dt_\(i), 1000\n"
                harness += "  %fmt_\(i) = select i1 %ok_\(i), ptr @.al_orc_pass, ptr @.al_orc_fail\n"
                harness += "  %_p_\(i) = call i32 (ptr, ...) @printf(ptr %fmt_\(i), i32 \(slotIdx), i64 %us_\(i))\n"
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
            let (status, output) = LinkerDriver.runTool(lliPath, ["--jit-kind=orc", tmpFile])
            guard status == 0 else { return nil }
            let prefix = "\(sentinel) "
            let taggedLines = output.split(separator: "\n").filter { $0.hasPrefix(prefix) }
            guard taggedLines.count == cases.count else { return nil }
            return output
        }
    #endif

    static func testBinCacheDir() -> String {
        if let env = ProcessInfo.processInfo.environment["AL_TEST_BIN_CACHE"], !env.isEmpty {
            return env
        }
        return "\(FileManager.default.homeDirectoryForCurrentUser.path)/.cache/al/test-bins"
    }

    static func persistToCache(srcBin: String, cacheDir: String, dstBin: String) -> Bool {
        let fm = FileManager.default
        do {
            try fm.createDirectory(atPath: cacheDir, withIntermediateDirectories: true)
            let stagePath = "\(dstBin).tmp.\(UUID().uuidString)"
            try fm.copyItem(atPath: srcBin, toPath: stagePath)
            if fm.fileExists(atPath: dstBin) {
                try? fm.removeItem(atPath: stagePath)
            } else {
                try fm.moveItem(atPath: stagePath, toPath: dstBin)
            }
            pruneTestBinCache(cacheDir: cacheDir)
            return fm.isExecutableFile(atPath: dstBin)
        } catch {
            return false
        }
    }

    private static func pruneTestBinCache(cacheDir: String) {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(atPath: cacheDir),
            entries.count > maxCachedTestBinaries
        else { return }
        let dated: [(path: String, mtime: Date)] = entries.compactMap { name in
            guard name.hasPrefix("al-test-"), !name.contains(".tmp.") else { return nil }
            let full = "\(cacheDir)/\(name)"
            let mtime = (try? fm.attributesOfItem(atPath: full))?[.modificationDate] as? Date ?? .distantPast
            return (full, mtime)
        }
        let sorted = dated.sorted { $0.mtime < $1.mtime }
        let excess = sorted.count - maxCachedTestBinaries
        guard excess > 0 else { return }
        for item in sorted.prefix(excess) {
            try? fm.removeItem(atPath: item.path)
        }
    }

    /// 128-bit dual-seed FNV-1a + length fingerprint for test binary caching (collision-free across suites).
    static func computeSuiteDigest(llvmIR: String, driverC: String) -> String {
        var h1: UInt64 = 14_695_981_039_346_656_037
        var h2: UInt64 = 0x9E37_79B9_7F4A_7C15
        for b in llvmIR.utf8 {
            h1 = (h1 ^ UInt64(b)) &* 1_099_511_628_211
            h2 = (h2 ^ UInt64(b)) &* 0x1000_0000_1B3 ^ (h2 >> 29)
        }
        h1 ^= 0xFF
        h2 ^= 0xAA
        for b in driverC.utf8 {
            h1 = (h1 ^ UInt64(b)) &* 1_099_511_628_211
            h2 = (h2 ^ UInt64(b)) &* 0x1000_0000_1B3 ^ (h2 >> 29)
        }
        return String(format: "%016llx%016llx_%x", h1, h2, llvmIR.utf8.count ^ driverC.utf8.count)
    }
}
