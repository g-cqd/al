/// E2E Regression Suite — `BSOTA-33` Compiler Hygiene (`t871`):
/// 1. Zero diagnostic line drift after `@threadLocal` (`relocateTlsStructsToEof`) & `@propertyWrapper` (`realignPropertyWrapperLines`).
/// 2. `ProcMacroSynth` skips `//`, `/* */`, and `"..."` strings cleanly AND preserves original line numbers when stripping `macro` defs.
/// 3. Deduplicated single-pass `ExprSugarSynth` + single-universe `ExistentialSynth` in `DriverDerive`.
/// 4. Explicit `"" as u64` in `DriverCapiCore` (`proven mod` clean).
mod al.compiler.tests.t_derive_line_map_and_u64

use compiler.driver.al_derive
use compiler.emit.proc_macro_synth
use compiler.emit.synth_core

private fun findLineOfSubstr(_ src: Span<u8>, _ needle: Span<u8>) -> u32 {
    if needle.count == 0 || src.count < needle.count { return 0 }
    var line: u32 = 1
    let lim: usize = src.count -% needle.count +% 1
    for i in 0..lim {
        if src[i] == needle[0] && SynthCore.matchAt(src, at: i, hi: src.count, needle) { return line }
        if src[i] == '\n' { line +%= 1 }
    }
    0
}

test "DriverDerive preserves exact original line numbers across @threadLocal expansion (0 line drift!)" {
    let orig: Span<u8> = b"mod m\n\n@threadLocal var counter: i64 = 1\n\npub fun buggyAfterTls() -> i64 {\n    unknownAfterTls()\n}\n"
    expect(findLineOfSubstr(orig, b"pub fun buggyAfterTls") == 5)
    expect(findLineOfSubstr(orig, b"unknownAfterTls()") == 6)

    var pool = Span<u8>(heap: 16_384)
    for i in 0..orig.count { pool[i] = orig[i] }
    var meta = Span<u32>(stack: 4)
    meta[0] = 0
    meta[1] = orig.count as u32
    var order = Span<u32>(stack: 2)
    order[0] = 0
    expect(DriverDerive.expandEligibleFiles(modeCode: 2, fileCount: 1, order, &pool, &meta))
    let exp: Span<u8> = pool[(meta[0] as usize)..((meta[0] as usize) +% (meta[1] as usize))]
    // User function & error line MUST remain at exact original lines 5 & 6 (NOT line 35/36!), with AlTls_counter relocated to EOF!
    expect(findLineOfSubstr(exp, b"pub fun buggyAfterTls") == 5)
    expect(findLineOfSubstr(exp, b"unknownAfterTls()") == 6)
    expect(findLineOfSubstr(exp, b"pub struct AlTls_counter") > 6)
}

test "DriverDerive preserves exact original line numbers across @propertyWrapper (2-line & inline, 0 line drift!)" {
    let orig2: Span<u8> = b"mod m\n\n@propertyWrapper\npub struct Clamped {\n    pub var wrappedValue: i64\n    pub init(wrappedValue: i64) { Clamped(wrappedValue: wrappedValue) }\n}\n\npub struct Model {\n    @Clamped\n    pub var score: i64 = 5\n}\n\npub fun buggyAfterPw() -> i64 {\n    unknownAfterPw()\n}\n"
    let origFnLine: u32 = findLineOfSubstr(orig2, b"pub fun buggyAfterPw")
    let origErrLine: u32 = findLineOfSubstr(orig2, b"unknownAfterPw()")
    expect(origFnLine == 14 && origErrLine == 15)

    var pool = Span<u8>(heap: 16_384)
    for i in 0..orig2.count { pool[i] = orig2[i] }
    var meta = Span<u32>(stack: 4)
    meta[0] = 0
    meta[1] = orig2.count as u32
    var order = Span<u32>(stack: 2)
    order[0] = 0
    expect(DriverDerive.expandEligibleFiles(modeCode: 2, fileCount: 1, order, &pool, &meta))
    let exp2: Span<u8> = pool[(meta[0] as usize)..((meta[0] as usize) +% (meta[1] as usize))]
    expect(findLineOfSubstr(exp2, b"pub fun buggyAfterPw") == origFnLine)
    expect(findLineOfSubstr(exp2, b"unknownAfterPw()") == origErrLine)

    // Inline `@Clamped pub var score: i64 = 5` on a single line ALSO preserves exact line numbers!
    let orig1: Span<u8> = b"mod m\n@propertyWrapper\npub struct Clamped {\n    pub var wrappedValue: i64\n    pub init(wrappedValue: i64) { Clamped(wrappedValue: wrappedValue) }\n}\npub struct Model {\n    @Clamped pub var score: i64 = 5\n}\npub fun afterInline() -> i64 {\n    errInline()\n}\n"
    let f1: u32 = findLineOfSubstr(orig1, b"pub fun afterInline")
    let e1: u32 = findLineOfSubstr(orig1, b"errInline()")
    expect(f1 == 10 && e1 == 11)
    for i in 0..orig1.count { pool[i] = orig1[i] }
    meta[0] = 0
    meta[1] = orig1.count as u32
    expect(DriverDerive.expandEligibleFiles(modeCode: 2, fileCount: 1, order, &pool, &meta))
    let exp1: Span<u8> = pool[(meta[0] as usize)..((meta[0] as usize) +% (meta[1] as usize))]
    expect(findLineOfSubstr(exp1, b"pub fun afterInline") == f1)
    expect(findLineOfSubstr(exp1, b"errInline()") == e1)
}

test "ProcMacroSynth skips // & /* */ comments and string literals while preserving line numbers" {
    let src: Span<u8> = b"mod m\n// #makeAdd(badComment, 1)\n/* macro fake(x) -> Code { #makeAdd(badBlock, 2) } */\nmacro makeAdd(name, k) -> Code {\n    Code.quote(\"pub fun #name(_ x: i64) -> i64 { x +% #k }\")\n}\n#makeAdd(realAdd, 9)\npub fun afterMacro() -> Str {\n    \"#makeAdd(inStr, 3)\"\n}\n"
    let origAfter: u32 = findLineOfSubstr(src, b"pub fun afterMacro")
    expect(origAfter == 8)
    var out = Span<u8>(heap: 4096)
    let n: usize = ProcMacroSynth.expandSource(src, &out)
    expect(n > 0)
    let exp: Span<u8> = out[0..n]
    // Real macro expanded, comments & string literals untouched, and `pub fun afterMacro` stays at exact line 8!
    expect(findLineOfSubstr(exp, b"pub fun realAdd") == 7)
    expect(findLineOfSubstr(exp, b"pub fun afterMacro") == origAfter)
    expect(findLineOfSubstr(exp, b"pub fun badComment") == 0)
    expect(findLineOfSubstr(exp, b"pub fun badBlock") == 0)
    expect(findLineOfSubstr(exp, b"pub fun inStr") == 0)
    expect(findLineOfSubstr(exp, b"\"#makeAdd(inStr, 3)\"") == 9)
}
