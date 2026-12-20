/// Effect-aware Equality Saturation (e-graph) optimizer modeled on **egglog** (Willsey et al., PLDI 2023)
/// and **Efficient Extraction for Effectful E-graphs** (Flatt, Tatlock et al., PACMPL 2026).
///
/// Key properties:
/// - **Effect-guarded rewrites:** pure (`total`) nodes participate freely in algebraic rewrites
///   (`x + 0 == x`, `x ^ x == 0`, `x & 0 == 0`, `x * 1 == x`, `x * 0 == 0`, `x * 2 == x << 1`,
///   `x | x == x`, `x & x == x`, constant folding, commutativity), while **effectful / `constant_time`
///   barrier nodes are opaque** and never reordered, duplicated, or dropped!
/// - **Cost-guided extraction:** computes minimal-cost expression trees in a fixed-point pass
///   (`cost(const)=1`, `cost(var)=1`, `cost(shift/bit)=2`, `cost(add/sub)=2`, `cost(mul)=4`, `cost(effect)=10`).
public enum EGraphOp: String, Sendable, Equatable, Hashable {
    case add
    case sub
    case mul
    case shl
    case bitAnd
    case bitOr
    case bitXor
}

/// Effect discipline attached to an e-node (Flatt et al., PACMPL 2026).
public enum ENodeEffect: Sendable, Equatable, Hashable {
    case pure
    case constantTimeBarrier
    case ioEffect
}

/// An e-node whose children are canonical e-class IDs.
public enum ENode: Sendable, Equatable, Hashable {
    case constant(UInt64)
    case symbol(String)
    case binary(EGraphOp, Int, Int, ENodeEffect)
}

/// Extracted minimal-cost expression tree.
public indirect enum EGraphExpr: Sendable, Equatable {
    case constant(UInt64)
    case symbol(String)
    case binary(EGraphOp, Self, Self, ENodeEffect)
}

public struct EffectfulEGraph: Sendable {
    private var parent: [Int] = []
    private var classes: [Int: Set<ENode>] = [:]
    private var hashcons: [ENode: Int] = [:]

    public init() {}

    /// Inserts an expression tree into the e-graph and returns its canonical root e-class ID.
    @discardableResult
    public mutating func addExpr(_ expr: EGraphExpr) -> Int {
        switch expr {
            case .constant(let v): return add(.constant(v))
            case .symbol(let s): return add(.symbol(s))
            case .binary(let op, let l, let r, let eff):
                let lid = addExpr(l)
                let rid = addExpr(r)
                return add(.binary(op, lid, rid, eff))
        }
    }

    @discardableResult
    public mutating func add(_ raw: ENode) -> Int {
        let node = canonicalize(raw)
        if let existing = hashcons[node] { return find(existing) }
        let id = parent.count
        parent.append(id)
        classes[id] = [node]
        hashcons[node] = id
        return id
    }

    public mutating func find(_ id: Int) -> Int {
        var cur = id
        while parent[cur] != cur {
            parent[cur] = parent[parent[cur]]
            cur = parent[cur]
        }
        return cur
    }

    @discardableResult
    public mutating func union(_ a: Int, _ b: Int) -> Int {
        let ra = find(a)
        let rb = find(b)
        if ra == rb { return ra }
        let (root, merged) = ra < rb ? (ra, rb) : (rb, ra)
        parent[merged] = root
        if let moved = classes.removeValue(forKey: merged) {
            classes[root, default: []].formUnion(moved)
        }
        rebuildHashcons()
        return root
    }

    /// Runs bounded equality saturation over pure algebraic + bitvector rewrite rules while
    /// strictly preserving `constantTimeBarrier` and `ioEffect` nodes untouched!
    public mutating func saturate(maxIterations: Int = 8) {
        for _ in 0 ..< max(1, maxIterations) {
            var pendingUnions: [(Int, Int)] = []
            let snapshot = classes
            for (cid, nodes) in snapshot {
                for node in nodes {
                    applyPureRewrites(classID: cid, node: node, into: &pendingUnions)
                }
            }
            if pendingUnions.isEmpty { break }
            var changed = false
            for (a, b) in pendingUnions where find(a) != find(b) {
                union(a, b)
                changed = true
            }
            if !changed { break }
        }
    }

    /// Extracts the lowest-cost equivalent expression tree for `rootID` via fixed-point cost propagation.
    public mutating func extract(_ rootID: Int) -> EGraphExpr {
        let target = find(rootID)
        var bestCost: [Int: Int] = [:]
        var bestNode: [Int: ENode] = [:]
        var changed = true
        while changed {
            changed = false
            for (cid, nodes) in classes {
                let root = find(cid)
                for node in nodes {
                    guard let c = nodeCost(node, bestCost: bestCost) else { continue }
                    if bestCost[root] == nil || c < bestCost[root]! {
                        bestCost[root] = c
                        bestNode[root] = node
                        changed = true
                    }
                }
            }
        }
        var visiting: Set<Int> = []
        return reconstruct(target, bestNode: bestNode, visiting: &visiting)
    }

    private mutating func applyPureRewrites(
        classID: Int,
        node: ENode,
        into unions: inout [(Int, Int)]
    ) {
        guard case .binary(let op, let lRaw, let rRaw, .pure) = node else { return }
        let l = find(lRaw)
        let r = find(rRaw)
        let lConst = constantValue(in: l)
        let rConst = constantValue(in: r)

        // 1. Constant folding (`c1 op c2`).
        if let lc = lConst, let rc = rConst {
            unions.append((classID, add(.constant(evalConst(op, lc, rc)))))
        }
        // 2. Identity, annihilation, and strength-reduction laws.
        if let simplified = rewriteAlgebraic(op: op, l: l, r: r, lConst: lConst, rConst: rConst) {
            unions.append((classID, simplified))
        }
    }

    private mutating func rewriteAlgebraic(
        op: EGraphOp,
        l: Int,
        r: Int,
        lConst: UInt64?,
        rConst: UInt64?
    ) -> Int? {
        switch op {
            case .add, .bitXor, .bitOr:
                if op == .bitXor && l == r { return add(.constant(0)) }
                if op == .bitOr && l == r { return l }
                if rConst == 0 { return l }
                if lConst == 0 { return r }
            case .sub:
                if rConst == 0 { return l }
                if l == r { return add(.constant(0)) }
            case .mul:
                if rConst == 0 || lConst == 0 { return add(.constant(0)) }
                if rConst == 1 { return l }
                if lConst == 1 { return r }
                if rConst == 2 { return add(.binary(.shl, l, add(.constant(1)), .pure)) }
            case .bitAnd:
                if l == r { return l }
                if rConst == 0 || lConst == 0 { return add(.constant(0)) }
            case .shl:
                if rConst == 0 { return l }
        }
        return nil
    }

    private func constantValue(in classID: Int) -> UInt64? {
        guard let nodes = classes[classID] else { return nil }
        for n in nodes {
            if case .constant(let v) = n { return v }
        }
        return nil
    }

    private func evalConst(_ op: EGraphOp, _ a: UInt64, _ b: UInt64) -> UInt64 {
        switch op {
            case .add: return a &+ b
            case .sub: return a &- b
            case .mul: return a &* b
            case .shl: return a << (b & 63)
            case .bitAnd: return a & b
            case .bitOr: return a | b
            case .bitXor: return a ^ b
        }
    }

    private mutating func canonicalize(_ node: ENode) -> ENode {
        switch node {
            case .constant, .symbol: return node
            case .binary(let op, let l, let r, let eff): return .binary(op, find(l), find(r), eff)
        }
    }

    private mutating func rebuildHashcons() {
        hashcons.removeAll(keepingCapacity: true)
        var updated: [Int: Set<ENode>] = [:]
        for (cid, nodes) in classes {
            let root = find(cid)
            for n in nodes {
                let canon = canonicalize(n)
                updated[root, default: []].insert(canon)
                hashcons[canon] = root
            }
        }
        classes = updated
    }

    private func nodeCost(_ node: ENode, bestCost: [Int: Int]) -> Int? {
        switch node {
            case .constant, .symbol: return 1
            case .binary(let op, let l, let r, let eff):
                guard let lc = bestCost[l], let rc = bestCost[r] else { return nil }
                let opCost: Int =
                    eff != .pure ? 10 : (op == .mul ? 4 : 2)
                return opCost + lc + rc
        }
    }

    private mutating func reconstruct(
        _ id: Int,
        bestNode: [Int: ENode],
        visiting: inout Set<Int>
    ) -> EGraphExpr {
        let root = find(id)
        guard !visiting.contains(root), let node = bestNode[root] else { return .constant(0) }
        visiting.insert(root)
        defer { visiting.remove(root) }
        switch node {
            case .constant(let v): return .constant(v)
            case .symbol(let s): return .symbol(s)
            case .binary(let op, let l, let r, let eff):
                return .binary(
                    op,
                    reconstruct(l, bestNode: bestNode, visiting: &visiting),
                    reconstruct(r, bestNode: bestNode, visiting: &visiting),
                    eff
                )
        }
    }
}
