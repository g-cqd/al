public import AlParse
internal import Foundation
internal import Synchronization

#if canImport(Darwin)
    internal import Darwin
#elseif canImport(Glibc)
    internal import Glibc
#endif

extension ModuleLoader {
    private struct FileStamp: Equatable, Sendable {
        let mtimeSec: Int
        let mtimeNsec: Int
        let size: Int64
    }

    private struct CachedEntry: Sendable {
        let stamp: FileStamp
        let canonicalPath: String
        let source: String
        let parsed: ModuleFile
    }

    private struct ParseCacheState: Sendable {
        var entries: [String: CachedEntry] = [:]
        var hits: Int = 0
        var misses: Int = 0
    }

    private static let maxCachedFiles = 512
    private static let parseCache = Mutex<ParseCacheState>(ParseCacheState())

    /// Returns cumulative `(hits, misses)` counters for the stat-keyed parsed-module cache.
    public static func parseCacheStats() -> (hits: Int, misses: Int) {
        parseCache.withLock { ($0.hits, $0.misses) }
    }

    /// Loads and parses an `.al` file, reusing a stat-verified cached `ModuleFile` when
    /// `(canonicalPath, mtime, fileSize)` matches unchanged disk contents.
    static func loadParsedFile(at path: String) -> (canonicalPath: String, source: String, parsed: ModuleFile)? {
        guard let stamp = fileStamp(at: path) else { return nil }
        if let hit = parseCache.withLock({ state -> (String, String, ModuleFile)? in
            guard let entry = state.entries[path], entry.stamp == stamp else { return nil }
            state.hits += 1
            return (entry.canonicalPath, entry.source, entry.parsed)
        }) {
            return hit
        }
        guard let src = try? String(contentsOfFile: path, encoding: .utf8),
            let parsed = try? Parser.parse(src)
        else { return nil }
        let canonicalPath = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        let entry = CachedEntry(stamp: stamp, canonicalPath: canonicalPath, source: src, parsed: parsed)
        parseCache.withLock { state in
            state.misses += 1
            if state.entries.count >= maxCachedFiles { state.entries.removeAll(keepingCapacity: true) }
            state.entries[path] = entry
        }
        return (canonicalPath, src, parsed)
    }

    private static func fileStamp(at path: String) -> FileStamp? {
        var st = stat()
        guard stat(path, &st) == 0 else { return nil }
        #if canImport(Darwin)
            let sec = st.st_mtimespec.tv_sec
            let nsec = st.st_mtimespec.tv_nsec
        #else
            let sec = st.st_mtim.tv_sec
            let nsec = st.st_mtim.tv_nsec
        #endif
        return FileStamp(mtimeSec: sec, mtimeNsec: nsec, size: Int64(st.st_size))
    }
}
