/// Pure-`al` Stage-1 Self-Hosting Compiler Driver (`al1`, SH4).
///
/// Single-parse per file: lexes & parses each `.al` module ONCE into the flat SoA `AstArena`,
/// indexes its symbols into `SemaTable`, and emits both forward prototypes and C11 definitions.
proven mod compiler.driver.al1_driver

use compiler.ast.arena
use compiler.ast.parse_expr
use compiler.ast.parse_mod
use compiler.ast.parse_stmt
use compiler.emit.c11_ast
use compiler.emit.c11_buf
use compiler.emit.c11_expr
use compiler.emit.c11_rt
use compiler.emit.c11_stmt
use compiler.emit.llvm_ast
use compiler.emit.llvm_bin
use compiler.emit.llvm_builder
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_lower_expr
use compiler.emit.llvm_render
use compiler.graph.imports
use compiler.graph.scc
use compiler.lexer.lexer
use compiler.lexer.scanners
use compiler.lexer.token
use compiler.parser.cursor
use compiler.sema.symbols
use compiler.verify.checker
use compiler.verify.sat_rup

/// Stage-1 pure-`al` single-parse compiler driver (`al1`).
pub struct Al1Driver {
    /// Lexes & parses `src` into disjoint `(toks, ast, extra)` slices WITHOUT touching `syms` (100% thread-safe for parallel Phase S3).
    pub static fun lexAndParseOnly(
        _ src: Span<u8>,
        toks: inout Span<u64>,
        scratch: inout Span<u8>,
        ast: inout Span<u32>,
        extra: inout Span<u32>,
        st: inout Span<u32>
    ) -> u32 {
        let tn: usize = al_lex_tokenize(src, &toks, &scratch)
        if tn == 0 {
            if st.count >= 4 {
                st[3] = 1
            }
            return 0
        }
        AstModParser.parseModule(src, toks, &ast, &extra, &st)
    }

    /// Lexes & parses `src` into `ast`/`extra` and pre-registers only its top-level `struct`/`enum` type names.
    pub static fun parseOnly(
        _ src: Span<u8>,
        fileIdentifier: u32,
        toks: inout Span<u64>,
        scratch: inout Span<u8>,
        ast: inout Span<u32>,
        extra: inout Span<u32>,
        st: inout Span<u32>,
        syms: inout Span<u64>,
        symbolState: inout Span<u32>
    ) -> u32 {
        let tn: usize = al_lex_tokenize(src, &toks, &scratch)
        if tn == 0 {
            return 0
        }
        let root: u32 = AstModParser.parseModule(src, toks, &ast, &extra, &st)
        if st.count >= 4 && st[3] != 0 {
            return 0
        }
        SemaTable.preRegisterModuleTypes(src, toks, ast, extra, moduleRoot: root, fileIdentifier: fileIdentifier, &syms, &symbolState)
        root
    }

    /// Lexes & parses `src` ONCE into `ast`/`extra` and indexes symbols into `syms`.
    /// Returns the root `AstKind.module_node()` ID (`0` on empty/error; `st[3] != 0` indicates error).
    pub static fun parseAndIndex(
        _ src: Span<u8>,
        fileIdentifier: u32,
        toks: inout Span<u64>,
        scratch: inout Span<u8>,
        ast: inout Span<u32>,
        extra: inout Span<u32>,
        st: inout Span<u32>,
        syms: inout Span<u64>,
        symbolState: inout Span<u32>
    ) -> u32 {
        let tn: usize = al_lex_tokenize(src, &toks, &scratch)
        if tn == 0 {
            return 0
        }
        let root: u32 = AstModParser.parseModule(src, toks, &ast, &extra, &st)
        if st.count >= 4 && st[3] != 0 {
            return 0
        }
        let _sc: u32 = SemaTable.indexModule(
            src, toks, ast, extra, moduleRoot: root, fileIdentifier: fileIdentifier, &syms, &symbolState
        )
        root
    }

    /// Emits both forward prototypes (`proto_out`/`pcur`) and C11 bodies (`body_out`/`bcur`)
    /// from an already-parsed module AST without re-lexing or re-parsing.
    pub static fun emitBoth(
        _ src: Span<u8>,
        _ toks: Span<u64>,
        _ ast: Span<u32>,
        _ extra: Span<u32>,
        moduleRoot: u32,
        prototypeOutput: inout Span<u8>,
        pcur: inout Span<u32>,
        bodyOutput: inout Span<u8>,
        bcur: inout Span<u32>
    ) {
        if moduleRoot == 0 {
            return
        }
        C11AstEmit.emitModulePass(
            src, toks, ast, extra, moduleRoot: moduleRoot, prototypeOnly: true, &prototypeOutput, &pcur
        )
        C11AstEmit.emitModulePass(
            src, toks, ast, extra, moduleRoot: moduleRoot, prototypeOnly: false, &bodyOutput, &bcur
        )
    }
}

/// Exported pure-`al` C-ABI Stage-1 parse+index entrypoint (`al1` -> `al2` -> `al3`).
pub fun al1_parse_and_index(
    _ src: Span<u8>,
    fileIdentifier: u32,
    toks: inout Span<u64>,
    scratch: inout Span<u8>,
    ast: inout Span<u32>,
    extra: inout Span<u32>,
    st: inout Span<u32>,
    syms: inout Span<u64>,
    symbolState: inout Span<u32>
) -> u32 {
    Al1Driver.parseAndIndex(
        src, fileIdentifier: fileIdentifier, &toks, &scratch, &ast, &extra, &st, &syms, &symbolState
    )
}

/// Exported pure-`al` C-ABI Stage-1 dual-buffer C11 emit entrypoint (`al1` -> `al2` -> `al3`).
pub fun al1_emit_both(
    _ src: Span<u8>,
    _ toks: Span<u64>,
    _ ast: Span<u32>,
    _ extra: Span<u32>,
    moduleRoot: u32,
    prototypeOutput: inout Span<u8>,
    pcur: inout Span<u32>,
    bodyOutput: inout Span<u8>,
    bcur: inout Span<u32>
) {
    Al1Driver.emitBoth(
        src, toks, ast, extra, moduleRoot: moduleRoot, &prototypeOutput, &pcur, &bodyOutput, &bcur
    )
}

/// Exported pure-`al` C-ABI Stage-2 strongly-typed LLVM IR emit entrypoint (SH12).
pub fun al1_emit_llvm(
    _ src: Span<u8>,
    _ toks: Span<u64>,
    _ ast: Span<u32>,
    _ extra: Span<u32>,
    _ syms: Span<u64>,
    symbolCount: u32,
    moduleRoot: u32,
    out: inout Span<u8>,
    cur: inout Span<u32>
) -> usize {
    LlvmAstLower.emitModule(src, toks, ast, extra, syms, symbolCount: symbolCount, moduleRoot: moduleRoot, &out, &cur)
}

/// Exported pure-`al` C-ABI zero-text binary typed-IR packer entrypoint (SH16).
pub fun al1_emit_llvm_bin(
    _ src: Span<u8>,
    _ toks: Span<u64>,
    _ ast: Span<u32>,
    _ extra: Span<u32>,
    _ syms: Span<u64>,
    symbolCount: u32,
    moduleRoot: u32,
    binaryOutput: inout Span<u64>,
    cur: inout Span<u32>
) -> usize {
    LlvmBinEmit.emitModuleBinary(src, toks, ast, extra, syms, symbolCount: symbolCount, moduleRoot: moduleRoot, &binaryOutput, &cur)
}

/// Exported pure-`al` C-ABI `use`-import extractor entrypoint (SH10).
pub fun al1_extract_imports(
    _ src: Span<u8>,
    toks: inout Span<u64>,
    scratch: inout Span<u8>,
    out: inout Span<u8>,
    cur: inout Span<u32>
) -> u32 {
    ImportScanner.extractImports(src, &toks, &scratch, &out, &cur)
}

/// Exported pure-`al` C-ABI Kahn topological sort entrypoint (SH10).
pub fun al1_topo_sort(
    nodeCount2: usize,
    _ rowPointer: Span<u32>,
    _ colIndex: Span<u32>,
    indeg: inout Span<u32>,
    visited: inout Span<u8>,
    outputOrder: inout Span<u32>
) -> usize {
    SelfHostGraph.kahnTopoSort(
        nodeCount2: nodeCount2, rowPointer, colIndex, &indeg, &visited, &outputOrder
    )
}

/// Exported pure-`al` C-ABI semantic checker entrypoint (`al3 check`, SH18).
pub fun al1_check_module(
    _ src: Span<u8>,
    _ toks: Span<u64>,
    _ ast: Span<u32>,
    _ extra: Span<u32>,
    _ syms: Span<u64>,
    symbolCount: u32,
    moduleRoot: u32,
    rep: inout Span<u32>
) -> u32 {
    SelfHostCheck.checkModule(src, toks, ast, extra, syms, symbolCount: symbolCount, moduleRoot: moduleRoot, &rep)
}

/// Exported pure-`al` C-ABI RUP-certified verifier entrypoint (`al3 verify`, SH18).
pub fun al1_verify_module(
    _ src: Span<u8>,
    _ toks: Span<u64>,
    _ ast: Span<u32>,
    _ extra: Span<u32>,
    _ syms: Span<u64>,
    symbolCount: u32,
    moduleRoot: u32,
    rep: inout Span<u32>
) -> u32 {
    SelfHostCheck.verifyModule2(src, toks, ast, extra, syms, symbolCount: symbolCount, moduleRoot: moduleRoot, &rep)
}

test "Al1Driver lexes, parses, indexes, and RUP-verifies a valid pure-al module end-to-end" {
    let src: Span<u8> = "proven mod demo\npub fun inc(_ x: u64) -> u64\nspec { effects no_alloc, no_recursion }\n{ x +% 1 }\n"
    var toks = Span<u64>(stack: 128)
    var scratch = Span<u8>(stack: 32)
    var ast = Span<u32>(stack: 512)
    var extra = Span<u32>(stack: 256)
    var syms = Span<u64>(stack: 256)
    var st = Span<u32>(stack: 16)
    var symCnt = Span<u32>(stack: 2)
    let root: u32 = Al1Driver.parseAndIndex(src, fileIdentifier: 0, &toks, &scratch, &ast, &extra, &st, &syms, &symCnt)
    expect(root != 0 && st[3] == 0 && symCnt[0] >= 1)
    var rep = Span<u32>(stack: 8)
    expect(al1_verify_module(src, toks, ast, extra, syms, symbolCount: symCnt[0], moduleRoot: root, &rep) == 0)
    expect(rep[3] >= 1)
}
