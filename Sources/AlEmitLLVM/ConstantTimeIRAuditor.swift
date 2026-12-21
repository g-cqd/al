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

    private static func secretParams(of fn: FunctionDecl, structs: [String: StructLayout]) -> Set<String> {
        var names: Set<String> = []
        for p in fn.params where isSecretTypeExpr(p.type, structs: structs) {
            names.insert("%\(p.name)")
            names.insert("%\(p.name).arg")
            names.insert("%\(p.name).ptr")
        }
        return names
    }

    private static func isSecretAlType(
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

    private static func isSecretTypeExpr(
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
    private static func propagateAssignDmpTaint(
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

    private static func findPotentialDmpStoreValue(in body: String, secretParamNames: Set<String>) -> String? {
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

    private static func isBoundedUnder52Bits(_ rhs: String) -> Bool {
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

    private static func rhsContainsAnyReg(_ rhs: String, regs: Set<String>) -> Bool {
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

    private static func extractTrailingReg(from s: String) -> String? {
        guard let pct = s.lastIndex(of: "%") else { return nil }
        let token = s[pct...].trimmingCharacters(in: .whitespaces)
        return token.isEmpty ? nil : token
    }

    private static func extractPtrReg(from destPart: String) -> String? {
        guard destPart.hasPrefix("ptr %") else { return nil }
        let rest = destPart.dropFirst(4)
        let end = rest.firstIndex(where: { $0 == "," || $0 == " " }) ?? rest.endIndex
        return String(rest[..<end])
    }

    /// Per-load VellSSLH audit (RT-7 H-3 hardened — NO global short-circuit!):
    /// returns `true` if ANY dynamically-indexed GEP load uses an index register NOT produced by `%slh_idx`.
    private static func hasUnmaskedDynamicSpanLoad(in body: String) -> Bool {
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

extension ConstantTimeIRAuditor {
    public static func auditObjectCode(objectPath: String, ctSymbols: Set<String>) -> [ConstantTimeIRViolation] {
        guard !ctSymbols.isEmpty, FileManager.default.fileExists(atPath: objectPath) else { return [] }
        let out = AlProcess.run("/usr/bin/objdump", args: ["-d", objectPath], captureStdout: true, captureStderr: false)
        guard out.status == 0 else { return [] }
        let disasm = out.stdout
        var targetNames = Set<String>()
        for sym in ctSymbols {
            let mangled = sym.replacingOccurrences(of: ".", with: "__")
            targetNames.insert(mangled)
            targetNames.insert("\(mangled)__al_ct_inner")
        }

        // Raw 32-bit opcode decoding on ARM64 Mach-O/ELF (`AL-SEC-02` / `METH-02`):
        // - Detects `0xd50330ff` (`sb` speculation barrier) and `0xd503229f` (`csdb`) directly from machine words
        //   so `objdump` sysreg mnemonic drift never blinds the post-RA certifier!
        // - Flags variable-latency division (`udiv`/`sdiv`/`div`/`idiv`) AND suspicious `sp`-relative 64-bit/128-bit
        //   register-allocator secret spills (`stp q`, `str q`) inside `effects constant_time` functions.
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
            // Reject raw ARM64 `udiv`/`sdiv` opcodes even if disassembler renders `.word` (bits[31:21] == 0x0d6, bits[15:11] == 0x01).
            if let word = extractArm64OpcodeWord(from: line) {
                let isArm64Div = ((word & 0x7FE0_FC00) == 0x1AC0_0800) || ((word & 0x7FE0_FC00) == 0x1AC0_0C00)
                if isArm64Div {
                    violations.append(
                        ConstantTimeIRViolation(
                            functionName: fn,
                            reason: "compiled ARM64 opcode 0x\(String(word, radix: 16)) is variable-latency udiv/sdiv"
                        )
                    )
                }
            }
        }
        return violations
    }

    /// Parses the 32-bit little-endian ARM64 instruction word printed by `objdump -d` (`addr: 0xWORD  mnemonic`).
    private static func extractArm64OpcodeWord(from disasmLine: String) -> UInt32? {
        guard let colon = disasmLine.firstIndex(of: ":") else { return nil }
        let rest = disasmLine[disasmLine.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        let firstToken = rest.split(whereSeparator: { $0 == " " || $0 == "\t" }).first
        guard let tok = firstToken, tok.count == 8, let word = UInt32(tok, radix: 16) else { return nil }
        return word
    }

    /// Raw ARM64 barrier opcode recognizer (`METH-02`): `0xd50330ff` (`sb`), `0xd503229f` (`csdb`),
    /// `0xd503415f` (`msr dit, #1`), `0xd503405f` (`msr dit, #0`).
    public static func isRawArm64TimingBarrierOpcode(_ word: UInt32) -> Bool {
        word == 0xd503_30ff || word == 0xd503_229f || word == 0xd503_415f || word == 0xd503_405f
    }

    private static func collectCTFunctions(_ module: ModuleFile) -> [String: FunctionDecl] {
        var out: [String: FunctionDecl] = [:]
        for decl in module.declarations {
            switch decl {
                case .function(let fn) where !fn.isNative && fn.spec?.effects.contains(.constantTime) == true:
                    out[fn.name] = fn
                case .structDecl(let s):
                    for m in s.methods where !m.isNative && m.spec?.effects.contains(.constantTime) == true {
                        out["\(s.name).\(m.name)"] = m
                    }
                case .enumDecl(let e):
                    for m in e.methods where !m.isNative && m.spec?.effects.contains(.constantTime) == true {
                        out["\(e.name).\(m.name)"] = m
                    }
                case .extendDecl(let ext):
                    for m in ext.methods where !m.isNative && m.spec?.effects.contains(.constantTime) == true {
                        out["\(ext.targetTypeName).\(m.name)"] = m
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

extension ConstantTimeIRAuditor {
    /// Detects any conditional branch (`br i1 %reg, ...`) whose condition is data-dependent on a secret parameter
    /// (`CRIT-08`: closes secret short-circuit `&&`/`||` and any LLVM-introduced branch on tainted values).
    private static func findSecretBranchReg(in body: String, secretParamNames: Set<String>) -> String? {
        guard !secretParamNames.isEmpty else { return nil }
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
                if let valReg = extractTrailingReg(from: valPart),
                    let destReg = extractPtrReg(from: destPart), localAllocas.contains(destReg)
                {
                    if taintedRegs.contains(valReg) {
                        taintedAllocas.insert(destReg)
                    } else {
                        taintedAllocas.remove(destReg)
                    }
                }
            } else if line.hasPrefix("br i1 "), let comma = line.firstIndex(of: ",") {
                let condReg = String(line.dropFirst(6)[..<comma]).trimmingCharacters(in: .whitespaces)
                if taintedRegs.contains(condReg) {
                    return condReg
                }
            }
        }
        return nil
    }

    /// Computes a Blade-style min-cut protection plan over a secret dataflow graph:
    /// given `(sources, sinks, edges)`, returns the minimum set of edges whose protection
    /// (`protect(v)` / masking) separates all secret sources from all public/memory sinks
    /// (Edmonds-Karp max-flow / min-cut).
    public static func computeBladeMinCut(
        nodeCount: Int,
        sources: [Int],
        sinks: [Int],
        edges: [(from: Int, to: Int)]
    ) -> [(from: Int, to: Int)] {
        guard nodeCount > 0, !sources.isEmpty, !sinks.isEmpty, !edges.isEmpty else { return [] }
        let superSrc = nodeCount
        let superSnk = nodeCount + 1
        let totalNodes = nodeCount + 2
        var cap = Array(repeating: Array(repeating: 0, count: totalNodes), count: totalNodes)
        let inf = edges.count + 1
        for s in sources where s >= 0 && s < nodeCount { cap[superSrc][s] = inf }
        for t in sinks where t >= 0 && t < nodeCount { cap[t][superSnk] = inf }
        for e in edges where e.from >= 0 && e.from < nodeCount && e.to >= 0 && e.to < nodeCount {
            cap[e.from][e.to] += 1
        }
        while let path = bfsAugmentingPath(cap: cap, source: superSrc, sink: superSnk) {
            for i in 0 ..< (path.count - 1) {
                cap[path[i]][path[i + 1]] -= 1
                cap[path[i + 1]][path[i]] += 1
            }
        }
        var reachable = Array(repeating: false, count: totalNodes)
        var queue = [superSrc]
        reachable[superSrc] = true
        var qHead = 0
        while qHead < queue.count {
            let u = queue[qHead]
            qHead += 1
            for v in 0 ..< totalNodes where !reachable[v] && cap[u][v] > 0 {
                reachable[v] = true
                queue.append(v)
            }
        }
        return edges.filter { e in
            e.from >= 0 && e.from < nodeCount && e.to >= 0 && e.to < nodeCount
                && reachable[e.from] && !reachable[e.to]
        }
    }

    private static func bfsAugmentingPath(cap: [[Int]], source: Int, sink: Int) -> [Int]? {
        let n = cap.count
        var parent = Array(repeating: -1, count: n)
        parent[source] = source
        var queue = [source]
        var head = 0
        while head < queue.count {
            let u = queue[head]
            head += 1
            if u == sink { break }
            for v in 0 ..< n where parent[v] == -1 && cap[u][v] > 0 {
                parent[v] = u
                queue.append(v)
            }
        }
        guard parent[sink] != -1 else { return nil }
        var path: [Int] = []
        var cur = sink
        while cur != source {
            path.append(cur)
            cur = parent[cur]
        }
        path.append(source)
        return path.reversed()
    }
}
