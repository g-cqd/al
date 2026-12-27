/// Thin Zero-Drift WebAssembly Export Shim for the In-Browser `al` Compiler & Verifier Playground (`BSOTA-46 W61-3`, `t971`).
///
/// Delegates 100% of expansion (all 15 synthesizers), lexing, parsing, semantic checking, SAT/RUP formal verification,
/// 14-rule linting (`W0001`–`W0214`), canonical formatting, and `TpdeWasm32` codegen directly to the shared
/// `compiler.driver.al_frontend.DriverFrontend` SSoT + `AlVfs` zero-OS stdlib resolution!
proven mod al_playground_wasm

use compiler.driver.al_frontend

/// Thin browser WASM export table (`pg_check_verify`, `pg_lint_source`, `pg_format_source`, `pg_compile_wasm`, `pg_expand_hir`, `pg_tokenize`, `pg_vfs_lookup`).
pub struct PlaygroundWasm {
    private static fun isStdioPath(_ p: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        let a: Span<u8> = b"al.std.io.stdio"
        let b: Span<u8> = b"std.io.stdio"
        if p.count == a.count {
            for i in 0..a.count { if p[i] != a[i] { return false } }
            return true
        }
        if p.count == b.count {
            for i in 0..b.count { if p[i] != b[i] { return false } }
            return true
        }
        false
    }

    private static fun putRange(_ src: Span<u8>, lo: usize, hi: usize, pos: inout Span<usize>, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        for i in lo..hi {
            if i < src.count && pos[0] < out.count { out[pos[0]] = src[i]
                pos[0] +%= 1 }
        }
    }

    private static fun vfsIndexFor(_ modPath: Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        if !AlVfs.contains(modPath) || PlaygroundWasm.isStdioPath(modPath) { return 99 }
        for idx in 1..AlVfs.moduleCount() {
            let mp: Span<u8> = AlVfs.modulePath(at: idx)
            if AlVfs.lookup(modPath).count == AlVfs.lookup(mp).count {
                let s1: Span<u8> = AlVfs.lookup(modPath)
                let s2: Span<u8> = AlVfs.lookup(mp)
                var eq = true
                for k in 0..(s1.count < 32 ? s1.count : 32) { if s1[k] != s2[k] { eq = false
                    break } }
                if eq { return idx }
            }
        }
        99
    }

    private static fun hasUsePrefix(_ src: Span<u8>, at p: usize, hi: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        p +% 4 < hi && src[p] == 'u' && src[p +% 1] == 's' && src[p +% 2] == 'e' && src[p +% 3] == ' '
    }

    private static fun matchUseVfsLine(_ rawSrc: Span<u8>, lineStart: usize, lineEnd: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var p: usize = lineStart
        while p < lineEnd && (rawSrc[p] == ' ' || rawSrc[p] == '\t') limit 64 { p +%= 1 }
        if !PlaygroundWasm.hasUsePrefix(rawSrc, at: p, hi: lineEnd) { return 99 }
        var mLo: usize = p +% 4
        while mLo < lineEnd && rawSrc[mLo] == ' ' limit 32 { mLo +%= 1 }
        var mHi: usize = mLo
        while mHi < lineEnd && rawSrc[mHi] != ' ' && rawSrc[mHi] != '\r' && rawSrc[mHi] != '/' limit 128 { mHi +%= 1 }
        mHi > mLo ? PlaygroundWasm.vfsIndexFor(rawSrc[mLo..mHi]) : 99
    }

    private static fun appendVfsBodies(mask: u32, pos: inout Span<usize>, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if pos[0] < out.count { out[pos[0]] = '\n'
            pos[0] +%= 1 }
        for idx in 1..AlVfs.moduleCount() {
            if ((mask >> (idx as u32)) & 1) == 0 { continue }
            let src: Span<u8> = AlVfs.lookup(AlVfs.modulePath(at: idx))
            var bodyOff: usize = 0
            while bodyOff < src.count && src[bodyOff] != '\n' limit 256 { bodyOff +%= 1 }
            if bodyOff < src.count { bodyOff +%= 1 }
            PlaygroundWasm.putRange(src, lo: bodyOff, hi: src.count, &pos, &out)
            if pos[0] < out.count { out[pos[0]] = '\n'
                pos[0] +%= 1 }
        }
    }

    /// Resolves `use al.std.*` / `use std.*` lines backed by `AlVfs` by commenting out the import line (preserving user line numbers)
    /// and appending the pure zero-OS VFS module declarations at EOF (`0` = no non-stdio VFS imports).
    private static fun resolveVfsImports(_ rawSrc: Span<u8>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var mask: u32 = 0
        var pos = Span<usize>(stack: 1)
        var i: usize = 0
        while i < rawSrc.count limit 262_144 {
            let lineStart: usize = i
            var lineEnd: usize = i
            while lineEnd < rawSrc.count && rawSrc[lineEnd] != '\n' limit 4096 { lineEnd +%= 1 }
            let nextI: usize = lineEnd < rawSrc.count ? (lineEnd +% 1) : lineEnd
            let matched: usize = PlaygroundWasm.matchUseVfsLine(rawSrc, lineStart: lineStart, lineEnd: lineEnd)
            if matched < 32 {
                mask |= (1 as u32) << (matched as u32)
                if pos[0] +% 2 < out.count { out[pos[0]] = '/'
                    out[pos[0] +% 1] = '/'
                    pos[0] +%= 2 }
            }
            PlaygroundWasm.putRange(rawSrc, lo: lineStart, hi: nextI, &pos, &out)
            i = nextI
        }
        if mask == 0 { return 0 }
        PlaygroundWasm.appendVfsBodies(mask: mask, &pos, &out)
        pos[0]
    }

    /// Expands, resolves `AlVfs` stdlib imports, type-checks, formally verifies, and lints `rawSrc` via shared `DriverFrontend`.
    /// Returns `(errCount << 16) | outBytes`.
    @export("pg_check_verify")
    pub static fun checkAndVerify(_ rawSrc: Span<u8>, out: inout Span<u8>, work: inout Span<u64>) -> u32 {
        var merged = Span<u8>.allocate(count: rawSrc.count +% 16_384)
        defer { merged.deallocate() }
        let mLen: usize = PlaygroundWasm.resolveVfsImports(rawSrc, &merged)
        DriverFrontend.checkVerifyReport(mLen > 0 ? merged[0..mLen] : rawSrc, &out, &work)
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

    /// Compiles `rawSrc` (with `AlVfs` stdlib imports) directly to a standalone WebAssembly 1.0 `.wasm` binary via `DriverFrontend` + `TpdeWasm32Enc`.
    @export("pg_compile_wasm")
    pub static fun compileWasm(_ rawSrc: Span<u8>, out: inout Span<u8>, work: inout Span<u64>) -> usize {
        var merged = Span<u8>.allocate(count: rawSrc.count +% 16_384)
        defer { merged.deallocate() }
        let mLen: usize = PlaygroundWasm.resolveVfsImports(rawSrc, &merged)
        DriverFrontend.compileSingleToWasm(mLen > 0 ? merged[0..mLen] : rawSrc, &out, &work)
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

test "PlaygroundWasm delegates to DriverFrontend SSoT + AlVfs + trailing closures with ZERO drift" {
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
    let vfsProg: Span<u8> = b"proven mod vfs_demo\nuse al.std.math.stats\npub fun ok(_ x: f64) -> bool { Stats.isFinite(x) }\n"
    expect((PlaygroundWasm.checkAndVerify(vfsProg, &out, &work) >> 16) == 0 && PlaygroundWasm.compileWasm(vfsProg, &out, &work) > 60)
    let trProg: Span<u8> = b"proven mod tr_demo\npub fun apply(_ x: i64, _ f: (i64) -> i64) -> i64 { f(x) }\npub fun main() -> i64 { apply(5) { $0 *% 2 } }\n"
    expect((PlaygroundWasm.checkAndVerify(trProg, &out, &work) >> 16) == 0 && PlaygroundWasm.compileWasm(trProg, &out, &work) > 60)
}
