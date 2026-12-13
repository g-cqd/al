internal import AlCheck
internal import AlParse

/// Declarations of one file and the references between them.
struct ReferenceGraph {
    struct Node {
        let name: String
        let kind: String
        let isRoot: Bool
        /// Name as written in the source (overloads are registered under their mangled checker name).
        let displayName: String

        var unusedRule: String {
            kind == "function" || kind == "method" ? DeadCode.ruleUnusedFunction : DeadCode.ruleUnusedType
        }
    }

    private(set) var declarations: [Node] = []
    private var index: [String: Int] = [:]
    /// Declaration → declarations it references.
    private var edges: [String: Set<String>] = [:]
    private(set) var testRoots: Set<String> = []
    /// Every name referenced anywhere (bodies, tests, signatures), including `Type.case` and `.case`.
    private(set) var allReferences: Set<String> = []

    init(module: ModuleFile, local: [Decl]) {
        for decl in local { register(decl, module: module) }
        for decl in module.declarations { addEdges(decl) }
    }

    private mutating func register(_ decl: Decl, module: ModuleFile) {
        let rootAll = module.isSeam
        switch decl {
            case .function(let fn):
                add(fn.name, "function", root: rootAll || fn.visibility >= .package || fn.isNative || fn.name == "main")
            case .structDecl(let s):
                add(s.name, "type", root: rootAll || s.visibility >= .package)
                for m in s.methods { add("\(s.name).\(m.name)", "method", root: rootAll || m.visibility >= .package) }
            case .enumDecl(let e):
                add(e.name, "type", root: rootAll || e.isPublic)
                for m in e.methods { add("\(e.name).\(m.name)", "method", root: rootAll || m.visibility >= .package) }
            case .actorDecl(let a):
                add(a.name, "type", root: rootAll || a.isPublic)
                for m in a.methods { add("\(a.name).\(m.name)", "method", root: rootAll || m.visibility >= .package) }
            case .protocolDecl(let p):
                add(p.name, "type", root: rootAll || p.isPublic)
                for r in p.requirements { add("\(p.name).\(r.name)", "method", root: true) }
            default:
                break
        }
    }

    private mutating func add(_ name: String, _ kind: String, root: Bool) {
        guard index[name] == nil else { return }
        index[name] = declarations.count
        declarations.append(Node(name: name, kind: kind, isRoot: root, displayName: Self.displayName(name)))
    }

    private mutating func addEdges(_ decl: Decl) {
        switch decl {
            case .function(let fn):
                link(fn.name, fn, owner: nil)
            case .structDecl(let s):
                linkType(s.name, fields: s.fields.map(\.type), methods: s.methods, conformances: s.conformances)
            case .actorDecl(let a):
                linkType(a.name, fields: a.fields.map(\.type), methods: a.methods, conformances: a.conformances)
            case .enumDecl(let e):
                linkType(
                    e.name,
                    fields: e.cases.flatMap { $0.payload.map(\.type) },
                    methods: e.methods,
                    conformances: []
                )
            case .extendDecl(let ext):
                record(ext.targetTypeName, Set(ext.methods.map { "\(ext.targetTypeName).\($0.name)" }))
                record(ext.targetTypeName, Set(ext.conformances.flatMap(Self.typeNames)))
                for m in ext.methods { link("\(ext.targetTypeName).\(m.name)", m, owner: ext.targetTypeName) }
            case .protocolDecl(let p):
                record(p.name, Set(p.inheritedProtocols.flatMap(Self.typeNames)))
            case .testDecl(let t):
                testRoots.formUnion(referencedNames(in: t.body, owner: nil))
            case .suiteDecl(let s):
                for t in s.tests { testRoots.formUnion(referencedNames(in: t.body, owner: nil)) }
            default:
                break
        }
    }

    private mutating func linkType(
        _ name: String,
        fields: [TypeExpr],
        methods: [FunctionDecl],
        conformances: [TypeExpr]
    ) {
        var refs = Set(fields.flatMap(Self.typeNames))
        refs.formUnion(conformances.flatMap(Self.typeNames))
        record(name, refs)
        // A type's methods are reachable from the type: a value of the type can call any of them.
        record(name, Set(methods.map { "\(name).\($0.name)" }))
        for m in methods { link("\(name).\(m.name)", m, owner: name) }
    }

    private mutating func link(_ name: String, _ fn: FunctionDecl, owner: String?) {
        var refs = referencedNames(in: fn.body, owner: owner)
        for p in fn.params { refs.formUnion(Self.typeNames(p.type)) }
        if let ret = fn.returnType { refs.formUnion(Self.typeNames(ret)) }
        for e in (fn.spec?.requires ?? []) + (fn.spec?.ensures ?? []) {
            ExprWalker.visit(e) { if case .ident(let n) = $0 { refs.insert(n) } }
        }
        record(name, refs)
    }

    private mutating func record(_ from: String, _ refs: Set<String>) {
        edges[from, default: []].formUnion(refs)
        allReferences.formUnion(refs)
    }

    mutating func addResolvedCalls(_ callees: [String: Set<String>]) {
        for (caller, set) in callees { record(caller, set) }
    }

    /// Identifiers, `Type.member` pairs, `.case` shorthands and type names used in a body.
    private mutating func referencedNames(in body: BlockExpr, owner: String?) -> Set<String> {
        var names: Set<String> = []
        ExprWalker.visit(body) { expr in
            switch expr {
                case .ident(let n):
                    names.insert(n)
                    if let owner { names.insert("\(owner).\(n)") }
                case .member(.ident(let base), let member):
                    names.insert("\(base).\(member)")
                case .member(.genericType(let base, _), let member):
                    names.insert(base)
                    names.insert("\(base).\(member)")
                case .genericType(let base, _):
                    names.insert(base)
                case .contextualMember(let name, _):
                    names.insert(".\(name)")
                case .switchExpr(_, let arms):
                    for arm in arms {
                        for case .enumCase(let caseName, _) in arm.patterns { names.insert(".\(caseName)") }
                    }
                case .cast(_, let ty):
                    names.formUnion(Self.typeNames(ty))
                default:
                    break
            }
        }
        allReferences.formUnion(names)
        return names
    }

    /// Source spelling of a checker name: `area__ov2_w_h` → `area`, `Box__u32.get` → `Box.get`.
    static func displayName(_ name: String) -> String {
        CheckedModule.sourceNames(for: name).first { !$0.contains("__") } ?? name
    }

    static func typeNames(_ type: TypeExpr) -> [String] {
        switch type {
            case .named(let name, let args): return [name] + args.flatMap(typeNames)
            case .optional(let t), .secret(let t), .linear(let t), .untrusted(let t): return typeNames(t)
            default: return []
        }
    }

    func roots(includeTests: Bool) -> Set<String> {
        var roots = Set(declarations.filter(\.isRoot).map(\.name))
        if includeTests { roots.formUnion(testRoots) }
        return roots
    }

    func reachable(from roots: Set<String>) -> Set<String> {
        var seen = roots
        var queue = Array(roots)
        var cursor = 0
        while cursor < queue.count {
            let name = queue[cursor]
            cursor += 1
            for next in edges[name] ?? [] where seen.insert(next).inserted { queue.append(next) }
        }
        return seen
    }

    /// Groups unreachable declarations: one used only by other unreachable declarations is folded into the
    /// group of an unreachable user that is not itself folded. Returns group head → members.
    func deadGroups(live: Set<String>) -> [String: [String]] {
        let dead = declarations.map(\.name).filter { !live.contains($0) }
        let deadSet = Set(dead)
        var usedBy: [String: [String]] = [:]
        for user in dead.sorted() {
            for target in edges[user] ?? [] where deadSet.contains(target) && target != user {
                usedBy[target, default: []].append(user)
            }
        }
        var head: [String: String] = [:]
        func resolve(_ name: String, _ seen: Set<String>) -> String {
            if let known = head[name] { return known }
            guard let user = usedBy[name]?.first, !seen.contains(user) else { return name }
            return resolve(user, seen.union([name]))
        }
        var groups: [String: [String]] = [:]
        for name in dead {
            let h = resolve(name, [])
            head[name] = h
            if h != name { groups[h, default: []].append(name) } else if groups[h] == nil { groups[h] = [] }
        }
        return groups
    }
}
