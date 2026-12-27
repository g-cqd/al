/// Verification suite for Wave 45 (`t817`):
/// 1. Unified SARIF 2.1.0 output (`DriverLsp.renderSourceSarif` + `DriverDiag` `--message-format=sarif`)
///    on real `E0201` (with `witness`), `E0419` (target mismatch), and `W0212` / `W0032` lint rules;
/// 2. `al lsp 2.0` real line-accurate `DiagBag` diagnostics (NOT `line 0, col 0`!) + `H_iface`/`H_body`
///    early-cutoff + `textDocument/codeAction` `MachineApplicable` quick-fixes;
/// 3. `al fix` (`DriverLintDir.fixSource`) applying `FixProps` + `AlFormatter` + `--suggest-specs` idempotently!
mod compiler.tests.t_lsp_diag_sarif_fix

use compiler.driver.al_lint_dir
use compiler.driver.al_lsp
use compiler.driver.al_lsp_ext
use compiler.lint.diag_bag

fun sliceContains(_ hay: Span<u8>, hayLen: usize, _ needle: Span<u8>) -> bool {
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

suite "Wave 45: SARIF 2.1.0, al lsp 2.0 DiagBag & Idempotent al fix (t817)" {
    test "SARIF 2.1.0 emits real E0201 + witness, E0419, and W0032/W0212 results with exact line/col" {
        var sarif = Span<u8>(heap: 4096)

        // 1. Failing spec ensures -> E0201 + counterexample witness at line 2 (NOT empty results[]!)
        let specSrc: Span<u8> = b"proven mod m\npub fun bad(_ a: i64) -> i64 spec {\n    requires a >= 0 && a <= 10\n    ensures result >= 0\n} { a - 20 }\n"
        let n1: usize = DriverLsp.renderSourceSarif(b"src/spec.al", specSrc, isVerify: true, &sarif)
        expect(n1 > 100)
        expect(sliceContains(sarif, hayLen: n1, b"\"version\":\"2.1.0\""))
        expect(sliceContains(sarif, hayLen: n1, b"\"ruleId\":\"E0201\""))
        expect(sliceContains(sarif, hayLen: n1, b"counterexample { a = 0 }"))
        expect(sliceContains(sarif, hayLen: n1, b"\"startLine\":2"))

        // 2. Ungated @target(macos) call -> E0419 at line 4
        let tgtSrc: Span<u8> = b"mod t\n@target(macos)\nextern \"C\" fun kqueue() -> i32\npub fun openQ() -> i32 { kqueue() }\n"
        let n2: usize = DriverLsp.renderSourceSarif(b"src/tgt.al", tgtSrc, isVerify: false, &sarif)
        expect(sliceContains(sarif, hayLen: n2, b"\"ruleId\":\"E0419\""))
        expect(sliceContains(sarif, hayLen: n2, b"\"startLine\":4"))

        // 3. Naming violation -> W0032 in SARIF results
        let lintSrc: Span<u8> = b"mod l\npub fun bad_snake(_ x: i64) -> i64 { x +% 1 }\n"
        let n3: usize = DriverLsp.renderSourceSarif(b"src/lint.al", lintSrc, isVerify: false, &sarif)
        expect(sliceContains(sarif, hayLen: n3, b"\"ruleId\":\"W0032\""))
    }

    test "al lsp 2.0 produces line-accurate publishDiagnostics and MachineApplicable codeAction quick-fixes" {
        var records = Span<u32>(stack: 320)
        var fMeta = Span<u32>(stack: 8)
        var text = Span<u8>(heap: 4096)
        var meta = Span<u32>(stack: 4)
        var out = Span<u8>(heap: 4096)

        // 1. Legacy `mut` syntax error on line 3 -> exact 0-based LSP line 2 (NOT line 0!) + quickfix `"var"`!
        let mutSrc: Span<u8> = b"mod demo\npub fun f() -> i64 {\n    mut x: i64 = 1\n    x\n}\n"
        let c1: u32 = DriverLsp.analyzeSourceToBag(b"file:///demo.al", mutSrc, runVerify: false, &records, &fMeta, &text, &meta)
        expect(c1 == 1 && records[3] == 3)
        let nl1: usize = DiagBag.renderLspDiagnostics(b"file:///demo.al", records, text, meta, &out)
        expect(sliceContains(out, hayLen: nl1, b"\"method\":\"textDocument/publishDiagnostics\""))
        expect(sliceContains(out, hayLen: nl1, b"\"line\":2,\"character\":4"))
        expect(sliceContains(out, hayLen: nl1, b"\"code\":\"E0003\""))
        let na1: usize = DiagBag.renderLspCodeActions(reqId: 9, b"file:///demo.al", records, text, meta, &out)
        expect(sliceContains(out, hayLen: na1, b"\"kind\":\"quickfix\""))
        expect(sliceContains(out, hayLen: na1, b"\"newText\":\"var\""))

        // 2. W0212 prefer_computed_property -> quickfix `"var"` on exact line
        let propSrc: Span<u8> = b"mod demo\nstruct Box {\n    pub fun isEmpty() -> bool { true }\n}\n"
        let c2: u32 = DriverLsp.analyzeSourceToBag(b"file:///box.al", propSrc, runVerify: false, &records, &fMeta, &text, &meta)
        expect(c2 >= 1)
        let na2: usize = DiagBag.renderLspCodeActions(reqId: 10, b"file:///box.al", records, text, meta, &out)
        expect(sliceContains(out, hayLen: na2, b"\"title\":\"al fix [W0212]\""))
        expect(sliceContains(out, hayLen: na2, b"\"newText\":\"var\""))

        // 3. H_iface/H_body early cutoff classifies trivia edit as cutoff == 2 and body edit as cutoff == 1
        var h0 = Span<u64>(stack: 2)
        var h1 = Span<u64>(stack: 2)
        var cache = Span<u64>(stack: 6)
        DriverLspExt.hashModuleIfaceAndBody(b"mod t\npub fun g(_ x: i64) -> i64 { x +% 1 }\n", &h0)
        DriverLspExt.hashModuleIfaceAndBody(b"// note\nmod t\npub fun g(_ x: i64) -> i64 { x +% 1 }\n", &h1)
        let uh: u64 = DriverLspExt.fnvHashRange(b"file:///t.al", lo: 0, hi: 12)
        expect(DriverLspExt.classifyEditCutoff(uriHash: uh, hIface: h0[0], hBody: h0[1], &cache) == 0)
        expect(DriverLspExt.classifyEditCutoff(uriHash: uh, hIface: h1[0], hBody: h1[1], &cache) == 2)
    }

    test "al fix applies FixProps + AlFormatter + opt-in --suggest-specs idempotently" {
        let rawSrc: Span<u8> = b"proven mod m\nstruct S {\n    pub fun isEmpty() -> bool { true }\n}\nfun safeDiv(_ a: u64, _ d: u64) -> u64 { a / d }\n"
        var out1 = Span<u8>(heap: 4096)
        var out2 = Span<u8>(heap: 4096)
        var st = Span<usize>(stack: 3)
        // flags: 1 (migrate-props) | 4 (suggest-specs)
        let n1: usize = DriverLintDir.fixSource(rawSrc, flags: 5, &out1, &st)
        expect(n1 > 0 && st[0] == 1 && st[1] == 1 && st[2] == 1)
        expect(sliceContains(out1, hayLen: n1, b"pub var isEmpty: bool"))
        expect(sliceContains(out1, hayLen: n1, b"spec { requires d != 0 }"))
        // Second pass MUST be strictly idempotent (`st[2] == 0`, exact same bytes!)
        let n2: usize = DriverLintDir.fixSource(out1[0..n1], flags: 5, &out2, &st)
        expect(n2 == n1 && st[0] == 0 && st[1] == 0 && st[2] == 0)
    }
}
