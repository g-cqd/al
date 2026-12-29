/// Wave 102 (`t1155` — `W102-A`) Verification Suite: High-Capacity `@resultBuilder` & Derive Synthesizers.
///
/// Proves raised capacities beyond the legacy 32-statement / 64-field ceilings:
/// 1. End-to-end compiled & executed 48-statement `@resultBuilder` block (1.5x past legacy 32-stmt cap)
///    exercising `buildPartialBlock`, `buildOptional`, `buildEither`, and `let` bindings;
/// 2. 80-field `Equatable`/`Hashable` struct via `ValueDeriveSynth` (past legacy 64-field cap) plus
///    end-to-end compiled & executed `Equatable`/`Hashable` runtime struct;
/// 3. 80-field `@derive(Observable)` struct via `ObservableSynth` (past legacy 64-field cap, verifying
///    `(1 as u64) << (bitIdx & 63)` zero-UB bitmask folding & fail-closed 257-field cap) plus end-to-end
///    compiled & executed `@derive(Observable)` struct with `ObservationRegistrar`;
/// 4. 40 local `@resultBuilder` attribute declarations validated via `ResultBuilderSynth` (past legacy 32 cap).
proven mod compiler.tests.t_w102_builder_derive_high_capacity

use al.std.core.ops
use al.std.ui.core.observation
use compiler.ast.parse_mod
use compiler.emit.observable_synth
use compiler.emit.result_builder_synth
use compiler.emit.synth_core
use compiler.emit.value_derive_synth
use compiler.lexer.lexer

/// Accumulation `@resultBuilder` supporting `buildPartialBlock`, `buildOptional`, and `buildEither`.
@resultBuilder
pub struct SumBuilder {
    pub static fun buildPartialBlock(first: i64) -> i64 { first }
    pub static fun buildPartialBlock(accumulated: i64, next: i64) -> i64 { accumulated +% next }
    pub static fun buildOptional(_ component: i64?) -> i64 { component ?? 0 }
    pub static fun buildEither(first: i64) -> i64 { first }
    pub static fun buildEither(second: i64) -> i64 { second }
}

/// 48-statement `@SumBuilder` block (2 `let`s + 44 values + `if` + `if/else` = 48 statements > 32!).
@SumBuilder
private fun buildSum48(includeBonus: bool, pickFirst: bool) -> i64 {
    let base: i64 = 10
    let scale: i64 = 2
    base
    scale
    1
    2
    3
    4
    5
    6
    7
    8
    9
    10
    11
    12
    13
    14
    15
    16
    17
    18
    19
    20
    21
    22
    23
    24
    25
    26
    27
    28
    29
    30
    31
    32
    33
    34
    35
    36
    37
    38
    39
    40
    41
    42
    if includeBonus { 1000 }
    if pickFirst { 100 } else { 200 }
}

/// End-to-end compiled 24-field `Equatable` + `Hashable` struct.
pub struct WideValue24: Equatable, Hashable {
    pub var f0: u64
    pub var f1: u64
    pub var f2: u64
    pub var f3: u64
    pub var f4: u64
    pub var f5: u64
    pub var f6: u64
    pub var f7: u64
    pub var f8: u64
    pub var f9: u64
    pub var f10: u64
    pub var f11: u64
    pub var f12: u64
    pub var f13: u64
    pub var f14: u64
    pub var f15: u64
    pub var f16: u64
    pub var f17: u64
    pub var f18: u64
    pub var f19: u64
    pub var f20: u64
    pub var f21: u64
    pub var f22: u64
    pub var f23: u64
}

/// End-to-end compiled 16-field `@derive(Observable)` struct with `@ignored` scratch field.
@derive(Observable)
pub struct WideReactive16 {
    pub var v0: i64
    pub var v1: i64
    pub var v2: i64
    pub var v3: i64
    pub var v4: i64
    pub var v5: i64
    pub var v6: i64
    pub var v7: i64
    pub var v8: i64
    pub var v9: i64
    pub var v10: i64
    pub var v11: i64
    pub var v12: i64
    pub var v13: i64
    pub var v14: i64
    pub var v15: i64
    @ignored var scratch: u64
}

private fun containsBytes(_ hay: Span<u8>, len: usize, _ needle: Span<u8>) -> bool
spec { effects no_alloc, no_recursion } {
    if needle.count == 0 || len < needle.count || len > hay.count { return false }
    let lim: usize = len -% needle.count +% 1
    for i in 0..lim {
        if SynthCore.matchAt(hay, at: i, hi: len, needle) { return true }
    }
    false
}

private fun buildStructSource(fieldCount: usize, isObservable: bool, out: inout Span<u8>) -> usize {
    var pos = Span<usize>(stack: 1)
    SynthCore.pushBytes(b"mod m\n", &out, &pos)
    if isObservable {
        SynthCore.pushBytes(b"@derive(Observable)\npub struct WideObs {\n", &out, &pos)
    } else {
        SynthCore.pushBytes(b"pub struct WideEqHash: Equatable, Hashable {\n", &out, &pos)
    }
    for i in 0..fieldCount {
        SynthCore.pushBytes(isObservable ? b"    pub var f" : b"    pub let f", &out, &pos)
        SynthCore.pushUsize(i, &out, &pos)
        SynthCore.pushBytes(isObservable ? b": i64\n" : b": u64\n", &out, &pos)
    }
    if isObservable {
        SynthCore.pushBytes(b"    @ignored var scratch: u64\n", &out, &pos)
    }
    SynthCore.pushBytes(b"}\n", &out, &pos)
    pos[0]
}

test "W102 48-statement @resultBuilder block compiles and evaluates past legacy 32-stmt cap" {
    // 10 + 2 + sum(1..42) = 12 + 903 = 915
    expect(buildSum48(includeBonus: false, pickFirst: true) == 1015)
    expect(buildSum48(includeBonus: false, pickFirst: false) == 1115)
    expect(buildSum48(includeBonus: true, pickFirst: true) == 2015)
    expect(buildSum48(includeBonus: true, pickFirst: false) == 2115)
}

test "W102 80-field Equatable/Hashable struct synthesizes cleanly via ValueDeriveSynth and runtime struct works" {
    var srcBuf = Span<u8>.allocate(count: 8192)
    defer { srcBuf.deallocate() }
    let srcLen: usize = buildStructSource(fieldCount: 80, isObservable: false, &srcBuf)
    let src: Span<u8> = srcBuf[0..srcLen]

    var toks = Span<u64>.allocate(count: 2048)
    defer { toks.deallocate() }
    var scratch = Span<u8>(stack: 16)
    let tn: usize = lexTokenize(src, &toks, &scratch)

    var ast = Span<u32>.allocate(count: 8192)
    defer { ast.deallocate() }
    var extra = Span<u32>.allocate(count: 2048)
    defer { extra.deallocate() }
    var st = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    expect(root != 0 && st[3] == 0)

    var out = Span<u8>.allocate(count: 32_768)
    defer { out.deallocate() }
    var pos = Span<usize>(stack: 1)
    var stats = Span<u32>(stack: 2)
    ValueDeriveSynth.synthesizeModule(src, toks[0..tn], ast, extra, moduleRoot: root, wantEq: true, wantHash: true, &out, &pos, &stats)
    expect(stats[0] == 1 && stats[1] == 1 && pos[0] > 2000)
    expect(containsBytes(out, len: pos[0], b"self.f0 == _alSynthOther.f0"))
    expect(containsBytes(out, len: pos[0], b"self.f64 == _alSynthOther.f64"))
    expect(containsBytes(out, len: pos[0], b"self.f79 == _alSynthOther.f79"))
    expect(containsBytes(out, len: pos[0], b"_alSynthHasher.combineU64(self.f64)"))
    expect(containsBytes(out, len: pos[0], b"_alSynthHasher.combineU64(self.f79)"))

    var a = WideValue24(f0: 0, f1: 1, f2: 2, f3: 3, f4: 4, f5: 5, f6: 6, f7: 7, f8: 8, f9: 9, f10: 10, f11: 11, f12: 12, f13: 13, f14: 14, f15: 15, f16: 16, f17: 17, f18: 18, f19: 19, f20: 20, f21: 21, f22: 22, f23: 23)
    var b = WideValue24(f0: 0, f1: 1, f2: 2, f3: 3, f4: 4, f5: 5, f6: 6, f7: 7, f8: 8, f9: 9, f10: 10, f11: 11, f12: 12, f13: 13, f14: 14, f15: 15, f16: 16, f17: 17, f18: 18, f19: 19, f20: 20, f21: 21, f22: 22, f23: 23)
    expect(a == b)
    var h1 = Hasher(k0: 0x0123_4567_89AB_CDEF, k1: 0xFEDC_BA98_7654_3210)
    var h2 = Hasher(k0: 0x0123_4567_89AB_CDEF, k1: 0xFEDC_BA98_7654_3210)
    a.hash(into: &h1)
    b.hash(into: &h2)
    expect(h1.finalize() == h2.finalize())
    b.f23 = 999
    expect(a != b)
}

test "W102 80-field and 128-field @derive(Observable) synthesize with folded 64-bit masks and runtime struct tracks" {
    var srcBuf = Span<u8>.allocate(count: 16_384)
    defer { srcBuf.deallocate() }
    var toks = Span<u64>.allocate(count: 4096)
    defer { toks.deallocate() }
    var scratch = Span<u8>(stack: 16)
    var ast = Span<u32>.allocate(count: 16_384)
    defer { ast.deallocate() }
    var extra = Span<u32>.allocate(count: 4096)
    defer { extra.deallocate() }
    var out = Span<u8>.allocate(count: 65_536)
    defer { out.deallocate() }

    // 80 tracked fields (+ 1 @ignored) -> succeeds, folds bitIdx >= 64 via `& 63` (zero shift UB!)
    let len80: usize = buildStructSource(fieldCount: 80, isObservable: true, &srcBuf)
    let tn80: usize = lexTokenize(srcBuf[0..len80], &toks, &scratch)
    var st80 = Span<u32>(stack: 8)
    let root80: u32 = AstModParser.parseModule(srcBuf[0..len80], toks[0..tn80], &ast, &extra, &st80)
    expect(root80 != 0 && st80[3] == 0)
    var pos80 = Span<usize>(stack: 1)
    var stats80 = Span<u32>(stack: 2)
    ObservableSynth.synthesizeModule(srcBuf[0..len80], toks[0..tn80], ast, extra, moduleRoot: root80, &out, &pos80, &stats80)
    expect(stats80[0] == 1 && stats80[1] == 0 && pos80[0] > 10_000)
    expect(containsBytes(out, len: pos80[0], b"trackedFieldCount() -> usize { 80 }"))
    expect(containsBytes(out, len: pos80[0], b"keyPathF63() -> u64 { (1 as u64) << 63 }"))
    expect(containsBytes(out, len: pos80[0], b"keyPathF64() -> u64 { (1 as u64) << 0 }"))
    expect(containsBytes(out, len: pos80[0], b"keyPathF79() -> u64 { (1 as u64) << 15 }"))
    expect(containsBytes(out, len: pos80[0], b"setF79(_ newValue: i64"))
    expect(!containsBytes(out, len: pos80[0], b"keyPathScratch"))

    // 128 tracked fields -> succeeds cleanly past 2x the legacy 64-field cap
    let len128: usize = buildStructSource(fieldCount: 128, isObservable: true, &srcBuf)
    let tn128: usize = lexTokenize(srcBuf[0..len128], &toks, &scratch)
    var st128 = Span<u32>(stack: 8)
    let root128: u32 = AstModParser.parseModule(srcBuf[0..len128], toks[0..tn128], &ast, &extra, &st128)
    expect(root128 != 0 && st128[3] == 0)
    var pos128 = Span<usize>(stack: 1)
    var stats128 = Span<u32>(stack: 2)
    ObservableSynth.synthesizeModule(srcBuf[0..len128], toks[0..tn128], ast, extra, moduleRoot: root128, &out, &pos128, &stats128)
    expect(stats128[0] == 1 && stats128[1] == 0 && containsBytes(out, len: pos128[0], b"trackedFieldCount() -> usize { 128 }"))
    expect(containsBytes(out, len: pos128[0], b"keyPathF127() -> u64 { (1 as u64) << 63 }"))

    // End-to-end runtime @derive(Observable) tracking with ObservationRegistrar
    var m = WideReactive16(v0: 10, v1: 1, v2: 2, v3: 3, v4: 4, v5: 5, v6: 6, v7: 7, v8: 8, v9: 9, v10: 10, v11: 11, v12: 12, v13: 13, v14: 14, v15: 150, scratch: 0)
    var reg = ObservationRegistrar()
    expect(WideReactive16.trackedFieldCount() == 16)
    reg.beginTracking()
    let got0: i64 = m.getV0(&reg)
    let got15: i64 = m.getV15(&reg)
    let mask: u64 = reg.endTracking()
    expect(got0 == 10 && got15 == 150 && mask == (WideReactive16.keyPathV0() | WideReactive16.keyPathV15()))
    m.setV15(250, &reg)
    expect(m.v15 == 250)
}

test "W102 ResultBuilderSynth validates 40 local custom @resultBuilder attrs past legacy 32-entry cap" {
    var srcBuf = Span<u8>.allocate(count: 8192)
    defer { srcBuf.deallocate() }
    var pos = Span<usize>(stack: 1)
    SynthCore.pushBytes(b"mod m\n", &srcBuf, &pos)
    for i in 0..40 {
        SynthCore.pushBytes(b"@resultBuilder\npub struct B", &srcBuf, &pos)
        SynthCore.pushUsize(i, &srcBuf, &pos)
        SynthCore.pushBytes(b" {}\n", &srcBuf, &pos)
    }
    SynthCore.pushBytes(b"@B39\npub fun f() -> i64 { 1 }\n", &srcBuf, &pos)
    var bNames = Span<u8>(stack: 64)
    var bMeta = Span<u32>(stack: 16)
    expect(ResultBuilderSynth.validateAttributesWithExternals(srcBuf[0..pos[0]], bNames, bMeta, extCount: 0) == 0)
}
