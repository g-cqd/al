/// Verified Radix-Tree KV Prefix Cache (`proven mod`, zero `unsafe`, zero heap pointer graphs).
///
/// Ported from Basalt's `RadixPrefixCache.swift` (SGLang RadixAttention, Zheng et al., NeurIPS 2024/2025):
/// Indexes already-prefilled prompt prefixes in a compact flat-array trie so multi-turn conversations,
/// coding agents, and shared system prompts reuse resident KV cache slots in O(`|prefix|`) instead of
/// re-prefilling identical prefixes, with deterministic LRU tick stamping and oldest-leaf eviction.
///
/// ```al
/// var nPar = Span<u32>(stack: 8)
/// var nFc = Span<u32>(stack: 8)
/// var nNs = Span<u32>(stack: 8)
/// var nAct = Span<u8>(stack: 8)
/// var meta = Span<u64>(stack: 2)
/// expect(RadixPrefixCache.reset(&nPar, &nFc, &nNs, &nAct, &meta) && meta[0] == 1)
/// ```
proven mod al.std.ml.radix_prefix

use al.std.text.string
use al.std.text.text_stream

/// Result of a longest-prefix KV cache lookup (`TextOutputStreamable`, `Sendable`).
pub struct PrefixMatchResult: TextOutputStreamable, Sendable {
    /// Number of leading prompt tokens matched in the radix trie.
    pub let matchedTokens: usize
    /// Node ID where the match ended (`0` = root).
    pub let lastNode: u32

    /// `TextOutputStreamable`: formats `"PrefixMatch(matched=..., lastNode=...)"` (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        var b0 = Span<u8>(stack: 24)
        var b1 = Span<u8>(stack: 16)
        let n0: usize = TextFormatBuf.formatU64(self.matchedTokens as u64, into: &b0)
        let n1: usize = TextFormatBuf.formatU64(self.lastNode as u64, into: &b1)
        out.write(text: b"PrefixMatch(matched=") && out.write(text: b0[0..n0])
            && out.write(text: b", lastNode=") && out.write(text: b1[0..n1]) && out.write(text: b")")
    }

    /// Formats this prefix match result into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 48)
        _ = self.write(to: &s)
        s
    }
}

/// Snapshot of Radix-Tree KV prefix cache occupancy and LRU clock (`TextOutputStreamable`, `Equatable`, `Sendable`).
pub struct RadixCacheStats: Equatable, TextOutputStreamable, Sendable {
    /// Active + allocated trie nodes (`meta[0]`).
    pub let usedNodes: usize
    /// Arena node capacity (`nodeTok.count`).
    pub let maxNodes: usize
    /// Current monotonic LRU access tick (`meta[1]`).
    pub let tick: u64

    /// Builds a `RadixCacheStats` snapshot from the 2-word `meta` header and arena `maxNodes`.
    pub static fun fromMeta(_ meta: Span<u64>, maxNodes: usize) -> RadixCacheStats
    spec { effects no_alloc, no_recursion } {
        let used: usize = meta.count >= 1 ? (meta[0] as usize) : 0
        let tk: u64 = meta.count >= 2 ? meta[1] : 0
        RadixCacheStats(usedNodes: used, maxNodes: maxNodes, tick: tk)
    }

    /// `TextOutputStreamable`: formats `"RadixCache(nodes=<u>/<max>, tick=<t>)"` (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        var b0 = Span<u8>(stack: 24)
        var b1 = Span<u8>(stack: 24)
        var b2 = Span<u8>(stack: 24)
        let n0: usize = TextFormatBuf.formatU64(self.usedNodes as u64, into: &b0)
        let n1: usize = TextFormatBuf.formatU64(self.maxNodes as u64, into: &b1)
        let n2: usize = TextFormatBuf.formatU64(self.tick, into: &b2)
        out.write(text: b"RadixCache(nodes=") && out.write(text: b0[0..n0])
            && out.write(text: b"/") && out.write(text: b1[0..n1])
            && out.write(text: b", tick=") && out.write(text: b2[0..n2]) && out.write(text: b")")
    }

    /// Formats this radix cache snapshot into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 64)
        _ = self.write(to: &s)
        s
    }
}

/// `al` flat-arena Radix-Tree KV Prefix Cache (`proven`, zero heap allocations per query/insert).
///
/// Arena arrays (caller-provided `Span`s of capacity `maxNodes`):
/// - `nodeTok`: token ID stored on node `n` (`node 0` is virtual root).
/// - `nodeSlot`: physical KV cache slot index for node `n`.
/// - `nodeParent`, `nodeFirstChild`, `nodeNextSibling`: compact child-sibling links (`0` = none).
/// - `nodeTick`: monotonic LRU access timestamp.
/// - `nodeActive`: `1` if live, `0` if evicted/free.
/// - `meta`: 2-word header (`meta[0] = usedNodes` initialized to `1`, `meta[1] = monotonicTick`).
pub struct RadixPrefixCache: Sendable {
    /// Initializes an empty radix prefix cache (`meta[0] = 1` for virtual root `0`, `meta[1] = 0`).
    pub static fun reset(
        nodeParent: inout Span<u32>,
        nodeFirstChild: inout Span<u32>,
        nodeNextSibling: inout Span<u32>,
        nodeActive: inout Span<u8>,
        meta: inout Span<u64>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if nodeParent.count == 0 || nodeFirstChild.count == 0 || nodeNextSibling.count == 0 || nodeActive.count == 0 || meta.count < 2 {
            return false
        }
        nodeParent[0] = 0
        nodeFirstChild[0] = 0
        nodeNextSibling[0] = 0
        nodeActive[0] = 1
        meta[0] = 1
        meta[1] = 0
        true
    }

    private static fun findChild(
        parent: u32,
        tok: u32,
        _ nodeTok: Span<u32>,
        _ nodeFirstChild: Span<u32>,
        _ nodeNextSibling: Span<u32>,
        _ nodeActive: Span<u8>
    ) -> u32
    spec { effects no_alloc, no_recursion } {
        var cur: u32 = nodeFirstChild[parent as usize]
        while cur != 0 limit 4096 {
            let idx = cur as usize
            if idx >= nodeTok.count {
                return 0
            }
            if nodeActive[idx] != 0 && nodeTok[idx] == tok {
                return cur
            }
            cur = nodeNextSibling[idx]
        }
        0
    }

    /// Finds the longest cached prefix of `prompt[0..promptLen)`, writes matching physical KV slots into
    /// `outSlots[0..result.matchedTokens)`, and updates LRU ticks on every traversed node.
    pub static fun matchPrefix(
        _ prompt: Span<u32>,
        promptLen: usize,
        _ nodeTok: Span<u32>,
        _ nodeSlot: Span<u32>,
        _ nodeFirstChild: Span<u32>,
        _ nodeNextSibling: Span<u32>,
        _ nodeActive: Span<u8>,
        nodeTick: inout Span<u64>,
        meta: inout Span<u64>,
        outSlots: inout Span<u32>
    ) -> PrefixMatchResult
    spec { effects no_alloc, no_recursion } {
        if promptLen > prompt.count || promptLen > outSlots.count || meta.count < 2 || nodeFirstChild.count == 0 {
            return PrefixMatchResult(matchedTokens: 0, lastNode: 0)
        }
        meta[1] = meta[1] +% 1
        let now: u64 = meta[1]
        var cur: u32 = 0
        var matched: usize = 0
        let maxNodes: usize = nodeTok.count
        for i in 0..promptLen {
            let tok: u32 = prompt[i]
            let ch: u32 = nodeFirstChild[cur as usize]
            if ch == 0 {
                break
            }
            let c0 = ch as usize
            let fastHit: bool = c0 < maxNodes && nodeActive[c0] != 0 && nodeTok[c0] == tok
            let found: u32 = fastHit ? ch : RadixPrefixCache.findChild(parent: cur, tok: tok, nodeTok, nodeFirstChild, nodeNextSibling, nodeActive)
            if found == 0 {
                break
            }
            let cIdx = found as usize
            nodeTick[cIdx] = now
            outSlots[matched] = nodeSlot[cIdx]
            matched +%= 1
            cur = found
        }
        PrefixMatchResult(matchedTokens: matched, lastNode: cur)
    }

    private static fun hasArenaCapacity(
        cap: usize,
        _ nodeSlot: Span<u32>,
        _ nodeParent: Span<u32>,
        _ nodeFirstChild: Span<u32>,
        _ nodeNextSibling: Span<u32>,
        _ nodeTick: Span<u64>,
        _ nodeActive: Span<u8>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        cap >= 2 && cap <= nodeSlot.count && cap <= nodeParent.count && cap <= nodeFirstChild.count && cap <= nodeNextSibling.count && cap <= nodeTick.count && cap <= nodeActive.count
    }

    /// Inserts `(tokens[0..len), slots[0..len))` into the radix trie, reusing any existing shared prefix nodes.
    /// Returns the number of newly allocated nodes (`0` if fully cached or if arena capacity was reached).
    pub static fun insertPrefix(
        _ tokens: Span<u32>,
        _ slots: Span<u32>,
        len: usize,
        nodeTok: inout Span<u32>,
        nodeSlot: inout Span<u32>,
        nodeParent: inout Span<u32>,
        nodeFirstChild: inout Span<u32>,
        nodeNextSibling: inout Span<u32>,
        nodeTick: inout Span<u64>,
        nodeActive: inout Span<u8>,
        meta: inout Span<u64>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        let cap: usize = nodeTok.count
        if len > tokens.count || len > slots.count || meta.count < 2 || !RadixPrefixCache.hasArenaCapacity(cap: cap, nodeSlot, nodeParent, nodeFirstChild, nodeNextSibling, nodeTick, nodeActive) {
            return 0
        }
        meta[1] = meta[1] +% 1
        let now: u64 = meta[1]
        var cur: u32 = 0
        var added: usize = 0
        for i in 0..len {
            let tok: u32 = tokens[i]
            let existing: u32 = RadixPrefixCache.findChild(parent: cur, tok: tok, nodeTok, nodeFirstChild, nodeNextSibling, nodeActive)
            if existing != 0 {
                nodeTick[existing as usize] = now
                cur = existing
                continue
            }
            let nextId = meta[0] as usize
            if nextId >= cap {
                return added
            }
            meta[0] = (nextId +% 1) as u64
            nodeTok[nextId] = tok
            nodeSlot[nextId] = slots[i]
            nodeParent[nextId] = cur
            nodeFirstChild[nextId] = 0
            nodeNextSibling[nextId] = nodeFirstChild[cur as usize]
            nodeFirstChild[cur as usize] = nextId as u32
            nodeTick[nextId] = now
            nodeActive[nextId] = 1
            cur = nextId as u32
            added +%= 1
        }
        added
    }

    /// Returns `true` iff node `n` currently has zero active children (eligible for LRU leaf eviction).
    private static fun isActiveLeaf(
        n: usize,
        _ nodeFirstChild: Span<u32>,
        _ nodeNextSibling: Span<u32>,
        _ nodeActive: Span<u8>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if n == 0 || n >= nodeActive.count || nodeActive[n] == 0 {
            return false
        }
        var ch: u32 = nodeFirstChild[n]
        while ch != 0 limit 4096 {
            let idx = ch as usize
            if idx < nodeActive.count && nodeActive[idx] != 0 {
                return false
            }
            ch = nodeNextSibling[idx]
        }
        true
    }

    /// Evicts up to `count` oldest unreferenced leaf nodes (preserving shared hot parent prefixes),
    /// writing freed physical KV slots into `freedSlots[0..result)`.
    pub static fun evictOldestLeaves(
        count: usize,
        _ nodeSlot: Span<u32>,
        _ nodeFirstChild: Span<u32>,
        _ nodeNextSibling: Span<u32>,
        _ nodeTick: Span<u64>,
        nodeActive: inout Span<u8>,
        _ meta: Span<u64>,
        freedSlots: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        if count == 0 || count > freedSlots.count || meta.count < 2 {
            return 0
        }
        let used = meta[0] as usize
        let lim: usize = used <= nodeActive.count ? used : nodeActive.count
        var evicted: usize = 0
        for _step in 0..count {
            var bestNode: usize = 0
            var bestTick: u64 = 0xFFFF_FFFF_FFFF_FFFF
            for n in 1..lim {
                if RadixPrefixCache.isActiveLeaf(n: n, nodeFirstChild, nodeNextSibling, nodeActive) && nodeTick[n] < bestTick {
                    bestTick = nodeTick[n]
                    bestNode = n
                }
            }
            if bestNode == 0 {
                break
            }
            nodeActive[bestNode] = 0
            freedSlots[evicted] = nodeSlot[bestNode]
            evicted +%= 1
        }
        evicted
    }
}

test "RadixPrefixCache shares system prompt prefix across branches and evicts oldest leaf first" {
    var nTok = Span<u32>(stack: 32)
    var nSlot = Span<u32>(stack: 32)
    var nPar = Span<u32>(stack: 32)
    var nFc = Span<u32>(stack: 32)
    var nNs = Span<u32>(stack: 32)
    var nTick = Span<u64>(stack: 32)
    var nAct = Span<u8>(stack: 32)
    var meta = Span<u64>(stack: 2)
    expect(RadixPrefixCache.reset(&nPar, &nFc, &nNs, &nAct, &meta))

    // Turn 1: system prompt [10, 20, 30] + user A [40, 41] -> slots [0, 1, 2, 3, 4]
    var p1 = Span<u32>(stack: 5)
    var s1 = Span<u32>(stack: 5)
    p1[0] = 10
    p1[1] = 20
    p1[2] = 30
    p1[3] = 40
    p1[4] = 41
    for i in 0..5 {
        s1[i] = i as u32
    }
    expect(RadixPrefixCache.insertPrefix(p1, s1, len: 5, &nTok, &nSlot, &nPar, &nFc, &nNs, &nTick, &nAct, &meta) == 5)

    // Turn 2: same system prompt [10, 20, 30] + user B [50, 51] -> matches 3 prefix tokens & adds only 2 new nodes
    var p2 = Span<u32>(stack: 5)
    var s2 = Span<u32>(stack: 5)
    p2[0] = 10
    p2[1] = 20
    p2[2] = 30
    p2[3] = 50
    p2[4] = 51
    s2[0] = 0
    s2[1] = 1
    s2[2] = 2
    s2[3] = 5
    s2[4] = 6
    var matchedSlots = Span<u32>(stack: 5)
    let m: PrefixMatchResult = RadixPrefixCache.matchPrefix(p2, promptLen: 5, nTok, nSlot, nFc, nNs, nAct, &nTick, &meta, &matchedSlots)
    expect(m.matchedTokens == 3 && matchedSlots[0] == 0 && matchedSlots[1] == 1 && matchedSlots[2] == 2)
    expect(RadixPrefixCache.insertPrefix(p2, s2, len: 5, &nTok, &nSlot, &nPar, &nFc, &nNs, &nTick, &nAct, &meta) == 2)

    // Evicting 2 oldest leaves frees Turn 1's suffix (slots 4, 3) while keeping shared prefix + Turn 2 intact
    var freed = Span<u32>(stack: 2)
    expect(RadixPrefixCache.evictOldestLeaves(count: 2, nSlot, nFc, nNs, nTick, &nAct, meta, &freed) == 2)
    expect(freed[0] == 4 && freed[1] == 3)
    let mAfter: PrefixMatchResult = RadixPrefixCache.matchPrefix(p2, promptLen: 5, nTok, nSlot, nFc, nNs, nAct, &nTick, &meta, &matchedSlots)
    expect(mAfter.matchedTokens == 5 && matchedSlots[4] == 6)
}
