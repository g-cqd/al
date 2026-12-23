/// Pure-`al` Unified REPL Compiler Pipeline (`proven mod`) — Check, Lint, Format, Verify & Run.
proven mod compiler.wasm.repl_core

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.lexer.lexer
use compiler.lint.formatter
use compiler.lint.linter
use compiler.parser.cursor
use compiler.sema.symbols
use compiler.verify.checker
use compiler.verify.comptime_reflect
use compiler.wasm.repl_out
use compiler.wasm.repl_runner

/// Pure-`al` 5-mode browser/REPL dispatcher (`0=Check, 1=Lint, 2=Format, 3=Verify, 4=Run`).
pub struct ReplCore {
    private static fun runCheckOrVerify(_ src: Span<u8>, out: inout Span<u8>, cur: inout Span<usize>, fullVerify: bool) -> u32 {
        var stripped = Span<u8>(heap: src.count +% 64)
        var errLine = Span<u32>(stack: 1)
        let sLen: usize = ComptimeReflect.evaluateAndStrip(src, &stripped, &errLine)
        if errLine[0] != 0 {
            ReplOut.putBytes(b"al-comptime: #assert failed at line ", &out, &cur)
            ReplOut.putU64(errLine[0] as u64, &out, &cur)
            ReplOut.putByte(10, &out, &cur)
            return 1
        }
        let work: Span<u8> = stripped[0..sLen]
        let tCap: usize = (sLen / 2) +% 1024
        var toks = Span<u64>(heap: tCap)
        var scratch = Span<u8>(heap: sLen +% 256)
        let tn: usize = al_lex_tokenize(work, &toks, &scratch)
        if tn == 0 {
            ReplOut.putBytes(b"al-check: empty or unlexable source\n", &out, &cur)
            return 1
        }
        var ast = Span<u32>(heap: tCap *% 4)
        var extra = Span<u32>(heap: tCap *% 2)
        var st = Span<u32>(stack: 8)
        st[1] = 1
        let root: u32 = AstModParser.parseModule(work, toks[0..tn], &ast, &extra, &st)
        if st[3] != 0 || root == 0 {
            ReplOut.putBytes(b"al-parse: syntax error", &out, &cur)
            if (st[0] as usize) < tn {
                ReplOut.putBytes(b" near line ", &out, &cur)
                ReplOut.putU64(ReplOut.lineAt(work, offset: tokenOffset(toks[st[0] as usize])), &out, &cur)
            }
            ReplOut.putByte(10, &out, &cur)
            return 1
        }
        var syms = Span<u64>(heap: 4096)
        var symSt = Span<u32>(stack: 4)
        SemaTable.preRegisterModuleTypes(work, toks[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
        let _ = SemaTable.indexModule(work, toks[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
        var rep = Span<u32>(stack: 8)
        let errs: u32 = fullVerify
            ? SelfHostCheck.verifyModule2(work, toks[0..tn], ast, extra, syms, symbolCount: symSt[0], moduleRoot: root, &rep)
            : SelfHostCheck.checkModule(work, toks[0..tn], ast, extra, syms, symbolCount: symSt[0], moduleRoot: root, &rep)
        ReplOut.putBytes(fullVerify ? b"al-verify: " : b"al-check: ", &out, &cur)
        ReplOut.putU64(rep[0] as u64, &out, &cur)
        ReplOut.putBytes(b" funs, ", &out, &cur)
        ReplOut.putU64(rep[1] as u64, &out, &cur)
        ReplOut.putBytes(b" calls, ", &out, &cur)
        ReplOut.putU64(rep[4] as u64, &out, &cur)
        ReplOut.putBytes(b" range-checks", &out, &cur)
        if fullVerify {
            ReplOut.putBytes(b", ", &out, &cur)
            ReplOut.putU64(rep[3] as u64, &out, &cur)
            ReplOut.putBytes(b" RUP-certified proofs", &out, &cur)
        }
        ReplOut.putBytes(b", ", &out, &cur)
        ReplOut.putU64(errs as u64, &out, &cur)
        ReplOut.putBytes(b" errors\n", &out, &cur)
        errs
    }

    private static fun runLint(_ src: Span<u8>, out: inout Span<u8>, cur: inout Span<usize>) -> u32 {
        let tCap: usize = (src.count / 2) +% 1024
        var toks = Span<u64>(heap: tCap)
        var scratch = Span<u8>(heap: src.count +% 256)
        let tn: usize = al_lex_tokenize(src, &toks, &scratch)
        let mask: u64 = SelfHostLinter.lintModule(src, toks[0..tn])
        ReplOut.putLintReport(mask, &out, &cur)
        mask == 0 ? 0 : 1
    }

    private static fun runFormat(_ src: Span<u8>, out: inout Span<u8>, cur: inout Span<usize>) -> u32 {
        var cfg = Span<u32>(stack: 4)
        cfg[0] = 4
        cfg[1] = 100
        let n: usize = AlFormatter.formatSource(src, &out, cfg)
        cur[0] = n <= out.count ? n : out.count
        0
    }

    /// Executes `mode` (`0=Check, 1=Lint, 2=Format, 3=Verify, 4=Run`) on `src`, writing UTF-8 output to `out[0..cur[0]]`.
    pub static fun execute(mode: u32, _ src: Span<u8>, out: inout Span<u8>, cur: inout Span<usize>) -> u32 {
        cur[0] = 0
        switch mode {
            case 0 { ReplCore.runCheckOrVerify(src, &out, &cur, fullVerify: false) }
            case 1 { ReplCore.runLint(src, &out, &cur) }
            case 2 { ReplCore.runFormat(src, &out, &cur) }
            case 3 { ReplCore.runCheckOrVerify(src, &out, &cur, fullVerify: true) }
            case 4 { ReplRunner.runSource(src, &out, &cur) }
            default {
                ReplOut.putBytes(b"al-repl: unknown mode\n", &out, &cur)
                1
            }
        }
    }
}

test "ReplCore executes all 5 modes (Check, Lint, Format, Verify with reflect.*, and Run)" {
    let prog: Span<u8> = b"proven mod demo\npub struct P { pub let x: u64 }\n#assert(reflect.sizeOf(P) == 8)\npub fun clamp(_ v: i64, max: i64) -> i64 spec { requires max >= 0 ensures result <= max } { v > max ? max : (v < 0 ? 0 : v) }\ntest \"clamp\" { expect(clamp(150, max: 100) == 100) }\n"
    var out = Span<u8>(heap: 4096)
    var cur = Span<usize>(stack: 1)
    expect(ReplCore.execute(mode: 0, prog, &out, &cur) == 0 && cur[0] > 0)
    expect(ReplCore.execute(mode: 1, prog, &out, &cur) == 0 && cur[0] > 0)
    expect(ReplCore.execute(mode: 2, prog, &out, &cur) == 0 && cur[0] > 0)
    expect(ReplCore.execute(mode: 3, prog, &out, &cur) == 0 && cur[0] > 0)
    expect(ReplCore.execute(mode: 4, prog, &out, &cur) == 0 && cur[0] > 0)

    let bad: Span<u8> = b"proven mod bad\n@budget(maxHeapAllocs: 0)\npub fun sneaky() -> usize { var s = Span<u8>(capacity: 64)\n s.count }\n"
    expect(ReplCore.execute(mode: 3, bad, &out, &cur) != 0)
}
