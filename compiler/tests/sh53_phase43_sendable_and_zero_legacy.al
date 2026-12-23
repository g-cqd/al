/// Phase 43 E2E Lock: Real Concurrency `Sendable` Verification (Opportunistic Value Structs,
/// Explicit `: Sendable` Override, Explicit `~Sendable` Opt-Out), Macro-Only `@derive(Codable, Observable)`,
/// and `al lint` Rule 128 (`redundant_protocol_derive`) Enforcement.
proven mod compiler.tests.sh53_phase43_sendable_and_zero_legacy

use compiler.emit.synth_core
use compiler.lexer.lexer
use compiler.lint.linter

/// Plain POD value struct — opportunistically `Sendable` with ZERO `: Sendable` annotation!
pub struct JobPayload {
    pub let jobId: u64
    pub let weight: i64
}

/// Manual `: Sendable` override on a struct holding a raw handle — manual conformance ALWAYS wins!
pub struct ExplicitSendHandle: Sendable {
    pub let rawAddr: *u8
    pub let tag: u64
}

/// Manual `~Sendable` opt-out on a pure scalar struct — manual opt-out ALWAYS wins!
pub struct LocalOnlyTicket: ~Sendable {
    pub let id: u64
}

#assert(reflect.isSendable(JobPayload))
#assert(reflect.isSendable(ExplicitSendHandle))
#assert(!reflect.isSendable(LocalOnlyTicket))

suite "Phase 43 — Opportunistic Sendable Concurrency & Zero Legacy @derive" {
    async test "Opportunistic Sendable value struct passes async let & TaskGroup cleanly" {
        let job = JobPayload(jobId: 42, weight: 7)
        async let doubled: i64 = {
            (job.jobId as i64) +% (job.weight *% 2)
        }
        let ans: i64 = await doubled
        expect(ans == 56)

        var out = Span<i64>(stack: 2)
        TaskGroup.run(2) { wid in
            out[wid] = job.weight +% (wid as i64)
        }
        expect(out[0] == 7 && out[1] == 8)
    }

    test "Compiler & al lint BOTH reject legacy @derive(Equatable|Hashable|CaseIterable|OptionSet)" {
        let badEq: Span<u8> = b"mod m\n@derive(Equatable)\npub struct P { pub let x: u64 }\n"
        let badOs: Span<u8> = b"mod m\n@derive(OptionSet)\npub struct F { pub let rawValue: u64 }\n"
        let goodMacro: Span<u8> = b"mod m\n@derive(Codable, Observable)\npub struct M: Equatable { pub var x: u64 }\n"
        expect(SynthCore.validateAttributes(badEq) == 2)
        expect(SynthCore.validateAttributes(badOs) == 2)
        expect(SynthCore.validateAttributes(goodMacro) == 0)

        var toks = Span<u64>(stack: 64)
        var scratch = Span<u8>(stack: 8)
        let n1: usize = al_lex_tokenize(badEq, &toks, &scratch)
        expect((al_lint_module(badEq, toks[0..n1]) & 128) != 0)
        let n2: usize = al_lex_tokenize(goodMacro, &toks, &scratch)
        expect((al_lint_module(goodMacro, toks[0..n2]) & 128) == 0)
    }
}
