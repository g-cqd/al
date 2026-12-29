/// Wave 101 (`t1150` — `W101-A`) Verification Suite: High-Capacity `switch`, Param/Defer Loops & Protocol Defaults.
///
/// Proves raised capacities beyond the legacy 12/16-item ceilings:
/// 1. 48-arm integer `switch` (well past 16 arms, testing low, mid, >16, >32, last arm 47, and `default`);
/// 2. 24-arm `Str` `switch` (well past 16 arms, zero heap allocations);
/// 3. 20-method protocol with default methods (`SemaIndex.registerProtoDefaults` raised `16 -> 128`), verifying
///    methods `d01()..d20()` (including `d17..d20` past the old 16-method ceiling) and selective override;
/// 4. High-capacity `LlvmExprP4` parameter/default loops (`countRemainingRequired`, `shouldFillNonTrailDefault`
///    with `fullP > 32` and zero shift UB) plus chained `try`/`defer` unwinding with 0 leaks.
proven mod compiler.tests.t_w101_switch_params_proto_caps

use compiler.emit.llvm_expr_p4

private enum CapErr {
    case boom
}

/// 48-arm integer `switch` testing arms 0..47 plus `default`.
private fun switchInt48(_ x: u32) -> u64
spec { effects no_alloc, no_recursion }
{
    switch x {
        case 0 { 100 }
        case 1 { 101 }
        case 2 { 102 }
        case 3 { 103 }
        case 4 { 104 }
        case 5 { 105 }
        case 6 { 106 }
        case 7 { 107 }
        case 8 { 108 }
        case 9 { 109 }
        case 10 { 110 }
        case 11 { 111 }
        case 12 { 112 }
        case 13 { 113 }
        case 14 { 114 }
        case 15 { 115 }
        case 16 { 116 }
        case 17 { 117 }
        case 18 { 118 }
        case 19 { 119 }
        case 20 { 120 }
        case 21 { 121 }
        case 22 { 122 }
        case 23 { 123 }
        case 24 { 124 }
        case 25 { 125 }
        case 26 { 126 }
        case 27 { 127 }
        case 28 { 128 }
        case 29 { 129 }
        case 30 { 130 }
        case 31 { 131 }
        case 32 { 132 }
        case 33 { 133 }
        case 34 { 134 }
        case 35 { 135 }
        case 36 { 136 }
        case 37 { 137 }
        case 38 { 138 }
        case 39 { 139 }
        case 40 { 140 }
        case 41 { 141 }
        case 42 { 142 }
        case 43 { 143 }
        case 44 { 144 }
        case 45 { 145 }
        case 46 { 146 }
        case 47 { 147 }
        default { 999 }
    }
}

/// 24-arm `Str` `switch` testing arms `"k00"`..`"k23"` plus `default`.
private fun switchStr24(_ key: Str) -> u32
spec { effects no_alloc, no_recursion }
{
    switch key {
        case "k00" { 0 }
        case "k01" { 1 }
        case "k02" { 2 }
        case "k03" { 3 }
        case "k04" { 4 }
        case "k05" { 5 }
        case "k06" { 6 }
        case "k07" { 7 }
        case "k08" { 8 }
        case "k09" { 9 }
        case "k10" { 10 }
        case "k11" { 11 }
        case "k12" { 12 }
        case "k13" { 13 }
        case "k14" { 14 }
        case "k15" { 15 }
        case "k16" { 16 }
        case "k17" { 17 }
        case "k18" { 18 }
        case "k19" { 19 }
        case "k20" { 20 }
        case "k21" { 21 }
        case "k22" { 22 }
        case "k23" { 23 }
        default { 999 }
    }
}

/// Protocol with 20 default methods (past the legacy 16-entry `protoDefs` ceiling in `SemaIndex`).
pub protocol WideDefaultProto {
    fun seed() -> u64
}

extend WideDefaultProto {
    pub fun d01() -> u64 { self.seed() +% 1 }
    pub fun d02() -> u64 { self.seed() +% 2 }
    pub fun d03() -> u64 { self.seed() +% 3 }
    pub fun d04() -> u64 { self.seed() +% 4 }
    pub fun d05() -> u64 { self.seed() +% 5 }
    pub fun d06() -> u64 { self.seed() +% 6 }
    pub fun d07() -> u64 { self.seed() +% 7 }
    pub fun d08() -> u64 { self.seed() +% 8 }
    pub fun d09() -> u64 { self.seed() +% 9 }
    pub fun d10() -> u64 { self.seed() +% 10 }
    pub fun d11() -> u64 { self.seed() +% 11 }
    pub fun d12() -> u64 { self.seed() +% 12 }
    pub fun d13() -> u64 { self.seed() +% 13 }
    pub fun d14() -> u64 { self.seed() +% 14 }
    pub fun d15() -> u64 { self.seed() +% 15 }
    pub fun d16() -> u64 { self.seed() +% 16 }
    pub fun d17() -> u64 { self.seed() +% 17 }
    pub fun d18() -> u64 { self.seed() +% 18 }
    pub fun d19() -> u64 { self.seed() +% 19 }
    pub fun d20() -> u64 { self.seed() +% 20 }
}

/// Conformer inheriting all 20 protocol default methods with 1 override (`d19`).
pub struct WideConformer: WideDefaultProto {
    pub let base: u64
    pub fun seed() -> u64 { self.base }
    pub fun d19() -> u64 { self.base +% 190 }
}

private fun maybeFail(_ fail: bool) throws(CapErr) -> u64
spec { effects no_alloc, no_recursion }
{
    if fail { throw CapErr.boom }
    7
}

private fun multiTryDeferUnwind(_ failAt: u32, log: inout u64) throws(CapErr) -> u64
spec { effects no_alloc, no_recursion }
{
    defer { log +%= 1 }
    let a: u64 = try maybeFail(failAt == 1)
    defer { log +%= 10 }
    let b: u64 = try maybeFail(failAt == 2)
    defer { log +%= 100 }
    let c: u64 = try maybeFail(failAt == 3)
    a +% b +% c
}

test "W101 48-arm integer switch resolves every arm 0..47 and default" {
    for i in 0..48 {
        let got: u64 = switchInt48(i as u32)
        expect(got == 100 +% (i as u64))
    }
    expect(switchInt48(48) == 999)
    expect(switchInt48(1024) == 999)
}

test "W101 24-arm Str switch resolves arms past 16 and default" {
    expect(switchStr24("k00") == 0)
    expect(switchStr24("k07") == 7)
    expect(switchStr24("k15") == 15)
    expect(switchStr24("k16") == 16)
    expect(switchStr24("k17") == 17)
    expect(switchStr24("k20") == 20)
    expect(switchStr24("k22") == 22)
    expect(switchStr24("k23") == 23)
    expect(switchStr24("k24") == 999)
    expect(switchStr24("") == 999)
}

test "W101 20-method protocol defaults register past legacy 16-entry cap" {
    let w = WideConformer(base: 1000)
    expect(w.d01() == 1001 && w.d02() == 1002 && w.d03() == 1003 && w.d04() == 1004)
    expect(w.d05() == 1005 && w.d06() == 1006 && w.d07() == 1007 && w.d08() == 1008)
    expect(w.d09() == 1009 && w.d10() == 1010 && w.d11() == 1011 && w.d12() == 1012)
    expect(w.d13() == 1013 && w.d14() == 1014 && w.d15() == 1015 && w.d16() == 1016)
    expect(w.d17() == 1017 && w.d18() == 1018 && w.d19() == 1190 && w.d20() == 1020)
}

test "W101 param/default helpers handle >16 and >32 parameters and try/defer unwinds cleanly" {
    expect(LlvmExprP4.countRemainingRequired(ntMask: 0, fromPi: 0, fullP: 64) == 63)
    expect(LlvmExprP4.countRemainingRequired(ntMask: 0xFFFF_FFFF, fromPi: 0, fullP: 48) == 16)
    let syms = Span<u64>(stack: 1)
    expect(!LlvmExprP4.shouldFillNonTrailDefault(syms, symCount: 0, symIdx: 0, pi: 32, ntMask: 0xFFFF_FFFF, defCur: 0, hasArg: false, argH: 0, remNeeded: 0, remGiven: 0))
    expect(!LlvmExprP4.shouldFillNonTrailDefault(syms, symCount: 0, symIdx: 0, pi: 63, ntMask: 0xFFFF_FFFF, defCur: 0, hasArg: false, argH: 0, remNeeded: 0, remGiven: 0))
    var logOk: u64 = 0
    let okRes: u64 = do { try multiTryDeferUnwind(0, &logOk) } catch { 0 }
    expect(okRes == 21 && logOk == 111)
    var logErr: u64 = 0
    let errRes: u64 = do { try multiTryDeferUnwind(2, &logErr) } catch { 42 }
    expect(errRes == 42 && logErr == 11)
}
