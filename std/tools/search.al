/// `al.std.tools.search` — Zero-allocation symbol index, camelCase-aware fuzzy matcher, and
/// transitive impact-graph engine (`proven`, `no_alloc`, `no_recursion`), providing `swift-search`
/// parity (`find --fuzzy`, `impact --max-depth N`, `callers`/`callees`).
///
/// ```al
/// let q: Span<u8> = "kr"
/// let exact: Span<u8> = "kr"
/// let camel: Span<u8> = "KeyedReconciler"
/// SymbolSearch.fuzzyScore(q, qLen: 2, exact, nLen: 2) == 10_000 && SymbolSearch.fuzzyScore(q, qLen: 2, camel, nLen: 15) > 0
/// ```
proven mod al.std.tools.search

/// Symbol declaration kind tags indexed by `SymbolSearch`.
pub struct SymbolKind: Sendable {
    /// Function or method declaration (`1`).
    pub static let function: u8 = 1
    /// Struct or actor type declaration (`2`).
    pub static let structType: u8 = 2
    /// Enum type declaration (`3`).
    pub static let enumType: u8 = 3
    /// Protocol declaration (`4`).
    pub static let protocolType: u8 = 4
    /// Property or constant declaration (`5`).
    pub static let property: u8 = 5
}

/// One ranked fuzzy-search hit returned by `SymbolSearch.fuzzyMatch`.
pub struct SearchHit: Sendable {
    /// Index of the matched symbol in the caller's table.
    pub let symbolId: u32
    /// Match score (`0..=10_000`; `10_000` = exact match, higher is better).
    pub let score: u32
}

/// Zero-allocation camelCase fuzzy symbol search & transitive impact-graph engine (`proven`).
pub struct SymbolSearch: Sendable {
    /// ASCII lowercase helper.
    private static fun lower(_ b: u8) -> u8
    spec { effects no_alloc, no_recursion } {
        (b >= 'A' && b <= 'Z') ? (b +% 32) : b
    }

    /// Returns `true` when `b` starts a new camelCase or snake_case word segment at `idx` in `name`.
    private static fun isWordStart(_ name: Span<u8>, at idx: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires idx < name.count
    } {
        if idx == 0 {
            return true
        }
        let prev: u8 = name[idx -% 1]
        let cur: u8 = name[idx]
        if prev == '_' || prev == '.' {
            return true
        }
        (cur >= 'A' && cur <= 'Z') && (prev >= 'a' && prev <= 'z')
    }

    /// Evaluates the character-level match contribution for `query[qi]` against `name[ni]`,
    /// updating `state[0] = qi`, `state[1] = score`, `state[2] = streak`, `state[3] = exactBytes`.
    private static fun scoreCharStep(_ query: Span<u8>, _ name: Span<u8>, ni: usize, state: inout Span<u32>)
    spec {
        effects no_alloc, no_recursion
        requires ni < name.count && state.count >= 4
    } {
        let qi = state[0] as usize
        if qi >= query.count {
            return
        }
        let qb: u8 = query[qi]
        let nb: u8 = name[ni]
        if SymbolSearch.lower(qb) == SymbolSearch.lower(nb) {
            let nextStreak: u32 = state[2] +% 1
            var bonus: u32 = 100 +% (nextStreak *% 35)
            if SymbolSearch.isWordStart(name, at: ni) {
                bonus +%= 120
            }
            state[0] = (qi +% 1) as u32
            state[1] = state[1] +% bonus
            state[2] = nextStreak
            if qb == nb {
                state[3] = state[3] +% 1
            }
        } else {
            state[2] = 0
        }
    }

    /// Scores `query[0..qLen)` against symbol `name[0..nLen)` (`0` = no subsequence match, `1..=10_000` = match quality).
    /// Rewards exact matches (`10_000`), prefix matches, consecutive runs, and camelCase/snake_case word starts.
    pub static fun fuzzyScore(_ query: Span<u8>, qLen: usize, _ name: Span<u8>, nLen: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires qLen <= query.count && nLen <= name.count && qLen <= 256 && nLen <= 1_024
        ensures result <= 10_000
    } {
        if qLen == 0 || nLen == 0 || qLen > nLen {
            return 0
        }
        var state = Span<u32>(stack: 4)
        for s in 0..4 {
            state[s] = 0
        }
        let qSlice: Span<u8> = query[0..qLen]
        for ni in 0..nLen {
            if (state[0] as usize) >= qLen {
                break
            }
            SymbolSearch.scoreCharStep(qSlice, name, ni: ni, &state)
        }
        if (state[0] as usize) < qLen {
            return 0
        }
        if qLen == nLen && (state[3] as usize) == qLen {
            return 10_000
        }
        let excess = (nLen -% qLen) as u32
        let adjusted: u32 = state[1] > (excess *% 8) ? (state[1] -% (excess *% 8)) : 1
        adjusted >= 10_000 ? 9_999 : adjusted
    }

    /// Expands callers referencing `cur` at BFS depth `depth`, appending newly impacted symbols into `outImpacted`.
    private static fun expandCallers(
        cur: u32,
        nextDepth: u32,
        symbolCount: usize,
        _ refFrom: Span<u32>,
        _ refTo: Span<u32>,
        edgeCount: usize,
        visited: inout Span<u8>,
        qNode: inout Span<u32>,
        qDepth: inout Span<u32>,
        outImpacted: inout Span<u32>,
        tails: inout Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires symbolCount <= 512 && edgeCount <= refFrom.count && edgeCount <= refTo.count && edgeCount <= 4_096
        requires visited.count >= 512 && qNode.count >= 512 && qDepth.count >= 512 && tails.count >= 2
    } {
        var qTail: usize = tails[0]
        var outCount: usize = tails[1]
        for e in 0..edgeCount {
            if refTo[e] == cur {
                let caller = refFrom[e] as usize
                if caller < symbolCount && visited[caller] == 0 && qTail < 512 {
                    visited[caller] = 1
                    qNode[qTail] = caller as u32
                    qDepth[qTail] = nextDepth
                    qTail +%= 1
                    if outCount < outImpacted.count {
                        outImpacted[outCount] = caller as u32
                        outCount +%= 1
                    }
                }
            }
        }
        tails[0] = qTail
        tails[1] = outCount
    }

    /// Computes transitive impact set (all symbols that directly or transitively depend on `seedSymbol`
    /// up to `maxDepth` hops over directed reference edges `refFrom[e] -> refTo[e]`, meaning `refFrom` uses `refTo`).
    /// Writes impacted symbol IDs into `outImpacted` and returns the count.
    pub static fun transitiveImpact(
        seedSymbol: u32,
        symbolCount: usize,
        _ refFrom: Span<u32>,
        _ refTo: Span<u32>,
        edgeCount: usize,
        maxDepth: u32,
        outImpacted: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires symbolCount <= 512 && edgeCount <= refFrom.count && edgeCount <= refTo.count && edgeCount <= 4_096
        ensures result <= outImpacted.count
    } {
        if (seedSymbol as usize) >= symbolCount || maxDepth == 0 {
            return 0
        }
        var visited = Span<u8>(stack: 512)
        var qNode = Span<u32>(stack: 512)
        var qDepth = Span<u32>(stack: 512)
        for i in 0..symbolCount {
            visited[i] = 0
        }
        visited[seedSymbol as usize] = 1
        qNode[0] = seedSymbol
        qDepth[0] = 0
        var tails = Span<usize>(stack: 2)
        tails[0] = 1
        tails[1] = 0
        var qHead: usize = 0
        while qHead < tails[0] invariant qHead <= 512 limit 512 -% qHead {
            let cur: u32 = qNode[qHead]
            let depth: u32 = qDepth[qHead]
            qHead +%= 1
            if depth < maxDepth {
                SymbolSearch.expandCallers(cur: cur, nextDepth: depth +% 1, symbolCount: symbolCount, refFrom, refTo, edgeCount: edgeCount, &visited, &qNode, &qDepth, &outImpacted, &tails)
            }
        }
        tails[1] <= outImpacted.count ? tails[1] : outImpacted.count
    }
}

suite "al.std.tools.search — CamelCase Fuzzy Symbol Search & Transitive Impact Graph" {
    test "ranks exact and camelCase word-start matches higher than scattered substrings" {
        let q: Span<u8> = "kr"
        let exact: Span<u8> = "kr"
        let camel: Span<u8> = "KeyedReconciler"
        let scattered: Span<u8> = "xkxxyrzzzy"
        let miss: Span<u8> = "VirtualWindow"
        let sExact: u32 = SymbolSearch.fuzzyScore(q, qLen: q.count, exact, nLen: exact.count)
        let sCamel: u32 = SymbolSearch.fuzzyScore(q, qLen: q.count, camel, nLen: camel.count)
        let sScat: u32 = SymbolSearch.fuzzyScore(q, qLen: q.count, scattered, nLen: scattered.count)
        let sMiss: u32 = SymbolSearch.fuzzyScore(q, qLen: q.count, miss, nLen: miss.count)
        expect(sExact == 10_000 && sCamel > sScat && sScat > 0 && sMiss == 0)
    }

    test "computes bounded-depth transitive impact graph across callers" {
        // 3 calls 2, 2 calls 1, 1 calls 0 (seed=0)
        let refFrom: Span<u32> = [1, 2, 3, 4]
        let refTo: Span<u32> = [0, 1, 2, 3]
        var impacted = Span<u32>(stack: 8)
        let d2: usize = SymbolSearch.transitiveImpact(seedSymbol: 0, symbolCount: 5, refFrom, refTo, edgeCount: 4, maxDepth: 2, &impacted)
        expect(d2 == 2 && impacted[0] == 1 && impacted[1] == 2)
        let d4: usize = SymbolSearch.transitiveImpact(seedSymbol: 0, symbolCount: 5, refFrom, refTo, edgeCount: 4, maxDepth: 4, &impacted)
        expect(d4 == 4 && impacted[3] == 4)
    }
}
