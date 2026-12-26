/// Verification suite for BSOTA-27 (`t804`): Unified `DiagBag` Structured Diagnostic IR.
///
/// Proves:
/// 1. Empty bag (`0` diagnostics) renders empty Human/NDJSON and clean SARIF 2.1.0 `"results":[]`;
/// 2. Human renderer emits Elm/Rust-grade `error[E0201]`, `file:line:col`, source snippet + `^^^^^^` carets,
///    secondary `note:`, verifier `witness:`, `help:`, and `fix:`;
/// 3. NDJSON renderer emits strict single-line JSON per diagnostic with proper escaping of `"`, `\`, `\n`, `\t`,
///    plus `"related"`, `"witness"`, and `"fix"` (`MachineApplicable`);
/// 4. SARIF 2.1.0 renderer emits valid `"version":"2.1.0"`, `ruleId`, `region`, `relatedLocations`, and warnings (`W0213`).
mod compiler.tests.t_diag_bag

use compiler.lint.diag_bag

fun sliceHas(_ hay: Span<u8>, hayLen: usize, _ needle: Span<u8>) -> bool {
    if needle.count == 0 || needle.count > hayLen || hayLen > hay.count { return false }
    let lim: usize = hayLen -% needle.count +% 1
    for i in 0..lim {
        var ok = true
        for j in 0..needle.count {
            if hay[i +% j] != needle[j] {
                ok = false
                break
            }
        }
        if ok { return true }
    }
    false
}

suite "Unified DiagBag Structured Diagnostic IR (BSOTA-27 t804)" {
    test "empty bag renders zero bytes for human/NDJSON and empty results array for SARIF 2.1.0" {
        var records = Span<u32>(stack: 160)
        var fileMeta = Span<u32>(stack: 16)
        var text = Span<u8>(stack: 512)
        var meta = Span<u32>(stack: 4)
        DiagBag.reset(&meta)
        var out = Span<u8>(stack: 1024)
        let nh: usize = DiagBag.renderHuman(records, fileMeta, text, meta, b"", &out)
        let nj: usize = DiagBag.renderNdjson(records, fileMeta, text, meta, &out)
        let ns: usize = DiagBag.renderSarif(records, fileMeta, text, meta, &out)
        expect(meta[0] == 0 && nh == 0 && nj == 0 && ns > 50)
        expect(sliceHas(out, hayLen: ns, b"{\"version\":\"2.1.0\",\"runs\":[{\"tool\":{\"driver\":{\"name\":\"al\"}},\"results\":[]}]}\n"))
    }

    test "human, NDJSON, and SARIF 2.1.0 render full error with related span, witness, fix-it, and JSON escaping" {
        var records = Span<u32>(stack: 320)
        var fileMeta = Span<u32>(stack: 16)
        var text = Span<u8>(stack: 2048)
        var meta = Span<u32>(stack: 4)
        DiagBag.reset(&meta)
        let f0: u32 = DiagBag.addFile(b"src/math.al", &fileMeta, &text, &meta)
        let f1: u32 = DiagBag.addFile(b"src/spec.al", &fileMeta, &text, &meta)
        let msg: Span<u8> = b"expected \"i64\", found \"Str\"\nline2\t\\esc"
        let r0: u32 = DiagBag.push(
            severity: DiagBag.sevError, codeNum: 201, fileId: f0, line: 2, col: 5, spanLen: 6,
            msg, b"tighten `requires`", &records, &text, &meta
        )
        DiagBag.attachRelated(recIdx: r0, relFileId: f1, relLine: 1, relCol: 9, relLen: 4, b"declared here", &records, &text, &meta)
        DiagBag.attachWitness(recIdx: r0, b"a = 0 => result = -20", &records, &text, &meta)
        DiagBag.attachFix(recIdx: r0, fixLine: 2, fixCol: 5, fixLen: 6, b"a >= 20", &records, &text, &meta)

        let r1: u32 = DiagBag.push(
            severity: DiagBag.sevWarning, codeNum: DiagBag.warnCodeBase +% 213, fileId: f0, line: 3, col: 1, spanLen: 3,
            b"prefer computed property", b"replace with `var`", &records, &text, &meta
        )
        expect(r0 == 0 && r1 == 1 && meta[0] == 2)

        let src: Span<u8> = b"proven mod math\n    ensures result >= 0\nvar x = 1\n"
        var hOut = Span<u8>(stack: 4096)
        let nh: usize = DiagBag.renderHuman(records, fileMeta, text, meta, src, &hOut)
        expect(sliceHas(hOut, hayLen: nh, b"error[E0201]: "))
        expect(sliceHas(hOut, hayLen: nh, b"--> src/math.al:2:5"))
        expect(sliceHas(hOut, hayLen: nh, b"2 |     ensures result >= 0"))
        expect(sliceHas(hOut, hayLen: nh, b"  |     ^^^^^^"))
        expect(sliceHas(hOut, hayLen: nh, b"  = note: src/spec.al:1:9: declared here"))
        expect(sliceHas(hOut, hayLen: nh, b"  = witness: a = 0 => result = -20"))
        expect(sliceHas(hOut, hayLen: nh, b"  = help: tighten `requires`"))
        expect(sliceHas(hOut, hayLen: nh, b"  = fix: a >= 20"))
        expect(sliceHas(hOut, hayLen: nh, b"warning[W0213]: prefer computed property"))

        var jOut = Span<u8>(stack: 4096)
        let nj: usize = DiagBag.renderNdjson(records, fileMeta, text, meta, &jOut)
        // Strict NDJSON: exactly 2 newline-terminated JSON objects (embedded \n must be escaped as \\n!)
        var nlCount: usize = 0
        for i in 0..nj { if jOut[i] == 10 { nlCount +%= 1 } }
        expect(nlCount == 2)
        expect(sliceHas(jOut, hayLen: nj, b"\"code\":\"E0201\""))
        expect(sliceHas(jOut, hayLen: nj, b"expected \\\"i64\\\", found \\\"Str\\\"\\nline2\\t\\\\esc"))
        expect(sliceHas(jOut, hayLen: nj, b"\"witness\":\"a = 0 => result = -20\""))
        expect(sliceHas(jOut, hayLen: nj, b"\"related\":[{\"file\":\"src/spec.al\",\"line\":1,\"column\":9,\"length\":4,\"message\":\"declared here\"}]"))
        expect(sliceHas(jOut, hayLen: nj, b"\"fix\":{\"applicability\":\"MachineApplicable\",\"line\":2,\"column\":5,\"length\":6,\"replacement\":\"a >= 20\"}"))
        expect(sliceHas(jOut, hayLen: nj, b"\"level\":\"warning\",\"code\":\"W0213\""))

        var sOut = Span<u8>(stack: 4096)
        let ns: usize = DiagBag.renderSarif(records, fileMeta, text, meta, &sOut)
        expect(sliceHas(sOut, hayLen: ns, b"\"version\":\"2.1.0\""))
        expect(sliceHas(sOut, hayLen: ns, b"\"ruleId\":\"E0201\""))
        expect(sliceHas(sOut, hayLen: ns, b"\"ruleId\":\"W0213\""))
        expect(sliceHas(sOut, hayLen: ns, b"\"startLine\":2,\"startColumn\":5,\"endColumn\":11"))
        expect(sliceHas(sOut, hayLen: ns, b"\"relatedLocations\":[{\"id\":1"))
    }
}
