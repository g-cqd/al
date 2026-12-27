/// Thin Zero-Drift WebAssembly Export Shim for the In-Browser `al` Compiler & Verifier Playground (`BSOTA-46 W61-3`).
///
/// Delegates 100% of expansion (all 15 synthesizers), lexing, parsing, semantic checking, SAT/RUP formal verification,
/// 14-rule linting (`W0001`–`W0214`), canonical formatting, and `TpdeWasm32` codegen directly to the shared
/// `compiler.driver.al_frontend.DriverFrontend` SSoT — ZERO duplicated pipeline, lint, or diagnostic logic!
proven mod al_playground_wasm

use compiler.driver.al_frontend

/// Thin browser WASM export table (`pg_check_verify`, `pg_lint_source`, `pg_format_source`, `pg_compile_wasm`, `pg_expand_hir`, `pg_tokenize`, `pg_vfs_lookup`).
pub struct PlaygroundWasm {
    /// Expands, type-checks, formally verifies, and lints `rawSrc` via shared `DriverFrontend`.
    /// Returns `(errCount << 16) | outBytes`.
    @export("pg_check_verify")
    pub static fun checkAndVerify(_ rawSrc: Span<u8>, out: inout Span<u8>, work: inout Span<u64>) -> u32 {
        DriverFrontend.checkVerifyReport(rawSrc, &out, &work)
    }

    /// Runs the canonical 14-rule `SelfHostLinter` (`ruleMask = 16383`, `W0001`–`W0214`) via `DriverFrontend`.
    /// Returns `(violationCount << 16) | outBytes`.
    @export("pg_lint_source")
    pub static fun lintSource(_ src: Span<u8>, out: inout Span<u8>) -> u32 {
        DriverFrontend.lintAndFormatSummary(src, &out)
    }

    /// Formats `src` via canonical `AlFormatter` using `DriverFrontend.defaultLintMask` (`16383`).
    @export("pg_format_source")
    pub static fun formatSource(_ src: Span<u8>, out: inout Span<u8>) -> u32 {
        DriverFrontend.formatCanonical(src, &out)
    }

    /// Compiles `rawSrc` directly to a standalone WebAssembly 1.0 `.wasm` binary via shared `DriverFrontend` + `TpdeWasm32Enc`.
    @export("pg_compile_wasm")
    pub static fun compileWasm(_ rawSrc: Span<u8>, out: inout Span<u8>, work: inout Span<u64>) -> usize {
        DriverFrontend.compileSingleToWasm(rawSrc, &out, &work)
    }

    /// Lowers & verifies `rawSrc` to canonical typed `HirPretty` text via shared `DriverFrontend` (`0` on error).
    @export("pg_expand_hir")
    pub static fun expandHir(_ rawSrc: Span<u8>, out: inout Span<u8>) -> usize {
        DriverFrontend.expandHirPretty(rawSrc, &out)
    }

    /// Tokenizes `src` using `al`'s real `lexTokenize` into packed 8-byte syntax-highlight spans.
    @export("pg_tokenize")
    pub static fun tokenizeSource(_ src: Span<u8>, out: inout Span<u8>) -> usize {
        if src.count > 1_000_000_000 { return 0 }
        PlaygroundHighlight.tokenize(src, &out)
    }

    /// Looks up a pure zero-OS virtual stdlib module (`al.std.*`) in `AlVfs` and copies its bytes into `out`.
    @export("pg_vfs_lookup")
    pub static fun vfsLookup(_ modPath: Span<u8>, out: inout Span<u8>) -> usize {
        let src: Span<u8> = AlVfs.lookup(modPath)
        let n: usize = src.count < out.count ? src.count : out.count
        for i in 0..n { out[i] = src[i] }
        n
    }
}

test "PlaygroundWasm thin shim delegates to DriverFrontend SSoT + AlVfs with ZERO drift" {
    let prog: Span<u8> = b"proven mod demo\npub fun fact(_ n: i64) -> i64 { if n <= 1 { 1 } else { n *% fact(n -% 1) } }\ntest \"fact(6) == 720\" { expect(fact(6) == 720) }\n"
    var out = Span<u8>(stack: 4096)
    var work = Span<u64>(heap: 40_960)
    defer { work.deallocate() }
    let rCheck: u32 = PlaygroundWasm.checkAndVerify(prog, &out, &work)
    expect((rCheck >> 16) == 0 && (rCheck & 0xFFFF) > 20)
    let tokBytes: usize = PlaygroundWasm.tokenizeSource(prog, &out)
    expect(tokBytes >= 64 && (tokBytes % 8) == 0)
    let wasmLen: usize = PlaygroundWasm.compileWasm(prog, &out, &work)
    expect(wasmLen > 60 && out[0] == 0x00 && out[1] == 0x61 && out[2] == 0x73 && out[3] == 0x6D)
    let badSpec: Span<u8> = b"proven mod liar\npub fun f(_ x: i64, max: i64) -> i64 spec { requires max >= 0\n ensures result >= 0 && result <= max } { x }\n"
    expect((PlaygroundWasm.checkAndVerify(badSpec, &out, &work) >> 16) >= 1)
    expect(PlaygroundWasm.expandHir(prog, &out) > 40)
    expect(PlaygroundWasm.vfsLookup(b"al.std.io.stdio", &out) > 20)
}
