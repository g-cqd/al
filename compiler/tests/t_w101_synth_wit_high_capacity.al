/// Wave 101 (`t1153` / `W101-D`): High-Capacity `SynthCore`, `ExprOpSynth`, & `WitComponentEmit` Scan Limits Tests.
proven mod compiler.tests.t_w101_synth_wit_high_capacity

use compiler.emit.bindgen_lex
use compiler.emit.expr_op_synth
use compiler.emit.synth_core
use compiler.emit.wit_component

private fun appendRep(_ ch: u8, count: usize, out: inout Span<u8>, pos: inout Span<usize>) {
    for _ in 0..count { SynthCore.pushByte(ch, &out, &pos) }
}

suite "W101-D: High-Capacity SynthCore, ExprOpSynth, & WitComponentEmit (Zero Silent Truncation, 0 Leaks)" {
    test "1. SynthCore handles >128-char idents, >256-space lines, 20-digit usize, >16 block comments & 40 custom attrs" {
        var buf = Span<u8>.allocate(count: 8192)
        defer { buf.deallocate() }
        var pos = Span<usize>(stack: 1)

        // >300 leading spaces + 200-char identifier
        appendRep(' ', count: 320, &buf, &pos)
        let idStart: usize = pos[0]
        appendRep('x', count: 200, &buf, &pos)
        let idEnd: usize = pos[0]
        appendRep(' ', count: 320, &buf, &pos)
        let trimmed: usize = SynthCore.trimEnd(buf, lo: idStart, hi0: pos[0])
        expect(SynthCore.skipHorizWs(buf, pos0: 0, hi: pos[0]) == 320)
        expect(SynthCore.scanIdentEnd(buf, pos0: idStart, hi: pos[0]) == idEnd && trimmed == idEnd)
        expect(SynthCore.isAtLineStart(buf, idx: idStart, off: 0))

        // Full 64-bit decimal pushUsize (18 digits, exceeded old 12-digit cap!)
        var numBuf = Span<u8>(stack: 32)
        var nPos = Span<usize>(stack: 1)
        SynthCore.pushUsize(123_456_789_012_345_678, &numBuf, &nPos)
        expect(nPos[0] == 18 && numBuf[0..18] == b"123456789012345678")

        // 24 consecutive leading block comments before `@inline` (exceeded old limit 16!)
        pos[0] = 0
        for _ in 0..24 { SynthCore.pushBytes(b"/* c */ ", &buf, &pos) }
        let atPos: usize = pos[0]
        SynthCore.pushBytes(b"@inline", &buf, &pos)
        expect(SynthCore.skipLeadingBlockComments(buf, pos0: 0, hi: pos[0]) == atPos)

        // 40 distinct @propertyWrapper structs in one module (exceeded old stack: 32 cap!)
        pos[0] = 0
        SynthCore.pushBytes(b"mod big_attrs\n", &buf, &pos)
        for k in 0..40 {
            SynthCore.pushBytes(b"@propertyWrapper\npub struct Wrap", &buf, &pos)
            SynthCore.pushUsize(k, &buf, &pos)
            SynthCore.pushBytes(b" { pub var wrappedValue: i64 }\n@Wrap", &buf, &pos)
            SynthCore.pushUsize(k, &buf, &pos)
            SynthCore.pushBytes(b"\npub var v", &buf, &pos)
            SynthCore.pushUsize(k, &buf, &pos)
            SynthCore.pushBytes(b": i64 = 0\n", &buf, &pos)
        }
        expect(SynthCore.validateAttributes(buf[0..pos[0]]) == 0)
    }

    test "2. ExprOpSynth expands deeply indented (>64-space) bare-op & trailing-closure lines and WitComponentEmit emits wide 40-param/40-fn WIT" {
        // ExprOpSynth with 80-space indentation & 80-space operator padding (exceeded old limit 32!)
        var opSrc = Span<u8>.allocate(count: 4096)
        defer { opSrc.deallocate() }
        var p = Span<usize>(stack: 1)
        SynthCore.pushBytes(b"mod wide_op\npub fun run() -> i64 {\n", &opSrc, &p)
        appendRep(' ', count: 80, &opSrc, &p)
        SynthCore.pushBytes(b"let y: i64 = xs.iter().filter", &opSrc, &p)
        appendRep(' ', count: 64, &opSrc, &p)
        SynthCore.pushBytes(b"{ $0 > 0 }.fold(0,", &opSrc, &p)
        appendRep(' ', count: 64, &opSrc, &p)
        SynthCore.pushBytes(b"+)\n    y\n}\n", &opSrc, &p)
        expect(ExprOpSynth.containsOpOrTrailingSugar(opSrc, off: 0, len: p[0]))
        var opOut = Span<u8>.allocate(count: 8192)
        defer { opOut.deallocate() }
        let outN: usize = ExprOpSynth.expandSource(opSrc[0..p[0]], &opOut)
        expect(outN > p[0] && BindgenLex.containsBytes(opOut, len: outN, b"__al_op_1"))

        // WitComponentEmit: 40 exported functions including a 40-parameter function (exceeded old limit 32!)
        var witSrc = Span<u8>.allocate(count: 16_384)
        defer { witSrc.deallocate() }
        var wp = Span<usize>(stack: 1)
        SynthCore.pushBytes(b"proven mod wide_component\n@export(\"wit\")\npub fun wideSum(", &witSrc, &wp)
        for k in 0..40 {
            if k > 0 { SynthCore.pushBytes(b", ", &witSrc, &wp) }
            SynthCore.pushBytes(b"_ arg", &witSrc, &wp)
            SynthCore.pushUsize(k, &witSrc, &wp)
            SynthCore.pushBytes(b": u32", &witSrc, &wp)
        }
        SynthCore.pushBytes(b") -> u32 { 0 }\n", &witSrc, &wp)
        for f in 0..39 {
            SynthCore.pushBytes(b"@export(\"wit\")\npub fun fnNum", &witSrc, &wp)
            SynthCore.pushUsize(f, &witSrc, &wp)
            SynthCore.pushBytes(b"(_ x: u32) -> u32 { x }\n", &witSrc, &wp)
        }
        var witOut = Span<u8>.allocate(count: 16_384)
        defer { witOut.deallocate() }
        var wOutPos = Span<usize>(stack: 1)
        let nExp: u32 = WitComponentEmit.emitWitPackage(witSrc[0..wp[0]], &witOut, &wOutPos)
        expect(nExp == 40 && BindgenLex.containsBytes(witOut, len: wOutPos[0], b"arg39: u32") && BindgenLex.containsBytes(witOut, len: wOutPos[0], b"fn-num38: func(x: u32) -> u32;"))
    }
}
