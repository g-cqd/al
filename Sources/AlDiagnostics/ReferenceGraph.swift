internal import AlCheck
internal import AlParse
internal import CAlBootstrap

/// Declarations of one file and the references between them.
struct ReferenceGraph {
    struct Node {
        let name: String
        let kind: String
        let isRoot: Bool
        /// Name as written in the source (overloads are registered under their mangled checker name).
        let displayName: String
        let file: String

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

    init() {}

    init(module: ModuleFile, local: [Decl], file: String = "") {
        addModule(module: module, local: local, file: file, publicIsRoot: true)
    }

    mutating func addModule(
        module: ModuleFile,
        local: [Decl],
        file: String,
        publicIsRoot: Bool = true
    ) {
        for decl in local { register(decl, module: module, file: file, publicIsRoot: publicIsRoot) }
        for decl in local { addEdges(decl) }
        // Also capture any edges from imported declarations when analyzing a single file
        if module.localDeclStartIndex > 0, declarations.allSatisfy({ $0.file == file }) {
            for decl in module.declarations[..<min(module.localDeclStartIndex, module.declarations.count)] {
                addEdges(decl)
            }
        }
    }

    private mutating func register(_ decl: Decl, module: ModuleFile, file: String, publicIsRoot: Bool) {
        let rootAll = module.isSeam
        switch decl {
            case .function(let fn):
                let visRoot = publicIsRoot && fn.visibility >= .package
                add(
                    fn.name,
                    "function",
                    root: rootAll || visRoot || fn.isNative || fn.name == "main",
                    file: file
                )
            case .structDecl(let s):
                let visRoot = publicIsRoot && s.visibility >= .package
                add(s.name, "type", root: rootAll || visRoot, file: file)
                for m in s.methods {
                    let mRoot = publicIsRoot && m.visibility >= .package
                    add("\(s.name).\(m.name)", "method", root: rootAll || mRoot, file: file)
                }
            case .enumDecl(let e):
                let visRoot = publicIsRoot && e.isPublic
                add(e.name, "type", root: rootAll || visRoot, file: file)
                for m in e.methods {
                    let mRoot = publicIsRoot && m.visibility >= .package
                    add("\(e.name).\(m.name)", "method", root: rootAll || mRoot, file: file)
                }
            case .actorDecl(let a):
                let visRoot = publicIsRoot && a.isPublic
                add(a.name, "type", root: rootAll || visRoot, file: file)
                for m in a.methods {
                    let mRoot = publicIsRoot && m.visibility >= .package
                    add("\(a.name).\(m.name)", "method", root: rootAll || mRoot, file: file)
                }
            case .protocolDecl(let p):
                let visRoot = publicIsRoot && p.isPublic
                add(p.name, "type", root: rootAll || visRoot, file: file)
                for r in p.requirements { add("\(p.name).\(r.name)", "method", root: true, file: file) }
            default:
                break
        }
    }

    private mutating func add(_ name: String, _ kind: String, root: Bool, file: String) {
        guard index[name] == nil else { return }
        index[name] = declarations.count
        declarations.append(
            Node(name: name, kind: kind, isRoot: root, displayName: Self.displayName(name), file: file)
        )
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
        // The receiver (explicit or synthesized `self`) names the owner itself: that is not a use of the type.
        for p in fn.params where p.name != "self" { refs.formUnion(Self.typeNames(p.type)) }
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
}

extension ReferenceGraph {
    struct PureAlAnalysis {
        let liveInProduction: Set<String>
        let liveWithTests: Set<String>
        let unusedGroups: [String: [String]]
        let testOnlyGroups: [String: [String]]
    }

    private struct CSRGraph {
        let names: [String]
        let rowPtr: [UInt32]
        let colIdx: [UInt32]
        let rootFlags: [UInt8]
    }

    /// Computes leveled reachability and dead-code groups via pure-`al` `DeadCodeKernel`.
    func analyzeViaPureAl() -> PureAlAnalysis {
        let csr = buildCSR()
        let n = csr.names.count
        guard n > 0, n <= 65_536 else {
            return PureAlAnalysis(liveInProduction: [], liveWithTests: [], unusedGroups: [:], testOnlyGroups: [:])
        }
        let (status, deadRoots, testRootsArr) = runPureAlKernels(csr: csr)
        return materializeAnalysis(names: csr.names, status: status, deadRoots: deadRoots, testRoots: testRootsArr)
    }

    private func buildCSR() -> CSRGraph {
        var names = declarations.map(\.name)
        var nameToID: [String: Int] = [:]
        for (i, n) in names.enumerated() { nameToID[n] = i }
        for (src, targets) in edges {
            if nameToID[src] == nil {
                nameToID[src] = names.count
                names.append(src)
            }
            for dst in targets where nameToID[dst] == nil {
                nameToID[dst] = names.count
                names.append(dst)
            }
        }
        for r in testRoots where nameToID[r] == nil {
            nameToID[r] = names.count
            names.append(r)
        }
        var rowPtr: [UInt32] = [0]
        var colIdx: [UInt32] = []
        for u in 0 ..< names.count {
            let targets = (edges[names[u]] ?? []).compactMap { nameToID[$0] }.sorted()
            for v in targets { colIdx.append(UInt32(v)) }
            rowPtr.append(UInt32(colIdx.count))
        }
        if colIdx.isEmpty { colIdx.append(0) }
        var rootFlags = [UInt8](repeating: 0, count: names.count)
        for decl in declarations where decl.isRoot {
            if let id = nameToID[decl.name] { rootFlags[id] |= 1 }
        }
        for r in testRoots {
            if let id = nameToID[r] { rootFlags[id] |= 2 }
        }
        return CSRGraph(names: names, rowPtr: rowPtr, colIdx: colIdx, rootFlags: rootFlags)
    }

    private func runPureAlKernels(csr: CSRGraph) -> ([UInt8], [UInt32], [UInt32]) {
        let n = csr.names.count
        var rp = csr.rowPtr
        var ci = csr.colIdx
        var rf = csr.rootFlags
        var queue = [UInt32](repeating: 0, count: n)
        var status = [UInt8](repeating: 0, count: n)
        var inDeg = [UInt32](repeating: 0, count: n)
        var deadRoots = [UInt32](repeating: 0xFFFF_FFFF, count: n)
        var testRootsArr = [UInt32](repeating: 0xFFFF_FFFF, count: n)

        rp.withUnsafeMutableBufferPointer { rpb in
            ci.withUnsafeMutableBufferPointer { cib in
                rf.withUnsafeMutableBufferPointer { rfb in
                    queue.withUnsafeMutableBufferPointer { qb in
                        status.withUnsafeMutableBufferPointer { sb in
                            let rpS = al_span_u32(ptr: rpb.baseAddress, count: rpb.count)
                            let ciS = al_span_u32(ptr: cib.baseAddress, count: cib.count)
                            let rfS = al_span_u8(ptr: rfb.baseAddress, count: rfb.count)
                            let qS = al_span_u32(ptr: qb.baseAddress, count: qb.count)
                            let stS = al_span_u8(ptr: sb.baseAddress, count: sb.count)
                            _ = al_dead_leveled_reach(n, rpS, ciS, rfS, qS, stS)
                            inDeg.withUnsafeMutableBufferPointer { idb in
                                let idS = al_span_u32(ptr: idb.baseAddress, count: idb.count)
                                deadRoots.withUnsafeMutableBufferPointer { dr in
                                    let drS = al_span_u32(ptr: dr.baseAddress, count: dr.count)
                                    _ = al_dead_group_roots(n, rpS, ciS, stS, 0, idS, qS, drS)
                                }
                                testRootsArr.withUnsafeMutableBufferPointer { tr in
                                    let trS = al_span_u32(ptr: tr.baseAddress, count: tr.count)
                                    _ = al_dead_group_roots(n, rpS, ciS, stS, 1, idS, qS, trS)
                                }
                            }
                        }
                    }
                }
            }
        }
        return (status, deadRoots, testRootsArr)
    }

    private func materializeAnalysis(
        names: [String],
        status: [UInt8],
        deadRoots: [UInt32],
        testRoots: [UInt32]
    ) -> PureAlAnalysis {
        let localSet = Set(declarations.map(\.name))
        var liveProd: Set<String> = []
        var liveTests: Set<String> = []
        var unusedGroups: [String: [String]] = [:]
        var testOnlyGroups: [String: [String]] = [:]
        for (i, name) in names.enumerated() {
            if status[i] >= 2 { liveProd.insert(name) }
            if status[i] >= 1 { liveTests.insert(name) }
            guard localSet.contains(name) else { continue }
            if status[i] == 0, deadRoots[i] < UInt32(names.count) {
                let rootName = names[Int(deadRoots[i])]
                if unusedGroups[rootName] == nil { unusedGroups[rootName] = [] }
                if rootName != name { unusedGroups[rootName, default: []].append(name) }
            } else if status[i] == 1, testRoots[i] < UInt32(names.count) {
                let rootName = names[Int(testRoots[i])]
                if testOnlyGroups[rootName] == nil { testOnlyGroups[rootName] = [] }
                if rootName != name { testOnlyGroups[rootName, default: []].append(name) }
            }
        }
        return PureAlAnalysis(
            liveInProduction: liveProd,
            liveWithTests: liveTests,
            unusedGroups: unusedGroups,
            testOnlyGroups: testOnlyGroups
        )
    }
}
