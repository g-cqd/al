/// Tier-1 Pentagon relational domain (`Logozzo & Fähndrich`, SAC 2008):
/// tracks symbolic unsigned ordering `x < y` (`strictLess`) and `x <= y` (`lessOrEqual`)
/// to discharge symbolic loop and `Span<T>` bounds in O(V + E) before invoking CDCL SAT.
struct PentagonRel: Sendable {
    var strictLess: [String: Set<String>] = [:]
    var lessOrEqual: [String: Set<String>] = [:]
    var arrayWidths: [String: Int] = [:]

    mutating func addStrictLess(_ a: String, _ b: String) -> Bool {
        if a == b { return false }
        strictLess[a, default: []].insert(b)
        lessOrEqual[a, default: []].insert(b)
        return !provesLessOrEqual(b, a)
    }

    mutating func addLessOrEqual(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        lessOrEqual[a, default: []].insert(b)
        return !provesStrictLess(b, a)
    }

    func provesLessOrEqual(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        var visited: Set<String> = [a]
        var queue: [String] = [a]
        var head = 0
        while head < queue.count {
            let cur = queue[head]
            head += 1
            for next in lessOrEqual[cur] ?? [] {
                if next == b { return true }
                if visited.insert(next).inserted { queue.append(next) }
            }
        }
        return false
    }

    func provesStrictLess(_ a: String, _ b: String) -> Bool {
        if strictLess[a]?.contains(b) == true { return true }
        // BFS over `(node, sawStrict)`: succeeds if we reach `b` using at least one strict edge.
        var seenWeak: Set<String> = [a]
        var seenStrict: Set<String> = []
        var queue: [(node: String, strict: Bool)] = [(a, false)]
        var head = 0
        while head < queue.count {
            let (cur, hasStrict) = queue[head]
            head += 1
            for next in strictLess[cur] ?? [] {
                if next == b { return true }
                if seenStrict.insert(next).inserted { queue.append((next, true)) }
            }
            for next in lessOrEqual[cur] ?? [] {
                if hasStrict {
                    if next == b { return true }
                    if seenStrict.insert(next).inserted { queue.append((next, true)) }
                } else if seenWeak.insert(next).inserted {
                    queue.append((next, false))
                }
            }
        }
        return false
    }
}
