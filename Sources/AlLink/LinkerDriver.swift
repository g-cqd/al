public import AlParse
internal import AlProcess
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

    /// Compiles `llvmIR` to a native `.o` and packages it into a static library archive (`.a`) using `ar`.
    public static func buildStaticLibrary(
        llvmIR: String,
        outputArchivePath: String,
        optimization: String = "-O3"
    ) throws(LinkError) {
        let tmpObj = outputArchivePath + ".tmp.o"
        defer { try? FileManager.default.removeItem(atPath: tmpObj) }

        try InProcessLLVM.compile(llvmIR: llvmIR, outputPath: tmpObj, optimization: optimization, emitKind: .objectFile)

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
            "/usr/bin/clang-20",
            "/usr/bin/clang-19",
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
    /// When `sanitizeThread` is enabled, delegates to `linkExecutable` so the ThreadSanitizer runtime
    /// (`libclang_rt.tsan_osx_dynamic.dylib` / `libtsan`) and rpaths are linked automatically.
    public static func linkObjectsDirect(
        objectPaths: [String],
        outputPath: String,
        frameworks: [String] = [],
        minimumOS: TargetFacts.OSVersion? = nil,
        sanitizeThread: Bool = false
    ) throws(LinkError) {
        if sanitizeThread {
            try linkExecutable(
                inputs: objectPaths,
                outputPath: outputPath,
                optimization: "-O0",
                minimumOS: minimumOS,
                sanitizeThread: true
            )
            return
        }
        #if os(macOS)
            guard let sdk = resolveMacOSSDKPath() else {
                try linkExecutable(
                    inputs: objectPaths,
                    outputPath: outputPath,
                    optimization: "-O0",
                    minimumOS: minimumOS
                )
                return
            }
            let minVer = (minimumOS ?? TargetFacts.defaultMinimumOS(for: .macOS)).description
            var args = [
                "-arch", "arm64",
                "-platform_version", "macos", minVer, minVer,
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
            try linkExecutable(
                inputs: objectPaths,
                outputPath: outputPath,
                optimization: "-O0",
                minimumOS: minimumOS
            )
        #endif
    }

    private static func effectiveLinuxOpt(_ optimization: String, inputs: [String]) -> String {
        #if os(Linux) && arch(x86_64)
            guard optimization == "-O0" else { return optimization }
            let hasSLH = inputs.contains { path in
                guard path.hasSuffix(".ll"), let text = try? String(contentsOfFile: path, encoding: .utf8) else {
                    return false
                }
                return text.contains("speculative_load_hardening")
            }
            return hasSLH ? "-O1" : optimization
        #else
            return optimization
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
    ///   - minimumOS: Optional minimum deployment version override (defaults to `TargetFacts.defaultMinimumOS`).
    ///   - sanitizeThread: Enables ThreadSanitizer instrumentation & runtime linking (`-fsanitize=thread`).
    /// - Throws: ``LinkError`` if invoking the compiler or linker fails.
    public static func linkExecutable(
        inputs: [String],
        outputPath: String,
        optimization: String = "-O3",
        thinLTO: Bool = false,
        thinLTOCacheDir: String? = nil,
        minimumOS: TargetFacts.OSVersion? = nil,
        sanitizeThread: Bool = false
    ) throws(LinkError) {
        let effectiveOpt = effectiveLinuxOpt(optimization, inputs: inputs)
        let isDevFast = (effectiveOpt == "-O0" && !thinLTO)
        let clang = isDevFast ? resolveDevClangPath() : resolveClangPath()
        var extraFlags: [String] = []
        if sanitizeThread {
            extraFlags.append("-fsanitize=thread")
        }
        let needsObjC = inputs.contains { path in
            guard path.hasSuffix(".ll"), let text = try? String(contentsOfFile: path, encoding: .utf8) else {
                return false
            }
            return text.contains("@MTLCreateSystemDefaultDevice") || text.contains("@objc_msgSend")
        }
        let needsAppKit = inputs.contains { path in
            guard path.hasSuffix(".ll"), let text = try? String(contentsOfFile: path, encoding: .utf8) else {
                return false
            }
            return text.contains("AppKit") || text.contains("NSApplication") || text.contains("CAMetalLayer")
        }
        #if os(macOS)
            let minVer = (minimumOS ?? TargetFacts.defaultMinimumOS(for: .macOS)).description
            extraFlags.append("-mmacosx-version-min=\(minVer)")
            if needsObjC {
                extraFlags.append(contentsOf: ["-framework", "Metal", "-framework", "Foundation", "-lobjc"])
            }
            if needsAppKit {
                extraFlags.append(contentsOf: ["-framework", "QuartzCore", "-framework", "AppKit"])
            }
            if thinLTO {
                let cacheDir = thinLTOCacheDir ?? defaultThinLTOCacheDir()
                try? FileManager.default.createDirectory(atPath: cacheDir, withIntermediateDirectories: true)
                extraFlags.append(contentsOf: ["-flto=thin", "-Wl,-cache_path_lto,\(cacheDir)"])
            }
        #endif
        #if os(Linux)
            extraFlags.append(contentsOf: ["-lm", "-lpthread"])
            if hasLinuxCompilerRTBuiltins(clang: clang) {
                extraFlags.append(contentsOf: ["--rtlib=compiler-rt", "--unwindlib=libgcc"])
            }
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
        if !isDevFast {
            let envCPU = ProcessInfo.processInfo.environment["AL_TARGET_CPU"]
            #if arch(arm64) && os(macOS)
                let cpuFlag = envCPU == "portable" ? "apple-m1" : (envCPU ?? "native")
                extraFlags.append("-mcpu=\(cpuFlag)")
            #elseif arch(x86_64)
                let cpuFlag = envCPU == "portable" ? "x86-64-v3" : (envCPU ?? "native")
                extraFlags.append("-march=\(cpuFlag)")
            #endif
        }
        let (status, output) = runTool(clang, [effectiveOpt] + inputs + extraFlags + ["-o", outputPath])
        guard status == 0 else {
            throw LinkError("linker failed (exit \(status)): \(output)")
        }
    }

    private static func hasLinuxCompilerRTBuiltins(clang: String) -> Bool {
        let (st, out) = runTool(clang, ["--rtlib=compiler-rt", "--print-libgcc-file-name"])
        guard st == 0 else { return false }
        let path = out.trimmingCharacters(in: .whitespacesAndNewlines)
        return !path.isEmpty && FileManager.default.fileExists(atPath: path)
    }

    private static func defaultThinLTOCacheDir() -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return "\(home)/.cache/al/thinlto"
    }

    public static func runTool(_ path: String, _ args: [String]) -> (Int32, String) {
        let out = AlProcess.run(path, args: args, captureStdout: true, captureStderr: true)
        return (out.status, out.combinedOutput)
    }
}
