public import AlCheck
public import AlParse
internal import AlVerify

/// Result of querying `FormalSAT` for semantic equivalence between original and mutated functions.
public enum AlEquivalenceResult: Sendable, Equatable {
    /// Mathematically proven: `∀ inputs: requires(inputs) => orig(inputs) == mutated(inputs)`.
    case provenEquivalent(smtHash: String)
    /// Either non-equivalent or outside the sound decidable `QF_BV` fragment (never produces false positives).
    case unknown
}

/// Strictly-gated `FormalSAT` semantic equivalence prover (`∀ x: requires(x) => orig(x) == mutated(x)`).
///
/// **Soundness Gate (Zero False Positives):**
/// Because `AlVerify` lowers unmodeled floats (`f32`/`f64`), `UnsafeRawBuffer`/`ObjC`/`Metal*`/`native` calls,
/// and unresolved callees to fallback `bvConst(0)`, `AlEquivalenceProver` refuses to certify equivalence
/// unless BOTH `orig` and `mutated` stay strictly inside the pure scalar `QF_BV` integer/bool fragment.
public enum AlEquivalenceProver {
    public static func checkEquivalence(
        site: AlMutationSite,
        in resolvedModule: ModuleFile,
        checked: CheckedModule
    ) -> AlEquivalenceResult {
        guard site.domain != .security && site.domain != .spec else { return .unknown }
        guard let sig = checked.functionTypes[site.functionName] else { return .unknown }
        guard isEquivalenceDecidable(fn: site.originalFunction, sig: sig, checked: checked),
            isEquivalenceDecidable(fn: site.mutatedFunction, sig: sig, checked: checked)
        else { return .unknown }

        let origFn = makeSynthFunction(name: "__al_eq_orig", from: site.originalFunction)
        let mutFn = makeSynthFunction(name: "__al_eq_mut", from: site.mutatedFunction)
        let callArgs = site.originalFunction.params.map { p in
            CallArg(label: p.externalLabel == "_" ? nil : p.externalLabel, mode: p.mode, value: .ident(p.name))
        }
        let eqExpr = Expr.binary(
            .eq,
            .call(callee: .ident("__al_eq_orig"), genericArgs: [], args: callArgs),
            .call(callee: .ident("__al_eq_mut"), genericArgs: [], args: callArgs)
        )
        let checkSpec = SpecBlock(
            effects: [],
            requires: site.originalFunction.spec?.requires ?? [],
            ensures: [.binary(.eq, .ident("result"), .boolLit(true))],
            invariants: [],
            limits: [],
            proves: []
        )
        let checkFn = FunctionDecl(
            visibility: .public,
            isNative: false,
            nativeABI: nil,
            isAsync: false,
            isThrows: false,
            thrownType: nil,
            isolation: .inherited,
            target: nil,
            name: "__al_eq_check",
            genericParams: [],
            params: site.originalFunction.params,
            returnType: .named(name: "bool", args: []),
            spec: checkSpec,
            body: BlockExpr(statements: [], trailingExpr: eqExpr)
        )
        let requiresList = site.originalFunction.spec?.requires ?? []
        let vacFn = makeVacuityFunction(from: site.originalFunction, requires: requiresList)
        let synthMod = ModuleFile(
            policy: .proven,
            isSeam: false,
            name: resolvedModule.name + ["__al_equiv"],
            imports: [],
            declarations: [.function(origFn), .function(mutFn), .function(checkFn), .function(vacFn)]
        )
        let synthChecked = Checker.check(synthMod)
        guard synthChecked.isValid else { return .unknown }
        if !requiresList.isEmpty,
            let vacReceipt = Verifier.verifySingle(functionNamed: "__al_eq_vacuity", in: synthChecked),
            vacReceipt.status == .proven
        {
            return .unknown
        }
        guard let receipt = Verifier.verifySingle(functionNamed: "__al_eq_check", in: synthChecked),
            receipt.status == .proven
        else { return .unknown }
        return .provenEquivalent(smtHash: receipt.smtHash)
    }

    /// AL-SEC-42: Dual-polarity vacuity gate — if `requires => false` is `.proven`, `requires` is UNSAT.
    private static func makeVacuityFunction(from fn: FunctionDecl, requires: [Expr]) -> FunctionDecl {
        FunctionDecl(
            visibility: .public,
            isNative: false,
            nativeABI: nil,
            isAsync: false,
            isThrows: false,
            thrownType: nil,
            isolation: .inherited,
            target: nil,
            name: "__al_eq_vacuity",
            genericParams: [],
            params: fn.params,
            returnType: .named(name: "bool", args: []),
            spec: SpecBlock(
                effects: [],
                requires: requires,
                ensures: [.boolLit(false)],
                invariants: [],
                limits: [],
                proves: []
            ),
            body: BlockExpr(statements: [], trailingExpr: .boolLit(true))
        )
    }

    private static func makeSynthFunction(name: String, from fn: FunctionDecl) -> FunctionDecl {
        FunctionDecl(
            visibility: .internal,
            isNative: false,
            nativeABI: nil,
            isAsync: false,
            isThrows: false,
            thrownType: nil,
            isolation: .inherited,
            target: nil,
            name: name,
            genericParams: [],
            params: fn.params,
            returnType: fn.returnType,
            spec: nil,
            body: fn.body
        )
    }

    /// Strict soundness gate: returns `true` ONLY for pure scalar integer/bool functions with no loops,
    /// no floats, no `UnsafeRawBuffer`/`ObjC`/`native`/external calls, no `Span`/struct params, and no `throws`/`async`.
    public static func isEquivalenceDecidable(
        fn: FunctionDecl,
        sig: FunctionSignature,
        checked: CheckedModule
    ) -> Bool {
        guard !fn.isNative, !fn.isAsync, !fn.isThrows, fn.genericParams.isEmpty else { return false }
        guard isPureScalarType(sig.returnType) else { return false }
        for (param, pTy) in zip(fn.params, sig.params) {
            guard param.name != "self", param.mode == .borrow, isPureScalarType(pTy) else { return false }
        }
        guard isBlockPureBV(fn.body) else { return false }
        // Require non-empty body and valid checked module.
        return checked.isValid
    }

    private static func isPureScalarType(_ ty: AlType) -> Bool {
        let base = ty.unwrappedSecret
        return base == .bool || base.portableBitWidth != nil
    }

    private static func isBlockPureBV(_ block: BlockExpr) -> Bool {
        for stmt in block.statements {
            switch stmt {
                case .letBind(_, _, let val), .varBind(_, _, let val), .assign(_, _, let val), .expr(let val):
                    guard isExprPureBV(val) else { return false }
                case .returnStmt(let val?):
                    guard isExprPureBV(val) else { return false }
                default:
                    // Loops, defers, throws, index/member assigns stay outside pure scalar equivalence fragment.
                    return false
            }
        }
        if let trailing = block.trailingExpr {
            return isExprPureBV(trailing)
        }
        return true
    }

    private static func isExprPureBV(_ expr: Expr) -> Bool {
        switch expr {
            case .intLit, .bigIntLit, .boolLit, .charLit, .ident:
                return true
            case .unary(_, let inner):
                return isExprPureBV(inner)
            case .binary(_, let l, let r):
                return isExprPureBV(l) && isExprPureBV(r)
            case .cast(let inner, let target):
                if case .named(let n, let args) = target, args.isEmpty {
                    let scalarNames: Set<String> = ["u8", "u16", "u32", "u64", "i32", "i64", "usize", "bool"]
                    return scalarNames.contains(n) && isExprPureBV(inner)
                }
                return false
            case .ifExpr(let cond, let t, let e):
                return isExprPureBV(cond) && isBlockPureBV(t) && (e.map(isBlockPureBV) ?? true)
            case .block(let b):
                return isBlockPureBV(b)
            default:
                // Floats, calls (potential UnsafeRawBuffer/native/unresolved bvConst(0) fallback!), structs, indices -> false!
                return false
        }
    }
}
