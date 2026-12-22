/// Dedicated `InvariantVerifier` Sugar & Soundness Suite (one-armed `if`, `guard`, De Morgan `||`, `+%=`/`-%=`) (`proven`).
proven mod compiler.tests.t_invariant_sugar_suite

use compiler.ast.parse_mod
use compiler.lexer.lexer
use compiler.verify.invariant_verify

/// Struct with two bounded fields verified across `guard`, one-armed `if`, De Morgan `||`, and `+%=`/`-%=`.
pub struct TwoBoundQuota {
    private var used: u32
    private var reserved: u32

    invariant { self.used <= 32 && self.reserved <= 16 }

    pub init() { TwoBoundQuota(used: 0, reserved: 0) }
    pub fun currentUsed() -> u32 { self.used }
    pub fun currentReserved() -> u32 { self.reserved }

    pub mutating fun takeBoth() {
        if self.used >= 32 || self.reserved >= 16 {
            return
        }
        self.used +%= 1
        self.reserved +%= 1
    }

    pub mutating fun releaseOne() {
        guard self.used > 0 else {
            return
        }
        self.used -%= 1
    }
}

test "TwoBoundQuota certifies De Morgan || guard, guard-else & +%=/-%= and InvariantVerifier rejects broken invariant" {
    var q = TwoBoundQuota()
    q.takeBoth()
    q.takeBoth()
    q.releaseOne()
    expect(q.currentUsed() == 1 && q.currentReserved() == 2)

    let badSrc: Span<u8> = b"proven mod m\npub struct Bad {\n private var n: u32\n invariant { self.n <= 10 }\n pub init() { Bad(n: 0) }\n pub mutating fun boom() { self.n +%= 1 }\n}\n"
    var toks = Span<u64>(stack: 128)
    var scratch = Span<u8>(stack: 16)
    let tn: usize = al_lex_tokenize(badSrc, &toks, &scratch)
    var ast = Span<u32>(stack: 512)
    var extra = Span<u32>(stack: 256)
    var st = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(badSrc, toks[0..tn], &ast, &extra, &st)
    var rep = Span<u32>(stack: 16)
    expect(InvariantVerifier.verifyModuleInvariants(badSrc, toks[0..tn], ast, extra, moduleRoot: root, &rep) > 0)
}
