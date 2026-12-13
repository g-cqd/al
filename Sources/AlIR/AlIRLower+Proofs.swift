internal import AlParse

extension AlIRLower {
    private struct BoundAccum {
        var minVal: Int64?
        var maxVal: Int64?
        var divisors: [Int] = []
    }

    /// Extracts integer range (`x >= lo`, `x < hi`, `x <= hi`) and divisibility (`x % k == 0`)
    /// proof facts from `requires` clauses verified by `FormalSAT`.
    static func extractRequiresProofs(_ requires: [Expr]) -> [String: Set<ProofFact>] {
        var bounds: [String: BoundAccum] = [:]
        for clause in requires {
            collectClause(clause, into: &bounds)
        }
        var out: [String: Set<ProofFact>] = [:]
        for (name, acc) in bounds {
            var facts: Set<ProofFact> = []
            if let lo = acc.minVal, let hi = acc.maxVal, lo <= hi {
                facts.insert(.range(min: lo, max: hi))
                if lo >= 0, hi <= Int64(UInt32.max) { facts.insert(.nonOverflow32) }
            } else if let lo = acc.minVal, lo >= 0 {
                facts.insert(.range(min: lo, max: Int64.max))
            }
            for div in acc.divisors where div > 1 {
                facts.insert(.divisibleBy(div))
            }
            if !facts.isEmpty { out[name] = facts }
        }
        return out
    }

    static func extractDivisibility(from proofs: Set<ProofFact>) -> Int? {
        for fact in proofs {
            if case .divisibleBy(let k) = fact { return k }
        }
        return nil
    }

    private static func collectClause(_ expr: Expr, into bounds: inout [String: BoundAccum]) {
        guard case .binary(let op, let lhs, let rhs) = expr else { return }
        if op == .and {
            collectClause(lhs, into: &bounds)
            collectClause(rhs, into: &bounds)
            return
        }
        if op == .eq, case .binary(.mod, .ident(let name), .intLit(let k)) = lhs,
            case .intLit(0) = rhs, k > 0
        {
            bounds[name, default: BoundAccum()].divisors.append(Int(k))
            return
        }
        if case .ident(let name) = lhs, case .intLit(let val) = rhs {
            recordComparison(name: name, op: op, val: val, into: &bounds)
        } else if case .intLit(let val) = lhs, case .ident(let name) = rhs {
            let flipped: BinaryOp? =
                switch op {
                    case .lt: .gt
                    case .le: .ge
                    case .gt: .lt
                    case .ge: .le
                    default: nil
                }
            if let flipped { recordComparison(name: name, op: flipped, val: val, into: &bounds) }
        }
    }

    private static func recordComparison(
        name: String,
        op: BinaryOp,
        val: Int64,
        into bounds: inout [String: BoundAccum]
    ) {
        var acc = bounds[name] ?? BoundAccum()
        switch op {
            case .ge: acc.minVal = acc.minVal.map { max($0, val) } ?? val
            case .gt: acc.minVal = acc.minVal.map { max($0, val &+ 1) } ?? (val &+ 1)
            case .le: acc.maxVal = acc.maxVal.map { min($0, val) } ?? val
            case .lt: acc.maxVal = acc.maxVal.map { min($0, val &- 1) } ?? (val &- 1)
            default: return
        }
        bounds[name] = acc
    }
}
