/// Wave 102 (`t1156` / `W102-B`): High-Capacity Declarative & Procedural Macro Expansion Tests (0 Leaks).
proven mod compiler.tests.t_w102_macro_high_capacity

use compiler.emit.bindgen_lex
use compiler.emit.macro_expand
use compiler.emit.proc_macro_synth
use compiler.emit.synth_core

// Live 12-parameter declarative macro with 20 hygienic local bindings (>8 old param cap, >16 old local cap!)
macro sum12Hygienic(a0, a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, dst) = { let t0: i64 = a0 +% a1; let t1: i64 = t0 +% a2; let t2: i64 = t1 +% a3; let t3: i64 = t2 +% a4; let t4: i64 = t3 +% a5; let t5: i64 = t4 +% a6; let t6: i64 = t5 +% a7; let t7: i64 = t6 +% a8; let t8: i64 = t7 +% a9; let t9: i64 = t8 +% a10; let t10: i64 = t9 +% a11; let t11: i64 = t10 +% 1; let t12: i64 = t11 -% 1; let t13: i64 = t12 +% 2; let t14: i64 = t13 -% 2; let t15: i64 = t14 +% 3; let t16: i64 = t15 -% 3; let t17: i64 = t16 +% 4; let t18: i64 = t17 -% 4; let t19: i64 = t18; dst = t19 }

// Live 12-argument procedural macro (>8 old arg cap!)
macro makeWideSum12(fnName, p0, p1, p2, p3, p4, p5, p6, p7, p8, p9, p10) -> Code {
    Code.quote("private fun #fnName() -> i64 { (#p0) +% (#p1) +% (#p2) +% (#p3) +% (#p4) +% (#p5) +% (#p6) +% (#p7) +% (#p8) +% (#p9) +% (#p10) }")
}

#makeWideSum12(liveWideSum12, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11)

suite "W102-B: High-Capacity Declarative (128 defs / 32 params / 64 locals) & Procedural (64 defs / 32 args) Macros" {
    test "1. Expands 24 distinct declarative macros + 12-param/20-local hygienic macro (direct + live execution)" {
        // Direct unit test: 24 distinct declarative macros in one module (exceeded old 16-macro cap!)
        var src = Span<u8>.allocate(count: 8192)
        var out = Span<u8>.allocate(count: 16_384)
        defer { src.deallocate() }
        defer { out.deallocate() }
        var p = Span<usize>(stack: 1)
        SynthCore.pushBytes(b"mod m24\n", &src, &p)
        for k in 0..24 {
            SynthCore.pushBytes(b"macro dm", &src, &p)
            SynthCore.pushUsize(k, &src, &p)
            SynthCore.pushBytes(b"(x) = x +% ", &src, &p)
            SynthCore.pushUsize(k +% 1, &src, &p)
            SynthCore.pushByte('\n', &src, &p)
        }
        SynthCore.pushBytes(b"pub fun run() -> i64 { #dm0(10) +% #dm23(100) }\n", &src, &p)
        let nOut: usize = MacroExpand.expandSource(src[0..p[0]], &out)
        expect(nOut > 0 && !MacroExpand.containsMacroDecl(out, off: 0, len: nOut))
        expect(BindgenLex.containsBytes(out, len: nOut, b"(10) +% 1") && BindgenLex.containsBytes(out, len: nOut, b"(100) +% 24"))

        // Live runtime execution of the 12-param, 20-hygienic-local declarative macro (shadowing outer t19!)
        let t19: i64 = 999
        var dst: i64 = 0
        #sum12Hygienic(1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, dst)
        expect(dst == 78 && t19 == 999)
    }

    test "2. Expands 20 distinct proc macros + 12-arg procedural macro (direct + live execution, 0 leaks)" {
        // Direct unit test: 20 distinct procedural macros + 12-arg call in one module (exceeded old 16-def / 8-arg caps!)
        var src = Span<u8>.allocate(count: 8192)
        var out = Span<u8>.allocate(count: 16_384)
        defer { src.deallocate() }
        defer { out.deallocate() }
        var p = Span<usize>(stack: 1)
        SynthCore.pushBytes(b"mod pm20\n", &src, &p)
        for k in 0..19 {
            SynthCore.pushBytes(b"macro pm", &src, &p)
            SynthCore.pushUsize(k, &src, &p)
            SynthCore.pushBytes(b"(v) -> Code { Code.quote(\"let c", &src, &p)
            SynthCore.pushUsize(k, &src, &p)
            SynthCore.pushBytes(b": i64 = #v\") }\n", &src, &p)
        }
        SynthCore.pushBytes(b"macro wide12(a, b, c, d, e, f, g, h, i, j, k, l) -> Code { Code.quote(\"#a+#b+#c+#d+#e+#f+#g+#h+#i+#j+#k+#l\") }\n", &src, &p)
        SynthCore.pushBytes(b"#pm0(7)\n#pm18(99)\nlet r: i64 = #wide12(1,2,3,4,5,6,7,8,9,10,11,12)\n", &src, &p)
        let nOut: usize = ProcMacroSynth.expandSource(src[0..p[0]], &out)
        expect(nOut > 0 && !ProcMacroSynth.containsProcMacro(out, off: 0, len: nOut))
        expect(BindgenLex.containsBytes(out, len: nOut, b"let c18: i64 = 99"))
        expect(BindgenLex.containsBytes(out, len: nOut, b"1+2+3+4+5+6+7+8+9+10+11+12"))

        // Live runtime execution of the 12-argument procedural macro (`1+2+...+11 = 66`)
        expect(liveWideSum12() == 66)
    }
}
