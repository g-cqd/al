public import AlCheck
internal import AlEmitC
internal import AlEmitLLVM
public import AlParse
internal import AlProcess
internal import AlVerify
internal import Foundation

/// Errors thrown while generating SwiftPM packages or Apple XCFrameworks from `al`.
public struct SwiftBindgenError: Error, CustomStringConvertible, Sendable {
    public let message: String
    public var description: String { message }
    public init(_ message: String) { self.message = message }
}

/// Output summary of a Tier C pure-C11 SwiftPM package or Tier B Apple XCFramework build.
public struct SwiftPackageArtifact: Sendable, Equatable {
    public let outputDirectory: String
    public let swiftModuleName: String
    public let cModuleName: String
    public let slices: [String]
}

/// Orchestrates Tier C (pure-C11 source-only SwiftPM packages) and Tier B (multi-slice Apple XCFrameworks).
public enum SwiftPackageAndXCFramework {
    /// Generates a self-contained pure-C11 SwiftPM package that compiles natively inside Xcode
    /// for iOS, iOS Simulator, macOS, visionOS, watchOS, and tvOS with ZERO `al` binary needed.
    public static func generateTierCSwiftPackage(
        checked: CheckedModule,
        swiftModuleName: String,
        outputDir: String
    ) throws(SwiftBindgenError) -> SwiftPackageArtifact {
        if checked.readsTarget {
            throw SwiftBindgenError(
                "portable Tier C C11 Swift package cannot emit a module that reads 'Target' facts (checked for \(checked.target.displayLabel))"
            )
        }
        let fm = FileManager.default
        let cMod = "C\(swiftModuleName)ABI"
        let root = URL(fileURLWithPath: outputDir)
        let cInclude = root.appendingPathComponent("Sources/\(cMod)/include")
        let cSrcDir = root.appendingPathComponent("Sources/\(cMod)")
        let sSrcDir = root.appendingPathComponent("Sources/\(swiftModuleName)")

        do {
            try fm.createDirectory(at: cInclude, withIntermediateDirectories: true)
            try fm.createDirectory(at: sSrcDir, withIntermediateDirectories: true)

            let bundle = CEmitter.emitBundle([checked], headerName: "\(cMod).h")
            let header = SwiftBindgenHeader.generate(
                checked: checked,
                swiftModuleName: swiftModuleName,
                useCABIThunks: false
            )
            let swiftSrc = SwiftBindgenWrapper.generate(
                checked: checked,
                swiftModuleName: swiftModuleName,
                cModuleName: cMod,
                useCABIThunks: false
            )

            // Combine CEmitter bundle types + SwiftBindgen zeroize helper in header.
            let combinedHeader =
                bundle.header
                + "\nstatic inline void \(cMod)_zeroize(void *ptr, size_t len) {\n    volatile uint8_t *p = (volatile uint8_t *)ptr;\n    for (size_t i = 0; i < len; i++) { p[i] = 0; }\n}\n"
            try combinedHeader.write(
                to: cInclude.appendingPathComponent("\(cMod).h"),
                atomically: true,
                encoding: .utf8
            )
            try header.moduleMapSource.write(
                to: cInclude.appendingPathComponent("module.modulemap"),
                atomically: true,
                encoding: .utf8
            )
            try bundle.source.write(
                to: cSrcDir.appendingPathComponent("\(cMod).c"),
                atomically: true,
                encoding: .utf8
            )
            try swiftSrc.write(
                to: sSrcDir.appendingPathComponent("\(swiftModuleName).swift"),
                atomically: true,
                encoding: .utf8
            )

            let pkgSwift = """
                // swift-tools-version: 6.0
                import PackageDescription

                let package = Package(
                    name: "\(swiftModuleName)",
                    platforms: [.iOS(.v17), .macOS(.v14)],
                    products: [
                        .library(name: "\(swiftModuleName)", targets: ["\(swiftModuleName)"])
                    ],
                    targets: [
                        .target(name: "\(cMod)", publicHeadersPath: "include"),
                        .target(name: "\(swiftModuleName)", dependencies: ["\(cMod)"])
                    ]
                )
                """
            try pkgSwift.write(to: root.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)
        } catch {
            throw SwiftBindgenError("failed to write Tier C SwiftPM package: \(error)")
        }

        return SwiftPackageArtifact(
            outputDirectory: outputDir,
            swiftModuleName: swiftModuleName,
            cModuleName: cMod,
            slices: ["c11-universal"]
        )
    }

    /// Compiles a multi-slice Apple `.xcframework` (`macos-arm64`, `ios-arm64`, `ios-arm64-simulator`)
    /// with portable C11-ABI thunks (`al_cabi_*`), `module.modulemap`, idiomatic Swift 6 wrapper,
    /// and embedded `FormalSAT` proof receipts (`proof-manifest.json`).
    /// Per-slice target-checked XCFramework builder: re-checks `module` for each requested Apple slice
    /// (`macos`, `ios`, `ios-sim`) so modules reading `Target.os`/`Target.environment` emit the exact
    /// branch for each slice cleanly.
    public static func buildXCFramework(
        module: ModuleFile,
        swiftModuleName: String,
        outputPath: String,
        platforms: [String] = ["macos", "ios", "ios-sim"]
    ) throws(SwiftBindgenError) -> SwiftPackageArtifact {
        let hostChecked = Checker.check(module, target: .host)
        guard hostChecked.isValid else {
            throw SwiftBindgenError(
                "check failed: \(hostChecked.diagnostics.map(\.message).joined(separator: "; "))"
            )
        }
        return try buildXCFrameworkImpl(
            baseChecked: hostChecked,
            sourceModule: module,
            swiftModuleName: swiftModuleName,
            outputPath: outputPath,
            platforms: platforms
        )
    }

    public static func buildXCFramework(
        checked: CheckedModule,
        swiftModuleName: String,
        outputPath: String,
        platforms: [String] = ["macos", "ios", "ios-sim"]
    ) throws(SwiftBindgenError) -> SwiftPackageArtifact {
        try buildXCFrameworkImpl(
            baseChecked: checked,
            sourceModule: nil,
            swiftModuleName: swiftModuleName,
            outputPath: outputPath,
            platforms: platforms
        )
    }

    private static func buildXCFrameworkImpl(
        baseChecked checked: CheckedModule,
        sourceModule: ModuleFile?,
        swiftModuleName: String,
        outputPath: String,
        platforms: [String]
    ) throws(SwiftBindgenError) -> SwiftPackageArtifact {
        let fm = FileManager.default
        let workDir = fm.temporaryDirectory.appendingPathComponent("al-xcfw-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: workDir) }

        let header = SwiftBindgenHeader.generate(
            checked: checked,
            swiftModuleName: swiftModuleName,
            useCABIThunks: true
        )
        let headersDir = workDir.appendingPathComponent("Headers")
        do {
            try fm.createDirectory(at: headersDir, withIntermediateDirectories: true)
            try header.headerSource.write(
                to: headersDir.appendingPathComponent(header.headerFilename),
                atomically: true,
                encoding: .utf8
            )
            try header.moduleMapSource.write(
                to: headersDir.appendingPathComponent("module.modulemap"),
                atomically: true,
                encoding: .utf8
            )
        } catch {
            throw SwiftBindgenError("failed to prepare XCFramework headers: \(error)")
        }

        var xcArgs: [String] = ["-create-xcframework"]
        var builtSlices: [String] = []

        for plat in platforms {
            guard let cfg = sliceConfig(for: plat), sdkIsInstalled(cfg.sdk) else { continue }
            let sliceChecked = try checkSliceModule(checked, sourceModule: sourceModule, plat: plat, cfg: cfg)
            let ll = LLVMEmitter.emitWithCABIThunks(sliceChecked, platform: cfg.llvmPlatform)
            let llFile = workDir.appendingPathComponent("\(plat).ll")
            let objFile = workDir.appendingPathComponent("\(plat).o")
            let libFile = workDir.appendingPathComponent("lib\(header.cModuleName)_\(plat).a")
            do {
                try ll.write(to: llFile, atomically: true, encoding: .utf8)
            } catch {
                throw SwiftBindgenError("failed to write \(plat).ll: \(error)")
            }
            try runTool(
                "/usr/bin/xcrun",
                ["--sdk", cfg.sdk, "clang", "-O2", "-c", "-target", cfg.triple, llFile.path, "-o", objFile.path]
            )
            try runTool("/usr/bin/libtool", ["-static", "-no_warning_for_no_symbols", "-o", libFile.path, objFile.path])
            xcArgs.append(contentsOf: ["-library", libFile.path, "-headers", headersDir.path])
            builtSlices.append(cfg.sliceLabel)
        }

        guard !builtSlices.isEmpty else {
            throw SwiftBindgenError("no matching Apple SDKs found for platforms \(platforms)")
        }

        let outURL = URL(fileURLWithPath: outputPath)
        try? fm.removeItem(at: outURL)
        try? fm.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        xcArgs.append(contentsOf: ["-output", outURL.path])
        try runTool("/usr/bin/xcodebuild", xcArgs)
        embedProofManifestAndWrapper(
            checked: checked,
            swiftModuleName: swiftModuleName,
            cModuleName: header.cModuleName,
            outURL: outURL
        )

        return SwiftPackageArtifact(
            outputDirectory: outputPath,
            swiftModuleName: swiftModuleName,
            cModuleName: header.cModuleName,
            slices: builtSlices
        )
    }

    private static func checkSliceModule(
        _ baseChecked: CheckedModule,
        sourceModule: ModuleFile?,
        plat: String,
        cfg: SliceConfig
    ) throws(SwiftBindgenError) -> CheckedModule {
        let sliceTarget = cfg.llvmPlatform.toTargetFacts()
        if let sourceModule {
            let rechecked = Checker.check(sourceModule, target: sliceTarget)
            guard rechecked.isValid else {
                throw SwiftBindgenError(
                    "check failed for slice '\(plat)': \(rechecked.diagnostics.map(\.message).joined(separator: "; "))"
                )
            }
            return rechecked
        }
        if let mismatch = baseChecked.targetMismatch(with: sliceTarget) {
            throw SwiftBindgenError("cannot build XCFramework slice '\(plat)': \(mismatch)")
        }
        return baseChecked
    }

    private static func embedProofManifestAndWrapper(
        checked: CheckedModule,
        swiftModuleName: String,
        cModuleName: String,
        outURL: URL
    ) {
        let report = Verifier.verify(checked)
        let manifest = report.receipts
            .map {
                "    {\"function\": \"\($0.functionName)\", \"obligations\": \($0.obligationsChecked), \"proven\": \($0.status == .proven), \"smtHash\": \"\($0.smtHash)\"}"
            }
            .joined(separator: ",\n")
        let manifestJSON =
            "{\n  \"module\": \"\(checked.module.name)\",\n  \"allProven\": \(report.allProven),\n  \"receipts\": [\n\(manifest)\n  ]\n}\n"
        try? manifestJSON.write(
            to: outURL.appendingPathComponent("proof-manifest.json"),
            atomically: true,
            encoding: .utf8
        )
        let swiftWrapper = SwiftBindgenWrapper.generate(
            checked: checked,
            swiftModuleName: swiftModuleName,
            cModuleName: cModuleName,
            useCABIThunks: true
        )
        try? swiftWrapper.write(
            to: outURL.appendingPathComponent("\(swiftModuleName).swift"),
            atomically: true,
            encoding: .utf8
        )
    }

    private struct SliceConfig {
        let sdk: String
        let triple: String
        let llvmPlatform: LLVMEmitter.TargetPlatform
        let sliceLabel: String
    }

    private static func sliceConfig(for name: String) -> SliceConfig? {
        switch name {
            case "macos":
                return SliceConfig(
                    sdk: "macosx",
                    triple: "arm64-apple-macos15.0",
                    llvmPlatform: .darwinArm64,
                    sliceLabel: "macos-arm64"
                )
            case "ios":
                return SliceConfig(
                    sdk: "iphoneos",
                    triple: "arm64-apple-ios18.0",
                    llvmPlatform: .iosArm64,
                    sliceLabel: "ios-arm64"
                )
            case "ios-sim":
                return SliceConfig(
                    sdk: "iphonesimulator",
                    triple: "arm64-apple-ios18.0-simulator",
                    llvmPlatform: .iosArm64Simulator,
                    sliceLabel: "ios-arm64-simulator"
                )
            default:
                return nil
        }
    }

    private static func sdkIsInstalled(_ sdk: String) -> Bool {
        let out = AlProcess.run(
            "/usr/bin/xcrun",
            args: ["--sdk", sdk, "--show-sdk-path"],
            captureStdout: false,
            captureStderr: false
        )
        return out.status == 0
    }

    private static func runTool(_ path: String, _ args: [String]) throws(SwiftBindgenError) {
        let out = AlProcess.run(path, args: args, captureStdout: false, captureStderr: true)
        if out.status != 0 {
            throw SwiftBindgenError("\(path) failed (exit \(out.status)): \(out.stderr)")
        }
    }
}
