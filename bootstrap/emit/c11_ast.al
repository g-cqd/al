/// Pure-`al` Stage-1/2 C11 declaration, struct, test & module emitter over `AstArena` (SH3/SH6).
mod bootstrap.emit.c11_ast

use bootstrap.ast.arena
use bootstrap.emit.c11_buf
use bootstrap.emit.c11_expr
use bootstrap.emit.c11_rt
use bootstrap.emit.c11_stmt
use bootstrap.parser.cursor
use bootstrap.sema.symbols

/// Module & declaration C11 emitter over `AstArena`.
pub struct C11AstEmit {
    private static fun emitFunctionParameters(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        pOffset: usize, pCount: usize, ownerToken: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        if pCount == 0 {
            C11Buf.putW(inout out, inout cur, 0x64696F76, len: 4)
            return
        }
        for i in 0..pCount {
            if i > 0 {
                C11Buf.putW(inout out, inout cur, 0x202C, len: 2)
            }
            if pOffset +% i >= extra.count {
                continue
            }
            let pn: u32 = extra[pOffset +% i]
            let paux: u32 = AstArena.nodeAux(ast, pn) & 3
            if paux >= 2 && ownerToken != 0xFFFF_FFFF {
                C11Buf.putToken(src, tokens, ownerToken, inout out, inout cur)
                C11Buf.putW(inout out, inout cur, 0x666C65732A20, len: 6) // " *self"
                if cur.count >= 6 {
                    cur[5] = 1
                }
            } else {
                let _pt: u32 = C11Buf.putTypeNode(src, tokens, ast, AstArena.nodeA(ast, pn), inout out, inout cur)
                C11Buf.putB(inout out, inout cur, 32)
                C11Buf.putToken(src, tokens, AstArena.nodeToken(ast, pn), inout out, inout cur)
            }
        }
    }

    private static fun emitFunctionSignature(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        functionNode: u32, ownerToken: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) -> u32 {
        let metadataOffset: usize = AstArena.nodeA(ast, functionNode) as usize
        if metadataOffset +% 2 >= extra.count {
            return 0
        }
        let returnType: u32 = C11Buf.putTypeNode(src, tokens, ast, extra[metadataOffset +% 2], inout out, inout cur)
        C11Buf.putB(inout out, inout cur, 32)
        if ownerToken != 0xFFFF_FFFF {
            C11Buf.putToken(src, tokens, ownerToken, inout out, inout cur)
            C11Buf.putW(inout out, inout cur, 0x5F5F, len: 2)
        }
        C11Buf.putToken(src, tokens, AstArena.nodeToken(ast, functionNode), inout out, inout cur)
        C11Buf.putB(inout out, inout cur, 40)
        if cur.count >= 7 {
            cur[4] = ownerToken
            cur[5] = 0
            cur[6] = 0
        }
        C11AstEmit.emitFunctionParameters(
            src, tokens, ast, extra, pOffset: extra[metadataOffset] as usize,
            pCount: extra[metadataOffset +% 1] as usize, ownerToken: ownerToken, inout out, inout cur
        )
        C11Buf.putB(inout out, inout cur, 41)
        returnType
    }

    private static fun emitStructTypedef(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        stateNode: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let mOffset: usize = AstArena.nodeA(ast, stateNode) as usize
        let mCount: usize = AstArena.nodeB(ast, stateNode) as usize
        var hasFields: bool = false
        for j in 0..mCount {
            if mOffset +% j < extra.count && AstArena.nodeKind(ast, extra[mOffset +% j]) == AstKind.fieldDeclaration() {
                hasFields = true
            }
        }
        if !hasFields {
            return
        }
        C11Buf.putW(inout out, inout cur, 0x2066656465707974, len: 8)
        C11Buf.putW(inout out, inout cur, 0x7B20746375727473, len: 8)
        C11Buf.putB(inout out, inout cur, 32)
        for j in 0..mCount {
            if mOffset +% j < extra.count {
                let m: u32 = extra[mOffset +% j]
                if AstArena.nodeKind(ast, m) == AstKind.fieldDeclaration() {
                    let _ft: u32 = C11Buf.putTypeNode(src, tokens, ast, AstArena.nodeA(ast, m), inout out, inout cur)
                    C11Buf.putB(inout out, inout cur, 32)
                    C11Buf.putToken(src, tokens, AstArena.nodeToken(ast, m), inout out, inout cur)
                    C11Buf.putW(inout out, inout cur, 0x203B, len: 2)
                }
            }
        }
        C11Buf.putW(inout out, inout cur, 0x207D, len: 2)
        C11Buf.putToken(src, tokens, AstArena.nodeToken(ast, stateNode), inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x0A3B, len: 2)
    }

    private static fun emitTestFunction(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        testNode: u32, prototypeOnly: bool, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        if cur.count < 4 {
            return
        }
        let tid: u32 = cur[3]
        cur[3] = tid +% 1
        if !prototypeOnly {
            C11Buf.putB(inout out, inout cur, 10)
        }
        C11Buf.putW(inout out, inout cur, 0x5F5F206C6F6F62, len: 7)
        C11Buf.putW(inout out, inout cur, 0x747365745F6C61, len: 7)
        C11Buf.putB(inout out, inout cur, 95)
        C11Buf.putU32(inout out, inout cur, tid)
        C11Buf.putW(inout out, inout cur, 0x2964696F7628, len: 6)
        if prototypeOnly {
            C11Buf.putW(inout out, inout cur, 0x0A3B, len: 2)
            return
        }
        if cur.count >= 7 {
            cur[4] = 0xFFFF_FFFF
            cur[5] = 0
            cur[6] = 0
        }
        C11Buf.putW(inout out, inout cur, 0x0A7B20, len: 3)
        C11StmtEmit.emitBlockBody(src, tokens, ast, extra, AstArena.nodeB(ast, testNode), tailReturn: true, inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x0A7D, len: 2)
    }

    private static fun emitEnumTypedef(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        enNode: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let cOffset: usize = AstArena.nodeA(ast, enNode) as usize
        let cCount: usize = AstArena.nodeB(ast, enNode) as usize
        let enToken: u32 = AstArena.nodeToken(ast, enNode)
        C11Buf.putW(inout out, inout cur, 0x2066656465707974, len: 8) // "typedef "
        C11Buf.putW(inout out, inout cur, 0x207B206D756E65, len: 7) // "enum { "
        for i in 0..cCount {
            if i > 0 {
                C11Buf.putW(inout out, inout cur, 0x202C, len: 2)
            }
            if cOffset +% i < extra.count {
                let cn: u32 = extra[cOffset +% i]
                C11Buf.putToken(src, tokens, enToken, inout out, inout cur)
                C11Buf.putW(inout out, inout cur, 0x5F5F, len: 2)
                C11Buf.putToken(src, tokens, AstArena.nodeToken(ast, cn), inout out, inout cur)
                let valueE: u32 = AstArena.nodeA(ast, cn)
                if valueE != 0 {
                    C11Buf.putW(inout out, inout cur, 0x203D20, len: 3)
                    C11ExprEmit.emitExpression(src, tokens, ast, extra, valueE, inout out, inout cur)
                }
            }
        }
        C11Buf.putW(inout out, inout cur, 0x207D20, len: 3)
        C11Buf.putToken(src, tokens, enToken, inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x0A3B, len: 2)
    }

    private static fun seenExtern(_ src: Span<u8>, _ tokens: Span<u64>, functionToken: u32, cur: inout Span<u32>) -> bool {
        if cur.count < 30 || (functionToken as usize) >= tokens.count {
            return false
        }
        let h: u32 = (AstArena.tokenHash(src, tokens[functionToken as usize]) as u32) | 1
        for k in 10..30 {
            if cur[k] == h {
                return true
            }
            if cur[k] == 0 {
                cur[k] = h
                return false
            }
        }
        false
    }

    private static fun emitNativeExtern(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        functionNode: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let fnTok: u32 = AstArena.nodeToken(ast, functionNode)
        if C11AstEmit.seenExtern(src, tokens, fnTok, inout cur) {
            return
        }
        if (fnTok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[fnTok as usize], 0x64697074696177, len: 7) {
            return
        }
        if (fnTok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[fnTok as usize], 0x6E65706F, len: 4) {
            C11Buf.putW(inout out, inout cur, 0x206E7265747865, len: 7) // "extern "
            C11Buf.putW(inout out, inout cur, 0x20745F3233746E69, len: 8) // "int32_t "
            C11Buf.putW(inout out, inout cur, 0x6F63286E65706F, len: 7) // "open(co"
            C11Buf.putW(inout out, inout cur, 0x6168632074736E, len: 7) // "nst cha"
            C11Buf.putW(inout out, inout cur, 0x6E69202C2A2072, len: 7) // "r *, in"
            C11Buf.putW(inout out, inout cur, 0x2C745F323374, len: 6) // "t32_t,"
            C11Buf.putW(inout out, inout cur, 0x0A3B292E2E2E20, len: 7) // " ...);\n"
            return
        }
        C11Buf.putW(inout out, inout cur, 0x206E7265747865, len: 7)
        let _r: u32 = C11AstEmit.emitFunctionSignature(src, tokens, ast, extra, functionNode: functionNode, ownerToken: 0xFFFF_FFFF, inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x0A3B, len: 2)
    }

    private static fun emitMainEntry(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        body: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        C11Buf.putW(inout out, inout cur, 0x69616D20746E69, len: 7)
        C11Buf.putW(inout out, inout cur, 0x20746E69286E, len: 6)
        C11Buf.putW(inout out, inout cur, 0x63202C63677261, len: 7)
        C11Buf.putW(inout out, inout cur, 0x2A2A726168, len: 5)
        C11Buf.putW(inout out, inout cur, 0x7B20295F76, len: 5)
        C11Buf.putW(inout out, inout cur, 0x74736E6F6320, len: 6)
        C11Buf.putW(inout out, inout cur, 0x2A7261686320, len: 6)
        C11Buf.putW(inout out, inout cur, 0x283D76677261, len: 6)
        C11Buf.putW(inout out, inout cur, 0x2074736E6F63, len: 6)
        C11Buf.putW(inout out, inout cur, 0x292A72616863, len: 6)
        C11Buf.putW(inout out, inout cur, 0x0A3B5F76, len: 4)
        if cur.count >= 32 {
            cur[30] = 0
            cur[31] = 0
        }
        C11StmtEmit.emitBlockBody(src, tokens, ast, extra, body, tailReturn: true, inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x0A7D, len: 2)
    }

    private static fun isMainToken(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, fnTok: u32) -> bool {
        ownerToken == 0xFFFF_FFFF && (fnTok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[fnTok as usize], 0x6E69616D, len: 4)
    }

    private static fun emitOneFunction(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        functionNode: u32, ownerToken: u32, prototypeOnly: bool, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let body: u32 = AstArena.nodeB(ast, functionNode)
        if body == 0 {
            if prototypeOnly && (AstArena.nodeAux(ast, functionNode) & 2) != 0 {
                C11AstEmit.emitNativeExtern(src, tokens, ast, extra, functionNode: functionNode, inout out, inout cur)
            }
            return
        }
        if !prototypeOnly {
            C11Buf.putB(inout out, inout cur, 10)
        }
        if C11AstEmit.isMainToken(src, tokens, ownerToken: ownerToken, fnTok: AstArena.nodeToken(ast, functionNode)) {
            if !prototypeOnly {
                C11AstEmit.emitMainEntry(src, tokens, ast, extra, body: body, inout out, inout cur)
            }
            return
        }
        let isExported: bool = ownerToken == 0xFFFF_FFFF && (AstArena.nodeAux(ast, functionNode) & 1) != 0
        if !isExported {
            C11Buf.putW(inout out, inout cur, 0x204E465F4C41, len: 6)
        }
        let returnType: u32 = C11AstEmit.emitFunctionSignature(src, tokens, ast, extra, functionNode: functionNode, ownerToken: ownerToken, inout out, inout cur)
        if prototypeOnly {
            C11Buf.putW(inout out, inout cur, 0x0A3B, len: 2)
            return
        }
        if cur.count >= 32 {
            cur[30] = 0
            cur[31] = returnType == 0 ? 1 : 0
        }
        C11Buf.putW(inout out, inout cur, 0x0A7B20, len: 3)
        C11StmtEmit.emitBlockBody(src, tokens, ast, extra, body, tailReturn: returnType != 0, inout out, inout cur)
        C11Buf.putW(inout out, inout cur, 0x0A7D, len: 2)
    }

    private static fun emitStructPass(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        stateNode: u32, prototypeOnly: bool, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        if prototypeOnly {
            C11AstEmit.emitStructTypedef(src, tokens, ast, extra, stateNode: stateNode, inout out, inout cur)
        }
        let stateToken: u32 = AstArena.nodeToken(ast, stateNode)
        let mOffset: usize = AstArena.nodeA(ast, stateNode) as usize
        let mCount: usize = AstArena.nodeB(ast, stateNode) as usize
        for j in 0..mCount {
            if mOffset +% j < extra.count && AstArena.nodeKind(ast, extra[mOffset +% j]) == AstKind.funDeclaration() {
                C11AstEmit.emitOneFunction(src, tokens, ast, extra, functionNode: extra[mOffset +% j], ownerToken: stateToken, prototypeOnly: prototypeOnly, inout out, inout cur)
            }
        }
    }

    /// Emits a complete module's forward prototypes (`proto_only == true`) or definitions into `out`.
    pub static fun emitModulePass(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, prototypeOnly: bool, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let dOffset: usize = AstArena.nodeA(ast, moduleRoot) as usize
        let dCount: usize = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..dCount {
            if dOffset +% i >= extra.count {
                break
            }
            let d: u32 = extra[dOffset +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.enumDeclaration() && prototypeOnly {
                C11AstEmit.emitEnumTypedef(src, tokens, ast, extra, enNode: d, inout out, inout cur)
            } else if dk == AstKind.funDeclaration() {
                C11AstEmit.emitOneFunction(src, tokens, ast, extra, functionNode: d, ownerToken: 0xFFFF_FFFF, prototypeOnly: prototypeOnly, inout out, inout cur)
            } else if dk == AstKind.structDeclaration() {
                C11AstEmit.emitStructPass(src, tokens, ast, extra, stateNode: d, prototypeOnly: prototypeOnly, inout out, inout cur)
            } else if dk == AstKind.testDeclaration() && cur.count >= 8 && cur[7] != 0 {
                C11AstEmit.emitTestFunction(src, tokens, ast, extra, testNode: d, prototypeOnly: prototypeOnly, inout out, inout cur)
            }
        }
    }
}

/// Exported pure-`al` C-ABI full-subset C11 emitter entry points (SH3/SH6/SH9).
pub fun al_emit_c11_prelude(out: inout Span<u8>, cur: inout Span<u32>) {
    C11Buf.putPrelude(inout out, inout cur)
    C11RtEmit.emitRuntimeHelpers(inout out, inout cur)
}

pub fun al_emit_c11_module_pass(
    _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
    moduleRoot: u32, prototypeOnly: u32, out: inout Span<u8>, cur: inout Span<u32>
) {
    C11AstEmit.emitModulePass(src, tokens, ast, extra, moduleRoot: moduleRoot, prototypeOnly: prototypeOnly != 0, inout out, inout cur)
}
