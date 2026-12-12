internal import AlCheck
internal import AlEmitArm64
internal import AlEmitLLVM
internal import AlEmitObject
internal import AlEmitWasm
internal import AlEmitX86_64
internal import AlParse
internal import AlVerify
internal import Foundation

public struct PackageBuildEntry: Sendable, Equatable {
    public let name: String
    public let version: String
    public let contentHash: String
    public let cacheHit: Bool
    public let artifactPath: String
    public let artifactBytes: Int
}

public struct PackageBuildResult: Sendable, Equatable {
    public let rootPackage: String
    public let target: String
    public let entries: [PackageBuildEntry]
    public let lockfilePath: String
}

/// Multi-package builder with capability auditing, content-addressed proof/build caching,
/// 3-lane codegen (`macho` / `elf` / `llvm` / `wasm`), and deterministic `al.lock` generation.
public enum PackageBuilder {
    private struct BuildEnv {
        let target: String
        let cache: BuildCache
        let outDir: URL
    }

    public static func build(packageDir: String, target: String = "macho") throws(PackageError) -> PackageBuildResult {
        let rootURL = URL(fileURLWithPath: packageDir)
        let manifest = try loadManifest(in: rootURL)
        let env = BuildEnv(
            target: target,
            cache: BuildCache(directoryPath: rootURL.appendingPathComponent(".al-cache").path),
            outDir: rootURL.appendingPathComponent("dist")
        )
        do {
            try FileManager.default.createDirectory(at: env.outDir, withIntermediateDirectories: true)
        } catch {
            throw PackageError("failed creating dist directory: \(error)")
        }

        var entries: [PackageBuildEntry] = []
        var depHashes: [String] = []

        for dep in manifest.dependencies {
            let depURL = rootURL.appendingPathComponent(dep.path).standardizedFileURL
            let depManifest = try loadManifest(in: depURL)
            let entry = try buildSinglePackage(
                dir: depURL,
                manifest: depManifest,
                auditSpec: dep,
                depHashes: [],
                env: env
            )
            entries.append(entry)
            depHashes.append("\(dep.name)=\(entry.contentHash)")
        }

        let rootEntry = try buildSinglePackage(
            dir: rootURL,
            manifest: manifest,
            auditSpec: nil,
            depHashes: depHashes,
            env: env
        )
        entries.append(rootEntry)

        let lockPath = try writeLockfile(entries: entries, target: target, in: rootURL)
        return PackageBuildResult(
            rootPackage: manifest.name,
            target: target,
            entries: entries,
            lockfilePath: lockPath
        )
    }

    private static func loadManifest(in dir: URL) throws(PackageError) -> PackageManifest {
        let path = dir.appendingPathComponent("al.toml")
        guard let text = try? String(contentsOf: path, encoding: .utf8) else {
            throw PackageError("cannot read '\(path.path)'")
        }
        return try PackageManifest.parse(text)
    }

    private static func buildSinglePackage(
        dir: URL,
        manifest: PackageManifest,
        auditSpec: DependencySpec?,
        depHashes: [String],
        env: BuildEnv
    ) throws(PackageError) -> PackageBuildEntry {
        let srcURL = dir.appendingPathComponent("src/lib.al")
        guard let source = try? String(contentsOf: srcURL, encoding: .utf8) else {
            throw PackageError("package '\(manifest.name)' missing 'src/lib.al'")
        }

        let key = BuildCache.contentKey(
            source: source,
            target: env.target,
            policy: "\(manifest.policy)",
            dependencyHashes: depHashes
        )

        let artifactURL = env.outDir.appendingPathComponent("\(manifest.name).\(fileExtension(for: env.target))")
        if let cached = env.cache.lookup(key: key) {
            try writeBytes(cached, to: artifactURL)
            return PackageBuildEntry(
                name: manifest.name,
                version: manifest.version,
                contentHash: key,
                cacheHit: true,
                artifactPath: artifactURL.path,
                artifactBytes: cached.count
            )
        }

        let checked = try verifyPackage(source: source, manifest: manifest, auditSpec: auditSpec)
        let bytes = try emitArtifact(checked, target: env.target)
        try env.cache.store(key: key, artifact: bytes)
        try writeBytes(bytes, to: artifactURL)

        return PackageBuildEntry(
            name: manifest.name,
            version: manifest.version,
            contentHash: key,
            cacheHit: false,
            artifactPath: artifactURL.path,
            artifactBytes: bytes.count
        )
    }

    private static func verifyPackage(
        source: String,
        manifest: PackageManifest,
        auditSpec: DependencySpec?
    ) throws(PackageError) -> CheckedModule {
        let module = try parseSource(source, pkg: manifest.name)
        if let auditSpec {
            let violations = CapabilityAudit.audit(module: module, against: auditSpec)
            if !violations.isEmpty {
                throw PackageError("capability audit failed:\n" + violations.joined(separator: "\n"))
            }
        }
        let checked = Checker.check(module)
        guard checked.isValid else {
            throw PackageError(
                "check failed in '\(manifest.name)': \(checked.diagnostics.map(\.message).joined(separator: "; "))"
            )
        }
        guard Verifier.verify(checked).allProven else {
            throw PackageError("formal verification failed in '\(manifest.name)'")
        }
        return checked
    }

    private static func parseSource(_ source: String, pkg: String) throws(PackageError) -> ModuleFile {
        do {
            return try Parser.parse(source)
        } catch {
            throw PackageError("parse error in '\(pkg)': \(error.message)")
        }
    }

    private static func emitArtifact(_ checked: CheckedModule, target: String) throws(PackageError) -> [UInt8] {
        do {
            switch target {
                case "macho": return MachOObjectEmitter.emit(try Arm64Emitter.emit(checked))
                case "elf": return Elf64ObjectEmitter.emit(try X64Emitter.emit(checked))
                case "llvm": return Array(LLVMEmitter.emit(checked).utf8)
                case "wasm": return try WasmEmitter.emit(checked)
                case "arm64": return try Arm64Emitter.emit(checked).functions.flatMap(\.bytes)
                case "x86_64": return try X64Emitter.emit(checked).functions.flatMap(\.bytes)
                default: throw PackageError("unsupported package target '\(target)'")
            }
        } catch let err as PackageError {
            throw err
        } catch {
            throw PackageError("codegen failed for '\(target)': \(error)")
        }
    }

    private static func fileExtension(for target: String) -> String {
        switch target {
            case "macho", "elf": return "o"
            case "llvm": return "ll"
            case "wasm": return "wasm"
            default: return "bin"
        }
    }

    private static func writeBytes(_ bytes: [UInt8], to url: URL) throws(PackageError) {
        do {
            try Data(bytes).write(to: url)
        } catch {
            throw PackageError("failed writing '\(url.path)': \(error)")
        }
    }

    private static func writeLockfile(entries: [PackageBuildEntry], target: String, in dir: URL) throws(PackageError)
        -> String
    {
        var lock = "# Generated by al package manager — deterministic content-addressed lockfile\n"
        lock += "target = \"\(target)\"\n\n"
        for entry in entries {
            lock += "[[package]]\n"
            lock += "name = \"\(entry.name)\"\n"
            lock += "version = \"\(entry.version)\"\n"
            lock += "content_hash = \"\(entry.contentHash)\"\n\n"
        }
        let lockURL = dir.appendingPathComponent("al.lock")
        do {
            try lock.write(to: lockURL, atomically: true, encoding: .utf8)
        } catch {
            throw PackageError("failed writing al.lock: \(error)")
        }
        return lockURL.path
    }
}
