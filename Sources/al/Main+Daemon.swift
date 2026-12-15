internal import AlPackage
internal import AlVerify
internal import Foundation

extension AlCLI {
    /// Resident Salsa-style incremental compiler daemon (`al daemon <file_or_dir> [--once]`).
    ///
    /// Keeps `IncrementalQueryDB` and `ProofCache` warm in RAM so edits re-check and re-verify
    /// with proof-aware early cutoff in sub-millisecond to low-millisecond latency.
    static func runDaemonCommand(_ args: [String]) {
        guard let target = args.first else {
            writeStderr("usage: al daemon <file_or_dir> [--once] [--poll-ms <ms>]\n")
            exit(1)
        }
        let runOnce = args.contains("--once")
        let pollMs = Int(optionValue(args, flag: "--poll-ms") ?? "100") ?? 100
        let proofCachePath = resolveProofCachePath()
        ProofCache.shared.load(fromPath: proofCachePath)
        defer {
            if ProofCache.shared.stats.misses > 0 {
                try? ProofCache.shared.save(toPath: proofCachePath)
            }
        }

        let isDir = isDirectoryPath(target)
        let roots = isDir ? [target] : [(target as NSString).deletingLastPathComponent]
        let db = IncrementalQueryDB(searchRoots: roots)
        var lastMtimes: [String: Date] = [:]

        func scanPass(initial: Bool) -> Bool {
            let paths = isDir ? collectAlFiles(in: target) : [target]
            var anyError = false
            for path in paths {
                let mtime = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
                if !initial, let mtime, lastMtimes[path] == mtime { continue }
                if let mtime { lastMtimes[path] = mtime }
                guard let src = try? String(contentsOfFile: path, encoding: .utf8) else { continue }
                let st = db.query(path: path, source: src)
                let tag = st.cacheHit ? "HIT" : (st.earlyCutoff ? "CUTOFF" : (st.allProven ? "PROVEN" : "FAIL"))
                print(
                    "[al daemon] rev=\(st.revision) [\(tag)] \(path) (\(st.obligationsChecked) obs, \(st.elapsedMicros) us)"
                )
                if !st.valid || !st.allProven {
                    anyError = true
                    for d in st.diagnostics { writeStderr("  error: \(d)\n") }
                }
            }
            if ProofCache.shared.stats.misses > 0 {
                try? ProofCache.shared.save(toPath: proofCachePath)
            }
            return !anyError
        }

        let ok = scanPass(initial: true)
        if runOnce {
            if !ok { exit(1) }
            return
        }
        print(
            "[al daemon] watching '\(target)' via AemiIO FileWatcher/KqueueWatcher (0% idle CPU, hot IncrementalQueryDB + ProofCache, Ctrl-C to stop)..."
        )
        _ = pollMs
        KernelFileWatcher.watchBlocking(path: target) {
            _ = scanPass(initial: false)
        }
    }

    private static func isDirectoryPath(_ path: String) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }
}
