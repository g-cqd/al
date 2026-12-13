public import AlEmitArm64
internal import AlEmitObject
internal import Foundation

public struct LinkError: Error, Sendable, Equatable {
    public let message: String
    public init(_ message: String) { self.message = message }
}

/// Native object linker, ThinLTO release driver & static archive driver for `al`.
///
/// Supports two distinct compilation lanes without compromising release binary quality:
/// - **Dev / Test (`-O0`)**: prefers fast Apple `/usr/bin/clang` (`~45 ms` vs `~81 ms` Homebrew)
///   and caches macOS SDK path once per process (eliminating per-link `xcrun` spawns).
/// - **Release (`-O3` / ThinLTO)**: prefers LLVM 23 `clang` with incremental ThinLTO caching
///   (`-flto=thin` + `-cache_path_lto` on Apple `ld_prime`, `--thinlto-cache-dir` on Linux `wild`/`mold`/`lld`).
public enum LinkerDriver {
    private static let sdkLock = NSLock()
    private nonisolated(unsafe) static var cachedSDKPath: String?
    private nonisolated(unsafe) static var didResolveSDK = false

    /// Emits a Mach-O arm64 `.o` and packages it into a static library archive (`.a`) using `ar`.
    public static func buildStaticLibrary(
        _ module: Arm64Module,
        outputArchivePath: String
    ) throws(LinkError) {
        let tmpObj = outputArchivePath + ".tmp.o"
        defer { try? FileManager.default.removeItem(atPath: tmpObj) }

        do {
            try Data(MachOObjectEmitter.emit(module)).write(to: URL(fileURLWithPath: tmpObj))
        } catch {
            throw LinkError("failed writing object file: \(error)")
        }

        let (status, output) = runTool("/usr/bin/ar", ["rcs", outputArchivePath, tmpObj])
        guard status == 0 else {
            throw LinkError("ar failed (exit \(status)): \(output)")
        }
    }

    /// Resolves the best available release `clang` driver (preferring Homebrew LLVM 23 when installed
    /// so `al`'s Lane-2 release backend matches `rustc`'s LLVM 23 optimizer, falling back to `/usr/bin/clang`).
    public static func resolveClangPath() -> String {
        let candidates = [
            "/opt/homebrew/opt/llvm@23/bin/clang",
            "/opt/homebrew/opt/llvm/bin/clang",
            "/usr/bin/clang"
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        return "/usr/bin/clang"
    }

    /// Resolves the lowest-startup-latency `clang` driver for `-O0` dev/test builds.
    /// On macOS, `/usr/bin/clang` avoids Homebrew's 162 MB `libLLVM.dylib` dynamic load (`45 ms` vs `81 ms`).
    public static func resolveDevClangPath() -> String {
        #if os(macOS)
            if FileManager.default.isExecutableFile(atPath: "/usr/bin/clang") {
                return "/usr/bin/clang"
            }
        #endif
        return resolveClangPath()
    }

    /// Resolves LLVM `lli` (ORC JIT) when available for zero-link, zero-AMFI-scan in-memory test execution.
    public static func resolveLliPath() -> String? {
        let candidates = [
            "/opt/homebrew/opt/llvm@23/bin/lli",
            "/opt/homebrew/opt/llvm/bin/lli",
            "/usr/local/opt/llvm/bin/lli",
            "/usr/bin/lli"
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        return nil
    }

    /// Resolves the fastest available native linker on Linux (`wild` -> `mold` -> `lld`).
    public static func resolveFastLinuxLinker() -> String? {
        #if os(Linux)
            for name in ["wild", "mold", "lld"] {
                for dir in ["/usr/local/bin", "/usr/bin"] {
                    let path = "\(dir)/\(name == "lld" ? "ld.lld" : name)"
                    if FileManager.default.isExecutableFile(atPath: path) { return name }
                }
            }
        #endif
        return nil
    }

    /// Resolves and caches the macOS SDK path once per process (eliminating repeated `xcrun` spawns).
    public static func resolveMacOSSDKPath() -> String? {
        #if os(macOS)
            sdkLock.lock()
            defer { sdkLock.unlock() }
            if didResolveSDK { return cachedSDKPath }
            didResolveSDK = true
            if let envSDK = ProcessInfo.processInfo.environment["SDKROOT"], !envSDK.isEmpty,
                FileManager.default.fileExists(atPath: envSDK)
            {
                cachedSDKPath = envSDK
                return envSDK
            }
            let (status, out) = runTool("/usr/bin/xcrun", ["--show-sdk-path"])
            let sdk = out.trimmingCharacters(in: .whitespacesAndNewlines)
            if status == 0, !sdk.isEmpty {
                cachedSDKPath = sdk
                return sdk
            }
        #endif
        return nil
    }

    /// Directly links precompiled native `.o` / `.a` files via raw `/usr/bin/ld` (`ld_prime`) on macOS,
    /// bypassing the `clang` driver wrapper overhead (`~11 ms` faster per link).
    public static func linkObjectsDirect(
        objectPaths: [String],
        outputPath: String,
        frameworks: [String] = []
    ) throws(LinkError) {
        #if os(macOS)
            guard let sdk = resolveMacOSSDKPath() else {
                try linkExecutable(inputs: objectPaths, outputPath: outputPath, optimization: "-O0")
                return
            }
            var args = [
                "-arch", "arm64",
                "-platform_version", "macos", "14.0.0", "14.0.0",
                "-syslibroot", sdk,
                "-lSystem"
            ]
            for fw in frameworks {
                args.append(contentsOf: ["-framework", fw])
            }
            args.append(contentsOf: objectPaths)
            args.append(contentsOf: ["-o", outputPath])
            let (status, output) = runTool("/usr/bin/ld", args)
            guard status == 0 else {
                throw LinkError("ld_prime failed (exit \(status)): \(output)")
            }
        #else
            try linkExecutable(inputs: objectPaths, outputPath: outputPath, optimization: "-O0")
        #endif
    }

    /// Links one or more `.o` / `.a` / `.ll` / `.c` inputs into a standalone native executable.
    ///
    /// - Parameters:
    ///   - inputs: Object, archive, LLVM IR, or C source paths to link.
    ///   - outputPath: Destination executable path.
    ///   - optimization: `-O0` (dev/fast lane), `-O2`, or `-O3` (peak release lane).
    ///   - thinLTO: Enables `-flto=thin` with an incremental linker cache (`-cache_path_lto` / `--thinlto-cache-dir`).
    ///   - thinLTOCacheDir: Optional override directory for incremental ThinLTO cache entries.
    /// - Throws: ``LinkError`` if invoking the compiler or linker fails.
    public static func linkExecutable(
        inputs: [String],
        outputPath: String,
        optimization: String = "-O3",
        thinLTO: Bool = false,
        thinLTOCacheDir: String? = nil
    ) throws(LinkError) {
        let isDevFast = (optimization == "-O0" && !thinLTO)
        let clang = isDevFast ? resolveDevClangPath() : resolveClangPath()
        var extraFlags: [String] = []
        let needsMetal = inputs.contains { path in
            path.hasSuffix(".ll")
                && ((try? String(contentsOfFile: path, encoding: .utf8))?.contains("@MTLCreateSystemDefaultDevice")
                    == true)
        }
        #if os(macOS)
            if needsMetal {
                extraFlags.append(contentsOf: ["-framework", "Metal", "-framework", "Foundation", "-lobjc"])
            }
            if thinLTO {
                let cacheDir = thinLTOCacheDir ?? defaultThinLTOCacheDir()
                try? FileManager.default.createDirectory(atPath: cacheDir, withIntermediateDirectories: true)
                extraFlags.append(contentsOf: ["-flto=thin", "-Wl,-cache_path_lto,\(cacheDir)"])
            }
        #endif
        #if os(Linux)
            extraFlags.append(contentsOf: ["-lm", "-lpthread"])
            if let fastLD = resolveFastLinuxLinker() {
                extraFlags.append("-fuse-ld=\(fastLD)")
            }
            if thinLTO {
                let cacheDir = thinLTOCacheDir ?? defaultThinLTOCacheDir()
                try? FileManager.default.createDirectory(atPath: cacheDir, withIntermediateDirectories: true)
                extraFlags.append(contentsOf: ["-flto=thin", "-Wl,--thinlto-cache-dir=\(cacheDir)"])
            }
        #endif
        if clang != "/usr/bin/clang", let sdk = resolveMacOSSDKPath() {
            extraFlags.append(contentsOf: ["-isysroot", sdk])
        }
        if inputs.contains(where: { $0.hasSuffix(".ll") }) {
            extraFlags.append("-Wno-override-module")
        }
        let (status, output) = runTool(clang, [optimization] + inputs + extraFlags + ["-o", outputPath])
        guard status == 0 else {
            throw LinkError("linker failed (exit \(status)): \(output)")
        }
    }

    private static func defaultThinLTOCacheDir() -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return "\(home)/.cache/al/thinlto"
    }

    internal static func runTool(_ path: String, _ args: [String]) -> (Int32, String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = args
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        do {
            try proc.run()
            // Drain pipe BEFORE waitUntilExit to avoid 64 KB pipe-buffer deadlocks on verbose output.
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            return (proc.terminationStatus, String(decoding: data, as: UTF8.self))
        } catch {
            return (1, String(describing: error))
        }
    }
}
