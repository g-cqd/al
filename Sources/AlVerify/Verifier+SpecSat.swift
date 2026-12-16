public import AlCheck
public import AlParse
internal import FormalSAT
internal import FormalSupport

internal import Foundation
internal import Synchronization

/// Spec satisfiability: a contract that no input and result can meet is a bug in the contract, and an unsound
/// one when the function is native or otherwise trusted, because callers assume its `ensures`, and every
/// obligation after such a call is then vacuously proven.
extension Verifier {
    public enum SpecContradiction: Sendable, Equatable {
        /// No argument satisfies `requires`: no caller can ever discharge it, and the body is checked vacuously.
        case requires
        /// For arguments meeting `requires`, no result satisfies `ensures`.
        case ensures
    }

    /// Checks `SAT(requires)` and `SAT(requires ∧ ensures)` with `result` unconstrained. Covers functions whose
    /// parameters and result are integers or `bool`; others are left to the obligation checks (nil).
    public static func specContradiction(
        of fn: FunctionDecl,
        sig: FunctionSignature,
        enclosingType: String? = nil
    ) -> SpecContradiction? {
        guard let spec = fn.spec, !spec.requires.isEmpty || !spec.ensures.isEmpty,
            fn.params.count == sig.params.count,
            sig.params.allSatisfy(isScalar),
            sig.returnType == .void || isScalar(sig.returnType)
        else { return nil }
        var ctx = SMTContext()
        ctx.enclosingType = enclosingType
        var env: [String: SMTBinding] = [:]
        for (param, ty) in zip(fn.params, sig.params) {
            env[param.name] = SMTBinding(smt: ctx.havoc(ty, prefix: "spec_p"), type: ty)
        }
        let requires = spec.requires.map { lowerExpr($0, env: env, ctx: &ctx, hint: .bool) }
        if !spec.requires.isEmpty, isUnsatisfiable(requires, ctx: ctx) { return .requires }
        guard !spec.ensures.isEmpty, sig.returnType != .void else { return nil }
        env["result"] = SMTBinding(smt: ctx.havoc(sig.returnType, prefix: "spec_result"), type: sig.returnType)
        let ensures = spec.ensures.map { lowerExpr($0, env: env, ctx: &ctx, hint: .bool) }
        return isUnsatisfiable(requires + ensures, ctx: ctx) ? .ensures : nil
    }

    /// All functions of `checked` (top level and methods) whose contract is contradictory.
    public static func specContradictions(in checked: CheckedModule) -> [(name: String, kind: SpecContradiction)] {
        var out: [(name: String, kind: SpecContradiction)] = []
        let check: (FunctionDecl, String, String?) -> Void = { fn, name, owner in
            guard let sig = checked.functionTypes[name] else { return }
            if let kind = specContradiction(of: fn, sig: sig, enclosingType: owner) { out.append((name, kind)) }
        }
        for decl in checked.module.declarations[
            min(checked.module.localDeclStartIndex, checked.module.declarations.count)...
        ] {
            switch decl {
                case .function(let fn): check(fn, fn.name, nil)
                case .structDecl(let s): for m in s.methods { check(m, "\(s.name).\(m.name)", s.name) }
                case .enumDecl(let e): for m in e.methods { check(m, "\(e.name).\(m.name)", e.name) }
                default: break
            }
        }
        return out
    }

    private struct SpecCandidate {
        let name: String
        let owner: String?
        let fn: FunctionDecl
        let sig: FunctionSignature
    }

    /// Contradictory contracts among the functions `verify` is about to check, keyed by qualified name.
    static func specContradictions(
        of items: [(qualified: String, enclosing: String?, fn: FunctionDecl)],
        in checked: CheckedModule
    ) -> [String: SpecContradiction] {
        let candidates = items.compactMap { item -> SpecCandidate? in
            guard let spec = item.fn.spec, !spec.requires.isEmpty || !spec.ensures.isEmpty,
                let sig = checked.functionTypes[item.qualified]
            else { return nil }
            return SpecCandidate(name: item.qualified, owner: item.enclosing, fn: item.fn, sig: sig)
        }
        if candidates.isEmpty { return [:] }
        if candidates.count == 1 {
            let c = candidates[0]
            guard let kind = specContradiction(of: c.fn, sig: c.sig, enclosingType: c.owner) else { return [:] }
            return [c.name: kind]
        }
        let slots = Mutex<[SpecContradiction?]>(Array(repeating: nil, count: candidates.count))
        DispatchQueue.concurrentPerform(iterations: candidates.count) { idx in
            let c = candidates[idx]
            if let kind = specContradiction(of: c.fn, sig: c.sig, enclosingType: c.owner) {
                slots.withLock { $0[idx] = kind }
            }
        }
        let results = slots.withLock { $0 }
        var out: [String: SpecContradiction] = [:]
        for (idx, kind) in results.enumerated() {
            if let kind { out[candidates[idx].name] = kind }
        }
        return out
    }

    static func contradictionReceipt(_ name: String, _ kind: SpecContradiction) -> FunctionProofReceipt {
        let what =
            switch kind {
                case .requires: "spec: no argument satisfies requires"
                case .ensures: "spec: no result satisfies ensures under requires"
            }
        return FunctionProofReceipt(
            functionName: name,
            obligationsChecked: 1,
            status: .counterexampleFound(obligation: what),
            smtHash: "spec-contradiction"
        )
    }

    /// Built-in capability tokens: they carry no data a proof could depend on, so they are modelled as unused.
    static let capabilityTypes: Set<String> = ["ConsoleCap"]

    private static func isScalar(_ ty: AlType) -> Bool {
        ty.unwrappedSecret == .bool || ty.unwrappedSecret.portableBitWidth != nil
    }

    /// `true` only when the solver proves the conjunction unsatisfiable; an error or budget exhaustion is not a
    /// contradiction.
    private static func isUnsatisfiable(_ formulas: [String], ctx: SMTContext) -> Bool {
        guard !formulas.isEmpty else { return false }
        if ctx.decls.contains(where: { $0.contains("(Array ") }) { return false }
        let conjunction = formulas.count == 1 ? formulas[0] : "(and \(formulas.joined(separator: " ")))"
        var script = "(set-logic QF_BV)\n"
        if !ctx.decls.isEmpty { script += ctx.decls.joined(separator: "\n") + "\n" }
        if !ctx.assumptions.isEmpty { script += ctx.assumptions.joined(separator: "\n") + "\n" }
        script += "(assert \(conjunction))\n(check-sat)\n"
        return isScriptUnsatisfiable(script)
    }
}
