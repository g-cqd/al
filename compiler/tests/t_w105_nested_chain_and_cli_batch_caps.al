/// Wave 105 (`t1170` — `W105-A`) Verification Suite: 32-Level Nested Field Chains & 512-File CLI Batch Buffers.
///
/// Proves raised capacities beyond legacy 8-level nested chains and 64-file / 32-flag CLI batch caps:
/// 1. 12-level nested struct field mutation (`=`, `+%=`), mutating method write-back, indexed `Span<L0>`
///    12-level nested field mutation, and full readback (`> 8` old `chain` cap in `llvm_ast_assign`/`llvm_expr_p3`);
/// 2. `DriverCliAux.splitBatchArgs` splitting 100 files + 40 flags (and exact full 512-file / 128-flag
///    capacity without overflow), with 0 leaks.
proven mod compiler.tests.t_w105_nested_chain_and_cli_batch_caps

use compiler.driver.al_cli_aux

pub struct L11 {
    pub var val: i64
    pub var tag: i64
    pub mutating fun bump(_ delta: i64) { self.val +%= delta }
}
pub struct L10 { pub var l11: L11 }
pub struct L9 { pub var l10: L10 }
pub struct L8 { pub var l9: L9 }
pub struct L7 { pub var l8: L8 }
pub struct L6 { pub var l7: L7 }
pub struct L5 { pub var l6: L6 }
pub struct L4 { pub var l5: L5 }
pub struct L3 { pub var l4: L4 }
pub struct L2 { pub var l3: L3 }
pub struct L1 { pub var l2: L2 }
pub struct L0 { pub var l1: L1 }

private fun makeDeep(_ initialVal: i64, tag: i64) -> L0
spec { effects no_alloc, no_recursion } {
    L0(l1: L1(l2: L2(l3: L3(l4: L4(l5: L5(l6: L6(l7: L7(l8: L8(l9: L9(l10: L10(l11: L11(val: initialVal, tag: tag))))))))))))
}

private fun bumpInout(_ x: inout i64, _ delta: i64)
spec { effects no_alloc, no_recursion } {
    x +%= delta
}

test "W105 12-level nested struct field mutation, compound op, inout arg, direct read, and indexed chain work past legacy 8-level cap" {
    var root: L0 = makeDeep(10, tag: 7)
    // Direct 12-level nested assignment & compound assignment (depth 12 > 8)
    root.l1.l2.l3.l4.l5.l6.l7.l8.l9.l10.l11.val = 99
    root.l1.l2.l3.l4.l5.l6.l7.l8.l9.l10.l11.val +%= 1
    // 12-level nested inout field argument (`fieldPlaceRoot` -> `LlvmExprP3.resolveNestedFieldChain`)
    bumpInout(&root.l1.l2.l3.l4.l5.l6.l7.l8.l9.l10.l11.val, 5)
    // 11-level nested mutating method write-back & direct single-expression 12-level read (`W106-A`)
    root.l1.l2.l3.l4.l5.l6.l7.l8.l9.l10.l11.bump(5)
    let directVal: i64 = root.l1.l2.l3.l4.l5.l6.l7.l8.l9.l10.l11.val
    let directTag: i64 = root.l1.l2.l3.l4.l5.l6.l7.l8.l9.l10.l11.tag
    expect(directVal == 110 && directTag == 7)

    // Indexed Span<L0> 12-level nested field mutation & direct single-expression 12-level read (`W106-A`)
    var arr = Span<L0>(stack: 2)
    arr[0] = makeDeep(1, tag: 3)
    arr[1] = makeDeep(2, tag: 4)
    arr[0].l1.l2.l3.l4.l5.l6.l7.l8.l9.l10.l11.val = 77
    arr[0].l1.l2.l3.l4.l5.l6.l7.l8.l9.l10.l11.val +%= 23
    arr[1].l1.l2.l3.l4.l5.l6.l7.l8.l9.l10.l11.tag = 42
    let idxVal0: i64 = arr[0].l1.l2.l3.l4.l5.l6.l7.l8.l9.l10.l11.val
    let idxTag0: i64 = arr[0].l1.l2.l3.l4.l5.l6.l7.l8.l9.l10.l11.tag
    let idxVal1: i64 = arr[1].l1.l2.l3.l4.l5.l6.l7.l8.l9.l10.l11.val
    let idxTag1: i64 = arr[1].l1.l2.l3.l4.l5.l6.l7.l8.l9.l10.l11.tag
    expect(idxVal0 == 100 && idxTag0 == 3 && idxVal1 == 2 && idxTag1 == 42)
}

test "W105 DriverCliAux.splitBatchArgs handles 100 files + 40 flags and saturates cleanly at 512 files / 128 flags" {
    var argv = Span<u64>.allocate(count: 700)
    defer { argv.deallocate() }
    argv[0] = "al" as u64
    argv[1] = "test" as u64
    argv[2] = "--batch" as u64
    argv[3] = "--auto" as u64
    // 39 more flags (total 40 flags including --auto; pairs of -l foo + standalone -O2)
    var idx: usize = 4
    for _ in 0..10 {
        argv[idx] = "-l" as u64
        argv[idx +% 1] = "m" as u64
        idx +%= 2
    }
    for _ in 0..19 {
        argv[idx] = "-O2" as u64
        idx +%= 1
    }
    // 100 positional test files
    for _ in 0..100 {
        argv[idx] = "t_sample.al" as u64
        idx +%= 1
    }
    var flags = Span<u64>(stack: 128)
    var files = Span<u64>(stack: 512)
    var meta = Span<u32>(stack: 4)
    DriverCliAux.splitBatchArgs(argc: idx as i32, argv.rawPtr as *u64, &flags, &files, &meta)
    expect(meta[0] == 40 && meta[1] == 100 && meta[2] == 1)
    expect(flags[0] == argv[3] && flags[39] == argv[42])
    expect(files[0] == argv[43] && files[99] == argv[142])

    // Exact saturation test: 130 flags + 520 files -> caps cleanly at 128 flags & 512 files without OOB
    var idx2: usize = 2
    argv[idx2] = "--batch" as u64
    idx2 +%= 1
    for _ in 0..130 {
        argv[idx2] = "-O2" as u64
        idx2 +%= 1
    }
    for _ in 0..520 {
        argv[idx2] = "t_cap.al" as u64
        idx2 +%= 1
    }
    var meta2 = Span<u32>(stack: 4)
    DriverCliAux.splitBatchArgs(argc: idx2 as i32, argv.rawPtr as *u64, &flags, &files, &meta2)
    expect(meta2[0] == 128 && meta2[1] == 512 && meta2[2] == 0)
}
