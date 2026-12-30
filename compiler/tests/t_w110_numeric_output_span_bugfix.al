/// Wave 110 (`t1195` — `W110-A`) Regression Suite: `al.std.core.numeric` + `OutputSpan` Fix.
///
/// Proves that importing `al.std.core.numeric` (which registers `extend u64`/`u32`/`i64` in `SemaTable`
/// with `flags == 0x20`) alongside `al.std.collections.output_span` no longer triggers a false
/// `struct initializer field count or label mismatch for 'OutputSpan'` on `OutputSpan<u64>(stack: 4)`,
/// while preserving strict rejection of real struct-init field/label mismatches and `OutputSpan<Struct>`.
proven mod compiler.tests.t_w110_numeric_output_span_bugfix

use al.std.collections.output_span
use al.std.core.numeric
use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.lexer.lexer
use compiler.sema.symbols
use compiler.verify.ownership_stmts

private fun checkSrcErrors(_ src: Span<u8>) -> u32 {
    var toks = Span<u64>.allocate(count: 1024)
    defer { toks.deallocate() }
    var scratch = Span<u8>(stack: 4)
    let tn: usize = lexTokenize(src, &toks, &scratch)
    var ast = Span<u32>.allocate(count: 4096)
    defer { ast.deallocate() }
    var extra = Span<u32>.allocate(count: 1024)
    defer { extra.deallocate() }
    var st = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    if root == 0 || st[3] != 0 { return 999 }
    var syms = Span<u64>.allocate(count: 4096)
    defer { syms.deallocate() }
    var symSt = Span<u32>(stack: 4)
    let symCnt: u32 = SemaTable.indexModule(src, toks[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
    let dOff = AstArena.nodeA(ast, root) as usize
    let dCnt = AstArena.nodeB(ast, root) as usize
    var errs: u32 = 0
    for i in 0..dCnt {
        if dOff +% i >= extra.count { break }
        let d: u32 = extra[dOff +% i]
        if AstArena.nodeKind(ast, d) == AstKind.funDeclaration {
            errs +%= OwnershipStmts.checkFunction(src, toks[0..tn], ast, extra, syms, symbolCount: symCnt, functionNode: d, ownerToken: 0xFFFF_FFFF)
        }
    }
    errs
}

test "W110 OutputSpan<u64/u32/i64/f64> works alongside al.std.core.numeric CheckedI64, SatU64, and FixedWidthInteger" {
    var out64 = OutputSpan<u64>(stack: 4)
    expect(out64.capacity == 4 && out64.count == 0 && out64.isEmpty)
    expect(out64.append(10) && out64.append(20) && out64.append(30))
    let view64: Span<u64> = out64.filled()
    expect(view64.count == 3 && view64[0] == 10 && view64[2] == 30)

    var backing = Span<u64>(stack: 3)
    var outBuf = OutputSpan<u64>(buffer: backing)
    expect(outBuf.append(100) && outBuf.append(200))
    expect(outBuf.filled().count == 2 && outBuf.filled()[1] == 200)

    var out32 = OutputSpan<u32>(stack: 2)
    expect(out32.capacity == 2 && out32.append(7))
    var outI64 = OutputSpan<i64>(stack: 2)
    expect(outI64.capacity == 2 && outI64.append(-42))
    var outF64 = OutputSpan<f64>(stack: 2)
    expect(outF64.capacity == 2 && outF64.append(3.5))

    let cOk: CheckedI64 = CheckedI64.add(40, 2)
    let cOv: CheckedI64 = CheckedI64.add(0x7FFF_FFFF_FFFF_FFFF, 1)
    expect(!cOk.overflowed && cOk.value == 42 && cOv.overflowed)
    let sSat: SatU64 = SatU64(value: 0xFFFF_FFFF_FFFF_FFF0).add(100)
    expect(sSat.value == 0xFFFF_FFFF_FFFF_FFFF && SatU64(value: 5).sub(10).value == 0)

    let v: u64 = 0x0102_0304_0506_0708
    let p2: u64 = 256
    expect(v.byteSwapped == 0x0807_0605_0403_0201 && p2.isPowerOfTwo && p2.leadingZeros == 55 && p2.trailingZeros == 8 && p2.popcount == 1)
}

test "W110 OwnershipLinear still rejects real struct-init field/label mismatches and OutputSpan<Struct> while allowing OutputSpan<u64> with extend u64" {
    // 1. Valid: OutputSpan<u64>(stack: 4) with `extend u64` in SemaTable -> 0 errors!
    let okSrc: Span<u8> = b"mod m\nextend u64 { pub fun id() -> u64 { self } }\npub struct OutputSpan<T> { let p: u64\n let c: usize\n pub init(stack count: usize) { OutputSpan<T>(p: 0, c: count) } }\npub fun f() { let o = OutputSpan<u64>(stack: 4)\n _ = o }\n"
    expect(checkSrcErrors(okSrc) == 0)

    // 2. Invalid: missing field in struct initializer -> rejected!
    let missingSrc: Span<u8> = b"mod m\npub struct Pair { pub let a: u64\n pub let b: u64 }\npub fun f() -> Pair { Pair(a: 1) }\n"
    expect(checkSrcErrors(missingSrc) > 0)

    // 3. Invalid: unknown label in struct initializer -> rejected!
    let badLblSrc: Span<u8> = b"mod m\npub struct Pair { pub let a: u64\n pub let b: u64 }\npub fun f() -> Pair { Pair(a: 1, z: 2) }\n"
    expect(checkSrcErrors(badLblSrc) > 0)

    // 4. Invalid: non-scalar aggregate OutputSpan<Pair>(stack: 4) -> still rejected!
    let badSpanSrc: Span<u8> = b"mod m\npub struct Pair { pub let a: u64\n pub let b: u64 }\npub struct OutputSpan<T> { let p: u64\n let c: usize\n pub init(stack count: usize) { OutputSpan<T>(p: 0, c: count) } }\npub fun f() { let o = OutputSpan<Pair>(stack: 4)\n _ = o }\n"
    expect(checkSrcErrors(badSpanSrc) > 0)
}
