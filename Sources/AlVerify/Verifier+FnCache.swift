internal import AlCheck
internal import AlParse
internal import Foundation
internal import Synchronization

/// Sound, exact-`Equatable`, Merkle-DAG in-process function verification cache (`FnReceiptCache`).
///
/// Across multi-file commands (`al verify std/`, `al doc std`, `al test std/`), imported helpers like
/// `FloatMath.clamp`, `ColorRGB.fromRGBA8`, and `UISceneStore.loadU32` are reachable from dozens of
/// modules. Because `Verifier.verify` processes functions in topological dependency waves, each
/// function's cache key folds its exact `FunctionDecl`, `FunctionSignature`, `SafetyPolicy`,
/// `TargetFacts` key, `protocolLaws`, transitively referenced `StructLayout`/`EnumLayout` definitions,
/// and exact hash-consed `FnCacheKey` references (plus `verified`/`contradictory` flags) for every
/// callee, initializer, and constant it can inspect.
///
/// Soundness guarantees:
/// - **Zero hash-collision risk:** Lookup checks exact `Equatable` equality (with O(1) pointer fast-path
///   on shared canonicalized callee keys).
/// - **Fail-closed on recursion / cycles:** Any function calling a same-wave or unkeyed non-native
///   function returns `nil` and runs `verifyFunction` live.
/// - **Never persisted to disk & cleared with `ProofCache.shared.clear()`**, bounded at `16_384` entries,
///   and **completely bypassed** under `--certify-rup` (`certifyRUP == true`) or `AL_NO_FN_CACHE=1`.
extension Verifier {
    struct ProtocolLawEntry: Equatable, Sendable {
        let proto: String
        let ensures: [Expr]
    }

    struct StructInvariantEntry: Equatable, Sendable {
        let typeName: String
        let predicates: [Expr]
    }

    enum CalleeDepKind: Equatable, @unchecked Sendable {
        case merkle(FnCacheKey)
        case inlineDecl(FunctionDecl, FunctionSignature)
    }

    struct CalleeDep: Equatable, @unchecked Sendable {
        let name: String
        let verified: Bool
        let contradictory: Bool
        let kind: CalleeDepKind
    }

    final class FnCacheKey: Hashable, @unchecked Sendable {
        let precomputedHash: Int
        let qualifiedName: String
        let enclosingType: String?
        let policy: SafetyPolicy
        let targetCacheKey: String
        let fn: FunctionDecl
        let sig: FunctionSignature
        let protocolLaws: [ProtocolLawEntry]
        let usedStructs: [StructLayout]
        let usedEnums: [EnumLayout]
        let usedInvariants: [StructInvariantEntry]
        let calleeDeps: [CalleeDep]

        init(
            qualifiedName: String,
            enclosingType: String?,
            policy: SafetyPolicy,
            targetCacheKey: String,
            fn: FunctionDecl,
            sig: FunctionSignature,
            protocolLaws: [ProtocolLawEntry],
            usedStructs: [StructLayout],
            usedEnums: [EnumLayout],
            usedInvariants: [StructInvariantEntry],
            calleeDeps: [CalleeDep]
        ) {
            self.qualifiedName = qualifiedName
            self.enclosingType = enclosingType
            self.policy = policy
            self.targetCacheKey = targetCacheKey
            self.fn = fn
            self.sig = sig
            self.protocolLaws = protocolLaws
            self.usedStructs = usedStructs
            self.usedEnums = usedEnums
            self.usedInvariants = usedInvariants
            self.calleeDeps = calleeDeps

            var h = Hasher()
            h.combine(qualifiedName)
            h.combine(enclosingType)
            h.combine(policy)
            h.combine(targetCacheKey)
            h.combine(fn.name)
            h.combine(fn.params.count)
            h.combine(fn.isNative)
            h.combine(fn.isAsync)
            h.combine(fn.isThrows)
            h.combine(fn.body.statements.count)
            h.combine(fn.body.trailingExpr != nil)
            h.combine(fn.spec?.requires.count ?? 0)
            h.combine(fn.spec?.ensures.count ?? 0)
            h.combine(sig.params.count)
            h.combine(protocolLaws.count)
            for s in usedStructs {
                h.combine(s.name)
                h.combine(s.fields.count)
            }
            for e in usedEnums {
                h.combine(e.name)
                h.combine(e.cases.count)
            }
            for inv in usedInvariants {
                h.combine(inv.typeName)
                h.combine(inv.predicates.count)
            }
            for dep in calleeDeps {
                h.combine(dep.name)
                h.combine(dep.verified)
                h.combine(dep.contradictory)
                switch dep.kind {
                    case .merkle(let k): h.combine(k.precomputedHash)
                    case .inlineDecl(let d, _):
                        h.combine(d.name)
                        h.combine(d.body.statements.count)
                }
            }
            self.precomputedHash = h.finalize()
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(precomputedHash)
        }

        static func == (lhs: FnCacheKey, rhs: FnCacheKey) -> Bool {
            if lhs === rhs { return true }
            if lhs.precomputedHash != rhs.precomputedHash { return false }
            return lhs.qualifiedName == rhs.qualifiedName
                && lhs.enclosingType == rhs.enclosingType
                && lhs.policy == rhs.policy
                && lhs.targetCacheKey == rhs.targetCacheKey
                && lhs.sig == rhs.sig
                && lhs.protocolLaws == rhs.protocolLaws
                && lhs.usedStructs == rhs.usedStructs
                && lhs.usedEnums == rhs.usedEnums
                && lhs.usedInvariants == rhs.usedInvariants
                && lhs.calleeDeps == rhs.calleeDeps
                && lhs.fn == rhs.fn
        }
    }

    final class FnReceiptCache: @unchecked Sendable {
        static let shared = FnReceiptCache()
        private static let maxEntries = 16_384
        private let lock = NSLock()
        private var table: [FnCacheKey: (key: FnCacheKey, receipt: FunctionProofReceipt)] = [:]

        func lookup(_ key: FnCacheKey) -> (key: FnCacheKey, receipt: FunctionProofReceipt)? {
            lock.lock()
            defer { lock.unlock() }
            return table[key]
        }

        func store(key: FnCacheKey, receipt: FunctionProofReceipt) {
            lock.lock()
            defer { lock.unlock() }
            if table.count >= Self.maxEntries, table[key] == nil {
                table.removeAll(keepingCapacity: true)
            }
            table[key] = (key, receipt)
        }

        func clear() {
            lock.lock()
            defer { lock.unlock() }
            table.removeAll()
        }
    }

    struct FnKeyIndex {
        let initsByType: [String: [String]]
        let methodsByType: [String: [String: [String]]]
        let freeOverloadsByName: [String: [String]]

        init(fnTable: [String: (decl: FunctionDecl, sig: FunctionSignature)]) {
            var inits: [String: [String]] = [:]
            var methods: [String: [String: [String]]] = [:]
            var freeOverloads: [String: [String]] = [:]
            for qual in fnTable.keys {
                if let dot = qual.lastIndex(of: ".") {
                    let owner = String(qual[..<dot])
                    let member = String(qual[qual.index(after: dot)...])
                    if member == "init" || member.hasPrefix("init__ov") {
                        inits[owner, default: []].append(qual)
                    } else {
                        let baseName = member.range(of: "__ov").map { String(member[..<$0.lowerBound]) } ?? member
                        methods[owner, default: [:]][baseName, default: []].append(qual)
                    }
                } else {
                    let baseName = qual.range(of: "__ov").map { String(qual[..<$0.lowerBound]) } ?? qual
                    freeOverloads[baseName, default: []].append(qual)
                }
            }
            self.initsByType = inits.mapValues { $0.sorted() }
            self.methodsByType = methods.mapValues { $0.mapValues { $0.sorted() } }
            self.freeOverloadsByName = freeOverloads.mapValues { $0.sorted() }
        }
    }

    struct FnKeyContext {
        let checked: CheckedModule
        let fnTable: [String: (decl: FunctionDecl, sig: FunctionSignature)]
        let keyIndex: FnKeyIndex
        let verifiedFunctions: Set<String>
        let contradictoryContracts: Set<String>
        let merkleKeys: [String: FnCacheKey]
    }

    struct WaveVerifyInput {
        let items: [(qualified: String, enclosing: String?, fn: FunctionDecl)]
        let checked: CheckedModule
        let fnTable: [String: (decl: FunctionDecl, sig: FunctionSignature)]
        let protoLaws: [String: [(proto: String, ensures: [Expr])]]
        let shouldCertify: Bool
        var stepBudget: Int = 1_000_000
    }

    static func verifyAllFunctionWaves(_ input: WaveVerifyInput) -> [FunctionProofReceipt] {
        var verifiedFunctions: Set<String> = []
        var merkleKeys: [String: FnCacheKey] = [:]
        var receipts: [FunctionProofReceipt] = []
        let keyIndex = FnKeyIndex(fnTable: input.fnTable)
        let useFnCache =
            !input.shouldCertify && ProofCache.shared.isEnabled
            && ProcessInfo.processInfo.environment["AL_NO_FN_CACHE"] != "1"
        let contradictions = specContradictions(of: input.items, in: input.checked)
        let contradictionSet = Set(contradictions.keys)
        let waves = groupIntoDependencyWaves(input.items)

        for wave in waves {
            let snapshotVerified = verifiedFunctions
            let snapshotKeys = merkleKeys
            let waveResults: [(receipt: FunctionProofReceipt?, key: FnCacheKey?)]
            if wave.count == 1 {
                waveResults = [
                    verifySingleItem(
                        wave[0],
                        input: input,
                        keyIndex: keyIndex,
                        useFnCache: useFnCache,
                        contradictions: contradictions,
                        contradictionSet: contradictionSet,
                        snapshotVerified: snapshotVerified,
                        snapshotKeys: snapshotKeys
                    )
                ]
            } else {
                let slots = Mutex<[(receipt: FunctionProofReceipt?, key: FnCacheKey?)]>(
                    Array(repeating: (nil, nil), count: wave.count)
                )
                DispatchQueue.concurrentPerform(iterations: wave.count) { idx in
                    let r = verifySingleItem(
                        wave[idx],
                        input: input,
                        keyIndex: keyIndex,
                        useFnCache: useFnCache,
                        contradictions: contradictions,
                        contradictionSet: contradictionSet,
                        snapshotVerified: snapshotVerified,
                        snapshotKeys: snapshotKeys
                    )
                    slots.withLock { $0[idx] = r }
                }
                waveResults = slots.withLock { $0 }
            }
            for entry in waveResults {
                guard let receipt = entry.receipt else { continue }
                if receipt.status == .proven, receipt.smtHash != "native-abi" {
                    verifiedFunctions.insert(receipt.functionName)
                }
                if let key = entry.key { merkleKeys[receipt.functionName] = key }
                receipts.append(receipt)
            }
        }
        return receipts
    }

    // swiftlint:disable:next function_parameter_count
    private static func verifySingleItem(
        _ item: (qualified: String, enclosing: String?, fn: FunctionDecl),
        input: WaveVerifyInput,
        keyIndex: FnKeyIndex,
        useFnCache: Bool,
        contradictions: [String: SpecContradiction],
        contradictionSet: Set<String>,
        snapshotVerified: Set<String>,
        snapshotKeys: [String: FnCacheKey]
    ) -> (receipt: FunctionProofReceipt?, key: FnCacheKey?) {
        if let kind = contradictions[item.qualified] { return (contradictionReceipt(item.qualified, kind), nil) }
        if item.fn.isNative {
            return (
                FunctionProofReceipt(
                    functionName: item.qualified,
                    obligationsChecked: 0,
                    status: .proven,
                    smtHash: "native-abi"
                ),
                nil
            )
        }
        guard input.checked.module.policy >= .safe else {
            return (
                FunctionProofReceipt(
                    functionName: item.qualified,
                    obligationsChecked: 0,
                    status: .deferred(reason: "draft-skipped"),
                    smtHash: "draft-skipped"
                ),
                nil
            )
        }
        guard let sig = input.checked.functionTypes[item.qualified] else { return (nil, nil) }
        let fnLaws = input.protoLaws[item.qualified] ?? []
        let cacheKey: FnCacheKey? =
            useFnCache
            ? buildFnCacheKey(
                item: item,
                sig: sig,
                protocolLaws: fnLaws,
                context: FnKeyContext(
                    checked: input.checked,
                    fnTable: input.fnTable,
                    keyIndex: keyIndex,
                    verifiedFunctions: snapshotVerified,
                    contradictoryContracts: contradictionSet,
                    merkleKeys: snapshotKeys
                )
            )
            : nil
        if let cacheKey, let hit = FnReceiptCache.shared.lookup(cacheKey) {
            return (hit.receipt, hit.key)
        }
        let receipt = verifyFunction(
            VerifyRequest(
                fn: item.fn,
                qualifiedName: item.qualified,
                enclosingType: item.enclosing,
                policy: input.checked.module.policy,
                sig: sig,
                structLayouts: input.checked.structLayouts,
                enumLayouts: input.checked.enumLayouts,
                structInvariants: input.checked.structInvariants,
                fnTable: input.fnTable,
                verifiedFunctions: snapshotVerified,
                contradictoryContracts: contradictionSet,
                protocolLaws: fnLaws,
                resolvedCallees: input.checked.semantics.directCallees[item.qualified] ?? [],
                targetCacheKey: input.checked.target.cacheKey,
                certifyRUP: input.shouldCertify,
                stepBudget: input.stepBudget
            )
        )
        if let cacheKey { FnReceiptCache.shared.store(key: cacheKey, receipt: receipt) }
        return (receipt, cacheKey)
    }

    static func buildFnCacheKey(
        item: (qualified: String, enclosing: String?, fn: FunctionDecl),
        sig: FunctionSignature,
        protocolLaws: [(proto: String, ensures: [Expr])],
        context: FnKeyContext
    ) -> FnCacheKey? {
        let lawEntries = protocolLaws.map { ProtocolLawEntry(proto: $0.proto, ensures: $0.ensures) }
        var syms = collectFunctionSymbols(item: item, sig: sig, lawEntries: lawEntries)
        let closed = closeDepsAndLayouts(
            item: item,
            syms: &syms,
            context: context
        )
        guard let calleeDeps = resolveCalleeDeps(depNames: closed.depNames, context: context) else {
            return nil
        }
        return FnCacheKey(
            qualifiedName: item.qualified,
            enclosingType: item.enclosing,
            policy: context.checked.module.policy,
            targetCacheKey: context.checked.target.cacheKey,
            fn: item.fn,
            sig: sig,
            protocolLaws: lawEntries,
            usedStructs: closed.usedStructs,
            usedEnums: closed.usedEnums,
            usedInvariants: closed.usedInvariants,
            calleeDeps: calleeDeps
        )
    }

    private static func resolveCalleeDeps(depNames: Set<String>, context: FnKeyContext) -> [CalleeDep]? {
        var calleeDeps: [CalleeDep] = []
        calleeDeps.reserveCapacity(depNames.count)
        for depName in depNames.sorted() {
            guard let entry = context.fnTable[depName] else { continue }
            let verified = context.verifiedFunctions.contains(depName)
            let contradictory = context.contradictoryContracts.contains(depName)
            if let depKey = context.merkleKeys[depName] {
                calleeDeps.append(
                    CalleeDep(name: depName, verified: verified, contradictory: contradictory, kind: .merkle(depKey))
                )
            } else if entry.decl.isNative || depName.contains(Parser.constantPrefix) {
                calleeDeps.append(
                    CalleeDep(
                        name: depName,
                        verified: verified,
                        contradictory: contradictory,
                        kind: .inlineDecl(entry.decl, entry.sig)
                    )
                )
            } else {
                // Mutual recursion or same-wave dependency: fail closed and verify live!
                return nil
            }
        }
        return calleeDeps
    }
}
