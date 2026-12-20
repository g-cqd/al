internal import AlCheck
public import AlParse
internal import Foundation

/// Litmus-compatible mutation operator evidence tier (each tier includes the ones before it).
public enum AlOperatorTier: String, Codable, CaseIterable, Sendable, Comparable {
    /// Conditions, ternaries, and logical connectives.
    case stable
    /// Adds relational, boolean-literal, arithmetic, and negation operators (default).
    case standard
    /// Adds bitwise, constant-boundary, unary-minus, and statement-removal (`defer`) operators.
    case experimental

    private var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }
    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rank < rhs.rank }
}

/// Static cross-operator subsumption mode (Just et al. ISSTA 2012; Ammann–Delamaro–Offutt ICST 2014; Litmus).
public enum AlMutantSubsumption: String, Codable, CaseIterable, Sendable {
    case none
    case minimal
}

/// Persistent Litmus-compatible rule identifiers for `al` AST mutation operators.
public enum AlMutationOperator: String, Codable, CaseIterable, Sendable {
    case negateCondition = "negate-condition"
    case swapTernary = "swap-ternary"
    case replaceLogical = "replace-logical"
    case replaceRelational = "replace-relational"
    case flipBoolean = "flip-boolean"
    case replaceArithmetic = "replace-arithmetic"
    case removeNegation = "remove-negation"
    case replaceBitwise = "replace-bitwise"
    case returnBoundary = "return-boundary"
    case removeUnaryMinus = "remove-unary-minus"
    case removeDefer = "remove-defer"
    /// MutDafny-style (ICSE 2026) specification-clause mutation operators.
    case dropRequires = "drop-requires"
    case negateEnsures = "negate-ensures"
    case tightenEnsures = "tighten-ensures"

    public var tier: AlOperatorTier {
        switch self {
            case .negateCondition, .swapTernary, .replaceLogical, .dropRequires, .negateEnsures: return .stable
            case .replaceRelational, .flipBoolean, .replaceArithmetic, .removeNegation, .tightenEnsures:
                return .standard
            case .replaceBitwise, .returnBoundary, .removeUnaryMinus, .removeDefer: return .experimental
        }
    }
}

/// Result of a single formal-proof mutation probe on a verified function.
public struct ProofMutantResult: Sendable, Equatable, Codable {
    public let functionName: String
    public let operatorID: AlMutationOperator
    public let mutation: String
    public let killed: Bool

    public init(functionName: String, operatorID: AlMutationOperator, mutation: String, killed: Bool) {
        self.functionName = functionName
        self.operatorID = operatorID
        self.mutation = mutation
        self.killed = killed
    }
}

/// Summary of Litmus-grade FormalSAT contract non-vacuity mutation auditing (`al audit --mutate`).
public struct ProofMutationReport: Sendable, Equatable, Codable {
    public let totalMutants: Int
    public let killedMutants: Int
    public let subsumedMutants: Int
    public let survivors: [ProofMutantResult]

    public init(
        totalMutants: Int,
        killedMutants: Int,
        subsumedMutants: Int = 0,
        survivors: [ProofMutantResult]
    ) {
        self.totalMutants = totalMutants
        self.killedMutants = killedMutants
        self.subsumedMutants = subsumedMutants
        self.survivors = survivors
    }

    public var killScorePercent: Double {
        totalMutants == 0 ? 100.0 : Double(killedMutants) * 100.0 / Double(totalMutants)
    }

    public func formatText() -> String {
        var lines = [
            String(
                format: "formal proof mutation audit: %d/%d mutants killed (%.1f%%, %d subsumed)",
                killedMutants,
                totalMutants,
                killScorePercent,
                subsumedMutants
            )
        ]
        for s in survivors {
            lines.append("  SURVIVED [\(s.functionName)] (\(s.operatorID.rawValue)): \(s.mutation)")
        }
        return lines.joined(separator: "\n")
    }
}

/// Litmus-inspired AST mutation auditor backed by targeted single-function `FormalSAT` verification.
public enum MutationAuditor {
    private struct CandidateMutant {
        let operatorID: AlMutationOperator
        let description: String
        let body: BlockExpr
    }

    public static func audit(
        module: ModuleFile,
        tier: AlOperatorTier = .experimental,
        subsumption: AlMutantSubsumption = .minimal,
        maxMutantsPerFunction: Int = 8
    ) -> ProofMutationReport {
        var total = 0
        var killed = 0
        var subsumed = 0
        var survivors: [ProofMutantResult] = []

        for (declIdx, decl) in module.declarations.enumerated() {
            switch decl {
                case .function(let fn):
                    guard let spec = fn.spec, !spec.ensures.isEmpty, !fn.isNative else { continue }
                    let (mutants, pruned) = generateMutants(
                        for: fn.body,
                        tier: tier,
                        subsumption: subsumption,
                        limit: maxMutantsPerFunction
                    )
                    subsumed += pruned
                    for m in mutants {
                        var modDecls = module.declarations
                        modDecls[declIdx] = .function(fn.withBody(m.body))
                        let outcome = evaluateMutant(
                            module: module,
                            mutatedDecls: modDecls,
                            qualifiedName: fn.name,
                            mutant: m
                        )
                        total += 1
                        if outcome.killed { killed += 1 } else { survivors.append(outcome) }
                    }
                case .structDecl(let sd):
                    guard sd.genericParams.isEmpty else { continue }
                    for (mIdx, fn) in sd.methods.enumerated() {
                        guard let spec = fn.spec, !spec.ensures.isEmpty, !fn.isNative else { continue }
                        let (mutants, pruned) = generateMutants(
                            for: fn.body,
                            tier: tier,
                            subsumption: subsumption,
                            limit: maxMutantsPerFunction
                        )
                        subsumed += pruned
                        for m in mutants {
                            var methods = sd.methods
                            methods[mIdx] = fn.withBody(m.body)
                            var modDecls = module.declarations
                            modDecls[declIdx] = .structDecl(sd.withMethods(methods))
                            let outcome = evaluateMutant(
                                module: module,
                                mutatedDecls: modDecls,
                                qualifiedName: "\(sd.name).\(fn.name)",
                                mutant: m
                            )
                            total += 1
                            if outcome.killed { killed += 1 } else { survivors.append(outcome) }
                        }
                    }
                default:
                    continue
            }
        }

        return ProofMutationReport(
            totalMutants: total,
            killedMutants: killed,
            subsumedMutants: subsumed,
            survivors: survivors
        )
    }

    private static func evaluateMutant(
        module: ModuleFile,
        mutatedDecls: [Decl],
        qualifiedName: String,
        mutant: CandidateMutant
    ) -> ProofMutantResult {
        let mutatedFile = ModuleFile(
            policy: module.policy,
            isSeam: module.isSeam,
            name: module.name,
            imports: module.imports,
            declarations: mutatedDecls
        )
        let checked = Checker.check(mutatedFile)
        if !checked.isValid {
            return ProofMutantResult(
                functionName: qualifiedName,
                operatorID: mutant.operatorID,
                mutation: mutant.description,
                killed: true
            )
        }
        let receipt = Verifier.verifySingle(functionNamed: qualifiedName, in: checked)
        let isKilled = (receipt?.status != VerificationStatus.proven)
        return ProofMutantResult(
            functionName: qualifiedName,
            operatorID: mutant.operatorID,
            mutation: mutant.description,
            killed: isKilled
        )
    }

    private static func generateMutants(
        for block: BlockExpr,
        tier: AlOperatorTier,
        subsumption: AlMutantSubsumption,
        limit: Int
    ) -> ([CandidateMutant], Int) {
        var out: [CandidateMutant] = []
        var pruned = 0
        if let trailing = block.trailingExpr {
            let (exprMuts, exprPruned) = mutateExpr(trailing, tier: tier, subsumption: subsumption, limit: limit)
            pruned += exprPruned
            for item in exprMuts {
                out.append(
                    CandidateMutant(
                        operatorID: item.op,
                        description: item.desc,
                        body: BlockExpr(statements: block.statements, trailingExpr: item.expr)
                    )
                )
                if out.count >= limit { return (out, pruned) }
            }
        }
        for (idx, stmt) in block.statements.enumerated() where out.count < limit {
            switch stmt {
                case .letBind(let name, let ty, let val):
                    let (eMuts, ePruned) = mutateExpr(
                        val,
                        tier: tier,
                        subsumption: subsumption,
                        limit: limit - out.count
                    )
                    pruned += ePruned
                    for item in eMuts {
                        var stmts = block.statements
                        stmts[idx] = .letBind(name: name, type: ty, value: item.expr)
                        out.append(
                            CandidateMutant(
                                operatorID: item.op,
                                description: "let \(name): \(item.desc)",
                                body: BlockExpr(statements: stmts, trailingExpr: block.trailingExpr)
                            )
                        )
                        if out.count >= limit { return (out, pruned) }
                    }
                case .returnStmt(let val?):
                    let (eMuts, ePruned) = mutateExpr(
                        val,
                        tier: tier,
                        subsumption: subsumption,
                        limit: limit - out.count
                    )
                    pruned += ePruned
                    for item in eMuts {
                        var stmts = block.statements
                        stmts[idx] = .returnStmt(item.expr)
                        out.append(
                            CandidateMutant(
                                operatorID: item.op,
                                description: "return: \(item.desc)",
                                body: BlockExpr(statements: stmts, trailingExpr: block.trailingExpr)
                            )
                        )
                        if out.count >= limit { return (out, pruned) }
                    }
                case .deferStmt where AlMutationOperator.removeDefer.tier <= tier:
                    var stmts = block.statements
                    stmts.remove(at: idx)
                    out.append(
                        CandidateMutant(
                            operatorID: .removeDefer,
                            description: "remove defer statement",
                            body: BlockExpr(statements: stmts, trailingExpr: block.trailingExpr)
                        )
                    )
                default:
                    continue
            }
        }
        return (out, pruned)
    }

    private static func mutateExpr(
        _ expr: Expr,
        tier: AlOperatorTier,
        subsumption: AlMutantSubsumption,
        limit: Int
    ) -> ([(op: AlMutationOperator, desc: String, expr: Expr)], Int) {
        guard limit > 0 else { return ([], 0) }
        var out: [(op: AlMutationOperator, desc: String, expr: Expr)] = []
        var pruned = 0
        switch expr {
            case .binary(let op, let lhs, let rhs):
                if let (mutID, alt) = mutatedOp(op), mutID.tier <= tier {
                    out.append((mutID, "\(op) -> \(alt)", .binary(alt, lhs, rhs)))
                }
                if out.count < limit {
                    let (lMuts, lPruned) = mutateExpr(
                        lhs,
                        tier: tier,
                        subsumption: subsumption,
                        limit: limit - out.count
                    )
                    pruned += lPruned
                    for m in lMuts {
                        out.append((m.op, m.desc, .binary(op, m.expr, rhs)))
                        if out.count >= limit { break }
                    }
                }
                if out.count < limit {
                    let (rMuts, rPruned) = mutateExpr(
                        rhs,
                        tier: tier,
                        subsumption: subsumption,
                        limit: limit - out.count
                    )
                    pruned += rPruned
                    for m in rMuts {
                        out.append((m.op, m.desc, .binary(op, lhs, m.expr)))
                        if out.count >= limit { break }
                    }
                }
            case .unary(.not, let inner) where AlMutationOperator.removeNegation.tier <= tier:
                out.append((.removeNegation, "remove '!' negation", inner))
            case .unary(.neg, let inner) where AlMutationOperator.removeUnaryMinus.tier <= tier:
                out.append((.removeUnaryMinus, "remove unary '-'", inner))
            case .boolLit(let b) where AlMutationOperator.flipBoolean.tier <= tier:
                out.append((.flipBoolean, "bool \(b) -> \(!b)", .boolLit(!b)))
            case .intLit(let n) where n < Int64.max && AlMutationOperator.returnBoundary.tier <= tier:
                out.append((.returnBoundary, "const \(n) -> \(n + 1)", .intLit(n + 1)))
            case .ifExpr(let cond, let thenB, let elseB):
                if let elseB, AlMutationOperator.swapTernary.tier <= tier {
                    out.append(
                        (
                            .swapTernary, "swap if/else branches",
                            .ifExpr(cond: cond, thenBranch: elseB, elseBranch: thenB)
                        )
                    )
                    // Litmus static cross-operator subsumption: when branches are swapped, negating `cond` produces the exact same mutant!
                    if subsumption == .minimal {
                        pruned += 1
                    } else if out.count < limit, AlMutationOperator.negateCondition.tier <= tier {
                        out.append(
                            (
                                .negateCondition,
                                "negate if condition",
                                .ifExpr(cond: .unary(.not, cond), thenBranch: thenB, elseBranch: elseB)
                            )
                        )
                    }
                } else if AlMutationOperator.negateCondition.tier <= tier {
                    out.append(
                        (
                            .negateCondition,
                            "negate if condition",
                            .ifExpr(cond: .unary(.not, cond), thenBranch: thenB, elseBranch: elseB)
                        )
                    )
                }
            default:
                break
        }
        return (out, pruned)
    }

    private static func mutatedOp(_ op: BinaryOp) -> (AlMutationOperator, BinaryOp)? {
        switch op {
            case .add: return (.replaceArithmetic, .sub)
            case .sub: return (.replaceArithmetic, .add)
            case .addWrap: return (.replaceArithmetic, .subWrap)
            case .subWrap: return (.replaceArithmetic, .addWrap)
            case .mul: return (.replaceArithmetic, .add)
            case .mulWrap: return (.replaceArithmetic, .addWrap)
            case .and: return (.replaceLogical, .or)
            case .or: return (.replaceLogical, .and)
            case .bitXor: return (.replaceBitwise, .bitAnd)
            case .bitOr: return (.replaceBitwise, .bitAnd)
            case .bitAnd: return (.replaceBitwise, .bitOr)
            case .shl: return (.replaceBitwise, .shr)
            case .shr: return (.replaceBitwise, .shl)
            case .lt: return (.replaceRelational, .le)
            case .gt: return (.replaceRelational, .ge)
            case .le: return (.replaceRelational, .lt)
            case .ge: return (.replaceRelational, .gt)
            case .eq: return (.replaceRelational, .ne)
            case .ne: return (.replaceRelational, .eq)
            default: return nil
        }
    }
}

extension FunctionDecl {
    fileprivate func withBody(_ newBody: BlockExpr) -> FunctionDecl {
        FunctionDecl(
            visibility: visibility,
            isNative: isNative,
            nativeABI: nativeABI,
            isAsync: isAsync,
            isThrows: isThrows,
            thrownType: thrownType,
            isolation: isolation,
            target: target,
            name: name,
            genericParams: genericParams,
            params: params,
            returnType: returnType,
            spec: spec,
            body: newBody
        )
    }
}

extension StructDecl {
    fileprivate func withMethods(_ newMethods: [FunctionDecl]) -> StructDecl {
        StructDecl(
            visibility: visibility,
            isLinear: isLinear,
            isPacked: isPacked,
            isolation: isolation,
            name: name,
            genericParams: genericParams,
            conformances: conformances,
            fields: fields,
            methods: newMethods,
            invariants: invariants
        )
    }
}
