/// `al.std.diagnostics.arcleak` — Zero-allocation ownership-cycle, anchor-retention, and
/// premature-token-release static graph analyzer (`proven`, `no_alloc`, `no_recursion`),
/// providing `arcleak` parity for retained references, closures, observers, and cancellation tokens.
///
/// ```al
/// var edges = Span<StrongEdge>(stack: 2)
/// edges[0] = StrongEdge(fromNode: 0, toNode: 1, isWeak: false, isSystemAnchor: false)
/// edges[1] = StrongEdge(fromNode: 1, toNode: 0, isWeak: false, isSystemAnchor: false)
/// let cancelled: Span<u8> = [0, 0]
/// var out = Span<LeakFinding>(stack: 4)
/// LeakAnalyzer.analyzeGraph(nodeCount: 2, edges, edgeCount: 2, cancelled, &out) == 2
/// ```
proven mod al.std.diagnostics.arcleak

use al.std.core.protocols
use al.std.text.string
use al.std.text.text_stream

/// Leak / retention finding categories matching `arcleak` rule taxonomy.
pub struct LeakFindingKind: Sendable {
    /// Strong reference cycle (e.g. `self -> storedClosure -> strong self`) (`1`).
    pub static let retainCycle: u8 = 1
    /// External system anchor (timer, notification observer, delegate) strongly retains an owner without cancellation (`2`).
    pub static let anchorLeak: u8 = 2
    /// Observation or cancellation token created and dropped without being stored (`3`).
    pub static let prematureRelease: u8 = 3

    /// Human-readable leak finding category label (`retainCycle`, `anchorLeak`, `prematureRelease`, `unknown`).
    pub static fun name(_ kind: u8) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        kind == 1 ? b"retainCycle" : (kind == 2 ? b"anchorLeak" : (kind == 3 ? b"prematureRelease" : b"unknown"))
    }
}

/// Directed strong ownership edge (`fromNode` strongly retains `toNode`).
pub struct StrongEdge: Sendable {
    /// Retainer object/closure node ID (`0..255`).
    pub let fromNode: u16
    /// Retained target node ID (`0..255`).
    pub let toNode: u16
    /// `true` when this edge is weak/unowned (excluded from strong cycle search).
    pub let isWeak: bool
    /// `true` when `fromNode` is an external system anchor (timer / observer / delegate).
    pub let isSystemAnchor: bool
}

/// One retention/leak diagnostic emitted by `LeakAnalyzer`.
pub struct LeakFinding: Equatable, TextOutputStreamable, Sendable {
    /// Finding kind (`LeakFindingKind.*`).
    pub let kind: u8
    /// Offending node ID (cycle entry node or anchored/dropped token ID).
    pub let nodeId: u32
    /// Secondary partner node ID (e.g., anchor source or cycle peer).
    pub let partnerId: u32

    /// `TextOutputStreamable`: streams `"LeakFinding(kind=<k>, node=<n>, partner=<p>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"LeakFinding(kind=")
            && TextStreamFmt.writeText(to: &out, LeakFindingKind.name(self.kind))
            && TextStreamFmt.writeText(to: &out, b", node=")
            && TextStreamFmt.writeU64(to: &out, self.nodeId as u64)
            && TextStreamFmt.writeText(to: &out, b", partner=")
            && TextStreamFmt.writeU64(to: &out, self.partnerId as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this leak finding into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 64)
        _ = self.write(to: &s)
        s
    }
}

/// Zero-allocation strong-reference cycle & anchor-retention analyzer (`proven`, `no_alloc`, `no_recursion`).
pub struct LeakAnalyzer: Sendable {
    /// Maximum object/closure nodes analyzed in stack storage (`256`).
    pub static let maxNodes: usize = 256

    /// Expands all strong outgoing edges of `srcNode`, returning `true` if `target` is hit directly,
    /// otherwise pushing unvisited neighbors into `queue` and updating `qTailBuf[0]`.
    private static fun expandStrongNeighbors(
        srcNode: u16,
        target: u16,
        nodeCount: usize,
        _ edges: Span<StrongEdge>,
        edgeCount: usize,
        visited: inout Span<u8>,
        queue: inout Span<u16>,
        qTailBuf: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires nodeCount <= 256 && edgeCount <= edges.count && edgeCount <= 2_048
        requires visited.count >= 256 && queue.count >= 256 && qTailBuf.count >= 1
    } {
        var qTail: usize = qTailBuf[0]
        for e in 0..edgeCount {
            let ed: StrongEdge = edges[e]
            if !ed.isWeak && ed.fromNode == srcNode {
                if ed.toNode == target {
                    return true
                }
                let dst = ed.toNode as usize
                if dst < nodeCount && visited[dst] == 0 && qTail < 256 {
                    visited[dst] = 1
                    queue[qTail] = ed.toNode
                    qTail +%= 1
                }
            }
        }
        qTailBuf[0] = qTail
        false
    }

    /// Returns `true` when `target` is reachable from `start` via non-weak edges in `edges[0..edgeCount)`.
    private static fun canReachStrong(
        start: u16,
        target: u16,
        nodeCount: usize,
        _ edges: Span<StrongEdge>,
        edgeCount: usize
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires nodeCount <= 256 && edgeCount <= edges.count && edgeCount <= 2_048
    } {
        var visited = Span<u8>(stack: 256)
        var queue = Span<u16>(stack: 256)
        for i in 0..nodeCount {
            visited[i] = 0
        }
        var qTailBuf = Span<usize>(stack: 1)
        qTailBuf[0] = 0
        if LeakAnalyzer.expandStrongNeighbors(start, target: target, nodeCount: nodeCount, edges, edgeCount: edgeCount, &visited, &queue, &qTailBuf) {
            return true
        }
        var qHead: usize = 0
        while qHead < qTailBuf[0] invariant qHead <= 256 limit 256 -% qHead {
            let cur: u16 = queue[qHead]
            qHead +%= 1
            if LeakAnalyzer.expandStrongNeighbors(cur, target: target, nodeCount: nodeCount, edges, edgeCount: edgeCount, &visited, &queue, &qTailBuf) {
                return true
            }
        }
        false
    }

    /// Detects strong retain cycles (ignoring `isWeak: true` back-edges) and uncancelled system anchors.
    /// `cancelledAnchors[nodeId] == 1` marks a system anchor with a verified teardown/invalidation path.
    pub static fun analyzeGraph(
        nodeCount: usize,
        _ edges: Span<StrongEdge>,
        edgeCount: usize,
        _ cancelledAnchors: Span<u8>,
        outFindings: inout Span<LeakFinding>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires nodeCount <= 256 && edgeCount <= edges.count && edgeCount <= 2_048 && nodeCount <= cancelledAnchors.count
        ensures result <= outFindings.count
    } {
        var found: usize = 0
        // 1. Strong retain cycles: every node participating in a directed cycle over non-weak edges
        for n in 0..nodeCount invariant found <= outFindings.count {
            if LeakAnalyzer.canReachStrong(start: n as u16, target: n as u16, nodeCount: nodeCount, edges, edgeCount: edgeCount) {
                if found < outFindings.count {
                    outFindings[found] = LeakFinding(kind: LeakFindingKind.retainCycle, nodeId: n as u32, partnerId: n as u32)
                    found +%= 1
                }
            }
        }
        // 2. Uncancelled system anchor leaks (timer / observer strongly retaining owner without cancel)
        for e in 0..edgeCount invariant found <= outFindings.count {
            let ed: StrongEdge = edges[e]
            let src = ed.fromNode as usize
            if ed.isSystemAnchor && !ed.isWeak && src < nodeCount && cancelledAnchors[src] == 0 {
                if found < outFindings.count {
                    outFindings[found] = LeakFinding(kind: LeakFindingKind.anchorLeak, nodeId: ed.toNode as u32, partnerId: ed.fromNode as u32)
                    found +%= 1
                }
            }
        }
        found
    }

    /// Flags created subscription/observation tokens (`tokenCreated[i] == 1`) that were never stored
    /// (`tokenStored[i] == 0`), catching premature release bugs.
    pub static fun findPrematureReleases(
        _ tokenCreated: Span<u8>,
        _ tokenStored: Span<u8>,
        tokenCount: usize,
        outFindings: inout Span<LeakFinding>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires tokenCount <= tokenCreated.count && tokenCount <= tokenStored.count && tokenCount <= 1_024
        ensures result <= outFindings.count
    } {
        var found: usize = 0
        for i in 0..tokenCount invariant found <= outFindings.count {
            if tokenCreated[i] != 0 && tokenStored[i] == 0 && found < outFindings.count {
                outFindings[found] = LeakFinding(kind: LeakFindingKind.prematureRelease, nodeId: i as u32, partnerId: 0)
                found +%= 1
            }
        }
        found
    }
}

suite "al.std.diagnostics.arcleak — Retain Cycle, System Anchor & Premature Release Analyzer" {
    test "detects strong self->closure->self cycle while clearing [weak self] and flags uncancelled timer anchor" {
        // Node 0 = ViewModel, Node 1 = Closure (0 -> 1 strong, 1 -> 0 strong => cycle!)
        // Node 2 = RepeatingTimer (system anchor, uncancelled) -> Node 3 (Controller)
        var edges = Span<StrongEdge>(stack: 4)
        edges[0] = StrongEdge(fromNode: 0, toNode: 1, isWeak: false, isSystemAnchor: false)
        edges[1] = StrongEdge(fromNode: 1, toNode: 0, isWeak: false, isSystemAnchor: false)
        edges[2] = StrongEdge(fromNode: 2, toNode: 3, isWeak: false, isSystemAnchor: true)
        var cancelled = Span<u8>(stack: 4)
        for i in 0..4 {
            cancelled[i] = 0
        }
        var out = Span<LeakFinding>(stack: 8)
        let n: usize = LeakAnalyzer.analyzeGraph(nodeCount: 4, edges, edgeCount: 3, cancelled, &out)
        expect(n == 3)
        let f0: LeakFinding = out[0]
        let f2: LeakFinding = out[2]
        expect(f0.kind == LeakFindingKind.retainCycle && f2.kind == LeakFindingKind.anchorLeak && f2.nodeId == 3 && f2.partnerId == 2)

        // Breaking the closure capture with [weak self] and cancelling the timer yields 0 leaks!
        edges[1] = StrongEdge(fromNode: 1, toNode: 0, isWeak: true, isSystemAnchor: false)
        cancelled[2] = 1
        expect(LeakAnalyzer.analyzeGraph(nodeCount: 4, edges, edgeCount: 3, cancelled, &out) == 0)
    }

    test "flags unstored observation/cancellable tokens as premature releases" {
        let created: Span<u8> = [1, 1, 0, 1]
        let stored: Span<u8> = [1, 0, 0, 0]
        var out = Span<LeakFinding>(stack: 4)
        let n: usize = LeakAnalyzer.findPrematureReleases(created, stored, tokenCount: 4, &out)
        expect(n == 2)
        let p0: LeakFinding = out[0]
        let p1: LeakFinding = out[1]
        expect(p0.kind == LeakFindingKind.prematureRelease && p0.nodeId == 1 && p1.nodeId == 3)
    }
}
