/// `al` package resolver, SemVer comparator & diamond-safe capability attenuator (`std/tools/pkg.al`).
///
/// Closes `AL-SEC-36` (diamond capability bypass): computes the greatest fixpoint of attenuated
/// capabilities across a dependency DAG (`eff[v] = ⋂_{u -> v} (eff[u] & grant[u -> v])`) so a stricter
/// diamond path `Root -> P2 (pure) -> B -> C` ALWAYS attenuates `C` regardless of traversal order.
///
/// ```al
/// let req = SemVer(major: 1, minor: 4, patch: 0)
/// let cand = SemVer(major: 1, minor: 9, patch: 0)
/// SemVer.satisfiesCaret(candidate: cand, required: req)
/// ```
proven mod al.std.tools.pkg

use al.std.core.protocols
use al.std.text.string
use al.std.text.text_stream

/// Semantic version `(major, minor, patch)` comparator, range checker & `TextOutputStreamable`.
pub struct SemVer: Equatable, TextOutputStreamable, Sendable {
    pub let major: u32
    pub let minor: u32
    pub let patch: u32

    /// Compares two semantic versions: returns `-1` if `a < b`, `0` if `a == b`, `1` if `a > b`.
    pub static fun compare(_ a: SemVer, _ b: SemVer) -> i32 {
        if a.major != b.major {
            return a.major < b.major ? -1 : 1
        }
        if a.minor != b.minor {
            return a.minor < b.minor ? -1 : 1
        }
        if a.patch != b.patch {
            return a.patch < b.patch ? -1 : 1
        }
        0
    }

    /// Caret compatibility check `^req`: `cand >= req` and same breaking major (`major > 0` or same `minor`).
    pub static fun satisfiesCaret(candidate: SemVer, required: SemVer) -> bool {
        if SemVer.compare(candidate, required) < 0 {
            return false
        }
        if required.major > 0 {
            return candidate.major == required.major
        }
        candidate.major == 0 && candidate.minor == required.minor
    }

    /// `TextOutputStreamable`: streams `"<major>.<minor>.<patch>"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeU64(to: &out, self.major as u64)
            && TextStreamFmt.writeByte(to: &out, '.')
            && TextStreamFmt.writeU64(to: &out, self.minor as u64)
            && TextStreamFmt.writeByte(to: &out, '.')
            && TextStreamFmt.writeU64(to: &out, self.patch as u64)
    }

    /// Formats this semantic version into an inline-SSO `String` (`<= 16 B` zero-heap for typical versions).
    pub fun toString() -> String {
        var s = String()
        _ = self.write(to: &s)
        s
    }
}

/// Diamond-safe greatest-fixpoint capability attenuator (`AL-SEC-36`).
pub struct CapabilityGraph: Sendable {
    /// Computes greatest-fixpoint attenuated capability bitmasks for `nodeCount` packages (`0` = root).
    /// Each directed edge `e` (`0..edgeCount`) is encoded as 3 words at `edges[e*3 .. e*3+3]`:
    /// `(fromNode, toNode, edgeGrantMask)`.
    /// Writes `eff[v] = ⋂_{u -> v} (eff[u] & edgeGrantMask)` into `eff[0..nodeCount)` until fixpoint.
    /// Returns `true` if fixpoint converged within `nodeCount + 2` passes, `false` on invalid graph.
    pub static fun attenuateFixpoint(
        nodeCount: usize,
        rootCaps: u32,
        _ edges: Span<u32>,
        edgeCount: usize,
        eff: inout Span<u32>
    ) -> bool {
        if nodeCount == 0 || nodeCount > eff.count || edgeCount *% 3 > edges.count {
            return false
        }
        eff[0] = rootCaps
        for v in 1..nodeCount {
            eff[v] = 0xFFFF_FFFF
        }
        let maxPasses: usize = nodeCount +% 2
        for _pass in 0..maxPasses {
            var changed = false
            for e in 0..edgeCount {
                let u = edges[e *% 3] as usize
                let v = edges[e *% 3 +% 1] as usize
                let grant: u32 = edges[e *% 3 +% 2]
                if u >= nodeCount || v >= nodeCount {
                    return false
                }
                let next: u32 = eff[v] & (eff[u] & grant)
                if next != eff[v] {
                    eff[v] = next
                    changed = true
                }
            }
            if !changed {
                return true
            }
        }
        false
    }
}

suite "std.tools.pkg — SemVer & Diamond-Safe Capability Attenuation (AL-SEC-36)" {
    test "diamond Root->P1(net|io)->B->C and Root->P2(pure)->B->C attenuates B and C to pure regardless of edge order" {
        // Nodes: 0=Root, 1=P1, 2=P2, 3=B, 4=C. Caps: bit0=io, bit1=net, bit2=unsafe.
        // Edge order visits permissive path FIRST (0->1->3->4), then strict pure path (0->2->3).
        let edges: Span<u32> = [
            0, 1, 7,
            1, 3, 7,
            3, 4, 7,
            0, 2, 0,
            2, 3, 7
        ]
        var eff = Span<u32>(stack: 5)
        let ok: bool = CapabilityGraph.attenuateFixpoint(nodeCount: 5, rootCaps: 7, edges, edgeCount: 5, &eff)
        let v1 = SemVer(major: 1, minor: 4, patch: 2)
        let v2 = SemVer(major: 1, minor: 9, patch: 0)
        let v3 = SemVer(major: 2, minor: 0, patch: 0)
        expect(ok)
        expect(eff[1] == 7)
        expect(eff[2] == 0)
        expect(eff[3] == 0)
        expect(eff[4] == 0)
        expect(SemVer.satisfiesCaret(candidate: v2, required: v1))
        expect(!SemVer.satisfiesCaret(candidate: v3, required: v1))
    }
}
