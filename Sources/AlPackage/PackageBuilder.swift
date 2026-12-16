internal import AemiFileSystem
internal import AlCheck
internal import AlEmitLLVM
internal import AlLink
internal import AlParse
internal import AlVerify
internal import Foundation

public struct PackageBuildEntry: Sendable, Equatable {
    public let name: String
    public let version: String
    public let contentHash: String
    public let interfaceHash: String
    public let cacheHit: Bool
    public let artifactPath: String
    public let interfacePath: String
    public let artifactBytes: Int

    public init(
        name: String,
        version: String,
        contentHash: String,
        interfaceHash: String = "",
        cacheHit: Bool,
        artifactPath: String,
        interfacePath: String = "",
        artifactBytes: Int
    ) {
        self.name = name
        self.version = version
        self.contentHash = contentHash
        self.interfaceHash = interfaceHash
        self.cacheHit = cacheHit
        self.artifactPath = artifactPath
        self.interfacePath = interfacePath
        self.artifactBytes = artifactBytes
    }
}

public struct PackageBuildResult: Sendable, Equatable {
    public let rootPackage: String
    public let target: String
    public let entries: [PackageBuildEntry]
    public let lockfilePath: String
    /// Non-nil when built with `lto: true`: path to the whole-program cross-module linked `.o` object.
    public let ltoObjectPath: String?

    public init(
        rootPackage: String,
        target: String,
        entries: [PackageBuildEntry],
        lockfilePath: String,
        ltoObjectPath: String? = nil
    ) {
        self.rootPackage = rootPackage
        self.target = target
        self.entries = entries
        self.lockfilePath = lockfilePath
        self.ltoObjectPath = ltoObjectPath
    }
}

/// Multi-package builder with capability auditing, content-addressed proof/build caching,
/// 3-lane codegen (`macho` / `elf` / `llvm` / `bc` / `wasm`), optional in-process whole-program LTO
/// (`InProcessLLVM.linkBitcodeFilesAndCompile`), and deterministic `al.lock` generation.
public enum PackageBuilder {
    private struct BuildEnv {
        let target: String
        let cache: BuildCache
        let outDir: URL
    }

    public static func build(
        packageDir: String,
        target: String = "macho",
        lto: Bool = false
    ) throws(PackageError) -> PackageBuildResult {
        let rootURL = URL(fileURLWithPath: packageDir).standardizedFileURL
        let nodes = try DependencyGraph.resolve(packageDir: packageDir)
        guard let rootNode = nodes.last else {
            throw PackageError("empty package graph at '\(packageDir)'")
        }
        if lto { try validateLTOTarget(target) }
        let distURL = rootURL.appendingPathComponent("dist")
        // Security (RT-11 H-3): refuse a pre-existing symlinked `dist/` directory (prevents writing outside package root!).
        if let attrs = try? FileManager.default.attributesOfItem(atPath: distURL.path),
            (attrs[.type] as? FileAttributeType) == .typeSymbolicLink
        {
            throw PackageError("refusing to build into symlinked dist directory '\(distURL.path)'")
        }
        let resolvedRoot = rootURL.resolvingSymlinksInPath().standardizedFileURL
        let rootPrefix = resolvedRoot.path.hasSuffix("/") ? resolvedRoot.path : resolvedRoot.path + "/"
        // When LTO is enabled, emit per-package `.bc` bitcode artifacts first, then link them in-process.
        let perPkgTarget = lto ? "bc" : target
        let env = BuildEnv(
            target: perPkgTarget,
            cache: BuildCache(directoryPath: rootURL.appendingPathComponent(".al-cache").path),
            outDir: distURL
        )
        do {
            try FileManager.default.createDirectory(at: env.outDir, withIntermediateDirectories: true)
        } catch {
            throw PackageError("failed creating dist directory: \(error)")
        }
        guard env.outDir.resolvingSymlinksInPath().standardizedFileURL.path.hasPrefix(rootPrefix) else {
            throw PackageError("dist directory '\(env.outDir.path)' escapes package root '\(resolvedRoot.path)'")
        }

        let allSrcRoots = nodes.map { $0.directory.appendingPathComponent("src").path }
        var entries: [PackageBuildEntry] = []
        var interfaceHashesByName: [String: String] = [:]

        for node in nodes {
            // Proof-aware early cutoff: downstream packages key on upstream `.almod` interfaceHash
            // (public signatures + spec contracts + proof status), NOT raw implementation body bytes!
            let depInterfaceHashes = node.directDependencyNames.compactMap { dep in
                interfaceHashesByName[dep].map { "\(dep)=\($0)" }
            }
            let entry = try buildSinglePackage(
                dir: node.directory,
                manifest: node.manifest,
                auditSpecs: node.auditSpecs,
                depHashes: depInterfaceHashes,
                searchRoots: allSrcRoots,
                env: env
            )
            entries.append(entry)
            interfaceHashesByName[node.name] = entry.interfaceHash
        }

        var ltoObjectPath: String?
        if lto {
            ltoObjectPath = try linkPackagesWithLTO(
                entries: entries,
                rootName: rootNode.name,
                target: target,
                outDir: env.outDir
            )
        }

        let lockPath = try writeLockfile(entries: entries, target: lto ? "\(target)+lto" : target, in: rootURL)
        return PackageBuildResult(
            rootPackage: rootNode.name,
            target: target,
            entries: entries,
            lockfilePath: lockPath,
            ltoObjectPath: ltoObjectPath
        )
    }

    private static func buildSinglePackage(
        dir: URL,
        manifest: PackageManifest,
        auditSpecs: [DependencySpec],
        depHashes: [String],
        searchRoots: [String],
        env: BuildEnv
    ) throws(PackageError) -> PackageBuildEntry {
        let srcURL = dir.appendingPathComponent("src/lib.al")
        guard let source = try? String(contentsOf: srcURL, encoding: .utf8) else {
            throw PackageError("package '\(manifest.name)' missing 'src/lib.al'")
        }

        // Hash ALL .al files inside the package `src/` tree + `al.toml` + active audit specs + ProofCache schema
        // so editing ANY imported submodule or revoking `allow_effects`/`min_policy` invalidates cached artifacts!
        let buildTarget = resolvePackageTarget(for: env.target, manifest: manifest)
        let key = packageContentKey(
            dir: dir,
            source: source,
            target: "\(env.target)|\(buildTarget.cacheKey)",
            policy: manifest.policy,
            auditSpecs: auditSpecs,
            depHashes: depHashes
        )

        let artifactURL = try containedArtifactURL(
            name: manifest.name,
            ext: fileExtension(for: env.target),
            in: env.outDir
        )
        let interfaceURL = try containedArtifactURL(name: manifest.name, ext: "almod", in: env.outDir)
        if let cached = env.cache.lookup(key: key), let cachedIface = env.cache.lookupInterface(key: key) {
            try writeBytes(cached, to: artifactURL)
            if let ifaceData = try? cachedIface.encodeJSON() {
                try writeBytes(Array(ifaceData), to: interfaceURL)
            }
            return PackageBuildEntry(
                name: manifest.name,
                version: manifest.version,
                contentHash: key,
                interfaceHash: cachedIface.interfaceHash,
                cacheHit: true,
                artifactPath: artifactURL.path,
                interfacePath: interfaceURL.path,
                artifactBytes: cached.count
            )
        }

        let (checked, verification) = try verifyPackage(
            source: source,
            srcPath: srcURL.path,
            manifest: manifest,
            auditSpecs: auditSpecs,
            searchRoots: searchRoots,
            target: buildTarget
        )
        let iface = AlModInterface.build(checked: checked, verification: verification)
        let bytes = try emitArtifact(
            checked,
            target: env.target,
            targetFacts: buildTarget,
            provenInvariantTypes: Verifier.provenInvariantTypes(checked, report: verification)
        )
        try env.cache.store(key: key, artifact: bytes)
        env.cache.storeInterface(key: key, interface: iface)
        try writeBytes(bytes, to: artifactURL)
        if let ifaceData = try? iface.encodeJSON() {
            try writeBytes(Array(ifaceData), to: interfaceURL)
        }

        return PackageBuildEntry(
            name: manifest.name,
            version: manifest.version,
            contentHash: key,
            interfaceHash: iface.interfaceHash,
            cacheHit: false,
            artifactPath: artifactURL.path,
            interfacePath: interfaceURL.path,
            artifactBytes: bytes.count
        )
    }

    private static func verifyPackage(
        source: String,
        srcPath: String,
        manifest: PackageManifest,
        auditSpecs: [DependencySpec],
        searchRoots: [String],
        target: TargetFacts = .host
    ) throws(PackageError) -> (CheckedModule, ModuleVerificationReport) {
        let parsed = try parseSource(source, pkg: manifest.name)
        let (module, importedMods, importDiags) = ModuleLoader.resolveDetailed(
            parsed,
            filePath: srcPath,
            searchRoots: searchRoots
        )
        if !importDiags.isEmpty {
            throw PackageError(
                "import check failed in '\(manifest.name)': \(importDiags.map(\.message).joined(separator: "; "))"
            )
        }
        // Audit the root module AND every transitively imported submodule after resolution!
        for auditSpec in auditSpecs {
            let violations = CapabilityAudit.audit(
                module: parsed,
                importedModules: importedMods,
                against: auditSpec
            )
            if !violations.isEmpty {
                throw PackageError("capability audit failed:\n" + violations.joined(separator: "\n"))
            }
        }
        let checked = Checker.check(module, target: target)
        guard checked.isValid else {
            throw PackageError(
                "check failed in '\(manifest.name)': \(checked.diagnostics.map(\.message).joined(separator: "; "))"
            )
        }
        let verification = Verifier.verify(checked)
        guard verification.allProven else {
            throw PackageError("formal verification failed in '\(manifest.name)'")
        }
        return (checked, verification)
    }
}

extension PackageBuilder {
    static func resolvePackageTarget(for target: String, manifest: PackageManifest) -> TargetFacts {
        let base: TargetFacts =
            switch target {
                case "elf", "x86_64", "llvm-linux": TargetFacts(os: .linux, arch: .x86_64)
                case "wasm", "wasm32": TargetFacts(os: .linux, arch: .wasm32)
                default: .host
            }
        if let minOS = manifest.minimumOS[base.os] {
            return base.withMinimumOS(minOS, for: base.os)
        }
        return base
    }

    private static func parseSource(_ source: String, pkg: String) throws(PackageError) -> ModuleFile {
        do {
            return try Parser.parse(source)
        } catch {
            throw PackageError("parse error in '\(pkg)': \(error.message)")
        }
    }

    private static func emitArtifact(
        _ checked: CheckedModule,
        target: String,
        targetFacts: TargetFacts = .host,
        provenInvariantTypes: Set<String> = []
    ) throws(PackageError) -> [UInt8] {
        if let mismatch = checked.targetMismatch(with: targetFacts) {
            throw PackageError("cannot emit package target '\(target)': \(mismatch)")
        }
        let platform = LLVMEmitter.TargetPlatform.from(targetFacts)
        do {
            switch target {
                case "obj", "macho", "elf":
                    return try emitNativeObjectViaLLVM(
                        checked,
                        platform: platform,
                        minimumOS: targetFacts.minimumOS,
                        emitKind: .objectFile,
                        provenInvariantTypes: provenInvariantTypes
                    )
                case "bc":
                    return try emitNativeObjectViaLLVM(
                        checked,
                        platform: platform,
                        minimumOS: targetFacts.minimumOS,
                        emitKind: .bitcode,
                        provenInvariantTypes: provenInvariantTypes
                    )
                case "llvm":
                    return Array(
                        LLVMEmitter.emit(
                            checked,
                            platform: platform,
                            minimumOS: targetFacts.minimumOS,
                            provenInvariantTypes: provenInvariantTypes
                        )
                        .utf8
                    )
                default: throw PackageError("unsupported package target '\(target)' (expected llvm|obj|macho|elf|bc)")
            }
        } catch let err as PackageError {
            throw err
        } catch {
            throw PackageError("codegen failed for '\(target)': \(error)")
        }
    }

    private static func emitNativeObjectViaLLVM(
        _ checked: CheckedModule,
        platform: LLVMEmitter.TargetPlatform = .host,
        minimumOS: TargetFacts.OSVersion? = nil,
        emitKind: InProcessLLVM.EmitKind = .objectFile,
        provenInvariantTypes: Set<String> = []
    ) throws(PackageError) -> [UInt8] {
        let ir = LLVMEmitter.emit(
            checked,
            platform: platform,
            minimumOS: minimumOS,
            provenInvariantTypes: provenInvariantTypes
        )
        let fm = FileManager.default
        let tmpDir = fm.temporaryDirectory.appendingPathComponent("al-obj-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: tmpDir) }
        do {
            try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            let outURL = tmpDir.appendingPathComponent(emitKind == .bitcode ? "mod.bc" : "mod.o")
            if InProcessLLVM.isAvailable {
                try InProcessLLVM.compile(
                    llvmIR: ir,
                    outputPath: outURL.path,
                    optimization: "-O3",
                    emitKind: emitKind
                )
                return Array(try Data(contentsOf: outURL))
            }
            let llURL = tmpDir.appendingPathComponent("mod.ll")
            try ir.write(to: llURL, atomically: true, encoding: .utf8)
            var args = ["-O3", "-Wno-override-module", "-c"]
            if emitKind == .bitcode { args.append("-flto=thin") }
            args.append(contentsOf: [llURL.path, "-o", outURL.path])
            let (status, output) = LinkerDriver.runTool(LinkerDriver.resolveClangPath(), args)
            guard status == 0 else {
                throw PackageError("native object compilation failed: \(output)")
            }
            return Array(try Data(contentsOf: outURL))
        } catch let err as PackageError {
            throw err
        } catch {
            throw PackageError("native object emission error: \(error)")
        }
    }

    private static func fileExtension(for target: String) -> String {
        switch target {
            case "macho", "elf", "obj": return "o"
            case "bc": return "bc"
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

    static func collectPackageInputs(in dir: URL) -> [(relativePath: String, contents: String)] {
        var out: [(relativePath: String, contents: String)] = []
        let manifestURL = dir.appendingPathComponent("al.toml")
        if let mTxt = try? String(contentsOf: manifestURL, encoding: .utf8) {
            out.append(("al.toml", mTxt))
        }
        let srcDir = dir.appendingPathComponent("src")
        let policy = DirectoryWalk.Policy(
            skippedNames: [".git", ".build", ".al-cache"],
            accepts: { $0.kind == .directory || $0.name.hasSuffix(".al") }
        )
        if let result = try? DirectoryWalk.walk(srcDir.path, policy: policy) {
            for entry in result.entries where entry.kind == .file && entry.relativePath.hasSuffix(".al") {
                if entry.relativePath != "lib.al" {
                    let fileURL = srcDir.appendingPathComponent(entry.relativePath)
                    if let contents = try? String(contentsOf: fileURL, encoding: .utf8) {
                        out.append(("src/\(entry.relativePath)", contents))
                    }
                }
            }
        }
        return out
    }
}
