internal import AlParse

/// What `ConstantIndex` derives from the constants it recorded: the type a value makes evident, the constants a
/// value depends on, and how large a value becomes once every constant it names is read in place.
extension ConstantIndex {
    // MARK: Evident types

    /// The type of the constant `key` (`limit`, `Color.red`): the one written, else the one its value makes evident.
    func evidentType(of key: String) -> TypeExpr? {
        var open: Set<String> = []
        return type(ofConstant: key, open: &open)
    }

    private func type(ofConstant key: String, open: inout Set<String>) -> TypeExpr? {
        if let written = writtenTypes[key] { return written }
        guard let entry = initializers[key], open.insert(key).inserted else { return nil }
        defer { open.remove(key) }
        let owner = key.split(separator: ".").count == 2 ? String(key.split(separator: ".")[0]) : nil
        return evidentType(of: entry.value, owner: owner, open: &open)
    }

    /// The type a value shows without context: a construction, a typed constant, an enum case, a cast, a
    /// comparison. An integer or float literal alone shows none.
    private func evidentType(of value: Expr, owner: String?, open: inout Set<String>) -> TypeExpr? {
        switch value {
            case .boolLit: return .named(name: "bool", args: [])
            case .stringLit: return .named(name: "Str", args: [])
            case .cast(_, let type): return type
            case .ident(let name):
                if let owner, typeConstants[owner]?.contains(name) == true {
                    return type(ofConstant: "\(owner).\(name)", open: &open)
                }
                return moduleConstants.contains(name) ? type(ofConstant: name, open: &open) : nil
            case .member(.ident(let type), let name) where enumCases[type]?.contains(name) == true:
                return .named(name: type, args: [])
            case .member(.ident(let type), let name) where typeConstants[type]?.contains(name) == true:
                return self.type(ofConstant: "\(type).\(name)", open: &open)
            case .member(let base, let field):
                guard case .named(let structName, _)? = evidentType(of: base, owner: owner, open: &open) else {
                    return nil
                }
                return fieldTypes[structName]?[field]
            case .call(.ident(let name), _, _) where structs.contains(name): return .named(name: name, args: [])
            case .call(.genericType(let name, let args), _, _) where structs.contains(name):
                return .named(name: name, args: args)
            case .call(.member(.ident(let type), let name), _, _) where enumCases[type]?.contains(name) == true:
                return .named(name: type, args: [])
            case .unary(.not, _): return .named(name: "bool", args: [])
            case .unary(_, let inner): return evidentType(of: inner, owner: owner, open: &open)
            case .binary(let op, let lhs, let rhs):
                switch op {
                    case .eq, .ne, .lt, .le, .gt, .ge, .and, .or, .imply, .equiv: return .named(name: "bool", args: [])
                    default:
                        return evidentType(of: lhs, owner: owner, open: &open)
                            ?? evidentType(of: rhs, owner: owner, open: &open)
                }
            case .ifExpr(_, let thenBranch, let elseBranch):
                for branch in [thenBranch.trailingExpr, elseBranch?.trailingExpr] {
                    if let branch, let type = evidentType(of: branch, owner: owner, open: &open) { return type }
                }
                return nil
            default: return nil
        }
    }

    // MARK: Cycles

    /// A constant that needs its own value has none.
    func cycles(localFrom localStart: Int) -> [CheckDiagnostic] {
        var state: [String: Int] = [:]  // 1 = on the path, 2 = done
        var reported: Set<String> = []
        var found: [CheckDiagnostic] = []
        func visit(_ key: String, path: [String]) {
            guard let entry = initializers[key] else { return }
            if state[key] == 2 { return }
            if state[key] == 1 {
                let loop = Array(path.drop { $0 != key }) + [key]
                if entry.position >= localStart, reported.insert(key).inserted {
                    let chain = loop.map { "'\($0)'" }.joined(separator: " -> ")
                    found.append(
                        .init(
                            message: "constant '\(key)' depends on itself: \(chain)",
                            functionName: key,
                            code: constantCode
                        )
                    )
                }
                return
            }
            state[key] = 1
            for next in references(in: entry.value) { visit(next, path: path + [key]) }
            state[key] = 2
        }
        for key in initializers.keys.sorted() { visit(key, path: []) }
        return found
    }

    /// Each use of a constant reads its whole value, so a chain such as `a = b + b`, `b = c + c` doubles at every
    /// step. A constant whose expansion passes this many terms is rejected instead of being expanded.
    static let expansionLimit = 10_000

    func oversized(localFrom localStart: Int) -> [CheckDiagnostic] {
        var sizes: [String: Int] = [:]
        var open: Set<String> = []
        func size(_ key: String) -> Int {
            if let known = sizes[key] { return known }
            guard let entry = initializers[key], open.insert(key).inserted else { return 1 }
            defer { open.remove(key) }
            let collector = ConstantReferences()
            countTerms(entry.value, into: collector)
            var total = collector.terms
            for next in references(in: entry.value) {
                total = min(Self.expansionLimit + 1, total + size(next))
            }
            sizes[key] = total
            return total
        }
        return initializers.keys.sorted()
            .compactMap { key in
                guard let entry = initializers[key], entry.position >= localStart, size(key) > Self.expansionLimit,
                    references(in: entry.value).allSatisfy({ size($0) <= Self.expansionLimit })  // the first one only
                else { return nil }
                let text =
                    "constant '\(key)' expands to more than \(Self.expansionLimit) terms: give the repeated part a simpler value"
                return CheckDiagnostic(message: text, functionName: key, code: constantCode)
            }
    }

    private func countTerms(_ value: Expr, into collector: ConstantReferences) {
        _ = ExprRewriter { expr in
            collector.terms += 1
            return expr
        }
        .expr(value)
    }

    func references(in value: Expr) -> [String] {
        let collector = ConstantReferences()
        _ = ExprRewriter { expr in
            switch expr {
                case .ident(let name) where moduleConstants.contains(name): collector.keys.append(name)
                case .member(.ident(let owner), let name) where typeConstants[owner]?.contains(name) == true:
                    collector.keys.append("\(owner).\(name)")
                default: break
            }
            return expr
        }
        .expr(value)
        return collector.keys
    }
}

private final class ConstantReferences {
    var keys: [String] = []
    var terms = 0
}
