/// Self-hosted AX-3: `protocol` axioms checked on `struct` conformances, parsed from real source.
mod bootstrap.verify.protocol_axiom_tests

use bootstrap.ast.arena
use bootstrap.ast.parse_mod
use bootstrap.lexer.lexer
use bootstrap.verify.protocol_axioms

/// Lexes, parses and runs `ProtocolAxiomVerifier.verifyModuleAxioms` on `bytes` (`rep[5]` = policy).
pub struct ProtocolAxiomHarness {
    pub static fun run(_ bytes: Span<u8>, policy: u32, rep: inout Span<u32>) -> u32 {
        if bytes.count > 1_000_000 {
            return 998
        }
        var toks: Span<u64> = Span<u64>(stack: 1024)
        var scratch: Span<u8> = Span<u8>(stack: 16)
        let _tn: usize = al_lex_tokenize(bytes, inout toks, inout scratch)
        var ast: Span<u32> = Span<u32>(stack: 2048)
        var extra: Span<u32> = Span<u32>(stack: 1024)
        var st: Span<u32> = Span<u32>(stack: 8)
        let root: u32 = AstModParser.parseModule(bytes, toks, inout ast, inout extra, inout st)
        if st[3] != 0 || root == 0 {
            return 999
        }
        rep[5] = policy
        ProtocolAxiomVerifier.verifyModuleAxioms(bytes, toks, ast, extra, moduleRoot: root, inout rep)
    }
}

test "AX-3 self-host protocols: Eq/Hash laws hold on a correct struct and are refuted on broken ones" {
    var rep: Span<u32> = Span<u32>(stack: 8)
    for i in 0..8 {
        rep[i] = 0
    }
    let good: u32 = ProtocolAxiomHarness.run(
        b"mod t\npub protocol Eq {\n  fun equals(self, _ other: Self) -> bool\n  axiom reflexive(a: Self) { a.equals(a) }\n  axiom symmetric(a: Self, b: Self) { a.equals(b) == b.equals(a) }\n  axiom transitive(a: Self, b: Self, c: Self) where a.equals(b) && b.equals(c) { a.equals(c) }\n}\npub protocol Hash {\n  fun hash(self) -> u64\n  axiom consistent(a: Self, b: Self) where a.equals(b) { a.hash() == b.hash() }\n}\npub struct Point: Eq, Hash {\n  pub let x: u64\n  pub let y: u64\n  pub fun equals(self, _ other: Point) -> bool { self.x == other.x && self.y == other.y }\n  pub fun hash(self) -> u64 { (self.x *% 31) ^ self.y }\n}\n",
        policy: 0, inout rep
    )
    let asym: u32 = ProtocolAxiomHarness.run(
        b"mod t\npub protocol Eq {\n  fun equals(self, _ other: Self) -> bool\n  axiom symmetric(a: Self, b: Self) { a.equals(b) == b.equals(a) }\n}\npub struct P: Eq {\n  pub let x: u64\n  pub fun equals(self, _ other: P) -> bool { self.x <= other.x }\n}\n",
        policy: 0, inout rep
    )
    let badHash: u32 = ProtocolAxiomHarness.run(
        b"mod t\npub protocol Hash {\n  fun equals(self, _ other: Self) -> bool\n  fun hash(self) -> u64\n  axiom consistent(a: Self, b: Self) where a.equals(b) { a.hash() == b.hash() }\n}\npub struct P: Hash {\n  pub let x: u64\n  pub let salt: u64\n  pub fun equals(self, _ other: P) -> bool { self.x == other.x }\n  pub fun hash(self) -> u64 { self.x ^ self.salt }\n}\n",
        policy: 0, inout rep
    )
    good == 0 && asym > 0 && badHash > 0 && rep[4] == 4
}

test "AX-3 self-host protocols: vacuous guard, impure law and unsupported field types" {
    var rep: Span<u32> = Span<u32>(stack: 8)
    for i in 0..8 {
        rep[i] = 0
    }
    let vac: u32 = ProtocolAxiomHarness.run(
        b"mod t\npub protocol V {\n  fun get(self) -> u64\n  axiom lie(a: Self) where a.get() < 5 && a.get() > 10 { false }\n}\npub struct S: V {\n  pub let x: u64\n  pub fun get(self) -> u64 { self.x }\n}\n",
        policy: 0, inout rep
    )
    let impure: u32 = ProtocolAxiomHarness.run(
        b"mod t\nfun f(mut v: u64) -> u64 { v }\npub protocol V {\n  axiom bad(a: Self) { f(mut a.x) == 0 }\n}\npub struct S: V {\n  pub let x: u64\n}\n",
        policy: 0, inout rep
    )
    let narrowSafe: u32 = ProtocolAxiomHarness.run(
        b"mod t\npub protocol V {\n  fun get(self) -> u8\n  axiom small(a: Self) { a.get() < 9 }\n}\npub struct S: V {\n  pub let x: u8\n  pub fun get(self) -> u8 { self.x }\n}\n",
        policy: 0, inout rep
    )
    let narrowProven: u32 = ProtocolAxiomHarness.run(
        b"mod t\npub protocol V {\n  fun get(self) -> u8\n  axiom small(a: Self) { a.get() < 9 }\n}\npub struct S: V {\n  pub let x: u8\n  pub fun get(self) -> u8 { self.x }\n}\n",
        policy: 2, inout rep
    )
    vac > 0 && impure > 0 && narrowSafe == 0 && narrowProven > 0
}

test "AX-3 self-host protocols: extend conformances are checked, enum conformers fail closed in proven" {
    var rep: Span<u32> = Span<u32>(stack: 8)
    for i in 0..8 {
        rep[i] = 0
    }
    let extBad: u32 = ProtocolAxiomHarness.run(
        b"mod t\npub protocol Eq {\n  fun equals(self, _ other: Self) -> bool\n  axiom symmetric(a: Self, b: Self) { a.equals(b) == b.equals(a) }\n}\npub struct P {\n  pub let x: u64\n}\nextend P: Eq {\n  pub fun equals(self, _ other: P) -> bool { self.x <= other.x }\n}\n",
        policy: 0, inout rep
    )
    let extGood: u32 = ProtocolAxiomHarness.run(
        b"mod t\npub protocol Eq {\n  fun equals(self, _ other: Self) -> bool\n  axiom symmetric(a: Self, b: Self) { a.equals(b) == b.equals(a) }\n}\npub struct P {\n  pub let x: u64\n}\nextend P: Eq {\n  pub fun equals(self, _ other: P) -> bool { self.x == other.x }\n}\n",
        policy: 0, inout rep
    )
    let enumSafe: u32 = ProtocolAxiomHarness.run(
        b"mod t\npub protocol Eq {\n  fun equals(self, _ other: Self) -> bool\n  axiom lie(a: Self) { !a.equals(a) }\n}\npub enum M: Eq {\n  case a\n  case b\n  pub fun equals(self, _ other: M) -> bool { true }\n}\n",
        policy: 0, inout rep
    )
    let enumProven: u32 = ProtocolAxiomHarness.run(
        b"mod t\npub protocol Eq {\n  fun equals(self, _ other: Self) -> bool\n  axiom lie(a: Self) { !a.equals(a) }\n}\npub enum M: Eq {\n  case a\n  case b\n  pub fun equals(self, _ other: M) -> bool { true }\n}\n",
        policy: 2, inout rep
    )
    extBad > 0 && extGood == 0 && enumSafe == 0 && enumProven > 0
}
