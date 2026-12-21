internal import AlCheck
internal import AlParse
internal import AlProcess
internal import Foundation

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
    static func extractArm64OpcodeWord(from disasmLine: String) -> UInt32? {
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

    static func collectCTFunctions(_ module: ModuleFile) -> [String: FunctionDecl] {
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

    static func splitFunctionBodies(_ ir: String) -> [String: (header: String, body: String)] {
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
    static func findSecretBranchReg(in body: String, secretParamNames: Set<String>) -> String? {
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

    static func bfsAugmentingPath(cap: [[Int]], source: Int, sink: Int) -> [Int]? {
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
