/// Phase 44 E2E Lock: Recursive Nested POD Struct Branchless `Equatable` + Inline Register `Hashable`,
/// Zero-Call Branchless Fast Path for Explicit `: Equatable, Hashable` POD Structs, Recursive `Sendable`
/// Propagation, and Manual Override Precedence.
proven mod compiler.tests.sh54_phase44_nested_pod_and_explicit_branchless

use al.std.core.ops

/// Plain 2-word POD struct (no annotations!).
pub struct Vec2 {
    pub let x: i64
    pub let y: i64
}

/// Nested 4-word POD struct (`Vec2` + `Vec2`) — recursively inherits POD `Equatable`/`Hashable` AND `Sendable`!
pub struct Box2D {
    pub let origin: Vec2
    pub let extent: Vec2
}

/// Explicit `: Equatable, Hashable` POD struct (no custom override) — gets 0-call branchless `xor`/`or` IR
/// AND inline register `Hasher.combineU64` (0 calls to `ExplicitPod__op_1` or `ExplicitPod__hash`)!
pub struct ExplicitPod: Equatable, Hashable {
    pub let a: u64
    pub let b: u64
    pub let c: u32
}

/// Manual `operator ==` override on a POD struct — MUST STILL RUN THE MANUAL BODY (ignores `tag`)!
pub struct ManualPod: Equatable {
    pub let key: u64
    pub let tag: u64

    pub operator fun ==(self, _ other: ManualPod) -> bool {
        self.key == other.key
    }
}

/// Exported helpers whose LLVM IR is verified to use branchless `xor` + `or` + `icmp eq ... 0` with ZERO calls!
pub fun nestedBoxEqBranchless(_ a: Box2D, _ b: Box2D) -> bool {
    a == b
}

pub fun explicitPodEqBranchless(_ a: ExplicitPod, _ b: ExplicitPod) -> bool {
    a == b
}

suite "Phase 44 — Recursive Nested POD, Explicit POD Branchless Fast Path & Recursive Sendable" {
    async test "Nested Box2D gets branchless equality, inline register hashing, and recursive Sendable" {
        let b1 = Box2D(origin: Vec2(x: 1, y: 2), extent: Vec2(x: 10, y: 20))
        let b2 = Box2D(origin: Vec2(x: 1, y: 2), extent: Vec2(x: 10, y: 20))
        let b3 = Box2D(origin: Vec2(x: 1, y: 2), extent: Vec2(x: 10, y: 21))
        expect(nestedBoxEqBranchless(b1, b2))
        expect(!nestedBoxEqBranchless(b1, b3))
        expect(b1 == b2 && b1 != b3)

        var h1 = Hasher(k0: 3, k1: 5)
        var h2 = Hasher(k0: 3, k1: 5)
        var h3 = Hasher(k0: 3, k1: 5)
        b1.hash(into: &h1)
        b2.hash(into: &h2)
        b3.hash(into: &h3)
        expect(h1.finalize() == h2.finalize() && h1.finalize() != h3.finalize())

        async let area: i64 = { b1.extent.x *% b1.extent.y }
        expect((await area) == 200)
    }

    test "Explicit : Equatable, Hashable POD uses branchless IR while manual operator == override wins" {
        let e1 = ExplicitPod(a: 11, b: 22, c: 33)
        let e2 = ExplicitPod(a: 11, b: 22, c: 33)
        let e3 = ExplicitPod(a: 11, b: 22, c: 34)
        expect(explicitPodEqBranchless(e1, e2))
        expect(!explicitPodEqBranchless(e1, e3))

        var eh1 = Hasher(k0: 7, k1: 9)
        var eh2 = Hasher(k0: 7, k1: 9)
        var eh3 = Hasher(k0: 7, k1: 9)
        e1.hash(into: &eh1)
        e2.hash(into: &eh2)
        e3.hash(into: &eh3)
        expect(eh1.finalize() == eh2.finalize() && eh1.finalize() != eh3.finalize())

        let m1 = ManualPod(key: 55, tag: 1)
        let m2 = ManualPod(key: 55, tag: 999)
        expect(m1 == m2)
    }
}
