public import AlCheck
internal import AlParse
internal import Foundation

/// Machine/IR-level constant-time audit violation detected in emitted LLVM IR.
public struct ConstantTimeIRViolation: Sendable, Equatable, Codable {
    public let functionName: String
    public let reason: String
}

/// Audits emitted LLVM IR for every `effects constant_time` function (Jasmin/Pitchfork style):
/// verifies hardware DIT/CSDB or LFENCE barriers, `speculative_load_hardening`, and absence of
/// variable-latency division/remainder (`sdiv`/`udiv`/`srem`/`urem`).
public enum ConstantTimeIRAuditor {
    public static func audit(
        checked: CheckedModule,
        platform: LLVMEmitter.TargetPlatform = .darwinArm64
    ) -> [ConstantTimeIRViolation] {
        let ctSymbols = collectCTSymbols(checked.module)
        guard !ctSymbols.isEmpty else { return [] }
        let ir = LLVMEmitter.emit(checked, platform: platform)
        let bodies = splitFunctionBodies(ir)

        var violations: [ConstantTimeIRViolation] = []
        for sym in ctSymbols.sorted() {
            let llvmName = sym.replacingOccurrences(of: ".", with: "__")
            guard let block = bodies[llvmName] else { continue }
            if !block.header.contains("speculative_load_hardening") {
                violations.append(
                    ConstantTimeIRViolation(
                        functionName: sym,
                        reason: "missing LLVM 'speculative_load_hardening' attribute"
                    )
                )
            }
            let hasBarrier =
                platform == .linuxX86_64
                ? block.body.contains("\"lfence\"")
                : (block.body.contains("@timingsafe_enable_if_supported") && block.body.contains("\"csdb\""))
            if !hasBarrier {
                violations.append(
                    ConstantTimeIRViolation(
                        functionName: sym,
                        reason: "missing hardware timing-safe prologue/epilogue barrier"
                    )
                )
            }
            for forbidden in [" sdiv ", " udiv ", " srem ", " urem "] where block.body.contains(forbidden) {
                violations.append(
                    ConstantTimeIRViolation(
                        functionName: sym,
                        reason: "emits variable-latency instruction '\(forbidden.trimmingCharacters(in: .whitespaces))'"
                    )
                )
            }
        }
        return violations
    }

    private static func collectCTSymbols(_ module: ModuleFile) -> Set<String> {
        var out: Set<String> = []
        for decl in module.declarations {
            switch decl {
                case .function(let fn) where !fn.isNative && fn.spec?.effects.contains(.constantTime) == true:
                    out.insert(fn.name)
                case .structDecl(let s):
                    for m in s.methods where !m.isNative && m.spec?.effects.contains(.constantTime) == true {
                        out.insert("\(s.name).\(m.name)")
                    }
                default: break
            }
        }
        return out
    }

    private static func splitFunctionBodies(_ ir: String) -> [String: (header: String, body: String)] {
        var map: [String: (header: String, body: String)] = [:]
        var currentName: String?
        var currentHeader = ""
        var currentLines: [String] = []
        for line in ir.split(separator: "\n", omittingEmptySubsequences: false) {
            let s = String(line)
            if s.hasPrefix("define "), let atIdx = s.firstIndex(of: "@") {
                let afterAt = s[s.index(after: atIdx)...]
                if let paren = afterAt.firstIndex(of: "(") {
                    currentName = String(afterAt[..<paren])
                    currentHeader = s
                    currentLines = []
                }
            } else if currentName != nil {
                if s == "}" {
                    if let name = currentName {
                        map[name] = (currentHeader, currentLines.joined(separator: "\n"))
                    }
                    currentName = nil
                } else {
                    currentLines.append(s)
                }
            }
        }
        return map
    }
}
