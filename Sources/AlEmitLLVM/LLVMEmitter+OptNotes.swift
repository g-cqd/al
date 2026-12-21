internal import AemiJSON
public import AlCheck
internal import AlParse
internal import Foundation

/// Structured compiler optimization-decline diagnostic (`--opt-notes`, modeled on Rattle `large.md` Step 9).
///
/// Surfaces every reason the compiler declined an optimization so performance engineers never fly blind
/// when bounds-check elision, verified `@llvm.assume` propagation, single-thread atomic demotion, or
/// Apple Silicon `SplittingSecrets` DMP lowering is skipped.
public struct OptimizationDeclineNote: Sendable, Equatable, Codable {
    public let functionName: String
    public let pass: String
    public let reason: String

    enum CodingKeys: String, CodingKey {
        case functionName = "function"
        case pass
        case reason
    }

    public init(functionName: String, pass: String, reason: String) {
        self.functionName = functionName
        self.pass = pass
        self.reason = reason
    }
}

extension LLVMEmitter {
    /// Collects deterministic optimization-decline notes for `checked` under the given emission options.
    public static func collectOptimizationDeclineNotes(
        _ checked: CheckedModule,
        platform: TargetPlatform = .host,
        wholeProgram: Bool = false,
        splitSecretsForDMP: Bool = false
    ) -> [OptimizationDeclineNote] {
        var notes: [OptimizationDeclineNote] = []
        let layouts = checked.structLayouts

        // 1. Whole-program single-thread atomic demotion note.
        if wholeProgram && !isProvablySingleThreaded(checked) {
            notes.append(
                OptimizationDeclineNote(
                    functionName: "<module>",
                    pass: "atomic_demotion",
                    reason: "declined: module is seam or may spawn threads/actors/non-intrinsic native FFI"
                )
            )
        } else if !wholeProgram {
            notes.append(
                OptimizationDeclineNote(
                    functionName: "<module>",
                    pass: "atomic_demotion",
                    reason: "declined: library build (pass --whole-program to enable closed-world atomic demotion)"
                )
            )
        }

        // 2. Module-wide verified `@llvm.assume` eligibility.
        let allowsAssumes = moduleAllowsVerifiedAssumes(in: checked, layouts: layouts)
        if !allowsAssumes {
            let why =
                checked.module.policy < .proven
                ? "policy '\(checked.module.policy)' is below 'proven'"
                : "module contains tests, actors, or unverified/async/throwing siblings"
            notes.append(
                OptimizationDeclineNote(
                    functionName: "<module>",
                    pass: "verified_assumes",
                    reason: "declined: \(why)"
                )
            )
        }

        // 3. Per-function bounds-check elision, CT lowering, and DMP split notes.
        let allFns = collectInspectableFunctions(checked)
        for (qName, fn) in allFns {
            let keepsChecks = Checker.keepsRuntimeChecks(fn, policy: checked.module.policy)
            if keepsChecks {
                notes.append(
                    OptimizationDeclineNote(
                        functionName: qName,
                        pass: "bounds_and_overflow_elision",
                        reason: "declined: runtime bounds/overflow checks kept under policy '\(checked.module.policy)'"
                    )
                )
            }
            let isCT = fn.spec?.effects.contains(.constantTime) == true
            if isCT {
                notes.append(
                    OptimizationDeclineNote(
                        functionName: qName,
                        pass: "verified_assumes",
                        reason: "declined: suppressed inside effects constant_time to avoid secret-dependent UB"
                    )
                )
                if !platform.isLinux && !splitSecretsForDMP && hasSecret64SpanParam(fn) {
                    notes.append(
                        OptimizationDeclineNote(
                            functionName: qName,
                            pass: "splitting_secrets_dmp",
                            reason:
                                "declined: 64-bit secret Span on darwinArm64 without --split-secrets-dmp"
                        )
                    )
                }
            } else if allowsAssumes && fn.visibility == .public && !(fn.spec?.requires.isEmpty ?? true) {
                notes.append(
                    OptimizationDeclineNote(
                        functionName: qName,
                        pass: "verified_assumes",
                        reason: "declined: public function boundary cannot assume caller-unchecked requires"
                    )
                )
            }
        }
        // 4. Dual-body target dispatch notes (`target(scalar)` + `target(neon|avx2|avx512)`).
        notes.append(contentsOf: collectTargetDispatchNotes(checked, platform: platform))
        return notes
    }

    private static func collectTargetDispatchNotes(
        _ checked: CheckedModule,
        platform: TargetPlatform
    ) -> [OptimizationDeclineNote] {
        var targetGroups: [String: Set<TargetArch>] = [:]
        for decl in checked.module.declarations {
            if case .function(let fn) = decl, fn.genericParams.isEmpty, !fn.isNative, let arch = fn.target,
                let range = fn.name.range(of: "__target_")
            {
                let base = String(fn.name[..<range.lowerBound])
                targetGroups[base, default: []].insert(arch)
            }
        }
        var notes: [OptimizationDeclineNote] = []
        for base in targetGroups.keys.sorted() {
            guard let arches = targetGroups[base], arches.contains(.scalar) else { continue }
            if platform.isLinux && platform != .linuxArm64 {
                if !arches.contains(.avx2) && !arches.contains(.avx512) {
                    notes.append(
                        OptimizationDeclineNote(
                            functionName: base,
                            pass: "target_dispatch",
                            reason:
                                "declined: no target(avx2)/target(avx512) variant for linuxX86_64 "
                                + "(falling back to target(scalar))"
                        )
                    )
                }
            } else if !platform.isWasm32 && !arches.contains(.neon) {
                notes.append(
                    OptimizationDeclineNote(
                        functionName: base,
                        pass: "target_dispatch",
                        reason:
                            "declined: no target(neon) variant for arm64 (falling back to target(scalar))"
                    )
                )
            }
        }
        return notes
    }

    public static func formatOptimizationNotesJSON(_ notes: [OptimizationDeclineNote]) -> String {
        var encoder = AemiJSON.JSONEncoder()
        encoder.prettyPrinted = true
        encoder.options.keyOrder = .sorted
        guard let data = try? encoder.encode(notes) else { return "[]" }
        return String(decoding: data, as: UTF8.self)
    }

    private static func collectInspectableFunctions(_ checked: CheckedModule) -> [(String, FunctionDecl)] {
        var out: [(String, FunctionDecl)] = []
        for decl in checked.module.declarations {
            switch decl {
                case .function(let fn) where !fn.isNative && fn.genericParams.isEmpty:
                    out.append((fn.name, fn))
                case .structDecl(let s) where s.genericParams.isEmpty:
                    for m in s.methods where !m.isNative && m.genericParams.isEmpty {
                        out.append(("\(s.name).\(m.name)", m))
                    }
                case .enumDecl(let e) where e.genericParams.isEmpty:
                    for m in e.methods where !m.isNative && m.genericParams.isEmpty {
                        out.append(("\(e.name).\(m.name)", m))
                    }
                default:
                    continue
            }
        }
        return out
    }

    private static func hasSecret64SpanParam(_ fn: FunctionDecl) -> Bool {
        for p in fn.params {
            if case .named(let name, let args) = p.type, name == "Span", let elem = args.first {
                if case .secret(let inner) = elem, case .named(let n, _) = inner,
                    n == "u64" || n == "i64" || n == "usize"
                {
                    return true
                }
            }
        }
        return false
    }
}
