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
            if platform == .darwinArm64, let dmpReg = findPotentialDmpStoreValue(in: block.body) {
                violations.append(
                    ConstantTimeIRViolation(
                        functionName: sym,
                        reason:
                            "potential Apple Silicon DMP (GoFetch) 64-bit secret store '\(dmpReg)' without 52-bit bound mask (< (1 << 52))"
                    )
                )
            }
        }
        return violations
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
        // Nodes reachable from `superSrc` in the residual graph define the S-side of the min-cut.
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

    /// Apple Silicon M1/M2 Data Memory-Dependent Prefetcher (DMP / GoFetch) audit:
    /// detects storing a 64-bit value directly from a secret parameter into heap/span memory
    /// without proving or masking the upper 12 bits (`and i64 ..., 4503599627370495` = `(1 << 52) - 1`).
    private static func findPotentialDmpStoreValue(in body: String) -> String? {
        var maskedRegs: Set<String> = []
        var ptrRegs: Set<String> = []
        for rawLine in body.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if let eq = line.range(of: " = ") {
                let lhs = String(line[..<eq.lowerBound])
                let rhs = String(line[eq.upperBound...])
                if rhs.hasPrefix("inttoptr i64 ") {
                    ptrRegs.insert(lhs)
                } else if rhs.hasPrefix("and i64 "), let comma = rhs.lastIndex(of: ",") {
                    let maskStr = rhs[rhs.index(after: comma)...].trimmingCharacters(in: .whitespaces)
                    if let maskVal = UInt64(maskStr), maskVal < (UInt64(1) << 52) {
                        maskedRegs.insert(lhs)
                    }
                } else if rhs.hasPrefix("zext i32 ") || rhs.hasPrefix("zext i16 ") || rhs.hasPrefix("zext i8 ") {
                    maskedRegs.insert(lhs)
                }
            }
        }
        for rawLine in body.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("store i64 %"), let comma = line.firstIndex(of: ",") else { continue }
            let valReg = String(line[line.index(line.startIndex, offsetBy: 10) ..< comma])
            let destPart = String(line[line.index(after: comma)...])
            // Flag heap/inttoptr stores of unmasked 64-bit values whose name indicates secret/key material.
            let isHeapStore = ptrRegs.contains { destPart.contains($0) }
            let isSecretNamed = valReg.contains("secret") || valReg.contains("key")
            if isHeapStore && isSecretNamed && !maskedRegs.contains(valReg) {
                return valReg
            }
        }
        return nil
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
