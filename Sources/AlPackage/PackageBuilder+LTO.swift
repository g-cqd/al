internal import AlLink
internal import Foundation

extension PackageBuilder {
    /// Links per-package `.bc` bitcode artifacts in-process via `InProcessLLVM.linkBitcodeFilesAndCompile`,
    /// preserving the root package's public functions & methods as exported symbols while internalizing
    /// all dependency helpers so LLVM `-O3` inlines and dead-strips across package boundaries.
    static func linkPackagesWithLTO(
        entries: [PackageBuildEntry],
        rootName: String,
        outDir: URL
    ) throws(PackageError) -> String {
        let bcPaths = entries.map(\.artifactPath)
        guard !bcPaths.isEmpty else { throw PackageError("LTO link requires at least one package bitcode artifact") }
        let ltoURL = try containedArtifactURL(name: rootName, ext: "lto.o", in: outDir)
        var exported: Set<String> = ["main"]
        if let rootEntry = entries.last, !rootEntry.interfacePath.isEmpty,
            let ifaceData = try? Data(contentsOf: URL(fileURLWithPath: rootEntry.interfacePath)),
            let iface = try? AlModInterface.decodeJSON(ifaceData)
        {
            for fn in iface.publicFunctions {
                exported.insert(fn.name.replacing(".", with: "__"))
            }
        }
        do {
            try InProcessLLVM.linkBitcodeFilesAndCompile(
                bitcodePaths: bcPaths,
                outputPath: ltoURL.path,
                exportedSymbols: exported,
                optimization: "-O3",
                emitKind: .objectFile
            )
        } catch {
            throw PackageError("in-process LTO link failed: \(error.message)")
        }
        return ltoURL.path
    }
}
