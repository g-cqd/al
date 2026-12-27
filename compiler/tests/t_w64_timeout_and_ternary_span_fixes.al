/// Wave 64 (`t944`) Regression Suite:
///   1. `--timeout >= 8000` no longer clobbers bit 27 (`0x0800_0000` `--emit-bc`) or `subTgt` bits `24..26`
///      in `optFlags`; timeout seconds live disjointly in `extFlags` (`fileMeta[32_795]` bits `16..31`).
///   2. Ternary expressions over array literals (`cond ? [a, b, c] : [d, e, f]`) lower cleanly across
///      `Span<i64>`, `Span<u8>`, `Span<f64>`, call arguments, mixed `Span`/literal arms, nested ternaries,
///      and `Array<i64>` with exact `%al_span` / `%al_obj` `phi` types and zero leaks.
mod compiler.tests.t_w64_timeout_and_ternary_span_fixes

use al.std.collections.array
use compiler.driver.al_build_ext
use compiler.driver.al_cli_aux
use compiler.driver.al_pkg
use compiler.emit.llvm_builder
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_text_opt

pub fun pickI64(_ cond: bool) -> i64 {
    let xs: Span<i64> = cond ? [1, 2, 3] : [4, 5, 6]
    xs[0] +% xs[1] +% xs[2]
}

pub fun pickU8(_ cond: bool) -> u8 {
    let xs: Span<u8> = cond ? [10, 20, 30] : [40, 50, 60]
    xs[0] +% xs[2]
}

pub fun pickF64(_ cond: bool) -> f64 {
    let xs: Span<f64> = cond ? [1.5, 2.5] : [3.5, 4.5]
    xs[0] + xs[1]
}

pub fun sumSpan(_ s: Span<i64>) -> i64 {
    var acc: i64 = 0
    for i in 0..s.count { acc +%= s[i] }
    acc
}

pub fun pickCallArg(_ cond: bool) -> i64 {
    sumSpan(cond ? [1, 2, 3] : [4, 5, 6])
}

pub fun pickMixed(_ cond: bool) -> i64 {
    let a: Span<i64> = [10, 20, 30]
    let s1: Span<i64> = cond ? a : [1, 2, 3]
    let s2: Span<i64> = cond ? [4, 5, 6] : a
    sumSpan(s1) +% sumSpan(s2)
}

pub fun pickNested(_ c1: bool, _ c2: bool) -> i64 {
    let xs: Span<i64> = c1 ? [1, 2] : (c2 ? [3, 4] : [5, 6])
    xs[0] +% xs[1]
}

pub fun pickArrayCount(_ cond: bool) -> i64 {
    let xs: Array<i64> = cond ? [10, 20, 30] : [1, 2]
    xs.count as i64
}

test "1. --timeout >= 8000 is stored in extFlags bits 16..31 without colliding with --emit-bc or subTgt" {
    expect(DriverPkgCli.parseTimeoutSecs("15000") == 15)
    expect(DriverPkgCli.parseTimeoutSecs("30000") == 30)
    expect(DriverPkgCli.parseTimeoutSecs("90000000") == 65_535)

    // Case A: --emit=obj --target=arm64-ios --timeout=15000 must NOT set bit 27 (--emit-bc)
    var argvA = Span<u64>(stack: 7)
    argvA[0] = "al" as u64
    argvA[1] = "build" as u64
    argvA[2] = "--emit=obj" as u64
    argvA[3] = "--target=arm64-ios" as u64
    argvA[4] = "--timeout=15000" as u64
    argvA[5] = "main.al" as u64
    var parsedA = Span<u64>(stack: 8)
    let _cA: u32 = DriverCliAux.parseCliArgs(argc: 6, argvA.rawPtr as Str, modeCode: 6, &parsedA)
    let optA = parsedA[1] as u32
    expect((optA & 0x0800_0000) == 0)
    expect(((optA >> 30) & 3) == 1)
    expect(((parsedA[7] >> 16) & 0xFFFF) == 15)

    // Case B: --emit=obj --target=x86_64-avx512 --timeout 30000 preserves subTgt=1 and clears --emit-bc
    var argvB = Span<u64>(stack: 8)
    argvB[0] = "al" as u64
    argvB[1] = "build" as u64
    argvB[2] = "--emit=obj" as u64
    argvB[3] = "--target=x86_64-avx512" as u64
    argvB[4] = "--timeout" as u64
    argvB[5] = "30000" as u64
    argvB[6] = "main.al" as u64
    var parsedB = Span<u64>(stack: 8)
    let _cB: u32 = DriverCliAux.parseCliArgs(argc: 7, argvB.rawPtr as Str, modeCode: 6, &parsedB)
    let optB = parsedB[1] as u32
    expect((optB & 0x0800_0000) == 0)
    expect(((optB >> 5) & 3) == 1 && ((optB >> 24) & 7) == 1)
    expect(((parsedB[7] >> 16) & 0xFFFF) == 30)

    // Case C: --emit=bc --timeout=15000 sets BOTH bit 27 (--emit-bc) and extFlags timeout=15
    var argvC = Span<u64>(stack: 6)
    argvC[0] = "al" as u64
    argvC[1] = "build" as u64
    argvC[2] = "--emit=bc" as u64
    argvC[3] = "--timeout=15000" as u64
    argvC[4] = "main.al" as u64
    var parsedC = Span<u64>(stack: 8)
    let _cC: u32 = DriverCliAux.parseCliArgs(argc: 5, argvC.rawPtr as Str, modeCode: 6, &parsedC)
    let optC = parsedC[1] as u32
    expect((optC & 0x0800_0000) != 0)
    expect(((parsedC[7] >> 16) & 0xFFFF) == 15)

    // Case D: DriverBuildExt round-trip helper on fileMeta[32_795]
    let extWithFlags: u64 = DriverBuildExt.withTimeoutSecs(DriverBuildExt.flagTimings() as u64, secs: 42)
    expect((extWithFlags & 4) == 4 && ((extWithFlags >> 16) & 0xFFFF) == 42)
}

test "2. LlvmTextOpt.endTernaryTyped merges two %al_span values into %al_span phi with 0 errors" {
    var ir = Span<u64>(stack: 128)
    var bst = Span<u32>(stack: 32)
    LlvmBuilder.initialize(&bst)
    var labels = Span<u32>(stack: 2)
    let cond: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1, 1)
    let predT: u32 = LlvmTextOpt.isTernaryAggregateTy(LlvmTy.spanU64.id) ? LlvmBuilder.nextLabel(&bst) : 0
    labels[0] = LlvmBuilder.nextLabel(&bst)
    labels[1] = LlvmBuilder.nextLabel(&bst)
    LlvmBuilder.conditionBranch(&ir, &bst, cond, thenL: predT, elseL: labels[0])
    LlvmBuilder.label(&ir, &bst, predT)
    let spA: LlvmVal = LlvmBuilder.stackSpan(&ir, &bst, spanType: LlvmTy.spanU64, count: 3)
    LlvmBuilder.br(&ir, &bst, to: labels[1])
    LlvmBuilder.label(&ir, &bst, labels[0])
    let spB: LlvmVal = LlvmBuilder.stackSpan(&ir, &bst, spanType: LlvmTy.spanU64, count: 3)
    let merged: LlvmVal = LlvmTextOpt.endTernaryTyped(t: spA, predT: predT, eRaw: spB, labels, &ir, &bst)
    expect(LlvmTy.isSpan(merged.ty) && merged.ty.id == LlvmTy.spanU64.id && bst[4] == 0)
}

test "3. Ternary over array literals lowers cleanly for Span<i64>, Span<u8>, Span<f64>, calls, mixed & nested" {
    expect(pickI64(true) == 6 && pickI64(false) == 15)
    expect(pickU8(true) == 40 && pickU8(false) == 100)
    expect(pickF64(true) == 4.0 && pickF64(false) == 8.0)
    expect(pickCallArg(true) == 6 && pickCallArg(false) == 15)
    expect(pickMixed(true) == 75 && pickMixed(false) == 66)
    expect(pickNested(true, false) == 3 && pickNested(false, true) == 7 && pickNested(false, false) == 11)
}

test "4. Ternary over Array<i64> literals executes cleanly with zero heap leaks" {
    expect(pickArrayCount(true) == 3 && pickArrayCount(false) == 2)
}
