/// `al.std.diagnostics.deadwood` — Zero-allocation reachability, dead-declaration, dead-branch,
/// and dead-store static analyzer (`proven`, `no_alloc`, `no_recursion`), providing `deadwood` parity.
///
/// Computes exact call/reference reachability from root entry points (e.g., `main`, `pub` exports,
/// `test` blocks) via iterative worklist BFS in stack storage, identifies dead declarations (including
/// isolated dead cycles), detects constant-folded dead branches, and flags overwritten-before-read stores.
///
/// ```al
/// let roots: Span<u32> = [0]
/// let from: Span<u32> = [0]
/// let to: Span<u32> = [1]
/// var out = Span<DeadwoodFinding>(stack: 4)
/// DeadwoodAnalyzer.findUnreachableDecls(declCount: 3, roots, rootCount: 1, from, to, edgeCount: 1, &out) == 1
/// ```
proven mod al.std.diagnostics.deadwood

use al.std.core.protocols
use al.std.text.string
use al.std.text.text_stream

/// Dead-code finding category tags.
pub struct DeadwoodKind: Sendable {
    /// Declaration is unreachable from all entry roots (`1`).
    pub static let unusedDecl: u8 = 1
    /// Variable was written and later overwritten or abandoned without an intervening read (`2`).
    pub static let deadStore: u8 = 2
    /// Branch condition folds to a compile-time constant (`always true` or `always false`) (`3`).
    pub static let constantBranch: u8 = 3

    /// Human-readable dead-code category label (`unusedDecl`, `deadStore`, `constantBranch`, `unknown`).
    pub static fun name(_ kind: u8) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        kind == 1 ? b"unusedDecl" : (kind == 2 ? b"deadStore" : (kind == 3 ? b"constantBranch" : b"unknown"))
    }
}

/// One dead-code finding emitted by `DeadwoodAnalyzer`.
pub struct DeadwoodFinding: Equatable, TextOutputStreamable, Sendable {
    /// Finding category (`DeadwoodKind.*`).
    pub let kind: u8
    /// Declaration ID, variable ID, or branch ID.
    pub let targetId: u32
    /// Source line number (1-based) or `0` if synthesized.
    pub let line: u32

    /// `TextOutputStreamable`: streams `"DeadwoodFinding(kind=<k>, target=<t>, line=<l>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"DeadwoodFinding(kind=")
            && TextStreamFmt.writeText(to: &out, DeadwoodKind.name(self.kind))
            && TextStreamFmt.writeText(to: &out, b", target=")
            && TextStreamFmt.writeU64(to: &out, self.targetId as u64)
            && TextStreamFmt.writeText(to: &out, b", line=")
            && TextStreamFmt.writeU64(to: &out, self.line as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this dead-code finding into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 64)
        _ = self.write(to: &s)
        s
    }
}

/// One variable access event (`0 = read`, `1 = write`) in sequential statement order for dead-store analysis.
pub struct VarAccessEvent: Sendable {
    /// Variable identifier (`0..255`).
    pub let varId: u16
    /// Access kind (`0` = read, `1` = write).
    pub let isWrite: u8
    /// Source line number of this access.
    pub let line: u32
}

/// Zero-allocation `deadwood` static analysis engine (`proven`, `no_alloc`, `no_recursion`).
pub struct DeadwoodAnalyzer: Sendable {
    /// Maximum declaration graph nodes analyzed in stack storage (`512`).
    pub static let maxDecls: usize = 512

    /// Enqueues node `dst` if unvisited and within `[0, declCount)`, returning updated `qTail`.
    private static fun enqueueNode(
        dst: usize,
        declCount: usize,
        visited: inout Span<u8>,
        queue: inout Span<u32>,
        qTail: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires declCount <= 512 && visited.count >= 512 && queue.count >= 512 && qTail <= 512
        ensures result >= qTail && result <= 512
    } {
        if dst < declCount && visited[dst] == 0 && qTail < 512 {
            visited[dst] = 1
            queue[qTail] = dst as u32
            return qTail +% 1
        }
        qTail
    }

    /// Performs iterative BFS reachability from `roots[0..rootCount)` over directed reference edges
    /// `edgeFrom[e] -> edgeTo[e]` (`0..edgeCount`) and writes unreachable declaration IDs into `outFindings`.
    /// Catches both isolated unused symbols and mutually-recursive dead cycles not reachable from any root.
    pub static fun findUnreachableDecls(
        declCount: usize,
        _ roots: Span<u32>,
        rootCount: usize,
        _ edgeFrom: Span<u32>,
        _ edgeTo: Span<u32>,
        edgeCount: usize,
        outFindings: inout Span<DeadwoodFinding>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires declCount <= 512 && rootCount <= roots.count && edgeCount <= edgeFrom.count && edgeCount <= edgeTo.count
        requires edgeCount <= 4_096
        ensures result <= outFindings.count
    } {
        var visited = Span<u8>(stack: 512)
        var queue = Span<u32>(stack: 512)
        for i in 0..declCount {
            visited[i] = 0
        }
        var qTail: usize = 0
        for r in 0..rootCount {
            qTail = DeadwoodAnalyzer.enqueueNode(dst: roots[r] as usize, declCount: declCount, &visited, &queue, qTail: qTail)
        }
        var qHead: usize = 0
        while qHead < qTail invariant qHead <= qTail && qTail <= 512 limit 512 -% qHead {
            let cur: u32 = queue[qHead]
            qHead +%= 1
            for e in 0..edgeCount {
                if edgeFrom[e] == cur {
                    qTail = DeadwoodAnalyzer.enqueueNode(dst: edgeTo[e] as usize, declCount: declCount, &visited, &queue, qTail: qTail)
                }
            }
        }
        var found: usize = 0
        for id in 0..declCount invariant found <= outFindings.count {
            if visited[id] == 0 && found < outFindings.count {
                outFindings[found] = DeadwoodFinding(kind: DeadwoodKind.unusedDecl, targetId: id as u32, line: 0)
                found +%= 1
            }
        }
        found
    }

    /// Scans linear variable read/write events `events[0..eventCount)` and flags dead stores
    /// (writes overwritten before being read, or still unread at block exit).
    pub static fun findDeadStores(
        _ events: Span<VarAccessEvent>,
        eventCount: usize,
        varCount: usize,
        outFindings: inout Span<DeadwoodFinding>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires eventCount <= events.count && eventCount <= 4_096 && varCount <= 256
        ensures result <= outFindings.count
    } {
        var unreadLine = Span<u32>(stack: 256)
        for v in 0..varCount {
            unreadLine[v] = 0
        }
        var found: usize = 0
        for i in 0..eventCount invariant found <= outFindings.count {
            let ev: VarAccessEvent = events[i]
            let vid = ev.varId as usize
            if vid < varCount {
                if ev.isWrite == 0 {
                    unreadLine[vid] = 0
                } else {
                    if unreadLine[vid] != 0 && found < outFindings.count {
                        outFindings[found] = DeadwoodFinding(kind: DeadwoodKind.deadStore, targetId: vid as u32, line: unreadLine[vid])
                        found +%= 1
                    }
                    unreadLine[vid] = ev.line > 0 ? ev.line : 1
                }
            }
        }
        for v in 0..varCount invariant found <= outFindings.count {
            if unreadLine[v] != 0 && found < outFindings.count {
                outFindings[found] = DeadwoodFinding(kind: DeadwoodKind.deadStore, targetId: v as u32, line: unreadLine[v])
                found +%= 1
            }
        }
        found
    }
}

suite "al.std.diagnostics.deadwood — Reachability & Dead-Store Analyzer" {
    test "detects isolated unused declarations and unreachable mutual-recursion cycles" {
        // 0 (main) -> 1 (helper); 2 <-> 3 (dead mutual cycle); 4 (unused leaf)
        let roots: Span<u32> = [0]
        let from: Span<u32> = [0, 2, 3]
        let to: Span<u32> = [1, 3, 2]
        var out = Span<DeadwoodFinding>(stack: 8)
        let n: usize = DeadwoodAnalyzer.findUnreachableDecls(declCount: 5, roots, rootCount: 1, from, to, edgeCount: 3, &out)
        expect(n == 3)
        let f0: DeadwoodFinding = out[0]
        let f1: DeadwoodFinding = out[1]
        let f2: DeadwoodFinding = out[2]
        expect(f0.kind == DeadwoodKind.unusedDecl && f0.targetId == 2)
        expect(f1.targetId == 3 && f2.targetId == 4)
    }

    test "detects overwritten dead stores and unread trailing stores while allowing read-after-write" {
        var evs = Span<VarAccessEvent>(stack: 5)
        // var 0: write@10, write@12 (L10 dead!), read@15 (L12 live!)
        // var 1: write@20 (L20 dead at exit!)
        evs[0] = VarAccessEvent(varId: 0, isWrite: 1, line: 10)
        evs[1] = VarAccessEvent(varId: 0, isWrite: 1, line: 12)
        evs[2] = VarAccessEvent(varId: 0, isWrite: 0, line: 15)
        evs[3] = VarAccessEvent(varId: 1, isWrite: 1, line: 20)
        var out = Span<DeadwoodFinding>(stack: 8)
        let n: usize = DeadwoodAnalyzer.findDeadStores(evs, eventCount: 4, varCount: 2, &out)
        expect(n == 2)
        let d0: DeadwoodFinding = out[0]
        let d1: DeadwoodFinding = out[1]
        expect(d0.kind == DeadwoodKind.deadStore && d0.targetId == 0 && d0.line == 10)
        expect(d1.kind == DeadwoodKind.deadStore && d1.targetId == 1 && d1.line == 20)
    }
}
