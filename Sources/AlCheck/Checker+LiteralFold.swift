internal import AlParse

extension Checker {
    /// Replaces every maximal literal-only integer expression with its exact value before type checking (see
    /// `LiteralFolding`), and reports constant expressions that cannot be evaluated (division by zero, beyond 256
    /// bits) as errors.
    static func foldLiteralExpressions(_ module: ModuleFile, diagnostics: inout [CheckDiagnostic]) -> ModuleFile {
        var failures: [String] = []
        let rewriter = ExprRewriter { expr in
            // Children are already folded, so a literal-only expression is a single fold here.
            switch expr {
                case .cast(let inner, .named(let name, [])):
                    guard let target = LiteralFolding.integerType(named: name), let value = constantIntegerValue(inner)
                    else { return expr }
                    let converted = LiteralFolding.converted(value, width: target.width, signed: target.signed)
                    return .cast(LiteralFolding.literal(converted), .named(name: name, args: []))
                case .binary, .unary(.bitNot, _):
                    if LiteralFolding.isLiteralOnly(expr) { return foldOrKeep(expr, failures: &failures) }
                    return foldComparisonOrKeep(expr, failures: &failures)
                default:
                    return expr
            }
        }
        let folded = rewriter.module(module)
        var seen: Set<String> = []
        for message in failures where seen.insert(message).inserted {
            diagnostics.append(CheckDiagnostic(message: message, code: "constant-expression"))
        }
        return folded
    }

    private static func foldComparisonOrKeep(_ expr: Expr, failures: inout [String]) -> Expr {
        do throws(LiteralFolding.Failure) {
            return try LiteralFolding.foldComparison(expr).map { .boolLit($0) } ?? expr
        } catch {
            failures.append(error.message)
            return expr
        }
    }

    private static func foldOrKeep(_ expr: Expr, failures: inout [String]) -> Expr {
        do throws(LiteralFolding.Failure) {
            return LiteralFolding.literal(try LiteralFolding.fold(expr))
        } catch {
            failures.append(error.message)
            return expr
        }
    }
}
