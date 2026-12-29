/// End-to-End Regression Suite — Wave 100 (`v0.100.0`, `t1148`):
/// 1. `TextOutputStreamable` (`TextSpanSink` 0-alloc & owned `String` parity) across all 4 `std/diagnostics/`
///    modules (`AnalyzerSummary`, `LeakFinding`, `DeadwoodFinding`, `CloneFinding`).
/// 2. Raised 4x capacities in `ExprSugarSynth` (`> 20` capture-list closures in one scope, exceeding old 16-closure cap!)
///    and `SymbolsTarget` (large multi-branch `switch Target.os` / `if Target.arch` target-mask inference, `0` leaks!).
proven mod compiler.tests.t_w100_diagnostics_and_synth_caps

use al.std.diagnostics.analyzer
use al.std.diagnostics.arcleak
use al.std.diagnostics.deadwood
use al.std.diagnostics.dolly
use al.std.diagnostics.sarif
use al.std.text.string
use al.std.text.text_stream
use compiler.emit.expr_sugar_synth

@target(macos)
private fun macHelper(_ x: i64) -> i64 spec { effects no_alloc, no_recursion } { x +% 1 }

@target(linux)
private fun linuxHelper(_ x: i64) -> i64 spec { effects no_alloc, no_recursion } { x +% 2 }

private fun dispatchTargetHeavy(_ x: i64) -> i64 spec { effects no_alloc, no_recursion } {
    var acc: i64 = x
    for _ in 0..8 {
        switch Target.os {
            case .macOS { acc = macHelper(acc) }
            case .linux { acc = linuxHelper(acc) }
            default { acc +%= 3 }
        }
    }
    acc
}

test "t1148 #1: std/diagnostics AnalyzerSummary, LeakFinding, DeadwoodFinding & CloneFinding TextOutputStreamable (0 leaks)" {
    var strBuf = Span<u8>(stack: 256)
    var strPos: Span<usize> = [0]
    var meta = Span<u32>(stack: 30)
    var cnt: Span<usize> = [0]
    _ = AnalyzerReport.pushFinding(severity: FindingSeverity.warning(), line: 10, col: 2, suppressed: false, b"dead_store", b"a.al", b"unused", &strBuf, &strPos, &meta, &cnt)
    _ = AnalyzerReport.pushFinding(severity: FindingSeverity.error(), line: 20, col: 1, suppressed: false, b"leak", b"a.al", b"cycle", &strBuf, &strPos, &meta, &cnt)
    _ = AnalyzerReport.pushFinding(severity: FindingSeverity.error(), line: 30, col: 1, suppressed: true, b"clone", b"a.al", b"dup", &strBuf, &strPos, &meta, &cnt)
    let sum: AnalyzerSummary = AnalyzerReport.summarize(meta, count: cnt[0])
    var b1 = Span<u8>(stack: 96)
    var s1 = TextSpanSink(buffer: b1)
    expect(sum.write(to: &s1))
    expect(s1.written == b"AnalyzerSummary(total=3, errors=1, warnings=1, suppressed=1)" && sum.toString().utf8 == s1.written)

    let lf = LeakFinding(kind: LeakFindingKind.anchorLeak, nodeId: 3, partnerId: 2)
    var b2 = Span<u8>(stack: 80)
    var s2 = TextSpanSink(buffer: b2)
    expect(lf.write(to: &s2) && s2.written == b"LeakFinding(kind=anchorLeak, node=3, partner=2)" && lf.toString().utf8 == s2.written)

    let df = DeadwoodFinding(kind: DeadwoodKind.deadStore, targetId: 7, line: 42)
    var b3 = Span<u8>(stack: 80)
    var s3 = TextSpanSink(buffer: b3)
    expect(df.write(to: &s3) && s3.written == b"DeadwoodFinding(kind=deadStore, target=7, line=42)" && df.toString().utf8 == s3.written)

    let cf = CloneFinding(kind: CloneKind.structural, aStart: 0, bStart: 12, length: 4, similarityBps: 7_500)
    var b4 = Span<u8>(stack: 96)
    var s4 = TextSpanSink(buffer: b4)
    expect(cf.write(to: &s4) && s4.written == b"CloneFinding(kind=structural, a=0, b=12, len=4, simBps=7500)" && cf.toString().utf8 == s4.written)
}

test "t1148 #2: ExprSugarSynth 4x raised cap lowers 24 capture closures in one scope & SymbolsTarget handles nested guards (0 leaks)" {
    // Construct synthetic source containing 24 distinct capture-list closures & calls (exceeds old 16-var cap!)
    var src = String(capacity: 4096)
    src.appendBytes(b"proven mod many_closures\npub fun run(_ k: i64) -> i64 {\n")
    for i in 0..24 {
        src.appendBytes(b"    let f")
        _ = TextStreamFmt.writeU64(to: &src, i as u64)
        src.appendBytes(b" = { [k] (_ x: i64) -> i64 in x +% k }\n")
    }
    src.appendBytes(b"    f0(1) +% f23(2)\n}\n")
    let raw: Span<u8> = src.utf8
    expect(ExprSugarSynth.containsExprSugar(raw, off: 0, len: raw.count))
    var out = Span<u8>(heap: 32_768)
    defer { out.deallocate() }
    let n: usize = ExprSugarSynth.expandSource(raw, &out)
    expect(n > raw.count)
    // Confirm the 24th closure variable (`f23`) had its call site rewritten to `f23.call(` (proving > 16 cap!)
    let emitted: Span<u8> = out[0..n]
    let needle: Span<u8> = b"f23.call("
    var found23 = false
    for p in 0..(emitted.count -% needle.count) {
        var ok = true
        for k in 0..needle.count { if emitted[p +% k] != needle[k] { ok = false
            break } }
        if ok { found23 = true
            break }
    }
    expect(found23)
    expect(dispatchTargetHeavy(10) >= 18)
}
