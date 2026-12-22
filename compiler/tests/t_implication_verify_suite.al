/// Dedicated RUP-Certified Implication Verification (`ensures A ==> B`) & Typed Seeding Suite (`proven`).
proven mod compiler.tests.t_implication_verify_suite

use compiler.ast.parse_mod
use compiler.lexer.lexer
use compiler.verify.spec_verify

/// Live RUP-certified implication contracts verified directly on this module!
pub fun stepWithImplications(_ x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    ensures x <= 50 ==> result <= 51
    ensures x <= 10 ==> result <= 11
    ensures x >= 5 && x <= 20 ==> result >= 6
} { x +% 1 }

test "SpecVerifier RUP-certifies valid implications and refutes liar implications fail-closed" {
    expect(stepWithImplications(10) == 11 && stepWithImplications(50) == 51)

    var toks = Span<u64>(stack: 128)
    var scratch = Span<u8>(stack: 16)
    var ast = Span<u32>(stack: 512)
    var extra = Span<u32>(stack: 256)
    var st = Span<u32>(stack: 8)
    var rep = Span<u32>(stack: 16)

    // Valid implication must certify with >= 1 RUP proof and 0 errors
    let okSrc: Span<u8> = b"proven mod m\npub fun f(_ x: u64) -> u64 spec { ensures x <= 50 ==> result <= 51 } { x +% 1 }\n"
    let tn1: usize = al_lex_tokenize(okSrc, &toks, &scratch)
    let r1: u32 = AstModParser.parseModule(okSrc, toks[0..tn1], &ast, &extra, &st)
    rep[3] = 0
    expect(SpecVerifier.verifyModuleSpecs(okSrc, toks[0..tn1], ast, extra, moduleRoot: r1, &rep) == 0 && rep[3] >= 1)

    // Liar implication MUST be rejected (> 0 errors)!
    let badSrc: Span<u8> = b"proven mod m\npub fun f(_ x: u64) -> u64 spec { ensures x <= 50 ==> result >= 100 } { x +% 1 }\n"
    let tn2: usize = al_lex_tokenize(badSrc, &toks, &scratch)
    let r2: u32 = AstModParser.parseModule(badSrc, toks[0..tn2], &ast, &extra, &st)
    expect(SpecVerifier.verifyModuleSpecs(badSrc, toks[0..tn2], ast, extra, moduleRoot: r2, &rep) > 0)

    // Vacuous hypothesis (x <= 5 && x >= 10) is trivially sound (`0` errors)
    let vacSrc: Span<u8> = b"proven mod m\npub fun f(_ x: u64) -> u64 spec { ensures x <= 5 && x >= 10 ==> result == 999 } { x +% 1 }\n"
    let tn3: usize = al_lex_tokenize(vacSrc, &toks, &scratch)
    let r3: u32 = AstModParser.parseModule(vacSrc, toks[0..tn3], &ast, &extra, &st)
    expect(SpecVerifier.verifyModuleSpecs(vacSrc, toks[0..tn3], ast, extra, moduleRoot: r3, &rep) == 0)
}
