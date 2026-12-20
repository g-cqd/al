internal import AlCheck
internal import AlParse

/// Proven half-open LLVM `!range !{iN lo, iN upper}` metadata for struct/actor fields constrained by
/// `invariant { ... }` blocks, plus `draft` construction-boundary runtime trap guards (AX-2).
extension LLVMEmitter {
    struct ProvenFieldRange: Sendable, Equatable {
        let bitWidth: Int
        let lo: UInt64
        let upper: UInt64
        let mdID: Int
    }

    private struct FieldInterval {
        var lo: Int64?
        var hi: Int64?
    }

    /// Extracts LLVM-legal half-open `!range` metadata entries from formally verified `structInvariants`.
    /// Strictly returns empty when `policy == .draft` (R5). Covers every invariant type when the whole module
    /// allows verified assumes, otherwise only `provenTypes` (types whose every construction and mutation site
    /// carries a `.proven` receipt; see `Verifier.provenInvariantTypes`).
    static func buildProvenFieldRanges(
        checked: CheckedModule,
        allowVerifiedAssumes: Bool,
        provenTypes: Set<String> = []
    ) -> (ranges: [String: ProvenFieldRange], defs: [String]) {
        guard allowVerifiedAssumes || !provenTypes.isEmpty, checked.module.policy >= .safe,
            !checked.structInvariants.isEmpty
        else {
            return ([:], [])
        }
        var outRanges: [String: ProvenFieldRange] = [:]
        var defs: [String] = []
        var nextID = 100_000

        for typeName in checked.structInvariants.keys.sorted()
        where allowVerifiedAssumes || provenTypes.contains(typeName) {
            guard let preds = checked.structInvariants[typeName], !preds.isEmpty,
                let layout = checked.structLayouts[typeName]
            else { continue }
            var intervals: [String: FieldInterval] = [:]
            for pred in preds {
                collectFieldConstBounds(pred, into: &intervals)
            }
            for field in layout.fields {
                // R7 CT gate: NEVER emit `!range` on `secret` fields!
                guard !field.type.isSecret,
                    let bw = field.type.portableBitWidth,
                    bw == 8 || bw == 16 || bw == 32 || bw == 64,
                    let iv = intervals[field.name]
                else { continue }
                let uMax: UInt64 = bw == 64 ? UInt64.max : ((UInt64(1) << bw) - 1)
                let isUnsigned = !field.type.unwrappedSecret.isSignedInt
                let loVal: UInt64
                if let explicitLo = iv.lo {
                    guard explicitLo >= 0 else { continue }
                    loVal = UInt64(explicitLo)
                } else if isUnsigned {
                    loVal = 0
                } else {
                    // Signed integer without explicit `>= 0` lower bound can be negative — skip `!range`!
                    continue
                }
                guard let explicitHi = iv.hi, explicitHi >= 0 else { continue }
                let hiVal = UInt64(explicitHi)
                // Enforce LLVM `!range` verifier rules (reject empty `lo > hi`, out-of-width, AND full domain `[0, uMax]`).
                guard loVal <= hiVal, hiVal <= uMax, !(loVal == 0 && hiVal == uMax) else { continue }
                let upper: UInt64 = hiVal == uMax ? 0 : (hiVal &+ 1)
                let mdID = nextID
                nextID += 1
                outRanges["\(typeName).\(field.name)"] = ProvenFieldRange(
                    bitWidth: bw,
                    lo: loVal,
                    upper: upper,
                    mdID: mdID
                )
                defs.append("!\(mdID) = !{i\(bw) \(loVal), i\(bw) \(upper)}")
            }
        }
        return (outRanges, defs)
    }

    private static func collectFieldConstBounds(_ expr: Expr, into intervals: inout [String: FieldInterval]) {
        guard case .binary(let op, let lhs, let rhs) = expr else { return }
        if op == .and {
            collectFieldConstBounds(lhs, into: &intervals)
            collectFieldConstBounds(rhs, into: &intervals)
            return
        }
        let fieldName: String
        let constant: Int64
        let effOp: BinaryOp
        if case .member(.ident("self"), let f) = lhs, let c = evalConstInt64(rhs) {
            fieldName = f
            constant = c
            effOp = op
        } else if case .member(.ident("self"), let f) = rhs, let c = evalConstInt64(lhs) {
            fieldName = f
            constant = c
            effOp = flipComparison(op)
        } else {
            return
        }
        var iv = intervals[fieldName] ?? FieldInterval()
        switch effOp {
            case .eq:
                iv.lo = iv.lo.map { max($0, constant) } ?? constant
                iv.hi = iv.hi.map { min($0, constant) } ?? constant
            case .ge:
                iv.lo = iv.lo.map { max($0, constant) } ?? constant
            case .gt:
                guard constant < Int64.max else { return }
                let bound = constant + 1
                iv.lo = iv.lo.map { max($0, bound) } ?? bound
            case .le:
                iv.hi = iv.hi.map { min($0, constant) } ?? constant
            case .lt:
                guard constant > Int64.min else { return }
                let bound = constant - 1
                iv.hi = iv.hi.map { min($0, bound) } ?? bound
            default:
                return
        }
        intervals[fieldName] = iv
    }

    private static func evalConstInt64(_ expr: Expr) -> Int64? {
        switch expr {
            case .intLit(let v): return v
            case .unary(.neg, .intLit(let v)) where v > Int64.min: return -v
            default: return nil
        }
    }

    private static func flipComparison(_ op: BinaryOp) -> BinaryOp {
        switch op {
            case .lt: return .gt
            case .le: return .ge
            case .gt: return .lt
            case .ge: return .le
            default: return op
        }
    }

    /// Emits a runtime `@llvm.trap()` guard on memberwise struct construction in `draft`/`unsafe`/deferred
    /// functions (§4.1c #1 & RT-AX-2P2) so unchecked code can NEVER smuggle broken invariants into `proven` code.
    static func emitDraftInvariantGuard(
        typeName: String,
        structVal: String,
        invariants: [Expr],
        into ir: inout IRBuilder
    ) {
        guard ir.needsRuntimeInvariantGuards, !invariants.isEmpty else { return }
        let tmpPtr = ir.fresh("inv_chk")
        ir.emit("\(tmpPtr) = alloca %struct.\(typeName)")
        ir.emit("store %struct.\(typeName) \(structVal), ptr \(tmpPtr)")
        emitInvariantTrapCheckOnSlot(
            slot: LocalSlot(irName: tmpPtr, type: .structType(typeName), isPointer: true, lenName: nil),
            typeName: typeName,
            invariants: invariants,
            into: &ir
        )
    }

    /// Emits runtime `@llvm.trap()` invariant guards at `mut self` / `actor` / `mut param` exits in
    /// `draft`/`unsafe`/deferred functions (RT-AX-2P2 CRITICAL-2).
    static func emitEpilogueInvariantGuards(into ir: inout IRBuilder) {
        guard ir.needsRuntimeInvariantGuards, !ir.epilogueInvariantChecks.isEmpty else { return }
        let checks = ir.epilogueInvariantChecks
        ir.epilogueInvariantChecks = []
        defer { ir.epilogueInvariantChecks = checks }
        for check in checks {
            guard let slot = ir.locals[check.localName],
                let invs = ir.structInvariants[check.typeName], !invs.isEmpty
            else { continue }
            emitInvariantTrapCheckOnSlot(slot: slot, typeName: check.typeName, invariants: invs, into: &ir)
        }
    }

    private static func emitInvariantTrapCheckOnSlot(
        slot: LocalSlot,
        typeName: String,
        invariants: [Expr],
        into ir: inout IRBuilder
    ) {
        let savedSelf = ir.locals["self"]
        let savedEnclosing = ir.enclosingType
        ir.locals["self"] = slot
        ir.enclosingType = typeName
        defer {
            if let savedSelf { ir.locals["self"] = savedSelf } else { ir.locals.removeValue(forKey: "self") }
            ir.enclosingType = savedEnclosing
        }
        for pred in invariants {
            let cond = emitExpr(pred, hint: .bool, into: &ir)
            let okLbl = ir.freshLabel("inv_ok")
            let failLbl = ir.freshLabel("inv_trap")
            ir.runtime.needsTrap = true
            ir.runtime.needsUnlikelyBranchWeights = true
            ir.emitTerminator("br i1 \(cond), label %\(okLbl), label %\(failLbl), !prof !9")
            ir.label(failLbl)
            ir.emit("call void @llvm.trap()")
            ir.emitTerminator("unreachable")
            ir.label(okLbl)
        }
    }

    struct EmitContextBuildParams {
        let checked: CheckedModule
        let allSigs: [String: FunctionSignature]
        let nativeFns: Set<String>
        let weakNativeFunctions: Set<String>
        let platform: TargetPlatform
        let facts: TargetFacts
        let debugSourcePath: String?
        let sanitizeThread: Bool
        let forTestRunner: Bool
        let checkLeaks: Bool
        var provenInvariantTypes: Set<String> = []
        var wholeProgram: Bool = false
        var splitSecretsForDMP: Bool = false
    }

    static func makeEmitContext(_ p: EmitContextBuildParams) -> EmitContext {
        let allowAssumes = moduleAllowsVerifiedAssumes(in: p.checked, layouts: p.checked.structLayouts)
        let (provenRanges, rangeDefs) = buildProvenFieldRanges(
            checked: p.checked,
            allowVerifiedAssumes: allowAssumes,
            provenTypes: p.provenInvariantTypes
        )
        var emitCtx = EmitContext(
            checked: p.checked,
            allSigs: p.allSigs,
            constantValues: collectConstantInitializers(in: p.checked),
            nativeFns: p.nativeFns,
            weakNativeFns: p.weakNativeFunctions,
            mayCapturePointerParams: computeMayCapturePointerFunctions(in: p.checked, nativeFns: p.nativeFns),
            impureFunctions: computeImpureOrDivergingFunctions(in: p.checked, nativeFns: p.nativeFns),
            allowVerifiedAssumes: allowAssumes,
            ctFunctions: collectConstantTimeFunctions(in: p.checked),
            provenFieldRanges: provenRanges,
            rangeMetadataDefs: rangeDefs,
            platform: p.platform,
            targetFacts: p.facts,
            sanitizeThread: p.sanitizeThread,
            demoteSingleThreadAtomics: p.wholeProgram && !p.sanitizeThread && isProvablySingleThreaded(p.checked),
            splitSecretsForDMP: p.splitSecretsForDMP,
            forTestRunner: p.forTestRunner,
            checkLeaks: p.checkLeaks,
            debugInfo: p.debugSourcePath.map(DebugMetadataBuilder.init(sourcePath:))
        )
        emitCtx.calleeRequires = collectCalleeRequires(p.checked)
        return emitCtx
    }
}
