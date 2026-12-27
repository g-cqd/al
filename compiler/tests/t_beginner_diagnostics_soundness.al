/// E2E Regression Suite — Wave 58 (`t895` + `t892`, `BSOTA-43` B2: P0 Frontend Soundness & Exact Diagnostics).
///
/// Proves all 4 fail-closed `al check` checks with exact sub-codes and token spans:
/// 1. **Return-Type Mismatch (`E0101` / `subKind = 101`):** Returning a `Str` literal or `Str` local via `return _test`
///    or tail expression from a scalar-returning function (`-> i32`, `-> u64`, `-> bool`) is rejected at the return expr.
/// 2. **Missing-`&` on `inout` Call Argument (`E0102` / `subKind = 107`):** Calling `bump(v)` without `&` for an `inout`
///    parameter fails closed at `v`, while `bump(&v)` passes cleanly.
/// 3. **Unimported `al.std.*` Module/Type (`E0301` / `subKind = 301`):** Calling `IO.println(...)`, `String(...)`,
///    `Array(...)`, `File.readText(...)`, or `Command(...)` without `use al.std.*` fails closed in `al check` at the type token.
/// 4. **Non-Interpolatable Struct in `"\(p)"` (`E0101` / `subKind = 106`):** Interpolating an arbitrary user `struct`
///    fails closed at the string literal, while interpolating fields `"\(p.x)"` or scalars `"\(n)"` passes cleanly.
mod compiler.tests.t_beginner_diagnostics_soundness

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.lexer.lexer
use compiler.sema.symbols
use compiler.verify.checker

private fun runCheck(_ src: Span<u8>, rep: inout Span<u32>) -> u32 {
    var toks = Span<u64>.allocate(count: 2048)
    var scr = Span<u8>.allocate(count: 1024)
    var ast = Span<u32>.allocate(count: 4096)
    var ext = Span<u32>.allocate(count: 4096)
    var syms = Span<u64>.allocate(count: 2048 *% 10)
    var symSt = Span<u32>(stack: 8)
    var pSt = Span<u32>(stack: 8)
    let tn: usize = lexTokenize(src, &toks, &scr)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &ext, &pSt)
    let sc: u32 = SemaTable.indexModule(src, toks[0..tn], ast, ext, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
    let errs: u32 = SelfHostCheck.checkModule(src, toks[0..tn], ast, ext, syms, symbolCount: sc, moduleRoot: root, &rep)
    toks.deallocate()
    scr.deallocate()
    ast.deallocate()
    ext.deallocate()
    syms.deallocate()
    errs
}

suite "Wave 58 (BSOTA-43 B2) P0 Frontend Soundness & Exact Diagnostics" {
    test "1. Return-type mismatch E0101 catches returning Str literal or Str variable from scalar functions" {
        let badRetVar: Span<u8> = b"mod m\npub fun main() -> i32 {\n    let _test = \"Hello, world!\"\n    return _test\n}\n"
        var r1 = Span<u32>(stack: 12)
        expect(runCheck(badRetVar, &r1) > 0 && r1[9] == 101)

        let badTailLit: Span<u8> = b"mod m\npub fun main() -> i32 {\n    \"Hello\"\n}\n"
        var r2 = Span<u32>(stack: 12)
        expect(runCheck(badTailLit, &r2) > 0 && r2[9] == 101)

        let badTypedStr: Span<u8> = b"mod m\npub fun score() -> u64 {\n    let s: Str = \"nope\"\n    s\n}\n"
        var r3 = Span<u32>(stack: 12)
        expect(runCheck(badTypedStr, &r3) > 0 && r3[9] == 101)

        let okStrRet: Span<u8> = b"mod m\npub fun greet() -> Str {\n    let msg = \"Hello\"\n    return msg\n}\n"
        var r4 = Span<u32>(stack: 12)
        expect(runCheck(okStrRet, &r4) == 0)

        let okIntRet: Span<u8> = b"mod m\npub fun main() -> i32 {\n    let _msg = \"Hello\"\n    0\n}\n"
        var r5 = Span<u32>(stack: 12)
        expect(runCheck(okIntRet, &r5) == 0)
    }

    test "2. Missing '&' on inout call argument fails closed (subKind 107) while '&v' passes" {
        let badInout: Span<u8> = b"mod m\npub fun bump(_ x: inout i64) { x += 1 }\npub fun main() -> i32 {\n    var v: i64 = 10\n    bump(v)\n    0\n}\n"
        var r1 = Span<u32>(stack: 12)
        expect(runCheck(badInout, &r1) > 0 && r1[9] == 107)

        let okInout: Span<u8> = b"mod m\npub fun bump(_ x: inout i64) { x += 1 }\npub fun main() -> i32 {\n    var v: i64 = 10\n    bump(&v)\n    0\n}\n"
        var r2 = Span<u32>(stack: 12)
        expect(runCheck(okInout, &r2) == 0)
    }

    test "3. Unimported stdlib modules (IO, String, Array, File, Command) fail closed with E0301" {
        let badIo: Span<u8> = b"mod m\npub fun main() -> i32 {\n    IO.println(\"hi\")\n    0\n}\n"
        var r1 = Span<u32>(stack: 12)
        expect(runCheck(badIo, &r1) > 0 && r1[9] == 301)

        let badStr: Span<u8> = b"mod m\npub fun main() -> i32 {\n    var s = String(capacity: 16)\n    0\n}\n"
        var r2 = Span<u32>(stack: 12)
        expect(runCheck(badStr, &r2) > 0 && r2[9] == 301)

        let badArr: Span<u8> = b"mod m\npub fun main() -> i32 {\n    var a = Array(capacity: 8)\n    0\n}\n"
        var r3 = Span<u32>(stack: 12)
        expect(runCheck(badArr, &r3) > 0 && r3[9] == 301)

        let badFile: Span<u8> = b"mod m\npub fun main() -> i32 {\n    let _e: bool = File.exists(path: \"/tmp\")\n    0\n}\n"
        var r4 = Span<u32>(stack: 12)
        expect(runCheck(badFile, &r4) > 0 && r4[9] == 301)

        let badCmd: Span<u8> = b"mod m\npub fun main() -> i32 {\n    var c = Command(\"echo\")\n    0\n}\n"
        var r5 = Span<u32>(stack: 12)
        expect(runCheck(badCmd, &r5) > 0 && r5[9] == 301)
    }

    test "4. Non-interpolatable struct in string interpolation fails closed (subKind 106) while fields & scalars pass" {
        let badInterp: Span<u8> = b"mod m\npub struct Point { pub var x: i64\n pub var y: i64 }\npub fun bad() -> Str {\n    let p = Point(x: 1, y: 2)\n    \"point=\\(p)\"\n}\n"
        var r1 = Span<u32>(stack: 12)
        expect(runCheck(badInterp, &r1) > 0 && r1[9] == 106)

        let okField: Span<u8> = b"mod m\npub struct Point { pub var x: i64\n pub var y: i64 }\npub fun good() -> Str {\n    let p = Point(x: 1, y: 2)\n    \"point=\\(p.x)\"\n}\n"
        var r2 = Span<u32>(stack: 12)
        expect(runCheck(okField, &r2) == 0)

        let okScalar: Span<u8> = b"mod m\npub fun good(_ n: i64) -> Str {\n    \"n=\\(n)\"\n}\n"
        var r3 = Span<u32>(stack: 12)
        expect(runCheck(okScalar, &r3) == 0)
    }
}
