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
        platform: LLVMEmitter.TargetPlatform = .darwinArm64,
        splitSecretsForDMP: Bool = false
    ) -> [ConstantTimeIRViolation] {
        let ir = LLVMEmitter.emit(checked, platform: platform, splitSecretsForDMP: splitSecretsForDMP)
        return audit(llvmIR: ir, checked: checked, platform: platform)
    }

    public static func audit(
        llvmIR ir: String,
        checked: CheckedModule,
        platform: LLVMEmitter.TargetPlatform = .darwinArm64
    ) -> [ConstantTimeIRViolation] {
        let ctFns = collectCTFunctions(checked.module)
        guard !ctFns.isEmpty else { return [] }
        let bodies = splitFunctionBodies(ir)

        var violations: [ConstantTimeIRViolation] = []
        for sym in ctFns.keys.sorted() {
            let llvmName = sym.replacingOccurrences(of: ".", with: "__")
            guard let block = bodies[llvmName], let fnDecl = ctFns[sym] else { continue }
            let secParams = secretParams(of: fnDecl, structs: checked.structLayouts)
            var targets: [(name: String, block: (header: String, body: String), needDit: Bool)] = [
                (sym, block, true)
            ]
            if let inner = bodies["\(llvmName)__al_ct_inner"] {
                targets.append(("\(sym)__al_ct_inner", inner, false))
            }
            for t in targets {
                if !t.block.header.contains("speculative_load_hardening") {
                    violations.append(
                        ConstantTimeIRViolation(
                            functionName: t.name,
                            reason: "missing LLVM 'speculative_load_hardening' attribute"
                        )
                    )
                }
                let hasBarrier =
                    !t.needDit
                    || (platform == .linuxX86_64
                        ? t.block.body.contains("\"lfence\"")
                        : (platform == .linuxArm64
                            ? t.block.body.contains("\"csdb\"")
                            : (t.block.body.contains("@timingsafe_enable_if_supported")
                                && (t.block.body.contains("\"sb\"") || t.block.body.contains("csdb")))))
                if !hasBarrier {
                    violations.append(
                        ConstantTimeIRViolation(
                            functionName: t.name,
                            reason: "missing hardware timing-safe prologue/epilogue barrier"
                        )
                    )
                }
                for forbidden in [" sdiv ", " udiv ", " srem ", " urem "] where t.block.body.contains(forbidden) {
                    violations.append(
                        ConstantTimeIRViolation(
                            functionName: t.name,
                            reason:
                                "emits variable-latency instruction '\(forbidden.trimmingCharacters(in: .whitespaces))'"
                        )
                    )
                }
                if hasUnmaskedDynamicSpanLoad(in: t.block.body) {
                    violations.append(
                        ConstantTimeIRViolation(
                            functionName: t.name,
                            reason: "missing VellSSLH speculative-load index masking ('%slh_idx') before span load"
                        )
                    )
                }
                if let branchReg = findSecretBranchReg(in: t.block.body, secretParamNames: secParams) {
                    violations.append(
                        ConstantTimeIRViolation(
                            functionName: t.name,
                            reason:
                                "secret-dependent conditional branch on '\(branchReg)' inside 'effects constant_time'"
                        )
                    )
                }
                if platform == .darwinArm64,
                    let dmpReg = findPotentialDmpStoreValue(in: t.block.body, secretParamNames: secParams)
                {
                    violations.append(
                        ConstantTimeIRViolation(
                            functionName: t.name,
                            reason:
                                "potential Apple Silicon DMP (GoFetch) 64-bit secret store '\(dmpReg)' without 52-bit bound mask (< (1 << 52))"
                        )
                    )
                }
            }
        }
        return violations
    }

    static func secretParams(of fn: FunctionDecl, structs: [String: StructLayout]) -> Set<String> {
        var names: Set<String> = []
        for p in fn.params where isSecretTypeExpr(p.type, structs: structs) {
            names.insert("%\(p.name)")
            names.insert("%\(p.name).arg")
            names.insert("%\(p.name).ptr")
        }
        return names
    }

    static func isSecretAlType(
        _ ty: AlType,
        structs: [String: StructLayout],
        visited: inout Set<String>
    ) -> Bool {
        switch ty {
            case .secret: return true
            case .span(let elem): return isSecretAlType(elem, structs: structs, visited: &visited)
            case .structType(let sName), .linear(let sName):
                guard visited.insert(sName).inserted, let layout = structs[sName] else { return false }
                return layout.fields.contains { isSecretAlType($0.type, structs: structs, visited: &visited) }
            case .untrusted(let i): return isSecretAlType(i, structs: structs, visited: &visited)
            default: return false
        }
    }

    static func isSecretTypeExpr(
        _ ty: TypeExpr,
        structs: [String: StructLayout],
        visited: Set<String> = []
    ) -> Bool {
        switch ty {
            case .secret: return true
            case .named(let sName, let args) where args.isEmpty:
                var seen = visited
                guard seen.insert(sName).inserted, let layout = structs[sName] else { return false }
                return layout.fields.contains { isSecretAlType($0.type, structs: structs, visited: &seen) }
            case .named(_, let args):
                return args.contains { isSecretTypeExpr($0, structs: structs, visited: visited) }
            case .optional(let i), .untrusted(let i), .linear(let i):
                return isSecretTypeExpr(i, structs: structs, visited: visited)
            default: return false
        }
    }

    /// Apple Silicon M1/M2 Data Memory-Dependent Prefetcher (DMP / GoFetch) audit (RT-7 H-3 hardened):
    /// tracks SSA taint forward from ALL `secret`-typed parameters (not just registers named "secret"/"key"!)
    /// through arithmetic/bitwise/select/alloca slots, clearing taint ONLY on `< (1 << 52)` masking or
    /// narrow `zext`, and flags ANY unmasked 64-bit tainted store into an escaped pointer (`Span` GEP or `inttoptr`).
    static func propagateAssignDmpTaint(
        lhs: String,
        rhs: String,
        localAllocas: inout Set<String>,
        taintedAllocas: inout Set<String>,
        taintedRegs: inout Set<String>
    ) {
        if rhs.hasPrefix("alloca ") {
            localAllocas.insert(lhs)
            return
        }
        if isBoundedUnder52Bits(rhs) {
            taintedRegs.remove(lhs)
            return
        }
        if rhs.hasPrefix("getelementptr ") {
            if taintedAllocas.contains(where: { rhs.contains("ptr \($0)") })
                || rhsContainsAnyReg(rhs, regs: taintedRegs)
            {
                taintedAllocas.insert(lhs)
            }
            return
        }
        if rhs.hasPrefix("load ") {
            if taintedAllocas.contains(where: { rhs.contains("ptr \($0)") })
                || rhsContainsAnyReg(rhs, regs: taintedRegs)
            {
                taintedRegs.insert(lhs)
            }
            return
        }
        if rhsContainsAnyReg(rhs, regs: taintedRegs) {
            taintedRegs.insert(lhs)
        }
    }

    static func findPotentialDmpStoreValue(in body: String, secretParamNames: Set<String>) -> String? {
        var taintedRegs = secretParamNames
        var localAllocas: Set<String> = []
        var taintedAllocas: Set<String> = []

        for rawLine in body.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if let eq = line.range(of: " = ") {
                propagateAssignDmpTaint(
                    lhs: String(line[..<eq.lowerBound]),
                    rhs: String(line[eq.upperBound...]),
                    localAllocas: &localAllocas,
                    taintedAllocas: &taintedAllocas,
                    taintedRegs: &taintedRegs
                )
            } else if line.hasPrefix("store "), let comma = line.firstIndex(of: ",") {
                let valPart = String(line[..<comma])
                let destPart = String(line[line.index(after: comma)...]).trimmingCharacters(in: .whitespaces)
                guard let valReg = extractTrailingReg(from: valPart) else { continue }
                let isTainted = taintedRegs.contains(valReg)
                if let destReg = extractPtrReg(from: destPart), localAllocas.contains(destReg) {
                    if isTainted { taintedAllocas.insert(destReg) } else { taintedAllocas.remove(destReg) }
                    continue
                }
                if line.hasPrefix("store i64 ") || line.hasPrefix("store <2 x i64> ")
                    || line.hasPrefix("store <4 x i64> "), isTainted
                {
                    return valReg
                }
            }
        }
        return nil
    }

    static func isBoundedUnder52Bits(_ rhs: String) -> Bool {
        if rhs.hasPrefix("zext i32 ") || rhs.hasPrefix("zext i16 ") || rhs.hasPrefix("zext i8 ")
            || rhs.hasPrefix("zext i1 ")
        {
            return true
        }
        if rhs.hasPrefix("and i64 "), let comma = rhs.lastIndex(of: ",") {
            let maskStr = rhs[rhs.index(after: comma)...].trimmingCharacters(in: .whitespaces)
            if let maskVal = UInt64(maskStr), maskVal < (UInt64(1) << 52) {
                return true
            }
        }
        return false
    }

    static func rhsContainsAnyReg(_ rhs: String, regs: Set<String>) -> Bool {
        for reg in regs where rhs.contains(reg) {
            if let r = rhs.range(of: reg) {
                let next = r.upperBound
                if next == rhs.endIndex
                    || (!rhs[next].isLetter && !rhs[next].isNumber && rhs[next] != "_" && rhs[next] != ".")
                {
                    return true
                }
            }
        }
        return false
    }

    static func extractTrailingReg(from s: String) -> String? {
        guard let pct = s.lastIndex(of: "%") else { return nil }
        let token = s[pct...].trimmingCharacters(in: .whitespaces)
        return token.isEmpty ? nil : token
    }

    static func extractPtrReg(from destPart: String) -> String? {
        guard destPart.hasPrefix("ptr %") else { return nil }
        let rest = destPart.dropFirst(4)
        let end = rest.firstIndex(where: { $0 == "," || $0 == " " }) ?? rest.endIndex
        return String(rest[..<end])
    }

    /// Per-load VellSSLH audit (RT-7 H-3 hardened — NO global short-circuit!):
    /// returns `true` if ANY dynamically-indexed GEP load uses an index register NOT produced by `%slh_idx`.
    static func hasUnmaskedDynamicSpanLoad(in body: String) -> Bool {
        var slhMaskedRegs: Set<String> = []
        var unmaskedDynamicGepRegs: Set<String> = []
        for rawLine in body.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if let eqRange = line.range(of: " = ") {
                let lhs = String(line[..<eqRange.lowerBound])
                let rhs = String(line[eqRange.upperBound...])
                if lhs.hasPrefix("%slh_idx") {
                    slhMaskedRegs.insert(lhs)
                    continue
                }
                if rhs.hasPrefix("getelementptr inbounds "), let lastComma = rhs.lastIndex(of: ",") {
                    let idxPart = rhs[rhs.index(after: lastComma)...].trimmingCharacters(in: .whitespaces)
                    if let idxReg = extractTrailingReg(from: idxPart), !slhMaskedRegs.contains(idxReg) {
                        unmaskedDynamicGepRegs.insert(lhs)
                    }
                    continue
                }
                if rhs.hasPrefix("load "), !unmaskedDynamicGepRegs.isEmpty {
                    for reg in unmaskedDynamicGepRegs
                    where rhs.hasSuffix("ptr \(reg)") || rhs.contains("ptr \(reg),") {
                        return true
                    }
                }
            }
        }
        return false
    }

    /// Disassembles a compiled Mach-O/ELF `.o` file via `/usr/bin/objdump -d` and audits every
    /// `effects constant_time` symbol to verify LLVM optimization did not introduce variable-latency
    /// division (`udiv`/`sdiv`/`div`/`idiv`) instructions in final machine code.
}
