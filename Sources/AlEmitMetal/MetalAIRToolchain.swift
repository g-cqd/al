public import AlCheck
public import Foundation

/// Invokes Apple's `metal`, `metallib`, and offline `metal-tt` tools to turn `al`-emitted AIR LLVM IR
/// into portable `.metallib` archives and target-specific AGX2/AGX3 GPU Mach-O binaries.
public enum MetalAIRToolchain {
    public struct AGXAuditReport: Sendable, Equatable {
        public let archName: String
        public let kernelNames: [String]
        public let agx2Audits: [AGX2Audit]
        public let agx3Audits: [AGXBinaryArchive.AGX3Audit]

        public func formatText() -> String {
            var lines = ["metal-agx audit [\(archName)] kernels=\(kernelNames.joined(separator: ", "))"]
            for a in agx2Audits { lines.append("  \(a.formatText())") }
            for a in agx3Audits { lines.append("  \(a.formatText())") }
            return lines.joined(separator: "\n")
        }
    }

    /// Compiles `al` `target(metal)` functions -> AIR `.ll` -> `.air` -> `.metallib` bytes.
    public static func compileMetallib(
        _ checked: CheckedModule,
        includeUntagged: Bool = false
    ) throws(MetalEmitError) -> (metallib: Data, kernelNames: [String]) {
        let emitted = try MetalAIREmitter.emit(checked, includeUntagged: includeUntagged)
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
        try runXcrun(["metal", "-c", llFile.path, "-o", airFile.path])
        try runXcrun(["metallib", airFile.path, "-o", libFile.path])
        do {
            let data = try Data(contentsOf: libFile)
            return (data, emitted.kernelNames)
        } catch {
            throw MetalEmitError("failed to read compiled metallib: \(error)")
        }
    }

    /// Translates `al` `target(metal)` functions offline to a specific Apple GPU Mach-O archive
    /// (`applegpu_g14s` for M2/AGX2, `applegpu_g15g` for M3/AGX3, etc.) via `xcrun metal-tt`.
    public static func compileAGXArchive(
        _ checked: CheckedModule,
        arch: String = "applegpu_g15g",
        platformVersion: String = "27.0",
        includeUntagged: Bool = false
    ) throws(MetalEmitError) -> (archiveData: Data, kernelNames: [String]) {
        let (metallib, names) = try compileMetallib(checked, includeUntagged: includeUntagged)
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
        try runXcrun([
            "metal-tt", "-arch", arch,
            "-platform_version", "macos", platformVersion, platformVersion,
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
        platformVersion: String = "27.0"
    ) throws(MetalEmitError) -> AGXAuditReport {
        let (archive, names) = try compileAGXArchive(checked, arch: arch, platformVersion: platformVersion)
        let agx2 = AGXBinaryArchive.auditAGX2Slices(in: archive)
        let agx3 = AGXBinaryArchive.auditAGX3Slices(in: archive)
        return AGXAuditReport(archName: arch, kernelNames: names, agx2Audits: agx2, agx3Audits: agx3)
    }

    private static func runXcrun(_ args: [String]) throws(MetalEmitError) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        proc.arguments = args
        let errPipe = Pipe()
        proc.standardOutput = Pipe()
        proc.standardError = errPipe
        do {
            try proc.run()
        } catch {
            throw MetalEmitError("failed to launch xcrun \(args.first ?? ""): \(error)")
        }
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        if proc.terminationStatus != 0 {
            let msg = String(decoding: errData, as: UTF8.self)
            throw MetalEmitError("xcrun \(args.first ?? "") failed (exit \(proc.terminationStatus)): \(msg)")
        }
    }
}
