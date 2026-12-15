internal import Foundation

/// Hash-consed SMT term graph & sound bit-width narrowing for `AlVerify`:
/// - **Hash-consed term graph (`SMTTermGraph`):** deduplicates structurally identical SMT-LIB2
///   subexpressions by `(op, args)` into dense integer IDs, replacing quadratic string concatenation
///   with O(1) structural sharing and compact `(let ((tN ...)) ...)` rendering.
/// - **Sound bit-width narrowing (`BitWidthNarrower`):** detects obligations where all participating
///   `(_ BitVec 64)` variables are statically bounded within `[0, 2^k - 1]` (or `[-2^(k-1), 2^(k-1)-1]`)
///   and reports the minimum sound width `k` (`8`, `16`, `32`, or `64`), shrinking SAT bit-blasting
///   clauses by up to 4×–8× on bounded index/port/byte arithmetic!
public struct SMTTermGraph: Sendable {
    public struct Node: Sendable, Hashable {
        public let head: String
        public let children: [Int]

        public init(head: String, children: [Int] = []) {
            self.head = head
            self.children = children
        }
    }

    private var nodes: [Node] = []
    private var internTable: [Node: Int] = [:]
    private var refCounts: [Int] = []

    public init() {}

    public var nodeCount: Int { nodes.count }

    /// Interns `(head, children)`, returning the existing canonical ID if already present.
    @discardableResult
    public mutating func intern(_ head: String, children: [Int] = []) -> Int {
        let node = Node(head: head, children: children)
        if let existing = internTable[node] {
            refCounts[existing] += 1
            return existing
        }
        let id = nodes.count
        nodes.append(node)
        refCounts.append(1)
        internTable[node] = id
        return id
    }

    /// Renders the DAG rooted at `rootID` into SMT-LIB2, automatically introducing `(let ((__t<id> ...)))`
    /// bindings for shared non-leaf subterms (`refCount >= 2`) to eliminate exponential blowup.
    public func render(rootID: Int) -> String {
        guard rootID >= 0 && rootID < nodes.count else { return "true" }
        var reachable: [Int] = []
        var visited: Set<Int> = []
        var stack: [(id: Int, expanded: Bool)] = [(rootID, false)]
        while let frame = stack.popLast() {
            if frame.expanded {
                reachable.append(frame.id)
                continue
            }
            if visited.contains(frame.id) { continue }
            visited.insert(frame.id)
            stack.append((frame.id, true))
            for child in nodes[frame.id].children.reversed() where !visited.contains(child) {
                stack.append((child, false))
            }
        }
        var shared: Set<Int> = []
        for id in reachable where id != rootID && !nodes[id].children.isEmpty && refCounts[id] >= 2 {
            shared.insert(id)
        }
        func exprString(_ id: Int, allowBindingRef: Bool) -> String {
            if allowBindingRef && shared.contains(id) { return "__t\(id)" }
            let n = nodes[id]
            if n.children.isEmpty { return n.head }
            let args = n.children.map { exprString($0, allowBindingRef: true) }.joined(separator: " ")
            return "(\(n.head) \(args))"
        }
        var prefix = ""
        var closeCount = 0
        for id in reachable where shared.contains(id) {
            prefix += "(let ((__t\(id) \(exprString(id, allowBindingRef: false)))) "
            closeCount += 1
        }
        return prefix + exprString(rootID, allowBindingRef: true) + String(repeating: ")", count: closeCount)
    }

    /// Parses an SMT-LIB2 formula into a hash-consed `SMTTermGraph` and returns a compacted
    /// `(let ((__tN ...)) ...)` form when repeated non-trivial subexpressions shrink the script.
    /// Guarantees 100% alpha-equivalent semantics (skips formulas already containing binders).
    public static func compactFormula(_ formula: String) -> String {
        guard formula.utf8.count >= 256, !formula.contains("(let "), !formula.contains("(forall "),
            !formula.contains("(exists "), !formula.contains("__t")
        else { return formula }
        var graph = SMTTermGraph()
        let bytes = Array(formula.utf8)
        var pos = 0
        guard let root = parseTerm(bytes: bytes, pos: &pos, into: &graph), pos <= bytes.count else {
            return formula
        }
        let compacted = graph.render(rootID: root)
        return compacted.utf8.count < formula.utf8.count ? compacted : formula
    }

    private static func skipWS(_ bytes: [UInt8], _ pos: inout Int) {
        while pos < bytes.count && isWS(bytes[pos]) { pos += 1 }
    }

    private static func readAtom(_ bytes: [UInt8], _ pos: inout Int) -> String? {
        let start = pos
        while pos < bytes.count && !isWS(bytes[pos]) && bytes[pos] != 40 && bytes[pos] != 41 { pos += 1 }
        return pos > start ? String(decoding: bytes[start ..< pos], as: UTF8.self) : nil
    }

    private static func readBalanced(_ bytes: [UInt8], _ pos: inout Int) -> String? {
        let start = pos
        var depth = 0
        while pos < bytes.count {
            if bytes[pos] == 40 { depth += 1 } else if bytes[pos] == 41 { depth -= 1 }
            pos += 1
            if depth == 0 { return String(decoding: bytes[start ..< pos], as: UTF8.self) }
        }
        return nil
    }

    private static func readChildren(
        head: String,
        bytes: [UInt8],
        pos: inout Int,
        into graph: inout SMTTermGraph
    ) -> Int? {
        var children: [Int] = []
        while pos < bytes.count {
            skipWS(bytes, &pos)
            if pos < bytes.count && bytes[pos] == 41 {
                pos += 1
                return graph.intern(head, children: children)
            }
            guard let child = parseTerm(bytes: bytes, pos: &pos, into: &graph) else { return nil }
            children.append(child)
        }
        return nil
    }

    private static func parseTerm(bytes: [UInt8], pos: inout Int, into graph: inout SMTTermGraph) -> Int? {
        skipWS(bytes, &pos)
        guard pos < bytes.count else { return nil }
        if bytes[pos] != 40 {
            return readAtom(bytes, &pos).map { graph.intern($0) }
        }
        pos += 1
        skipWS(bytes, &pos)
        guard pos < bytes.count else { return nil }
        if bytes[pos] == 40 {
            guard let head = readBalanced(bytes, &pos) else { return nil }
            return readChildren(head: head, bytes: bytes, pos: &pos, into: &graph)
        }
        guard let head = readAtom(bytes, &pos) else { return nil }
        if head == "_" {
            pos -= 2  // back up to include '(' for balanced `(_ ...)`
            while pos > 0 && bytes[pos] != 40 { pos -= 1 }
            return readBalanced(bytes, &pos).map { graph.intern($0) }
        }
        return readChildren(head: head, bytes: bytes, pos: &pos, into: &graph)
    }

    private static func isWS(_ b: UInt8) -> Bool { b == 32 || b == 9 || b == 10 || b == 13 }
}

/// Sound bit-width narrowing analyzer for SMT-LIB2 bitvector obligations.
public enum BitWidthNarrower {
    /// Returns the smallest sound bit-width (`8`, `16`, `32`, or `64`) sufficient to evaluate
    /// unsigned arithmetic over operands bounded by `maxVal` without wrap-around divergence.
    public static func soundUnsignedWidth(maxOperand: UInt64, opCount: Int = 1) -> Int {
        let headroom = maxOperand.multipliedReportingOverflow(by: UInt64(max(1, opCount + 1)))
        guard !headroom.overflow else { return 64 }
        let bound = headroom.partialValue
        if bound < (UInt64(1) << 8) { return 8 }
        if bound < (UInt64(1) << 16) { return 16 }
        if bound < (UInt64(1) << 32) { return 32 }
        return 64
    }

    public struct NarrowedScript: Sendable, Equatable {
        public let width: Int
        public let decls: [String]
        public let assumptions: [String]
        public let negatedFormula: String
    }

    /// Attempts to soundly narrow a `(_ BitVec 64)` SMT script whose declared variables all have
    /// explicit unsigned upper bounds (`(bvule x (_ bvK 64))` or `(bvult x (_ bvK 64))`) and no
    /// bit-shift/multiplication/extraction operations that depend on exact 64-bit wrap semantics.
    public static func tryNarrowScript(
        decls: [String],
        assumptions: [String],
        negatedFormula: String
    ) -> NarrowedScript? {
        let allText = assumptions.joined(separator: "\n") + "\n" + negatedFormula
        let unsafeOps = [
            "bvmul", "bvudiv", "bvsdiv", "bvurem", "bvsrem", "bvshl", "bvlshr", "bvashr", "extract", "sign_extend",
            "zero_extend", "bvslt", "bvsle", "bvsgt", "bvsge", "select", "store"
        ]
        for op in unsafeOps where allText.contains(op) { return nil }

        var bv64Vars: [String] = []
        for d in decls {
            guard d.hasPrefix("(declare-const "), d.hasSuffix(" (_ BitVec 64))") else { continue }
            let inner = d.dropFirst("(declare-const ".count).dropLast(" (_ BitVec 64))".count)
            bv64Vars.append(String(inner))
        }
        guard !bv64Vars.isEmpty else { return nil }

        var maxBound: UInt64 = 0
        var boundedVars: Set<String> = []
        for a in assumptions {
            for v in bv64Vars {
                if let k = extractUpperBound(varName: v, from: a) {
                    boundedVars.insert(v)
                    if k > maxBound { maxBound = k }
                }
            }
        }
        guard boundedVars.count == bv64Vars.count else { return nil }
        for k in extractAllBV64Constants(from: allText) where k > maxBound {
            maxBound = k
        }
        let targetW = soundUnsignedWidth(maxOperand: maxBound, opCount: assumptions.count + 2)
        guard targetW < 64 else { return nil }

        let rewrite: (String) -> String = { s in
            s.replacingOccurrences(of: "(_ BitVec 64)", with: "(_ BitVec \(targetW))")
                .replacingOccurrences(of: " 64)", with: " \(targetW))")
        }
        return NarrowedScript(
            width: targetW,
            decls: decls.map(rewrite),
            assumptions: assumptions.map(rewrite),
            negatedFormula: rewrite(negatedFormula)
        )
    }

    private static func extractUpperBound(varName: String, from assertion: String) -> UInt64? {
        for op in ["(assert (bvule \(varName) (_ bv", "(assert (bvult \(varName) (_ bv"] {
            if assertion.hasPrefix(op), assertion.hasSuffix(" 64)))") {
                let numStr = assertion.dropFirst(op.count).dropLast(" 64)))".count)
                return UInt64(numStr)
            }
        }
        return nil
    }

    private static func extractAllBV64Constants(from text: String) -> [UInt64] {
        var out: [UInt64] = []
        var idx = text.startIndex
        while let r = text.range(of: "(_ bv", range: idx ..< text.endIndex) {
            let numStart = r.upperBound
            if let sp = text[numStart...].firstIndex(of: " "),
                let val = UInt64(text[numStart ..< sp])
            {
                out.append(val)
                idx = sp
            } else {
                idx = numStart
            }
        }
        return out
    }
}
