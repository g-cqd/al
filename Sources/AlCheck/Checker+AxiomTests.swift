internal import AlParse

/// Deterministic seeded property-test synthesis for non-QF_BV / floating-point protocol `axiom`s (`al test`, AX-3).
extension Checker {
    /// Synthesizes deterministic seeded `TestDecl`s (`property_tested(256)`) for local protocol axioms whose
    /// parameters involve non-QF_BV types (e.g. `f32`/`f64`) so `al test` automatically exercises float & scalar
    /// algebraic laws with adversarial IEEE-754 seeds (`0.0, -0.0, 1.0, -1.0, 1e-6, ...`)!
    static func synthesizeAxiomPropertyTests(
        axioms: [CheckedProtocolAxiom],
        structLayouts: [String: StructLayout],
        structInvariants: [String: [Expr]]
    ) -> [Decl] {
        var out: [Decl] = []
        for ax in axioms where ax.isLocal && axiomNeedsPropertyTest(ax, layouts: structLayouts) {
            guard let body = buildAxiomPropertyTestBody(ax, layouts: structLayouts, invariants: structInvariants) else {
                continue
            }
            out.append(
                .testDecl(
                    TestDecl(
                        name: "axiom[\(ax.conformingType): \(ax.protocolName).\(ax.axiomName)]",
                        isSerialized: false,
                        isAsync: false,
                        isThrows: false,
                        paramName: nil,
                        paramCases: [],
                        body: body
                    )
                )
            )
        }
        return out
    }

    private static func axiomNeedsPropertyTest(
        _ ax: CheckedProtocolAxiom,
        layouts: [String: StructLayout]
    ) -> Bool {
        func hasFloat(_ ty: AlType) -> Bool {
            switch ty.unwrappedSecret {
                case .f32, .f64: return true
                case .structType(let n), .linear(let n):
                    return layouts[n]?.fields.contains { hasFloat($0.type) } == true
                default: return false
            }
        }
        return ax.params.contains { hasFloat($0.type) }
    }

    private static func buildAxiomPropertyTestBody(
        _ ax: CheckedProtocolAxiom,
        layouts: [String: StructLayout],
        invariants: [String: [Expr]]
    ) -> BlockExpr? {
        var loopStmts: [Stmt] = []
        var invGuards: [Expr] = []
        for (pIdx, param) in ax.params.enumerated() {
            guard let valExpr = buildSeededValueExpr(type: param.type, seedIdx: pIdx, layouts: layouts) else {
                return nil
            }
            loopStmts.append(.letBind(name: param.name, type: nil, value: valExpr))
            if let tn = structTypeName(param.type), let invs = invariants[tn], !invs.isEmpty {
                for inv in invs {
                    let subst = ExprRewriter { e in
                        if case .ident("self") = e { return .ident(param.name) }
                        return e
                    }
                    .expr(inv)
                    invGuards.append(subst)
                }
            }
        }
        if let pre = ax.precondition { invGuards.append(pre) }
        let predConj: Expr = ax.predicates.dropFirst().reduce(ax.predicates[0]) { .binary(.and, $0, $1) }
        let failCheck = Expr.ifExpr(
            cond: .unary(.not, predConj),
            thenBranch: BlockExpr(statements: [.returnStmt(.boolLit(false))], trailingExpr: nil),
            elseBranch: nil
        )
        let countHit = Stmt.assign(target: "__ax_hits", op: .add, value: .intLit(1))
        let guarded: Expr =
            if let first = invGuards.first {
                .ifExpr(
                    cond: invGuards.dropFirst().reduce(first) { .binary(.and, $0, $1) },
                    thenBranch: BlockExpr(statements: [countHit, .expr(failCheck)], trailingExpr: nil),
                    elseBranch: nil
                )
            } else {
                .ifExpr(
                    cond: .boolLit(true),
                    thenBranch: BlockExpr(statements: [countHit, .expr(failCheck)], trailingExpr: nil),
                    elseBranch: nil
                )
            }
        loopStmts.append(.expr(guarded))

        let loop = Stmt.forRange(
            ForRangeStmt(
                binding: "__ax_i",
                start: .intLit(0),
                end: .intLit(256),
                inclusive: false,
                invariant: nil,
                limit: nil,
                body: BlockExpr(statements: loopStmts, trailingExpr: nil)
            )
        )
        // Vacuity: a `where` guard that no seed satisfies is a failing test, never a silent pass.
        let hits = Stmt.varBind(name: "__ax_hits", type: .named(name: "u64", args: []), value: .intLit(0))
        return BlockExpr(statements: [hits, loop], trailingExpr: .binary(.gt, .ident("__ax_hits"), .intLit(0)))
    }

    /// IEEE-754 adversarial seeds: signed zeros, ±1, tiny, NaN, ±Inf, subnormal, huge, max, min-normal, fractions.
    private static func floatEdgeSeeds(isF32: Bool) -> [(Int64, Expr)] {
        let nan = Expr.binary(.div, .floatLit(0.0), .floatLit(0.0))
        let inf = Expr.binary(.div, .floatLit(1.0), .floatLit(0.0))
        return [
            (0, .floatLit(0.0)),
            (1, .unary(.neg, .floatLit(0.0))),
            (2, .floatLit(1.0)),
            (3, .unary(.neg, .floatLit(1.0))),
            (4, .floatLit(0.000001)),
            (5, nan),
            (6, inf),
            (7, .unary(.neg, inf)),
            (8, .floatLit(isF32 ? 1.0e-40 : Double.leastNonzeroMagnitude)),
            (9, .floatLit(isF32 ? 1.0e30 : 1.0e300)),
            (10, .floatLit(isF32 ? 3.4028235e38 : 1.7976931348623157e308)),
            (11, .unary(.neg, .floatLit(isF32 ? 3.4028235e38 : 1.7976931348623157e308))),
            (12, .floatLit(isF32 ? 1.17549435e-38 : 2.2250738585072014e-308))
        ]
    }

    /// Per-parameter slot: parameter 0 walks the low nibble of `__ax_i`, parameter 1 the next nibble, so two
    /// parameters see the full 16x16 edge cross product over 256 iterations (NaN vs NaN, Inf vs -Inf, ...).
    private static func floatSlot(seedIdx: Int) -> Expr {
        let shift = Int64((seedIdx % 2) * 4)
        return .binary(
            .bitAnd,
            .binary(.addWrap, .binary(.shr, .ident("__ax_i"), .intLit(shift)), .intLit(Int64((seedIdx / 2) * 5))),
            .intLit(15)
        )
    }

    private static func buildSeededFloatExpr(fTyName: String, seedIdx: Int, mix: Expr) -> Expr {
        let slot = floatSlot(seedIdx: seedIdx)
        let rawFrac = Expr.binary(
            .div,
            .cast(
                .binary(
                    .subWrap,
                    .cast(.binary(.bitAnd, mix, .intLit(1023)), .named(name: "i64", args: [])),
                    .intLit(512)
                ),
                .named(name: fTyName, args: [])
            ),
            .floatLit(64.0)
        )
        return floatEdgeSeeds(isF32: fTyName == "f32").reversed()
            .reduce(rawFrac) { acc, pair in
                .ifExpr(
                    cond: .binary(.eq, slot, .intLit(pair.0)),
                    thenBranch: BlockExpr(statements: [], trailingExpr: pair.1),
                    elseBranch: BlockExpr(statements: [], trailingExpr: acc)
                )
            }
    }

    private static func buildSeededValueExpr(
        type: AlType,
        seedIdx: Int,
        layouts: [String: StructLayout]
    ) -> Expr? {
        let mix = Expr.binary(
            .bitXor,
            .binary(
                .mulWrap,
                .binary(.addWrap, .ident("__ax_i"), .intLit(Int64(seedIdx * 17 + 1))),
                .intLit(2_654_435_761)
            ),
            .intLit(Int64(seedIdx * 101 + 7))
        )
        switch type.unwrappedSecret {
            case .bool: return .binary(.ne, .binary(.bitAnd, mix, .intLit(1)), .intLit(0))
            case .u8: return .cast(.binary(.bitAnd, mix, .intLit(0xFF)), .named(name: "u8", args: []))
            case .u16: return .cast(.binary(.bitAnd, mix, .intLit(0xFFFF)), .named(name: "u16", args: []))
            case .u32: return .cast(mix, .named(name: "u32", args: []))
            case .u64, .usize: return mix
            case .i32: return .cast(mix, .named(name: "i32", args: []))
            case .i64: return .cast(mix, .named(name: "i64", args: []))
            case .f32: return buildSeededFloatExpr(fTyName: "f32", seedIdx: seedIdx, mix: mix)
            case .f64: return buildSeededFloatExpr(fTyName: "f64", seedIdx: seedIdx, mix: mix)
            case .structType(let n):
                guard let layout = layouts[n], !layout.isActor else { return nil }
                var args: [CallArg] = []
                for (fIdx, f) in layout.fields.enumerated() {
                    guard
                        let fVal = buildSeededValueExpr(type: f.type, seedIdx: seedIdx * 7 + fIdx + 1, layouts: layouts)
                    else { return nil }
                    args.append(CallArg(label: f.name, value: fVal))
                }
                return .call(callee: .ident(n), genericArgs: [], args: args)
            default:
                return nil
        }
    }
}
