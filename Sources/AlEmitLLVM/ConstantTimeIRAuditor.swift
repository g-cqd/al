public import AlCheck
internal import AlParse
internal import AlProcess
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
            if hasUnmaskedDynamicSpanLoad(in: block.body) {
                violations.append(
                    ConstantTimeIRViolation(
                        functionName: sym,
                        reason: "missing VellSSLH speculative-load index masking ('%slh_idx') before span load"
                    )
                )
            }
        }
        return violations
    }

    /// Returns `true` if `body` loads from a dynamically-indexed GEP (`%gep = getelementptr ..., i64 %reg`
    /// followed by `= load ..., ptr %gep`) without VellSSLH `%slh_idx` masking.
    private static func hasUnmaskedDynamicSpanLoad(in body: String) -> Bool {
        if body.contains("%slh_idx") { return false }
        var dynamicGepRegs: Set<String> = []
        for rawLine in body.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if let eqRange = line.range(of: " = getelementptr inbounds ") {
                let reg = String(line[..<eqRange.lowerBound])
                if let lastComma = line.lastIndex(of: ",") {
                    let idxPart = line[line.index(after: lastComma)...].trimmingCharacters(in: .whitespaces)
                    // Dynamic index register (e.g. `i64 %idx` or `i64 %gep_idx`) vs constant (`i64 0`).
                    if idxPart.contains("%") {
                        dynamicGepRegs.insert(reg)
                    }
                }
            } else if line.contains(" = load "), !dynamicGepRegs.isEmpty {
                for reg in dynamicGepRegs where line.hasSuffix("ptr \(reg)") || line.contains("ptr \(reg),") {
                    return true
                }
            }
        }
        return false
    }

    /// Disassembles a compiled Mach-O/ELF `.o` file via `/usr/bin/objdump -d` and audits every
    /// `effects constant_time` symbol to verify LLVM optimization did not introduce variable-latency
    /// division (`udiv`/`sdiv`/`div`/`idiv`) instructions in final machine code.
    public static func auditObjectCode(objectPath: String, ctSymbols: Set<String>) -> [ConstantTimeIRViolation] {
        guard !ctSymbols.isEmpty, FileManager.default.fileExists(atPath: objectPath) else { return [] }
        let out = AlProcess.run("/usr/bin/objdump", args: ["-d", objectPath], captureStdout: true, captureStderr: false)
        guard out.status == 0 else { return [] }
        let disasm = out.stdout
        let targetNames = Set(ctSymbols.map { $0.replacingOccurrences(of: ".", with: "__") })

        var activeFn: String?
        var violations: [ConstantTimeIRViolation] = []
        for rawLine in disasm.split(separator: "\n") {
            let line = String(rawLine)
            if line.hasSuffix(">:"), let lt = line.firstIndex(of: "<"), let gt = line.firstIndex(of: ">") {
                var sym = String(line[line.index(after: lt) ..< gt])
                if sym.hasPrefix("_") { sym.removeFirst() }
                activeFn = targetNames.contains(sym) ? sym : nil
                continue
            }
            guard let fn = activeFn else { continue }
            for badInst in ["\tudiv\t", "\tsdiv\t", "\tdiv\t", "\tidiv\t", " udiv ", " sdiv "]
            where line.contains(badInst) {
                violations.append(
                    ConstantTimeIRViolation(
                        functionName: fn,
                        reason:
                            "compiled machine code contains variable-latency instruction '\(badInst.trimmingCharacters(in: .whitespaces))'"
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
