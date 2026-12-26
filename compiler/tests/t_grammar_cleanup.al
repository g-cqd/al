/// E2E Regression Suite — `t800` (`BSOTA-24` Grammar Rationalization: Retire `with`, Bare `threadlocal`/`observable`, Register `@repr` & `@unchecked`).
proven mod al.compiler.tests.t_grammar_cleanup

use compiler.ast.parse_ext
use compiler.emit.synth_core
use compiler.lexer.token

@repr(C)
pub struct ReprPair {
    pub let a: u32
    pub let b: u64
}

pub struct UncheckedTag: @unchecked Sendable {
    pub let id: u64
}

@threadLocal var tlCounter: i64 = 10

private fun addWith(_ with: u64, _ delta: u64) -> u64
spec { effects no_alloc, no_recursion } {
    with +% delta
}

test "retired hard keywords 'with' and 'mut' work as ordinary identifiers for bindings, params, and fields" {
    let with: u64 = 42
    let mut: u64 = 7
    expect(with == 42 && mut == 7)
    expect(addWith(with, mut) == 49)
    expect(classifyKeywordLen4(b"with", start: 0) == 25)
    expect(classifyKeywordLen4(b"else", start: 0) == 15)
    expect(classifyKeywordLen3(b"mut", start: 0) == 25)
    expect(classifyKeywordLen3(b"var", start: 0) == 12)
}

test "@repr(C), @unchecked, and canonical @threadLocal are registered and accepted while bare threadlocal/observable modifiers are retired" {
    let p = ReprPair(a: 7, b: 99)
    let u = UncheckedTag(id: p.b)
    expect(p.a == 7 && u.id == 99)
    tlCounter +%= 5
    expect(tlCounter == 15)

    let okSrc: Span<u8> = b"mod m\n@repr(C)\npub struct S { pub let x: u32 }\n@unchecked\npub struct U { pub let y: u32 }\n@threadLocal var v: i64 = 1\n"
    expect(SynthCore.validateAttributes(okSrc) == 0)
    expect(SynthCore.isKnownBuiltinAttr(b"repr", lo: 0, hi: 4))
    expect(SynthCore.isKnownBuiltinAttr(b"unchecked", lo: 0, hi: 9))

    // Bare `threadlocal` and `observable` are no longer recognized as declaration modifiers
    let tlTok: u64 = packToken(25, flags: 0, offset: 0, length: 11)
    let obTok: u64 = packToken(25, flags: 0, offset: 0, length: 10)
    expect(AstParseExt.matchModifierFlag(b"threadlocal", tlTok) == 0)
    expect(AstParseExt.matchModifierFlag(b"observable", obTok) == 0)
}
