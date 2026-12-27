/// Real In-Browser `al` Compiler, Verifier, Linter, Formatter, AST Evaluator & Zero-LLVM `al -> .wasm` Emitter (`t828`).
///
/// Compiles the REAL self-hosted `al` compiler front-end + verifier + linter + formatter + AST interpreter
/// + pure-`al` `TpdeWasm32Enc` WebAssembly 1.0 binary emitter directly to standalone WebAssembly via
/// `al build-obj -O2 --target wasm32 --auto`.
proven mod al_playground_wasm

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.emit.llvm_bin
use compiler.lexer.lexer
use compiler.lint.formatter
use compiler.lint.linter
use compiler.sema.symbols
use compiler.tpde.wasm32
use compiler.verify.checker

/// Real compiler-in-WASM entry points (`pg_check_verify`, `pg_lint_source`, `pg_format_source`, `pg_run_source`, `pg_compile_wasm`, `pg_tokenize`).
pub struct PlaygroundWasm {
    private static fun emitLintRule(_ label: Span<u8>, active: bool, env: inout Span<i64>, out: inout Span<u8>)
    spec { effects no_alloc; requires env.count >= 528 } {
        if !active { return }
        if env[522] == 0 { PlaygroundEvalOps.putS(b", ", &env, &out) }
        PlaygroundEvalOps.putS(label, &env, &out)
        env[522] = 0
    }

    private static fun emitLintMaskSummary(mask: u64, env: inout Span<i64>, out: inout Span<u8>)
    spec { effects no_alloc; requires env.count >= 528 } {
        if mask == 0 {
            PlaygroundEvalOps.putS(b"al lint: 0 violations (all 13 rules pass)\n", &env, &out)
            return
        }
        PlaygroundEvalOps.putS(b"al lint: violations [", &env, &out)
        env[522] = 1
        PlaygroundWasm.emitLintRule(b"W0001:file_length", active: (mask & 1) != 0, &env, &out)
        PlaygroundWasm.emitLintRule(b"W0002:line_length", active: (mask & 2) != 0, &env, &out)
        PlaygroundWasm.emitLintRule(b"W0004:parameter_count", active: (mask & 4) != 0, &env, &out)
        PlaygroundWasm.emitLintRule(b"W0008:nesting_depth", active: (mask & 8) != 0, &env, &out)
        PlaygroundWasm.emitLintRule(b"W0016:cyclomatic_complexity", active: (mask & 16) != 0, &env, &out)
        PlaygroundWasm.emitLintRule(b"W0032:naming_convention", active: (mask & 32) != 0, &env, &out)
        PlaygroundWasm.emitLintRule(b"W0064:redundant_type_cast", active: (mask & 64) != 0, &env, &out)
        PlaygroundWasm.emitLintRule(b"W0128:redundant_protocol_derive", active: (mask & 128) != 0, &env, &out)
        PlaygroundWasm.emitLintRule(b"W0211:inline_budget_explosion", active: (mask & 1024) != 0, &env, &out)
        PlaygroundWasm.emitLintRule(b"W0212:prefer_computed_property", active: (mask & 2048) != 0, &env, &out)
        PlaygroundWasm.emitLintRule(b"W0213:write_only_private_field", active: (mask & 4096) != 0, &env, &out)
        PlaygroundEvalOps.putS(b"] (mask=", &env, &out)
        PlaygroundEvalOps.putI64(val: mask as i64, &env, &out)
        PlaygroundEvalOps.putS(b")\n", &env, &out)
    }

    private static fun countLintBits(mask: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        var m: u64 = mask & 8191
        var c: u32 = 0
        for m != 0 limit 16 {
            c +%= (m & 1) as u32
            m = m >> 1
        }
        c
    }

    private static fun runVerifyPipeline(
        _ src: Span<u8>, _ toks: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        root: u32, work: inout Span<u64>, rep: inout Span<u32>
    ) -> u32 {
        for i in 0..work.count { work[i] = 0 }
        var symSt = Span<u32>(stack: 4)
        let sc: u32 = SemaTable.indexModule(src, toks, ast, extra, moduleRoot: root, fileIdentifier: 0, &work, &symSt)
        SelfHostCheck.verifyModule2(src, toks, ast, extra, work, symbolCount: sc, moduleRoot: root, &rep)
    }

    /// Compiles, type-checks, and formally verifies `src` via the REAL `al` compiler & SAT/RUP verifier.
    /// Writes a human-readable report to `out` and returns `(errCount << 16) | outBytes`.
    @export("pg_check_verify")
    pub static fun checkAndVerify(_ src: Span<u8>, out: inout Span<u8>, work: inout Span<u64>) -> u32 {
        var env = Span<i64>(stack: 528)
        var toks = Span<u64>(stack: 2048)
        var scr = Span<u8>(stack: 32)
        let tn: usize = lexTokenize(src, &toks, &scr)
        var ast = Span<u32>(stack: 4096)
        var extra = Span<u32>(stack: 2048)
        var st = Span<u32>(stack: 12)
        let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
        if st[3] != 0 {
            PlaygroundEvalOps.putS(b"error[E0001]: syntax/parse error near token #", &env, &out)
            PlaygroundEvalOps.putI64(val: (st[3] -% 1) as i64, &env, &out)
            PlaygroundEvalOps.putB('\n', &env, &out)
            return (1 << 16) | ((env[520] as u32) & 0xFFFF)
        }
        var rep = Span<u32>(stack: 12)
        let errs: u32 = PlaygroundWasm.runVerifyPipeline(src, toks[0..tn], ast, extra, root: root, &work, &rep)
        let lm: u64 = SelfHostLinter.lintModule(src, toks[0..tn])
        let nLint: u32 = PlaygroundWasm.countLintBits(lm)
        PlaygroundEvalOps.putS(errs == 0 ? b"al verify: PASS | " : b"al verify: FAIL | ", &env, &out)
        PlaygroundEvalOps.putI64(val: rep[0] as i64, &env, &out)
        PlaygroundEvalOps.putS(b" funs, ", &env, &out)
        PlaygroundEvalOps.putI64(val: rep[1] as i64, &env, &out)
        PlaygroundEvalOps.putS(b" calls, ", &env, &out)
        PlaygroundEvalOps.putI64(val: rep[4] as i64, &env, &out)
        PlaygroundEvalOps.putS(b" range-checks, ", &env, &out)
        PlaygroundEvalOps.putI64(val: rep[3] as i64, &env, &out)
        PlaygroundEvalOps.putS(b" RUP-certified proofs, ", &env, &out)
        PlaygroundEvalOps.putI64(val: errs as i64, &env, &out)
        PlaygroundEvalOps.putS(b" errors, ", &env, &out)
        PlaygroundEvalOps.putI64(val: nLint as i64, &env, &out)
        PlaygroundEvalOps.putS(b" lint warnings\n", &env, &out)
        if errs != 0 {
            PlaygroundEvalOps.putS(b"error[E0201]: semantic check or `spec` contract obligation failed\n", &env, &out)
        }
        PlaygroundWasm.emitLintMaskSummary(lm, &env, &out)
        ((errs & 0xFFFF) << 16) | ((env[520] as u32) & 0xFFFF)
    }

    /// Runs the REAL `SelfHostLinter` (all 13 rules `W0001`–`W0213`) on `src`.
    /// Returns `(violationCount << 16) | outBytes`.
    @export("pg_lint_source")
    pub static fun lintSource(_ src: Span<u8>, out: inout Span<u8>) -> u32 {
        var env = Span<i64>(stack: 528)
        var toks = Span<u64>(stack: 2048)
        var scr = Span<u8>(stack: 32)
        let tn: usize = lexTokenize(src, &toks, &scr)
        let lm: u64 = SelfHostLinter.lintModule(src, toks[0..tn])
        let nLint: u32 = PlaygroundWasm.countLintBits(lm)
        PlaygroundWasm.emitLintMaskSummary(lm, &env, &out)
        ((nLint & 0xFFFF) << 16) | ((env[520] as u32) & 0xFFFF)
    }

    /// Formats `src` using the REAL `AlFormatter` compiler module (canonical 4-space config). Returns written byte count.
    @export("pg_format_source")
    pub static fun formatSource(_ src: Span<u8>, out: inout Span<u8>) -> u32 {
        var cfg = Span<u32>(stack: 16)
        cfg[0] = 4
        cfg[1] = 120
        cfg[2] = 1
        cfg[3] = 500
        cfg[4] = 80
        cfg[5] = 300
        cfg[6] = 12
        cfg[7] = 4
        cfg[8] = 6
        cfg[9] = 8191
        AlFormatter.formatSource(src, &out, cfg) as u32
    }

    /// Parses, type-checks, verifies, and dynamically EXECUTES arbitrary user `al` code (`test "..."` + `main()`).
    /// Returns `(totalFails << 16) | outBytes`.
    @export("pg_run_source")
    pub static fun runSource(_ src: Span<u8>, out: inout Span<u8>, work: inout Span<u64>) -> u32 {
        var env = Span<i64>(stack: 528)
        var toks = Span<u64>(stack: 2048)
        var scr = Span<u8>(stack: 32)
        let tn: usize = lexTokenize(src, &toks, &scr)
        var ast = Span<u32>(stack: 4096)
        var extra = Span<u32>(stack: 2048)
        var st = Span<u32>(stack: 12)
        let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
        if st[3] != 0 {
            PlaygroundEvalOps.putS(b"error[E0001]: syntax/parse error near token #", &env, &out)
            PlaygroundEvalOps.putI64(val: (st[3] -% 1) as i64, &env, &out)
            PlaygroundEvalOps.putB('\n', &env, &out)
            return (1 << 16) | ((env[520] as u32) & 0xFFFF)
        }
        var rep = Span<u32>(stack: 12)
        let verifyErrs: u32 = PlaygroundWasm.runVerifyPipeline(src, toks[0..tn], ast, extra, root: root, &work, &rep)
        if verifyErrs != 0 {
            PlaygroundEvalOps.putS(b"error[E0201]: check/verify failed (", &env, &out)
            PlaygroundEvalOps.putI64(val: verifyErrs as i64, &env, &out)
            PlaygroundEvalOps.putS(b" error(s)) — fix contract or type errors before running\n", &env, &out)
            return ((verifyErrs & 0xFFFF) << 16) | ((env[520] as u32) & 0xFFFF)
        }
        PlaygroundEvalCls.hydrateClosures(src, toks[0..tn], &ast, &extra, &st)
        var summary = Span<u32>(stack: 5)
        PlaygroundEval.runModule(src, toks[0..tn], ast, extra, root: root, &out, &summary)
        env[520] = summary[4] as i64
        let totTests: u32 = summary[0] +% summary[1]
        if totTests > 0 {
            PlaygroundEvalOps.putS(b"al test: ", &env, &out)
            PlaygroundEvalOps.putI64(val: summary[0] as i64, &env, &out)
            PlaygroundEvalOps.putB('/', &env, &out)
            PlaygroundEvalOps.putI64(val: totTests as i64, &env, &out)
            PlaygroundEvalOps.putS(b" (", &env, &out)
            PlaygroundEvalOps.putI64(val: rep[3] as i64, &env, &out)
            PlaygroundEvalOps.putS(b" RUP proofs)\n", &env, &out)
        } else if summary[2] == 0 {
            PlaygroundEvalOps.putS(b"(compiled & verified cleanly; add `test \"...\" { ... }` or `fun main() -> i32` to run)\n", &env, &out)
        }
        ((summary[1] & 0xFFFF) << 16) | ((env[520] as u32) & 0xFFFF)
    }
    /// Compiles pure `al` source text directly into a real, spec-compliant WebAssembly 1.0 `.wasm` binary
    /// inside the browser (WASM compiling `al` -> fresh `.wasm` with ZERO LLVM!), using `work` as scratch!
    /// Writes `.wasm` bytes into `out` and returns the emitted `.wasm` byte count (`0` on error/unsupported op).
    @export("pg_compile_wasm")
    pub static fun compileWasm(_ src: Span<u8>, out: inout Span<u8>, work: inout Span<u64>) -> usize {
        if work.count < 8192 { return 0 }
        var toks = Span<u64>(stack: 2048)
        var scr = Span<u8>(stack: 32)
        let tn: usize = lexTokenize(src, &toks, &scr)
        var ast = Span<u32>(stack: 4096)
        var extra = Span<u32>(stack: 2048)
        var st = Span<u32>(stack: 12)
        let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
        if st[3] != 0 { return 0 }
        var syms: Span<u64> = work[0..4096]
        var bin: Span<u64> = work[4096..8192]
        for i in 0..4096 { syms[i] = 0 }
        var symSt = Span<u32>(stack: 4)
        SemaTable.preRegisterModuleTypes(src, toks[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
        let sc: u32 = SemaTable.indexModule(src, toks[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
        var bcur = Span<u32>(stack: 16)
        bcur[7] = 1
        let wCnt: usize = LlvmBinEmit.emitModuleBinary(src, toks[0..tn], ast, extra, syms, symbolCount: sc, moduleRoot: root, &bin, &bcur)
        wCnt > 0 ? TpdeWasm32Enc.emitBinStream(src, toks[0..tn], bin, wCnt: wCnt, &out) : 0
    }

    /// Tokenizes `src` using `al`'s real `lexTokenize` + comment/interpolation scanner into packed 8-byte
    /// syntax-highlight spans `[offset: u32 LE][len: u24 LE | classId: u8]` (`0` on oversized input).
    @export("pg_tokenize")
    pub static fun tokenizeSource(_ src: Span<u8>, out: inout Span<u8>) -> usize {
        if src.count > 1_000_000_000 { return 0 }
        PlaygroundHighlight.tokenize(src, &out)
    }
}

test "PlaygroundWasm compiles, verifies, formats, lints, runs, tokenizes, and emits real .wasm bytecode" {
    let prog: Span<u8> = b"proven mod demo\npub fun fact(_ n: i64) -> i64 { if n <= 1 { 1 } else { n *% fact(n -% 1) } }\ntest \"fact(6) == 720\" { expect(fact(6) == 720) }\n"
    var out = Span<u8>(stack: 4096)
    var work = Span<u64>(heap: 40_960)
    let rCheck: u32 = PlaygroundWasm.checkAndVerify(prog, &out, &work)
    expect((rCheck >> 16) == 0 && (rCheck & 0xFFFF) > 20)
    let rRun: u32 = PlaygroundWasm.runSource(prog, &out, &work)
    expect((rRun >> 16) == 0 && (rRun & 0xFFFF) > 20)
    let tokBytes: usize = PlaygroundWasm.tokenizeSource(prog, &out)
    expect(tokBytes >= 64 && (tokBytes % 8) == 0)
    let wasmLen: usize = PlaygroundWasm.compileWasm(prog, &out, &work)
    expect(wasmLen > 60 && out[0] == 0x00 && out[1] == 0x61 && out[2] == 0x73 && out[3] == 0x6D)
    let badTest: Span<u8> = b"proven mod bad\ntest \"fails\" { expect(2 +% 2 == 5) }\n"
    let rFail: u32 = PlaygroundWasm.runSource(badTest, &out, &work)
    expect((rFail >> 16) == 1)
    let badSpec: Span<u8> = b"proven mod liar\npub fun f(_ x: i64, max: i64) -> i64 spec { requires max >= 0\n ensures result >= 0 && result <= max } { x }\n"
    let rSpec: u32 = PlaygroundWasm.checkAndVerify(badSpec, &out, &work)
    expect((rSpec >> 16) >= 1)
    work.deallocate()
}
