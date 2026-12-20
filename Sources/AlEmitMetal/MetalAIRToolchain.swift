public import AlCheck
public import Foundation

/// Invokes Apple's `metal`, `metallib`, and offline `metal-tt` tools to turn `al`-emitted AIR LLVM IR
/// into portable `.metallib` archives and target-specific AGX2/AGX3 GPU Mach-O binaries (macOS & iOS).
public enum MetalAIRToolchain {
    public struct AGXAuditReport: Sendable, Equatable {
        public let archName: String
        public let platform: MetalPlatform
        public let kernelNames: [String]
        public let agx2Audits: [AGX2Audit]
        public let agx3Audits: [AGXBinaryArchive.AGX3Audit]

        public func formatText() -> String {
            var lines = [
                "metal-agx audit [\(archName) \(platform.metalTTPlatform)] kernels=\(kernelNames.joined(separator: ", "))"
            ]
            for a in agx2Audits { lines.append("  \(a.formatText())") }
            for a in agx3Audits { lines.append("  \(a.formatText())") }
            return lines.joined(separator: "\n")
        }
    }

    /// Returns `true` when Apple's offline `metal` & `metal-tt` compiler toolchain is installed on this host
    /// (`false` on Linux or on headless macOS CI VMs lacking Xcode's downloadable Metal Toolchain component).
    public static let isAvailable: Bool = {
        #if os(macOS)
            do {
                try XcrunProcess.run(["--sdk", "macosx", "metal", "--version"], timeoutSeconds: 10)
                return true
            } catch {
                return false
            }
        #else
            return false
        #endif
    }()

    /// Compiles `al` `target(metal)` functions -> AIR `.ll` -> `.air` -> `.metallib` bytes.
    public static func compileMetallib(
        _ checked: CheckedModule,
        platform: MetalPlatform = .macOS,
        includeUntagged: Bool = false
    ) throws(MetalEmitError) -> (metallib: Data, kernelNames: [String]) {
        let emitted = try MetalAIREmitter.emit(
            checked,
            platform: platform,
            includeUntagged: includeUntagged
        )
        let fm = FileManager.default
        let workDir = fm.temporaryDirectory.appendingPathComponent("al-air-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: workDir) }
        do {
            try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
        } catch {
            throw MetalEmitError("failed to create temp AIR dir: \(error)")
        }
        let llFile = workDir.appendingPathComponent("module.ll")
        let airFile = workDir.appendingPathComponent("module.air")
        let libFile = workDir.appendingPathComponent("module.metallib")
        do {
            try emitted.airIR.write(to: llFile, atomically: true, encoding: .utf8)
        } catch {
            throw MetalEmitError("failed to write AIR IR: \(error)")
        }
        try XcrunProcess.run(["--sdk", platform.sdkName, "metal", "-c", llFile.path, "-o", airFile.path])
        try XcrunProcess.run(["--sdk", platform.sdkName, "metallib", airFile.path, "-o", libFile.path])
        do {
            let data = try Data(contentsOf: libFile)
            return (data, emitted.kernelNames)
        } catch {
            throw MetalEmitError("failed to read compiled metallib: \(error)")
        }
    }

    /// Translates `al` `target(metal)` functions offline to a specific Apple GPU Mach-O archive
    /// (`applegpu_g14s` M2/AGX2, `applegpu_g15g` M3/AGX3-RevA, `applegpu_g16p` A17 Pro/AGX3-RevB,
    /// `applegpu_g17g`/`applegpu_g18p` AGX3-RevC, `applegpu_g19p` AGX3-RevD) via `xcrun metal-tt`.
    public static func compileAGXArchive(
        _ checked: CheckedModule,
        arch: String = "applegpu_g15g",
        platform: MetalPlatform? = nil,
        platformVersion: String = "27.0",
        includeUntagged: Bool = false
    ) throws(MetalEmitError) -> (archiveData: Data, kernelNames: [String]) {
        let resolvedArch = AGXArchitecture.resolveArchName(arch)
        let resolvedPlatform = resolvePlatform(explicit: platform, arch: resolvedArch)
        let (metallib, names) = try compileMetallib(
            checked,
            platform: resolvedPlatform,
            includeUntagged: includeUntagged
        )
        let fm = FileManager.default
        let workDir = fm.temporaryDirectory.appendingPathComponent("al-agx-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: workDir) }
        do {
            try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
        } catch {
            throw MetalEmitError("failed to create temp AGX dir: \(error)")
        }
        let libFile = workDir.appendingPathComponent("module.metallib")
        let scriptFile = workDir.appendingPathComponent("pipelines.mtlp-json")
        let outFile = workDir.appendingPathComponent("out.agx.bin")

        let pipelines = names.map { "{\"compute_function\": \"alias:main#\($0)\"}" }.joined(separator: ", ")
        let scriptJSON = """
            {
              "libraries": {
                "paths": [{ "label": "main", "path": "\(libFile.path)" }]
              },
              "pipelines": {
                "compute_pipelines": [\(pipelines)]
              }
            }
            """
        do {
            try metallib.write(to: libFile)
            try scriptJSON.write(to: scriptFile, atomically: true, encoding: .utf8)
        } catch {
            throw MetalEmitError("failed to write metal-tt inputs: \(error)")
        }
        try XcrunProcess.run([
            "metal-tt", "-arch", resolvedArch,
            "-platform_version", resolvedPlatform.metalTTPlatform, platformVersion, platformVersion,
            "-o", outFile.path, scriptFile.path, libFile.path
        ])
        do {
            return (try Data(contentsOf: outFile), names)
        } catch {
            throw MetalEmitError("failed to read metal-tt archive: \(error)")
        }
    }

    /// End-to-end AGX shader audit: compiles `al` kernels -> AIR -> `.metallib` -> `metal-tt` -> AGX2/AGX3 audit.
    public static func auditAGX(
        _ checked: CheckedModule,
        arch: String = "applegpu_g15g",
        platform: MetalPlatform? = nil,
        platformVersion: String = "27.0"
    ) throws(MetalEmitError) -> AGXAuditReport {
        let resolvedArch = AGXArchitecture.resolveArchName(arch)
        let resolvedPlatform = resolvePlatform(explicit: platform, arch: resolvedArch)
        let (archive, names) = try compileAGXArchive(
            checked,
            arch: resolvedArch,
            platform: resolvedPlatform,
            platformVersion: platformVersion
        )
        let agx2 = AGXBinaryArchive.auditAGX2Slices(in: archive)
        let agx3 = AGXBinaryArchive.auditAGX3Slices(in: archive)
        return AGXAuditReport(
            archName: resolvedArch,
            platform: resolvedPlatform,
            kernelNames: names,
            agx2Audits: agx2,
            agx3Audits: agx3
        )
    }

    /// Directly assembles zero-MSL textual Apple AIR (`air64_v29`) into a Metal binary `.metallib`
    /// (`xcrun metal -c kernel.ll` → `xcrun metallib`).
    public static func assembleAIRToMetallib(
        ir: String,
        platform: MetalPlatform = .macOS
    ) throws(MetalEmitError) -> Data {
        let fm = FileManager.default
        let workDir = fm.temporaryDirectory.appendingPathComponent("al-air-lib-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: workDir) }
        do {
            try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
        } catch {
            throw MetalEmitError("failed to create temp AIR dir: \(error)")
        }
        let llFile = workDir.appendingPathComponent("kernel.ll")
        let airFile = workDir.appendingPathComponent("kernel.air")
        let libFile = workDir.appendingPathComponent("kernel.metallib")
        do {
            try ir.write(to: llFile, atomically: true, encoding: .utf8)
        } catch {
            throw MetalEmitError("failed to write AIR IR: \(error)")
        }
        try XcrunProcess.run(["--sdk", platform.sdkName, "metal", "-c", llFile.path, "-o", airFile.path])
        try XcrunProcess.run(["--sdk", platform.sdkName, "metallib", airFile.path, "-o", libFile.path])
        do {
            return try Data(contentsOf: libFile)
        } catch {
            throw MetalEmitError("failed to read metallib: \(error)")
        }
    }

    private static func resolvePlatform(explicit: MetalPlatform?, arch: String) -> MetalPlatform {
        if let explicit { return explicit }
        if let known = AGXArchitecture.named(arch), known.isPhoneOnly { return .iOS }
        return .macOS
    }
}
