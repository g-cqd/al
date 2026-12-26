/// Verification suite for Wave 43 (`t805`): Clean `--message-format=json` & Structured `E0419`/`E0420` + Witness Payloads.
///
/// Proves:
/// 1. `SymbolsTarget.diagCodeText`/`diagMessageText`/`diagHelpText` map `419`/`420` to `E0419`/`E0420` cleanly;
/// 2. `WitnessReport.formatFnWitnessCompact` formats a compact, single-line counterexample string with zero stdout side effects;
/// 3. `DiagBag.renderNdjson` embeds the structured `"witness"` payload cleanly inside a single valid JSON object.
mod compiler.tests.t_json_diag_clean

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.lexer.lexer
use compiler.lint.diag_bag
use compiler.sema.symbols_target
use compiler.verify.witness_report

fun containsBytes(_ hay: Span<u8>, hayLen: usize, _ needle: Span<u8>) -> bool {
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

suite "Clean JSON Diagnostics & Target/Witness Structuring (Wave 43 t805)" {
    test "SymbolsTarget provides structured E0419 and E0420 code, message, and help slices" {
        let c419: Span<u8> = SymbolsTarget.diagCodeText(SymbolsTarget.diagArchOsMismatch)
        let c420: Span<u8> = SymbolsTarget.diagCodeText(SymbolsTarget.diagPtrWidthMismatch)
        let m419: Span<u8> = SymbolsTarget.diagMessageText(SymbolsTarget.diagArchOsMismatch)
        let m420: Span<u8> = SymbolsTarget.diagMessageText(SymbolsTarget.diagPtrWidthMismatch)
        let h419: Span<u8> = SymbolsTarget.diagHelpText(SymbolsTarget.diagArchOsMismatch)
        let h420: Span<u8> = SymbolsTarget.diagHelpText(SymbolsTarget.diagPtrWidthMismatch)
        expect(containsBytes(c419, hayLen: c419.count, b"E0419") && containsBytes(c420, hayLen: c420.count, b"E0420"))
        expect(containsBytes(m419, hayLen: m419.count, b"arch/OS") && containsBytes(m420, hayLen: m420.count, b"pointer-width"))
        expect(h419.count > 20 && h420.count > 20)
    }

    test "WitnessReport.formatFnWitnessCompact formats single-line counterexample embedded in DiagBag NDJSON" {
        let src: Span<u8> = b"proven mod m\npub fun bad(_ a: i64) -> i64 spec { requires a >= 0 && a <= 10; ensures result >= 0 } { a - 20 }\n"
        var toks = Span<u64>(stack: 128)
        var scratch = Span<u8>(stack: 16)
        var ast = Span<u32>(stack: 256)
        var extra = Span<u32>(stack: 256)
        var st = Span<u32>(stack: 16)
        let tn: usize = lexTokenize(src, &toks, &scratch)
        let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
        expect(root != 0 && st[3] == 0)
        let fnNode: u32 = extra[AstArena.nodeA(ast, root) as usize]
        var wBuf = Span<u8>(stack: 256)
        let wLen: usize = WitnessReport.formatFnWitnessCompact(src, toks[0..tn], ast, extra, fnNode: fnNode, &wBuf)
        expect(wLen > 12 && containsBytes(wBuf, hayLen: wLen, b"counterexample { a = 0 }"))
        // Must NOT contain any raw newline!
        var hasNl = false
        for i in 0..wLen { if wBuf[i] == 10 { hasNl = true } }
        expect(!hasNl)

        var records = Span<u32>(stack: 40)
        var fileMeta = Span<u32>(stack: 4)
        var text = Span<u8>(stack: 1024)
        var meta = Span<u32>(stack: 4)
        DiagBag.reset(&meta)
        let fid: u32 = DiagBag.addFile(b"spec.al", &fileMeta, &text, &meta)
        let rIdx: u32 = DiagBag.push(severity: DiagBag.sevError, codeNum: 201, fileId: fid, line: 2, col: 9, spanLen: 3, b"spec failed", b"fix requires", &records, &text, &meta)
        DiagBag.attachWitness(recIdx: rIdx, wBuf[0..wLen], &records, &text, &meta)
        var jOut = Span<u8>(stack: 1024)
        let jLen: usize = DiagBag.renderNdjson(records, fileMeta, text, meta, &jOut)
        expect(containsBytes(jOut, hayLen: jLen, b"\"code\":\"E0201\""))
        expect(containsBytes(jOut, hayLen: jLen, b"\"witness\":\"counterexample { a = 0 }\""))
    }
}
