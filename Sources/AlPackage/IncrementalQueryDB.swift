public import AlCheck
internal import AlParse
public import AlVerify
internal import Foundation

/// Result of a single Salsa-style red-green incremental query for one `.al` file.
public struct IncrementalFileStatus: Sendable, Equatable {
    public let path: String
    public let contentHash: String
    public let interfaceHash: String
    public let revision: UInt64
    public let cacheHit: Bool
    public let earlyCutoff: Bool
    public let valid: Bool
    public let allProven: Bool
    public let obligationsChecked: Int
    public let elapsedMicros: UInt64
    public let diagnostics: [String]
}

/// Salsa-style red-green incremental query database for resident `al daemon` / IDE / watch workflows (Track F6).
///
/// Keeps parsed ASTs, checked types, `.almod` interface/spec hashes, and `ProofCache` warm in RAM:
/// - **Zero process launch tax** (eliminates the ~12 ms OS dyld spawn on every edit).
/// - **Exact SHA-256 content memoization**: unchanged files return in microseconds (`cacheHit == true`).
/// - **Proof-aware red-green early cutoff**: body-only edits that preserve a module's `.almod`
///   `interfaceHash` preserve downstream modules' `verifiedAt` revision without re-checking or re-verifying them.
public final class IncrementalQueryDB: @unchecked Sendable {
    private struct FileSlot {
        var source: String
        var contentHash: String
        var moduleName: String
        var imports: [String]
        var checked: CheckedModule?
        var verification: ModuleVerificationReport?
        var interfaceHash: String
        var diagnostics: [String]
        var changedAt: UInt64
        var verifiedAt: UInt64
    }

    private let lock = NSLock()
    private var revision: UInt64 = 0
    private var files: [String: FileSlot] = [:]
    private var moduleToPath: [String: String] = [:]
    private let searchRoots: [String]

    public init(searchRoots: [String] = []) {
        self.searchRoots = searchRoots
    }

    public var currentRevision: UInt64 {
        lock.lock()
        defer { lock.unlock() }
        return revision
    }

    /// Updates a file in the incremental database and returns its red-green query status with microsecond timing.
    @discardableResult
    public func query(path: String, source: String) -> IncrementalFileStatus {
        let t0 = DispatchTime.now().uptimeNanoseconds
        let hash = BuildCache.sha256Hex(Array(source.utf8))

        lock.lock()
        let prev = files[path]
        let rev = revision
        lock.unlock()

        // Fast Path 1: Exact content match AND all imported modules are green (changedAt <= prev.verifiedAt).
        if let prev, prev.contentHash == hash, areDependenciesGreen(prev) {
            let dt = (DispatchTime.now().uptimeNanoseconds - t0) / 1000
            return IncrementalFileStatus(
                path: path,
                contentHash: prev.contentHash,
                interfaceHash: prev.interfaceHash,
                revision: rev,
                cacheHit: true,
                earlyCutoff: false,
                valid: prev.checked?.isValid ?? false,
                allProven: prev.verification?.allProven ?? false,
                obligationsChecked: prev.verification?.receipts.reduce(0) { $0 + $1.obligationsChecked } ?? 0,
                elapsedMicros: dt,
                diagnostics: prev.diagnostics
            )
        }

        // Re-evaluate this single file (parse -> resolve -> check -> verify with hot ProofCache).
        let eval = evaluateFile(path: path, source: source)

        lock.lock()
        revision += 1
        let newRev = revision
        let interfaceUnchanged =
            (prev != nil && prev?.interfaceHash == eval.interfaceHash && !eval.interfaceHash.isEmpty)
        let effectiveChangedAt = interfaceUnchanged ? (prev?.changedAt ?? newRev) : newRev
        let slot = FileSlot(
            source: source,
            contentHash: hash,
            moduleName: eval.moduleName,
            imports: eval.imports,
            checked: eval.checked,
            verification: eval.verification,
            interfaceHash: eval.interfaceHash,
            diagnostics: eval.diagnostics,
            changedAt: effectiveChangedAt,
            verifiedAt: newRev
        )
        files[path] = slot
        if !eval.moduleName.isEmpty {
            moduleToPath[eval.moduleName] = path
        }
        lock.unlock()

        let dt = (DispatchTime.now().uptimeNanoseconds - t0) / 1000
        return IncrementalFileStatus(
            path: path,
            contentHash: hash,
            interfaceHash: eval.interfaceHash,
            revision: newRev,
            cacheHit: false,
            earlyCutoff: interfaceUnchanged,
            valid: eval.checked?.isValid ?? false,
            allProven: eval.verification?.allProven ?? false,
            obligationsChecked: eval.verification?.receipts.reduce(0) { $0 + $1.obligationsChecked } ?? 0,
            elapsedMicros: dt,
            diagnostics: eval.diagnostics
        )
    }

    /// Sound transitive Salsa green check: walks the full import closure of `slot` via iterative DFS
    /// with a `visited` cycle guard so any transitive upstream interface change (`C -> B -> A` when `A`
    /// changes before `B` is re-queried) immediately invalidates `slot`.
    private func areDependenciesGreen(_ slot: FileSlot) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        var visited: Set<String> = []
        var stack: [String] = slot.imports
        while let imp = stack.popLast() {
            guard visited.insert(imp).inserted else { continue }
            guard let depPath = moduleToPath[imp], let dep = files[depPath] else { continue }
            if dep.changedAt > slot.verifiedAt { return false }
            for nextImp in dep.imports where !visited.contains(nextImp) {
                stack.append(nextImp)
            }
        }
        return true
    }

    private struct EvalOutput {
        let moduleName: String
        let imports: [String]
        let checked: CheckedModule?
        let verification: ModuleVerificationReport?
        let interfaceHash: String
        let diagnostics: [String]
    }

    private func evaluateFile(path: String, source: String) -> EvalOutput {
        do {
            let parsed = try Parser.parse(source)
            let modName = parsed.name.joined(separator: ".")
            let imports = parsed.imports.map { $0.path.joined(separator: ".") }
            let (mod, importDiags) = ModuleLoader.resolveWithDiagnostics(
                parsed,
                filePath: path,
                searchRoots: searchRoots
            )
            if !importDiags.isEmpty {
                return EvalOutput(
                    moduleName: modName,
                    imports: imports,
                    checked: nil,
                    verification: nil,
                    interfaceHash: "",
                    diagnostics: importDiags.map(\.message)
                )
            }
            let checked = Checker.check(mod)
            if !checked.isValid {
                return EvalOutput(
                    moduleName: modName,
                    imports: imports,
                    checked: checked,
                    verification: nil,
                    interfaceHash: "",
                    diagnostics: checked.diagnostics.map(\.message)
                )
            }
            let report = Verifier.verify(checked)
            let iface = AlModInterface.build(checked: checked, verification: report)
            let verifyDiags: [String] = report.receipts.compactMap { receipt in
                guard receipt.status != .proven else { return nil }
                return "\(receipt.functionName): \(receipt.status)"
            }
            return EvalOutput(
                moduleName: modName,
                imports: imports,
                checked: checked,
                verification: report,
                interfaceHash: iface.interfaceHash,
                diagnostics: verifyDiags
            )
        } catch {
            return EvalOutput(
                moduleName: "",
                imports: [],
                checked: nil,
                verification: nil,
                interfaceHash: "",
                diagnostics: ["\(error)"]
            )
        }
    }
}
