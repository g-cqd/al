/// Real In-Browser `al` Compiler, Verifier, Linter, Formatter, Real-Lexer Highlighter & Zero-LLVM `al -> .wasm` JIT (`t867`).
///
/// Compiles the REAL self-hosted `al` compiler front-end + SAT/RUP verifier + linter + formatter + highlighter
/// + pure-`al` `TpdeWasm32Enc` WebAssembly 1.0 binary emitter directly to standalone WebAssembly via
/// `al build --emit=obj -O2 --target wasm32` — ZERO parallel AST interpreter!
proven mod al_playground_wasm

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.emit.expr_sugar_synth
use compiler.emit.llvm_bin
use compiler.lexer.lexer
use compiler.lint.formatter
use compiler.lint.linter
use compiler.sema.symbols
use compiler.tpde.wasm32
use compiler.verify.checker

/// Real compiler-in-WASM entry points (`pg_check_verify`, `pg_lint_source`, `pg_format_source`, `pg_compile_wasm`, `pg_tokenize`).
pub struct PlaygroundWasm {
    private static fun putB(_ b: u8, st: inout Span<usize>, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires st.count >= 2 } {
        if st[0] < out.count { out[st[0]] = b
            st[0] +%= 1 }
    }

    private static fun putS(_ s: Span<u8>, st: inout Span<usize>, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires st.count >= 2 } {
        for i in 0..s.count { PlaygroundWasm.putB(s[i], &st, &out) }
    }

    private static fun putU64(_ valIn: u64, st: inout Span<usize>, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires st.count >= 2 } {
        if valIn == 0 { PlaygroundWasm.putB('0', &st, &out)
            return }
        var buf = Span<u8>(stack: 24)
        var n: usize = 0
        var v: u64 = valIn
        for v != 0 limit 24 { buf[n] = '0' +% ((v % 10) as u8)
            n +%= 1
            v = v / 10 }
        for n > 0 limit 24 { n -%= 1
            PlaygroundWasm.putB(buf[n], &st, &out) }
    }

    private static fun emitLintRule(_ label: Span<u8>, active: bool, st: inout Span<usize>, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires st.count >= 2 } {
        if !active { return }
        if st[1] == 0 { PlaygroundWasm.putS(b", ", &st, &out) }
        PlaygroundWasm.putS(label, &st, &out)
        st[1] = 0
    }

    private static fun emitLintMaskSummary(mask: u64, st: inout Span<usize>, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires st.count >= 2 } {
        if mask == 0 { PlaygroundWasm.putS(b"al lint: 0 violations (all 13 rules pass)\n", &st, &out)
            return }
        PlaygroundWasm.putS(b"al lint: violations [", &st, &out)
        st[1] = 1
        PlaygroundWasm.emitLintRule(b"W0001:file_length", active: (mask & 1) != 0, &st, &out)
        PlaygroundWasm.emitLintRule(b"W0002:line_length", active: (mask & 2) != 0, &st, &out)
        PlaygroundWasm.emitLintRule(b"W0004:parameter_count", active: (mask & 4) != 0, &st, &out)
        PlaygroundWasm.emitLintRule(b"W0008:nesting_depth", active: (mask & 8) != 0, &st, &out)
        PlaygroundWasm.emitLintRule(b"W0016:cyclomatic_complexity", active: (mask & 16) != 0, &st, &out)
        PlaygroundWasm.emitLintRule(b"W0032:naming_convention", active: (mask & 32) != 0, &st, &out)
        PlaygroundWasm.emitLintRule(b"W0064:redundant_type_cast", active: (mask & 64) != 0, &st, &out)
        PlaygroundWasm.emitLintRule(b"W0128:redundant_protocol_derive", active: (mask & 128) != 0, &st, &out)
        PlaygroundWasm.emitLintRule(b"W0211:inline_budget_explosion", active: (mask & 1024) != 0, &st, &out)
        PlaygroundWasm.emitLintRule(b"W0212:prefer_computed_property", active: (mask & 2048) != 0, &st, &out)
        PlaygroundWasm.emitLintRule(b"W0213:write_only_private_field", active: (mask & 4096) != 0, &st, &out)
        PlaygroundWasm.putS(b"] (mask=", &st, &out)
        PlaygroundWasm.putU64(mask, &st, &out)
        PlaygroundWasm.putS(b")\n", &st, &out)
    }

    private static fun countLintBits(mask: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        var m: u64 = mask & 8191
        var c: u32 = 0
        for m != 0 limit 16 { c +%= (m & 1) as u32
            m = m >> 1 }
        c
    }

    private static fun preIndexBuiltinIo(work: inout Span<u64>, symSt: inout Span<u32>) {
        let ioStub: Span<u8> = b"mod _pg_io\npub struct IO { pub static fun println(_ s: Str) {} pub static fun print(_ s: Str) {} }\n"
        var toks = Span<u64>(stack: 64)
        var scr = Span<u8>(stack: 32)
        let tn: usize = lexTokenize(ioStub, &toks, &scr)
        var ast = Span<u32>(stack: 128)
        var extra = Span<u32>(stack: 64)
        var st = Span<u32>(stack: 12)
        let root: u32 = AstModParser.parseModule(ioStub, toks[0..tn], &ast, &extra, &st)
        if st[3] == 0 {
            SemaTable.preRegisterModuleTypes(ioStub, toks[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 1, &work, &symSt)
            let _sc: u32 = SemaTable.indexModule(ioStub, toks[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 1, &work, &symSt)
        }
    }

    private static fun runVerifyPipeline(
        _ src: Span<u8>, _ toks: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        root: u32, work: inout Span<u64>, rep: inout Span<u32>
    ) -> u32 {
        for i in 0..work.count { work[i] = 0 }
        var symSt = Span<u32>(stack: 4)
        PlaygroundWasm.preIndexBuiltinIo(&work, &symSt)
        SemaTable.preRegisterModuleTypes(src, toks, ast, extra, moduleRoot: root, fileIdentifier: 0, &work, &symSt)
        let sc: u32 = SemaTable.indexModule(src, toks, ast, extra, moduleRoot: root, fileIdentifier: 0, &work, &symSt)
        SelfHostCheck.verifyModule2(src, toks, ast, extra, work, symbolCount: sc, moduleRoot: root, &rep)
    }

    /// Compiles, type-checks, and formally verifies `rawSrc` via the REAL `al` compiler & SAT/RUP verifier.
    /// Writes a human-readable report to `out` and returns `(errCount << 16) | outBytes`.
    @export("pg_check_verify")
    pub static fun checkAndVerify(_ rawSrc: Span<u8>, out: inout Span<u8>, work: inout Span<u64>) -> u32 {
        var stOut = Span<usize>(stack: 2)
        var expBuf = Span<u8>(heap: 65_536)
        defer { expBuf.deallocate() }
        let eLen: usize = ExprSugarSynth.expandSource(rawSrc, &expBuf)
        let src: Span<u8> = eLen > 0 ? expBuf[0..eLen] : rawSrc
        var toks = Span<u64>(stack: 2048)
        var scr = Span<u8>(stack: 32)
        let tn: usize = lexTokenize(src, &toks, &scr)
        var ast = Span<u32>(stack: 4096)
        var extra = Span<u32>(stack: 2048)
        var st = Span<u32>(stack: 12)
        let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
        if st[3] != 0 {
            PlaygroundWasm.putS(b"error[E0001]: syntax/parse error near token #", &stOut, &out)
            PlaygroundWasm.putU64((st[3] -% 1) as u64, &stOut, &out)
            PlaygroundWasm.putB('\n', &stOut, &out)
            return (1 << 16) | ((stOut[0] as u32) & 0xFFFF)
        }
        var rep = Span<u32>(stack: 12)
        let errs: u32 = PlaygroundWasm.runVerifyPipeline(src, toks[0..tn], ast, extra, root: root, &work, &rep)
        var rawToks = Span<u64>(stack: 2048)
        let rtn: usize = lexTokenize(rawSrc, &rawToks, &scr)
        let lm: u64 = SelfHostLinter.lintModule(rawSrc, rawToks[0..rtn])
        let nLint: u32 = PlaygroundWasm.countLintBits(lm)
        PlaygroundWasm.putS(errs == 0 ? b"al verify: PASS | " : b"al verify: FAIL | ", &stOut, &out)
        PlaygroundWasm.putU64(rep[0] as u64, &stOut, &out)
        PlaygroundWasm.putS(b" funs, ", &stOut, &out)
        PlaygroundWasm.putU64(rep[1] as u64, &stOut, &out)
        PlaygroundWasm.putS(b" calls, ", &stOut, &out)
        PlaygroundWasm.putU64(rep[4] as u64, &stOut, &out)
        PlaygroundWasm.putS(b" range-checks, ", &stOut, &out)
        PlaygroundWasm.putU64(rep[3] as u64, &stOut, &out)
        PlaygroundWasm.putS(b" RUP-certified proofs, ", &stOut, &out)
        PlaygroundWasm.putU64(errs as u64, &stOut, &out)
        PlaygroundWasm.putS(b" errors, ", &stOut, &out)
        PlaygroundWasm.putU64(nLint as u64, &stOut, &out)
        PlaygroundWasm.putS(b" lint warnings\n", &stOut, &out)
        if errs != 0 { PlaygroundWasm.putS(b"error[E0201]: semantic check or `spec` contract obligation failed\n", &stOut, &out) }
        PlaygroundWasm.emitLintMaskSummary(lm, &stOut, &out)
        ((errs & 0xFFFF) << 16) | ((stOut[0] as u32) & 0xFFFF)
    }

    /// Runs the REAL `SelfHostLinter` (all 13 rules `W0001`–`W0213`) on `src`.
    /// Returns `(violationCount << 16) | outBytes`.
    @export("pg_lint_source")
    pub static fun lintSource(_ src: Span<u8>, out: inout Span<u8>) -> u32 {
        var stOut = Span<usize>(stack: 2)
        var toks = Span<u64>(stack: 2048)
        var scr = Span<u8>(stack: 32)
        let tn: usize = lexTokenize(src, &toks, &scr)
        let lm: u64 = SelfHostLinter.lintModule(src, toks[0..tn])
        let nLint: u32 = PlaygroundWasm.countLintBits(lm)
        PlaygroundWasm.emitLintMaskSummary(lm, &stOut, &out)
        ((nLint & 0xFFFF) << 16) | ((stOut[0] as u32) & 0xFFFF)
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

    /// Compiles `rawSrc` directly into a real, spec-compliant WebAssembly 1.0 `.wasm` binary inside the browser
    /// (WASM compiling `al` -> fresh `.wasm` with ZERO LLVM & ZERO interpreter!), using `work` as scratch!
    /// Writes `.wasm` bytes into `out` and returns the emitted `.wasm` byte count (`0` on error/unsupported op).
    @export("pg_compile_wasm")
    pub static fun compileWasm(_ rawSrc: Span<u8>, out: inout Span<u8>, work: inout Span<u64>) -> usize {
        if work.count < 12_288 { return 0 }
        var expBuf = Span<u8>(heap: 65_536)
        defer { expBuf.deallocate() }
        let eLen: usize = ExprSugarSynth.expandSource(rawSrc, &expBuf)
        let src: Span<u8> = eLen > 0 ? expBuf[0..eLen] : rawSrc
        var toks = Span<u64>(stack: 2048)
        var scr = Span<u8>(stack: 32)
        let tn: usize = lexTokenize(src, &toks, &scr)
        var ast = Span<u32>(stack: 4096)
        var extra = Span<u32>(stack: 2048)
        var st = Span<u32>(stack: 12)
        let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
        if st[3] != 0 { return 0 }
        var syms: Span<u64> = work[0..4096]
        var bin: Span<u64> = work[4096..12_288]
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

test "PlaygroundWasm verifies, formats, lints, tokenizes, and compiles real .wasm bytecode with ZERO interpreter" {
    let prog: Span<u8> = b"proven mod demo\npub fun fact(_ n: i64) -> i64 { if n <= 1 { 1 } else { n *% fact(n -% 1) } }\ntest \"fact(6) == 720\" { expect(fact(6) == 720) }\n"
    var out = Span<u8>(stack: 4096)
    var work = Span<u64>(heap: 40_960)
    let rCheck: u32 = PlaygroundWasm.checkAndVerify(prog, &out, &work)
    expect((rCheck >> 16) == 0 && (rCheck & 0xFFFF) > 20)
    let tokBytes: usize = PlaygroundWasm.tokenizeSource(prog, &out)
    expect(tokBytes >= 64 && (tokBytes % 8) == 0)
    let wasmLen: usize = PlaygroundWasm.compileWasm(prog, &out, &work)
    expect(wasmLen > 60 && out[0] == 0x00 && out[1] == 0x61 && out[2] == 0x73 && out[3] == 0x6D)
    let badSpec: Span<u8> = b"proven mod liar\npub fun f(_ x: i64, max: i64) -> i64 spec { requires max >= 0\n ensures result >= 0 && result <= max } { x }\n"
    let rSpec: u32 = PlaygroundWasm.checkAndVerify(badSpec, &out, &work)
    expect((rSpec >> 16) >= 1)
    work.deallocate()
}
