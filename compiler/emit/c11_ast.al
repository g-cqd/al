/// `al` Stage-1/2 C11 declaration, struct, test & module emitter over `AstArena` (SH3/SH6).
proven mod compiler.emit.c11_ast

use compiler.ast.arena
use compiler.emit.c11_buf
use compiler.emit.c11_expr
use compiler.emit.c11_prop
use compiler.emit.c11_raii
use compiler.emit.c11_rt
use compiler.emit.c11_stmt
use compiler.parser.cursor
use compiler.sema.symbols
use compiler.sema.symbols_ty

/// Module & declaration C11 emitter over `AstArena`.
pub struct C11AstEmit {
    private static fun emitFunctionParameters(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        pOffset: usize, pCount: usize, ownerToken: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        if pCount == 0 {
            C11Buf.putW(&out, &cur, 0x64696F76, len: 4)
            return
        }
        for i in 0..pCount {
            if i > 0 {
                C11Buf.putW(&out, &cur, 0x202C, len: 2)
            }
            if pOffset +% i >= extra.count {
                continue
            }
            let pn: u32 = extra[pOffset +% i]
            let paux: u32 = AstArena.nodeAux(ast, pn) & 3
            if paux >= 2 && ownerToken != 0xFFFF_FFFF {
                C11Buf.putToken(src, tokens, ownerToken, &out, &cur)
                C11Buf.putW(&out, &cur, 0x666C65732A20, len: 6) // " *self"
                if cur.count >= 6 {
                    cur[5] = 1
                }
            } else {
                let pt: u32 = C11Buf.putTypeNode(src, tokens, ast, AstArena.nodeA(ast, pn), &out, &cur)
                if pt == SemaTy.typeUser() && cur.count >= 32 {
                    let ln = cur[6] as usize
                    if ln < 12 {
                        cur[8 +% (ln *% 2)] = AstArena.nodeToken(ast, pn)
                        cur[8 +% (ln *% 2) +% 1] = AstArena.nodeToken(ast, AstArena.nodeA(ast, pn))
                        cur[6] = (ln +% 1) as u32
                    }
                }
                C11Buf.putB(&out, &cur, 32)
                C11Buf.putToken(src, tokens, AstArena.nodeToken(ast, pn), &out, &cur)
            }
        }
    }

    private static fun emitFunctionSignature(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        functionNode: u32, ownerToken: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) -> u32 {
        let metadataOffset = AstArena.nodeA(ast, functionNode) as usize
        if metadataOffset +% 2 >= extra.count {
            return 0
        }
        let returnType: u32 = C11Buf.putTypeNode(src, tokens, ast, extra[metadataOffset +% 2], &out, &cur)
        C11Buf.putB(&out, &cur, 32)
        if ownerToken != 0xFFFF_FFFF {
            C11Buf.putToken(src, tokens, ownerToken, &out, &cur)
            C11Buf.putW(&out, &cur, 0x5F5F, len: 2)
        }
        C11Buf.putToken(src, tokens, AstArena.nodeToken(ast, functionNode), &out, &cur)
        if C11Prop.isInstanceSetter(ast, functionNode: functionNode) {
            C11Buf.putW(&out, &cur, 0x7465735F, len: 4) // "_set"
        }
        C11Buf.putB(&out, &cur, 40)
        if cur.count >= 7 {
            cur[4] = ownerToken
            cur[5] = 0
            cur[6] = 0
        }
        C11AstEmit.emitFunctionParameters(
            src, tokens, ast, extra, pOffset: extra[metadataOffset] as usize,
            pCount: extra[metadataOffset +% 1] as usize, ownerToken: ownerToken, &out, &cur
        )
        C11Buf.putB(&out, &cur, 41)
        returnType
    }

    private static fun emitStructTypedef(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        stateNode: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let mOffset = AstArena.nodeA(ast, stateNode) as usize
        let mCount = AstArena.nodeB(ast, stateNode) as usize
        var hasFields = false
        for j in 0..mCount {
            if mOffset +% j < extra.count && AstArena.nodeKind(ast, extra[mOffset +% j]) == AstKind.fieldDeclaration() {
                hasFields = true
            }
        }
        if !hasFields {
            return
        }
        C11Buf.putW(&out, &cur, 0x2066656465707974, len: 8)
        C11Buf.putW(&out, &cur, 0x7B20746375727473, len: 8)
        C11Buf.putB(&out, &cur, 32)
        for j in 0..mCount {
            if mOffset +% j < extra.count {
                let m: u32 = extra[mOffset +% j]
                if AstArena.nodeKind(ast, m) == AstKind.fieldDeclaration() {
                    let _ft: u32 = C11Buf.putTypeNode(src, tokens, ast, AstArena.nodeA(ast, m), &out, &cur)
                    C11Buf.putB(&out, &cur, 32)
                    C11Buf.putToken(src, tokens, AstArena.nodeToken(ast, m), &out, &cur)
                    C11Buf.putW(&out, &cur, 0x203B, len: 2)
                }
            }
        }
        C11Buf.putW(&out, &cur, 0x207D, len: 2)
        C11Buf.putToken(src, tokens, AstArena.nodeToken(ast, stateNode), &out, &cur)
        C11Buf.putW(&out, &cur, 0x0A3B, len: 2)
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
            C11Buf.putB(&out, &cur, 10)
        }
        C11Buf.putW(&out, &cur, 0x5F5F206C6F6F62, len: 7)
        C11Buf.putW(&out, &cur, 0x747365745F6C61, len: 7)
        C11Buf.putB(&out, &cur, 95)
        C11Buf.putU32(&out, &cur, tid)
        C11Buf.putW(&out, &cur, 0x2964696F7628, len: 6)
        if prototypeOnly {
            C11Buf.putW(&out, &cur, 0x0A3B, len: 2)
            return
        }
        if cur.count >= 7 {
            cur[4] = 0xFFFF_FFFF
            cur[5] = 0
            cur[6] = 0
        }
        C11Buf.putW(&out, &cur, 0x0A7B20, len: 3)
        C11StmtEmit.emitBlockBody(src, tokens, ast, extra, AstArena.nodeB(ast, testNode), tailReturn: true, &out, &cur)
        C11Buf.putW(&out, &cur, 0x0A7D, len: 2)
    }

    private static fun emitEnumTypedef(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        enNode: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let cOffset = AstArena.nodeA(ast, enNode) as usize
        let cCount = AstArena.nodeB(ast, enNode) as usize
        let enToken: u32 = AstArena.nodeToken(ast, enNode)
        C11Buf.putW(&out, &cur, 0x2066656465707974, len: 8) // "typedef "
        C11Buf.putW(&out, &cur, 0x207B206D756E65, len: 7) // "enum { "
        for i in 0..cCount {
            if i > 0 {
                C11Buf.putW(&out, &cur, 0x202C, len: 2)
            }
            if cOffset +% i < extra.count {
                let cn: u32 = extra[cOffset +% i]
                C11Buf.putToken(src, tokens, enToken, &out, &cur)
                C11Buf.putW(&out, &cur, 0x5F5F, len: 2)
                C11Buf.putToken(src, tokens, AstArena.nodeToken(ast, cn), &out, &cur)
                let valueE: u32 = AstArena.nodeA(ast, cn)
                if valueE != 0 {
                    C11Buf.putW(&out, &cur, 0x203D20, len: 3)
                    C11ExprEmit.emitExpression(src, tokens, ast, extra, valueE, &out, &cur)
                }
            }
        }
        C11Buf.putW(&out, &cur, 0x207D20, len: 3)
        C11Buf.putToken(src, tokens, enToken, &out, &cur)
        C11Buf.putW(&out, &cur, 0x0A3B, len: 2)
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
        if C11AstEmit.seenExtern(src, tokens, fnTok, &cur) {
            return
        }
        if (fnTok as usize) < tokens.count && (AstArena.tokenIsWord(src, tokens[fnTok as usize], 0x64697074696177, len: 7) || AstArena.tokenIsWord(src, tokens[fnTok as usize], 0x766E65746567, len: 6)) {
            return
        }
        if (fnTok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[fnTok as usize], 0x6E65706F, len: 4) {
            C11Buf.putW(&out, &cur, 0x206E7265747865, len: 7) // "extern "
            C11Buf.putW(&out, &cur, 0x20745F3233746E69, len: 8) // "int32_t "
            C11Buf.putW(&out, &cur, 0x6F63286E65706F, len: 7) // "open(co"
            C11Buf.putW(&out, &cur, 0x6168632074736E, len: 7) // "nst cha"
            C11Buf.putW(&out, &cur, 0x6E69202C2A2072, len: 7) // "r *, in"
            C11Buf.putW(&out, &cur, 0x2C745F323374, len: 6) // "t32_t,"
            C11Buf.putW(&out, &cur, 0x0A3B292E2E2E20, len: 7) // " ...);\n"
            return
        }
        C11Buf.putW(&out, &cur, 0x206E7265747865, len: 7)
        let _r: u32 = C11AstEmit.emitFunctionSignature(src, tokens, ast, extra, functionNode: functionNode, ownerToken: 0xFFFF_FFFF, &out, &cur)
        C11Buf.putW(&out, &cur, 0x0A3B, len: 2)
    }

    private static fun emitMainEntry(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        body: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        C11Buf.putW(&out, &cur, 0x69616D20746E69, len: 7)
        C11Buf.putW(&out, &cur, 0x20746E69286E, len: 6)
        C11Buf.putW(&out, &cur, 0x63202C63677261, len: 7)
        C11Buf.putW(&out, &cur, 0x2A2A726168, len: 5)
        C11Buf.putW(&out, &cur, 0x7B20295F76, len: 5)
        C11Buf.putW(&out, &cur, 0x74736E6F6320, len: 6)
        C11Buf.putW(&out, &cur, 0x2A7261686320, len: 6)
        C11Buf.putW(&out, &cur, 0x283D76677261, len: 6)
        C11Buf.putW(&out, &cur, 0x2074736E6F63, len: 6)
        C11Buf.putW(&out, &cur, 0x292A72616863, len: 6)
        C11Buf.putW(&out, &cur, 0x0A3B5F76, len: 4)
        C11Buf.putW(&out, &cur, 0x64696F7628, len: 5)
        C11Buf.putW(&out, &cur, 0x6367726129, len: 5)
        C11Buf.putW(&out, &cur, 0x6F7628203B, len: 5)
        C11Buf.putW(&out, &cur, 0x677261296469, len: 6)
        C11Buf.putW(&out, &cur, 0x0A3B76, len: 3)
        if cur.count >= 32 {
            cur[30] = 0
            cur[31] = 0
        }
        C11Raii.resetScope(&cur, retTypeNode: 0xFFFF_FFFE)
        C11StmtEmit.emitBlockBody(src, tokens, ast, extra, body, tailReturn: true, &out, &cur)
        C11Buf.putW(&out, &cur, 0x0A7D, len: 2)
    }

    private static fun isMainToken(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, fnTok: u32) -> bool {
        ownerToken == 0xFFFF_FFFF && (fnTok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[fnTok as usize], 0x6E69616D, len: 4)
    }

    private static fun retTypeNodeOf(_ ast: Span<u32>, _ extra: Span<u32>, functionNode: u32) -> u32 {
        let metaOff = AstArena.nodeA(ast, functionNode) as usize
        metaOff +% 2 < extra.count ? extra[metaOff +% 2] : 0
    }

    private static fun emitOneFunctionBody(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        functionNode: u32, ownerToken: u32, returnType: u32, body: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        if cur.count >= 32 {
            cur[30] = 0
            cur[31] = returnType == 0 ? 1 : 0
        }
        C11Raii.resetScope(&cur, retTypeNode: C11AstEmit.retTypeNodeOf(ast, extra, functionNode: functionNode))
        C11Buf.putW(&out, &cur, 0x0A7B20, len: 3)
        C11StmtEmit.emitBlockBody(src, tokens, ast, extra, body, tailReturn: returnType != 0, &out, &cur)
        C11Buf.putW(&out, &cur, 0x0A7D, len: 2)
        if C11Prop.isInstanceGetter(ast, extra, functionNode: functionNode) {
            C11Prop.emitGetterByValTrampoline(src, tokens, ast, extra, functionNode: functionNode, ownerToken: ownerToken, prototypeOnly: false, &out, &cur)
        }
    }

    private static fun tryEmitSpecialFunction(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        functionNode: u32, ownerToken: u32, body: u32, prototypeOnly: bool, out: inout Span<u8>, cur: inout Span<u32>
    ) -> bool {
        if body == 0 {
            if prototypeOnly && (AstArena.nodeAux(ast, functionNode) & 2) != 0 {
                C11AstEmit.emitNativeExtern(src, tokens, ast, extra, functionNode: functionNode, &out, &cur)
            }
            return true
        }
        let scalarExpr: u32 = C11Prop.scalarStaticLetExpr(ast, extra, functionNode: functionNode)
        if scalarExpr != 0 {
            if prototypeOnly {
                C11Prop.emitScalarStaticLetMacro(src, tokens, ast, extra, functionNode: functionNode, ownerToken: ownerToken, exprNode: scalarExpr, &out, &cur)
            }
            return true
        }
        if C11AstEmit.isMainToken(src, tokens, ownerToken: ownerToken, fnTok: AstArena.nodeToken(ast, functionNode)) {
            if !prototypeOnly {
                C11Buf.putB(&out, &cur, 10)
                C11AstEmit.emitMainEntry(src, tokens, ast, extra, body: body, &out, &cur)
            }
            return true
        }
        false
    }

    private static fun emitOneFunction(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        functionNode: u32, ownerToken: u32, prototypeOnly: bool, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let body: u32 = AstArena.nodeB(ast, functionNode)
        if C11AstEmit.tryEmitSpecialFunction(src, tokens, ast, extra, functionNode: functionNode, ownerToken: ownerToken, body: body, prototypeOnly: prototypeOnly, &out, &cur) {
            return
        }
        if !prototypeOnly { C11Buf.putB(&out, &cur, 10) }
        if ownerToken != 0xFFFF_FFFF || (AstArena.nodeAux(ast, functionNode) & 1) == 0 {
            C11Buf.putW(&out, &cur, 0x204E465F4C41, len: 6)
        }
        let returnType: u32 = C11AstEmit.emitFunctionSignature(src, tokens, ast, extra, functionNode: functionNode, ownerToken: ownerToken, &out, &cur)
        if prototypeOnly {
            C11Buf.putW(&out, &cur, 0x0A3B, len: 2)
            if C11Prop.isInstanceGetter(ast, extra, functionNode: functionNode) {
                C11Prop.emitGetterByValTrampoline(src, tokens, ast, extra, functionNode: functionNode, ownerToken: ownerToken, prototypeOnly: true, &out, &cur)
            }
            return
        }
        C11AstEmit.emitOneFunctionBody(src, tokens, ast, extra, functionNode: functionNode, ownerToken: ownerToken, returnType: returnType, body: body, &out, &cur)
    }

    private static fun emitStructPass(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        stateNode: u32, prototypeOnly: bool, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        if prototypeOnly {
            C11AstEmit.emitStructTypedef(src, tokens, ast, extra, stateNode: stateNode, &out, &cur)
        }
        C11Prop.indexStructMembers(src, tokens, ast, extra, stateNode: stateNode, &cur)
        let stateToken: u32 = AstArena.nodeToken(ast, stateNode)
        let mOffset = AstArena.nodeA(ast, stateNode) as usize
        let mCount = AstArena.nodeB(ast, stateNode) as usize
        for j in 0..mCount {
            if mOffset +% j < extra.count && AstArena.nodeKind(ast, extra[mOffset +% j]) == AstKind.funDeclaration() {
                C11AstEmit.emitOneFunction(src, tokens, ast, extra, functionNode: extra[mOffset +% j], ownerToken: stateToken, prototypeOnly: prototypeOnly, &out, &cur)
            }
        }
    }

    /// Pre-indexes all struct members in `moduleRoot` into `cur[64..1024)` so forward/order-independent
    /// references to computed properties and `static let` constants resolve cleanly in body emission.
    private static fun preIndexModuleProps(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, cur: inout Span<u32>
    ) {
        let dOffset = AstArena.nodeA(ast, moduleRoot) as usize
        let dCount = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..dCount {
            if dOffset +% i >= extra.count { break }
            let d: u32 = extra[dOffset +% i]
            if AstArena.nodeKind(ast, d) == AstKind.structDeclaration() {
                C11Prop.indexStructMembers(src, tokens, ast, extra, stateNode: d, &cur)
            }
        }
    }

    /// Emits a complete module's forward prototypes (`proto_only == true`) or definitions into `out`.
    pub static fun emitModulePass(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, prototypeOnly: bool, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        if !prototypeOnly {
            C11AstEmit.preIndexModuleProps(src, tokens, ast, extra, moduleRoot: moduleRoot, &cur)
        }
        let dOffset = AstArena.nodeA(ast, moduleRoot) as usize
        let dCount = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..dCount {
            if dOffset +% i >= extra.count {
                break
            }
            let d: u32 = extra[dOffset +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.enumDeclaration() && prototypeOnly {
                C11AstEmit.emitEnumTypedef(src, tokens, ast, extra, enNode: d, &out, &cur)
            } else if dk == AstKind.funDeclaration() {
                C11AstEmit.emitOneFunction(src, tokens, ast, extra, functionNode: d, ownerToken: 0xFFFF_FFFF, prototypeOnly: prototypeOnly, &out, &cur)
            } else if dk == AstKind.structDeclaration() {
                C11AstEmit.emitStructPass(src, tokens, ast, extra, stateNode: d, prototypeOnly: prototypeOnly, &out, &cur)
            } else if dk == AstKind.testDeclaration() && cur.count >= 8 && cur[7] != 0 {
                C11AstEmit.emitTestFunction(src, tokens, ast, extra, testNode: d, prototypeOnly: prototypeOnly, &out, &cur)
            }
        }
    }
}

/// Exported `al` C-ABI full-subset C11 emitter entry points (SH3/SH6/SH9).
pub fun al_emit_c11_prelude(out: inout Span<u8>, cur: inout Span<u32>) {
    C11Buf.putPrelude(&out, &cur)
    C11RtEmit.emitRuntimeHelpers(&out, &cur)
}

pub fun al_emit_c11_module_pass(
    _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
    moduleRoot: u32, prototypeOnly: u32, out: inout Span<u8>, cur: inout Span<u32>
) {
    C11AstEmit.emitModulePass(src, tokens, ast, extra, moduleRoot: moduleRoot, prototypeOnly: prototypeOnly != 0, &out, &cur)
}

test "C11AstEmit emits valid ANSI C11 prelude and handles empty module pass cleanly" {
    var out = Span<u8>(heap: 16_384)
    var cur = Span<u32>(stack: 8)
    al_emit_c11_prelude(&out, &cur)
    expect(cur[0] > 500 && out[0] == '#')
    let src: Span<u8> = "mod m"
    var toks = Span<u64>(stack: 2)
    var ast = Span<u32>(stack: 16)
    var extra = Span<u32>(stack: 4)
    var st = Span<u32>(stack: 8)
    st[1] = 1
    let root: u32 = AstArena.alloc(&ast, &st, kind: AstKind.moduleNode(), aux: 0, tok: 0, a: 0, b: 0)
    let before: u32 = cur[0]
    al_emit_c11_module_pass(src, toks, ast, extra, moduleRoot: root, prototypeOnly: 1, &out, &cur)
    expect(cur[0] == before)
}
