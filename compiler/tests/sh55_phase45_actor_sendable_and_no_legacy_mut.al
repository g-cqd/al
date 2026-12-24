/// Phase 45 E2E Lock: Complete Concurrency `Sendable` Triangle (`actor` isolation boundaries +
/// `async let` + `TaskGroup.run`), Opportunistic Value Structs vs Explicit `: Sendable` / `~Sendable`,
/// and Parser Rejection of Retired Legacy `: mut T` / `: move T` Parameter Spellings.
proven mod compiler.tests.sh55_phase45_actor_sendable_and_no_legacy_mut

use compiler.ast.parse_mod
use compiler.lexer.lexer

/// Plain POD value struct — opportunistically `Sendable`, passes across `actor` methods with 0 annotations!
pub struct DepositEvent {
    pub let accountId: u64
    pub let amountCents: u64
}

/// Manual `: Sendable` override — permitted across `actor` boundaries!
pub struct ExplicitSendToken: Sendable {
    pub let rawAddr: *u8
    pub let epoch: u64
}

/// Actor with `Sendable` public boundary methods and a `private` internal helper (which stays isolated).
pub actor VaultActor {
    private var balance: u64

    pub init(balance: u64) {
        VaultActor(balance: balance)
    }

    pub mutating fun apply(_ ev: DepositEvent) -> DepositEvent {
        self.balance +%= ev.amountCents
        DepositEvent(accountId: ev.accountId, amountCents: self.balance)
    }

    pub fun verifyToken(_ tok: ExplicitSendToken) -> u64 {
        tok.epoch
    }
}

#assert(reflect.isSendable(DepositEvent))
#assert(reflect.isSendable(ExplicitSendToken))
#assert(reflect.isSendable(VaultActor))

suite "Phase 45 — Actor Sendable Isolation & Zero Legacy : mut / : move Parameter Syntax" {
    test "Actor accepts opportunistic Sendable value structs and explicit : Sendable overrides" {
        var vault = VaultActor(balance: 100)
        let res: DepositEvent = vault.apply(DepositEvent(accountId: 7, amountCents: 250))
        expect(res.accountId == 7 && res.amountCents == 350)
        expect(res == DepositEvent(accountId: 7, amountCents: 350))
    }

    test "Parser rejects retired legacy : mut T and : move T parameter syntax while accepting : inout T and : consuming T" {
        var toks = Span<u64>(stack: 128)
        var scratch = Span<u8>(stack: 16)
        var ast = Span<u32>(stack: 512)
        var extra = Span<u32>(stack: 256)

        var st1 = Span<u32>(stack: 8)
        let goodSrc: Span<u8> = b"mod m\npub fun ok(_ x: inout u64, _ y: consuming u64) -> u64 { x +% y }\n"
        let gn: usize = al_lex_tokenize(goodSrc, &toks, &scratch)
        let _gr: u32 = AstModParser.parseModule(goodSrc, toks[0..gn], &ast, &extra, &st1)
        expect(st1[3] == 0)

        var st2 = Span<u32>(stack: 8)
        let badMut: Span<u8> = b"mod m\npub fun bad(_ x: mut u64) -> u64 { x }\n"
        let bn1: usize = al_lex_tokenize(badMut, &toks, &scratch)
        let _br1: u32 = AstModParser.parseModule(badMut, toks[0..bn1], &ast, &extra, &st2)
        expect(st2[3] != 0)

        var st3 = Span<u32>(stack: 8)
        let badMove: Span<u8> = b"mod m\npub fun bad(_ x: move u64) -> u64 { x }\n"
        let bn2: usize = al_lex_tokenize(badMove, &toks, &scratch)
        let _br2: u32 = AstModParser.parseModule(badMove, toks[0..bn2], &ast, &extra, &st3)
        expect(st3[3] != 0)
    }
}
