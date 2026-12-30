/// `al` Stage-1/2 C11 declaration, struct, protocol-synthesis (`t640`), test & module emitter over `AstArena` (SH3/SH6).
proven mod compiler.emit.c11_ast

use compiler.ast.arena
use compiler.emit.c11_buf
use compiler.emit.c11_expr
use compiler.emit.c11_expr_ops
use compiler.emit.c11_opt_wrap
use compiler.emit.c11_prop
use compiler.emit.c11_raii
use compiler.emit.c11_rt
use compiler.emit.c11_stmt
use compiler.parser.cursor
use compiler.sema.layout
use compiler.sema.symbols
use compiler.sema.symbols_ty

/// Module & declaration C11 emitter over `AstArena`.
pub struct C11AstEmit {
    private static fun putTokWrap(_ src: Span<u8>, _ tokens: Span<u64>, _ pre: Span<u8>, tok: u32, _ post: Span<u8>, out: inout Span<u8>, cur: inout Span<u32>) {
        C11ExprOps.putBytes(pre, &out, &cur)
        C11Buf.putToken(src, tokens, tok, &out, &cur)
        C11ExprOps.putBytes(post, &out, &cur)
    }

    private static fun isSpanSema(_ ft: u32) -> bool { ft == 10 || ft == 11 || ft == 12 || ft == 23 || ft == 24 || ft == 28 }
    private static fun isScalarInoutParam(_ ast: Span<u32>, pn: u32, pt: u32) -> bool { (AstArena.nodeAux(ast, pn) & 3) == 1 && !C11AstEmit.isSpanSema(pt) && pt >= 1 && pt <= 8 }
    private static fun recordParamSlot(_ ast: Span<u32>, pn: u32, pt: u32, isInoutSc: bool, cur: inout Span<u32>) {
        if !(pt == SemaTy.typeUser || isInoutSc) || cur.count < 32 { return }
        let ln = cur[6] as usize
        if ln >= 12 { return }
        cur[8 +% (ln *% 2)] = AstArena.nodeToken(ast, pn)
        cur[8 +% (ln *% 2) +% 1] = isInoutSc ? 0xC000_0002 : AstArena.nodeToken(ast, AstArena.nodeA(ast, pn))
        cur[6] = (ln +% 1) as u32
    }
    private static fun emitFunctionParameters(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, pOffset: usize, pCount: usize, ownerToken: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        if pCount == 0 { C11ExprOps.putBytes(b"void", &out, &cur)
            return }
        for i in 0..pCount {
            if i > 0 { C11ExprOps.putBytes(b", ", &out, &cur) }
            if pOffset +% i >= extra.count { continue }
            let pn: u32 = extra[pOffset +% i]
            if (AstArena.nodeAux(ast, pn) & 3) >= 2 && ownerToken != 0xFFFF_FFFF {
                C11AstEmit.putTokWrap(src, tokens, b"", tok: ownerToken, b" *self", &out, &cur)
                if cur.count >= 6 { cur[5] = 1 }
            } else {
                let pt: u32 = C11Buf.putTypeNode(src, tokens, ast, AstArena.nodeA(ast, pn), &out, &cur)
                let isInoutSc: bool = C11AstEmit.isScalarInoutParam(ast, pn: pn, pt: pt)
                C11AstEmit.recordParamSlot(ast, pn: pn, pt: pt, isInoutSc: isInoutSc, &cur)
                C11AstEmit.putTokWrap(src, tokens, isInoutSc ? b" *" : b" ", tok: AstArena.nodeToken(ast, pn), b"", &out, &cur)
            }
        }
    }

    private static fun emitFunctionSignature(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, functionNode: u32, ownerToken: u32, out: inout Span<u8>, cur: inout Span<u32>) -> u32 {
        let mOff = AstArena.nodeA(ast, functionNode) as usize
        if mOff +% 2 >= extra.count { return 0 }
        let returnType: u32 = C11Buf.putTypeNode(src, tokens, ast, extra[mOff +% 2], &out, &cur)
        C11Buf.putB(&out, &cur, 32)
        if ownerToken != 0xFFFF_FFFF { C11AstEmit.putTokWrap(src, tokens, b"", tok: ownerToken, b"__", &out, &cur) }
        C11Buf.putToken(src, tokens, AstArena.nodeToken(ast, functionNode), &out, &cur)
        if C11Prop.isInstanceSetter(ast, functionNode: functionNode) { C11ExprOps.putBytes(b"_set", &out, &cur) }
        C11Buf.putB(&out, &cur, '(')
        if cur.count >= 7 {
            cur[4] = ownerToken
            cur[5] = 0
            cur[6] = 0
        }
        C11AstEmit.emitFunctionParameters(src, tokens, ast, extra, pOffset: extra[mOff] as usize, pCount: extra[mOff +% 1] as usize, ownerToken: ownerToken, &out, &cur)
        C11Buf.putB(&out, &cur, ')')
        returnType
    }

    private static fun emitStructSizeAssert(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, stateNode: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        var offs = Span<u32>(stack: 256)
        var sum = Span<u32>(stack: 4)
        let sAux: u32 = AstArena.nodeAux(ast, stateNode)
        if !SemaLayout.computeStructLayoutFromAst(src, tokens, ast, extra, stateNode: stateNode, cAbiZst: true, &offs, &sum) || sum[0] == 0 { return }
        C11AstEmit.putTokWrap(src, tokens, b"_Static_assert(sizeof(", tok: AstArena.nodeToken(ast, stateNode), b") == ", &out, &cur)
        C11Buf.putU32(&out, &cur, sum[0])
        C11AstEmit.putTokWrap(src, tokens, b" && _Alignof(", tok: AstArena.nodeToken(ast, stateNode), b") == ", &out, &cur)
        C11Buf.putU32(&out, &cur, sum[1])
        if (SemaLayout.packedEndian(sAux) != 0 || (sAux & 32) != 0) && SemaLayout.computePackedStructLayoutFromAst(src, tokens, ast, extra, stateNode: stateNode, &offs, &sum) && sum[0] > 0 {
            C11ExprOps.putBytes(b" && ", &out, &cur)
            C11Buf.putU32(&out, &cur, sum[0])
            C11AstEmit.putTokWrap(src, tokens, b" <= sizeof(", tok: AstArena.nodeToken(ast, stateNode), b")", &out, &cur)
        }
        C11ExprOps.putBytes(b", \"SemaLayout ABI\");\n", &out, &cur)
    }

    private static fun emitStructDefaultInit(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, stateNode: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let mOff = AstArena.nodeA(ast, stateNode) as usize
        let mCnt = AstArena.nodeB(ast, stateNode) as usize
        let stTok: u32 = AstArena.nodeToken(ast, stateNode)
        C11AstEmit.putTokWrap(src, tokens, b"static inline ", tok: stTok, b" _al_def_", &out, &cur)
        C11Buf.putToken(src, tokens, stTok, &out, &cur)
        C11ExprOps.putBytes(b"(void) { ", &out, &cur)
        C11Buf.putToken(src, tokens, stTok, &out, &cur)
        C11ExprOps.putBytes(b" _v = {0}; ", &out, &cur)
        for j in 0..mCnt {
            if mOff +% j >= extra.count { break }
            let m: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, m) != AstKind.fieldDeclaration || AstArena.nodeB(ast, m) == 0 { continue }
            C11AstEmit.putTokWrap(src, tokens, b"_v.", tok: AstArena.nodeToken(ast, m), b" = ", &out, &cur)
            C11ExprEmit.emitExpression(src, tokens, ast, extra, AstArena.nodeB(ast, m), &out, &cur)
            C11ExprOps.putBytes(b"; ", &out, &cur)
        }
        C11ExprOps.putBytes(b"return _v; }\n", &out, &cur)
    }

    private static fun emitStructTypedef(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, stateNode: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let mOff = AstArena.nodeA(ast, stateNode) as usize
        let mCnt = AstArena.nodeB(ast, stateNode) as usize
        var hasFields = false
        for j in 0..mCnt { if mOff +% j < extra.count && AstArena.nodeKind(ast, extra[mOff +% j]) == AstKind.fieldDeclaration { hasFields = true } }
        if !hasFields { return }
        C11ExprOps.putBytes(b"typedef struct { ", &out, &cur)
        for j in 0..mCnt {
            if mOff +% j < extra.count && AstArena.nodeKind(ast, extra[mOff +% j]) == AstKind.fieldDeclaration {
                let m: u32 = extra[mOff +% j]
                let _ft: u32 = C11Buf.putTypeNode(src, tokens, ast, AstArena.nodeA(ast, m), &out, &cur)
                C11AstEmit.putTokWrap(src, tokens, b" ", tok: AstArena.nodeToken(ast, m), b"; ", &out, &cur)
            }
        }
        C11AstEmit.putTokWrap(src, tokens, b"} ", tok: AstArena.nodeToken(ast, stateNode), b";\n", &out, &cur)
        C11AstEmit.emitStructSizeAssert(src, tokens, ast, extra, stateNode: stateNode, &out, &cur)
        C11AstEmit.emitStructDefaultInit(src, tokens, ast, extra, stateNode: stateNode, &out, &cur)
    }

    private static fun emitFieldEq(_ src: Span<u8>, _ tokens: Span<u64>, ft: u32, ftok: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        if ft == 9 {
            C11AstEmit.putTokWrap(src, tokens, b"(self->", tok: ftok, b" == other.", &out, &cur)
            C11AstEmit.putTokWrap(src, tokens, b"", tok: ftok, b" || (self->", &out, &cur)
            C11AstEmit.putTokWrap(src, tokens, b"", tok: ftok, b" && other.", &out, &cur)
            C11AstEmit.putTokWrap(src, tokens, b"", tok: ftok, b" && strcmp(self->", &out, &cur)
            C11AstEmit.putTokWrap(src, tokens, b"", tok: ftok, b", other.", &out, &cur)
            C11AstEmit.putTokWrap(src, tokens, b"", tok: ftok, b") == 0))", &out, &cur)
        } else if C11AstEmit.isSpanSema(ft) {
            C11AstEmit.putTokWrap(src, tokens, b"(self->", tok: ftok, b".count == other.", &out, &cur)
            C11AstEmit.putTokWrap(src, tokens, b"", tok: ftok, b".count && (self->", &out, &cur)
            C11AstEmit.putTokWrap(src, tokens, b"", tok: ftok, b".count == 0 || memcmp(self->", &out, &cur)
            C11AstEmit.putTokWrap(src, tokens, b"", tok: ftok, b".ptr, other.", &out, &cur)
            C11AstEmit.putTokWrap(src, tokens, b"", tok: ftok, b".ptr, self->", &out, &cur)
            C11AstEmit.putTokWrap(src, tokens, b"", tok: ftok, b".count * sizeof(*self->", &out, &cur)
            C11AstEmit.putTokWrap(src, tokens, b"", tok: ftok, b".ptr)) == 0))", &out, &cur)
        } else if ft >= 13 && ft <= 16 {
            C11AstEmit.putTokWrap(src, tokens, b"(memcmp(&self->", tok: ftok, b", &other.", &out, &cur)
            C11AstEmit.putTokWrap(src, tokens, b"", tok: ftok, b", sizeof(self->", &out, &cur)
            C11AstEmit.putTokWrap(src, tokens, b"", tok: ftok, b")) == 0)", &out, &cur)
        } else {
            C11AstEmit.putTokWrap(src, tokens, b"(self->", tok: ftok, b" == other.", &out, &cur)
            C11AstEmit.putTokWrap(src, tokens, b"", tok: ftok, b")", &out, &cur)
        }
    }

    private static fun emitFieldHash(_ src: Span<u8>, _ tokens: Span<u64>, ft: u32, ftok: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        if ft == 9 {
            C11AstEmit.putTokWrap(src, tokens, b"  if (self->", tok: ftok, b") { for (const char *_q = self->", &out, &cur)
            C11AstEmit.putTokWrap(src, tokens, b"", tok: ftok, b"; *_q; ++_q) _h = (_h ^ (uint64_t)(unsigned char)*_q) * 1099511628211ULL; }\n", &out, &cur)
        } else if C11AstEmit.isSpanSema(ft) {
            C11AstEmit.putTokWrap(src, tokens, b"  _h = (_h ^ (uint64_t)self->", tok: ftok, b".count) * 1099511628211ULL;\n  for (size_t _i = 0; _i < self->", &out, &cur)
            C11AstEmit.putTokWrap(src, tokens, b"", tok: ftok, b".count; ++_i) _h = (_h ^ (uint64_t)self->", &out, &cur)
            C11AstEmit.putTokWrap(src, tokens, b"", tok: ftok, b".ptr[_i]) * 1099511628211ULL;\n", &out, &cur)
        } else if ft >= 13 && ft <= 16 {
            C11AstEmit.putTokWrap(src, tokens, b"  { const unsigned char *_bp = (const unsigned char *)&self->", tok: ftok, b"; for (size_t _i = 0; _i < sizeof(self->", &out, &cur)
            C11AstEmit.putTokWrap(src, tokens, b"", tok: ftok, b"); ++_i) _h = (_h ^ (uint64_t)_bp[_i]) * 1099511628211ULL; }\n", &out, &cur)
        } else {
            C11AstEmit.putTokWrap(src, tokens, b"  _h = (_h ^ (uint64_t)(self->", tok: ftok, b")) * 1099511628211ULL;\n", &out, &cur)
        }
    }

    private static fun isSignedIntSema(_ ft: u32) -> bool { ft == 6 || ft == 7 || ft == 40 || ft == 41 }
    private static fun isUnsignedIntSema(_ ft: u32) -> bool { ft == 2 || ft == 3 || ft == 4 || ft == 5 || ft == 8 }

    private static fun emitFieldDesc(_ src: Span<u8>, _ tokens: Span<u64>, ft: u32, ftok: u32, idx: usize, out: inout Span<u8>, cur: inout Span<u32>) {
        if idx > 0 { C11ExprOps.putBytes(b"  if (_p + 2 < sizeof(_b)) { _b[_p++] = ','; _b[_p++] = ' '; }\n", &out, &cur) }
        C11AstEmit.putTokWrap(src, tokens, b"  { const char *_k = \"", tok: ftok, b"=\"; for (; *_k && _p + 1 < sizeof(_b); ++_k) _b[_p++] = *_k; }\n", &out, &cur)
        if ft == 1 {
            C11AstEmit.putTokWrap(src, tokens, b"  { const char *_v = self->", tok: ftok, b" ? \"true\" : \"false\"; for (; *_v && _p + 1 < sizeof(_b); ++_v) _b[_p++] = *_v; }\n", &out, &cur)
        } else if ft == 9 {
            C11AstEmit.putTokWrap(src, tokens, b"  { const char *_v = self->", tok: ftok, b" ? self->", &out, &cur)
            C11AstEmit.putTokWrap(src, tokens, b"", tok: ftok, b" : \"nil\"; for (; *_v && _p + 1 < sizeof(_b); ++_v) _b[_p++] = *_v; }\n", &out, &cur)
        } else if C11AstEmit.isSignedIntSema(ft) {
            C11AstEmit.putTokWrap(src, tokens, b"  { int64_t _sv = (int64_t)self->", tok: ftok, b"; uint64_t _u = _sv < 0 ? (0ULL - (uint64_t)_sv) : (uint64_t)_sv; if (_sv < 0 && _p + 1 < sizeof(_b)) _b[_p++] = '-'; char _d[24]; size_t _dn = 0; do { _d[_dn++] = (char)('0' + (_u % 10ULL)); _u /= 10ULL; } while (_u); while (_dn && _p + 1 < sizeof(_b)) _b[_p++] = _d[--_dn]; }\n", &out, &cur)
        } else if C11AstEmit.isUnsignedIntSema(ft) {
            C11AstEmit.putTokWrap(src, tokens, b"  { uint64_t _u = (uint64_t)self->", tok: ftok, b"; char _d[24]; size_t _dn = 0; do { _d[_dn++] = (char)('0' + (_u % 10ULL)); _u /= 10ULL; } while (_u); while (_dn && _p + 1 < sizeof(_b)) _b[_p++] = _d[--_dn]; }\n", &out, &cur)
        } else {
            C11ExprOps.putBytes(b"  if (_p + 3 < sizeof(_b)) { _b[_p++] = '.'; _b[_p++] = '.'; _b[_p++] = '.'; }\n", &out, &cur)
        }
    }

    private static fun beginTuGuard(out: inout Span<u8>, cur: inout Span<u32>, fixedTu: u32) {
        var tu: u32 = fixedTu
        if fixedTu == 0xFFFF_FFFF {
            tu = cur.count >= 63 ? (cur[62] & 7) : 0
            if cur.count >= 63 { cur[62] = cur[62] +% 1 }
        }
        C11ExprOps.putBytes(b"\n#if !defined(AL_SEED_TU) || AL_SEED_TU == ", &out, &cur)
        C11Buf.putU32(&out, &cur, tu)
        C11Buf.putB(&out, &cur, 10)
    }
    private static fun endTuGuard(out: inout Span<u8>, cur: inout Span<u32>) { C11ExprOps.putBytes(b"#endif\n", &out, &cur) }

    private static fun emitStructSynthEq(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, stateNode: u32, protoOnly: bool, out: inout Span<u8>, cur: inout Span<u32>) {
        let stTok: u32 = AstArena.nodeToken(ast, stateNode)
        if !protoOnly { C11AstEmit.beginTuGuard(&out, &cur, fixedTu: 0xFFFF_FFFF) }
        C11AstEmit.putTokWrap(src, tokens, b"AL_FN bool ", tok: stTok, b"__equals(const ", &out, &cur)
        C11AstEmit.putTokWrap(src, tokens, b"", tok: stTok, b" *self, ", &out, &cur)
        C11AstEmit.putTokWrap(src, tokens, b"", tok: stTok, protoOnly ? b" other);\n" : b" other) {\n  return ", &out, &cur)
        if protoOnly { return }
        let mOff = AstArena.nodeA(ast, stateNode) as usize
        let mCnt = AstArena.nodeB(ast, stateNode) as usize
        var fIdx: usize = 0
        for j in 0..mCnt {
            if mOff +% j >= extra.count { break }
            let m: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, m) != AstKind.fieldDeclaration { continue }
            if fIdx > 0 { C11ExprOps.putBytes(b" && ", &out, &cur) }
            C11AstEmit.emitFieldEq(src, tokens, ft: SemaTable.resolveType(src, tokens, ast, AstArena.nodeA(ast, m)), ftok: AstArena.nodeToken(ast, m), &out, &cur)
            fIdx +%= 1
        }
        if fIdx == 0 { C11ExprOps.putBytes(b"((void)self, (void)other, true)", &out, &cur) }
        C11ExprOps.putBytes(b";\n}\n", &out, &cur)
        C11AstEmit.endTuGuard(&out, &cur)
    }

    private static fun emitStructSynthHash(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, stateNode: u32, protoOnly: bool, out: inout Span<u8>, cur: inout Span<u32>) {
        let stTok: u32 = AstArena.nodeToken(ast, stateNode)
        if !protoOnly { C11AstEmit.beginTuGuard(&out, &cur, fixedTu: 0xFFFF_FFFF) }
        C11AstEmit.putTokWrap(src, tokens, b"AL_FN uint64_t ", tok: stTok, b"__hash(const ", &out, &cur)
        C11AstEmit.putTokWrap(src, tokens, b"", tok: stTok, protoOnly ? b" *self);\n" : b" *self) {\n  uint64_t _h = 14695981039346656037ULL;\n  (void)self;\n", &out, &cur)
        if protoOnly { return }
        let mOff = AstArena.nodeA(ast, stateNode) as usize
        for j in 0..(AstArena.nodeB(ast, stateNode) as usize) {
            if mOff +% j >= extra.count { break }
            let m: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, m) == AstKind.fieldDeclaration { C11AstEmit.emitFieldHash(src, tokens, ft: SemaTable.resolveType(src, tokens, ast, AstArena.nodeA(ast, m)), ftok: AstArena.nodeToken(ast, m), &out, &cur) }
        }
        C11ExprOps.putBytes(b"  return _h;\n}\n", &out, &cur)
        C11AstEmit.endTuGuard(&out, &cur)
    }
    private static fun emitStructSynthDesc(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, stateNode: u32, protoOnly: bool, out: inout Span<u8>, cur: inout Span<u32>) {
        let stTok: u32 = AstArena.nodeToken(ast, stateNode)
        if !protoOnly { C11AstEmit.beginTuGuard(&out, &cur, fixedTu: 0xFFFF_FFFF) }
        C11AstEmit.putTokWrap(src, tokens, b"AL_FN const char *", tok: stTok, b"__description(const ", &out, &cur)
        C11AstEmit.putTokWrap(src, tokens, b"", tok: stTok, protoOnly ? b" *self);\n" : b" *self) {\n  static _Thread_local char _b[1024];\n  size_t _p = 0;\n  (void)self;\n", &out, &cur)
        if protoOnly { return }
        C11AstEmit.putTokWrap(src, tokens, b"  { const char *_k = \"", tok: stTok, b"(\"; for (; *_k && _p + 1 < sizeof(_b); ++_k) _b[_p++] = *_k; }\n", &out, &cur)
        let mOff = AstArena.nodeA(ast, stateNode) as usize
        var fIdx: usize = 0
        for j in 0..(AstArena.nodeB(ast, stateNode) as usize) {
            if mOff +% j >= extra.count { break }
            let m: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, m) == AstKind.fieldDeclaration { C11AstEmit.emitFieldDesc(src, tokens, ft: SemaTable.resolveType(src, tokens, ast, AstArena.nodeA(ast, m)), ftok: AstArena.nodeToken(ast, m), idx: fIdx, &out, &cur)
                fIdx +%= 1 }
        }
        C11ExprOps.putBytes(b"  if (_p + 1 < sizeof(_b)) _b[_p++] = ')';\n  _b[_p] = '\\0';\n  return _b;\n}\n", &out, &cur)
        C11AstEmit.endTuGuard(&out, &cur)
    }
    private static fun emitTestFunction(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, testNode: u32, prototypeOnly: bool, out: inout Span<u8>, cur: inout Span<u32>) {
        if cur.count < 4 { return }
        let tid: u32 = cur[3]
        cur[3] = tid +% 1
        let body: u32 = AstArena.nodeB(ast, testNode)
        if !prototypeOnly { C11AstEmit.beginTuGuard(&out, &cur, fixedTu: 0xFFFF_FFFF)
            C11ExprOps.hoistSpanLiteralsInFn(src, tokens, ast, extra, body: body, retTypeNode: 0, &out, &cur) }
        C11ExprOps.putBytes(b"bool __al_test_", &out, &cur)
        C11Buf.putU32(&out, &cur, tid)
        C11ExprOps.putBytes(prototypeOnly ? b"(void);\n" : b"(void) {\n", &out, &cur)
        if prototypeOnly { return }
        if cur.count >= 7 { cur[4] = 0xFFFF_FFFF
            cur[5] = 0
            cur[6] = 0 }
        C11StmtEmit.emitBlockBody(src, tokens, ast, extra, body, tailReturn: true, &out, &cur)
        C11ExprOps.putBytes(b"}\n", &out, &cur)
        C11AstEmit.endTuGuard(&out, &cur)
    }
    private static fun rawEnumSemaTy(_ rc: u32) -> u32 { rc == 1 ? SemaTy.typeU8 : (rc == 2 ? SemaTy.typeU16 : (rc == 4 ? SemaTy.typeU64 : (rc == 5 ? SemaTy.typeI8 : (rc == 6 ? SemaTy.typeI16 : (rc == 7 ? SemaTy.typeI32 : (rc == 8 ? SemaTy.typeI64 : SemaTy.typeU32)))))) }

    private static fun emitRawEnumTypedef(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, enNode: u32, rawCode: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let cOffset = AstArena.nodeA(ast, enNode) as usize
        let cCount = AstArena.nodeB(ast, enNode) as usize
        let enToken: u32 = AstArena.nodeToken(ast, enNode)
        C11ExprOps.putBytes(b"typedef ", &out, &cur)
        C11Buf.putCType(&out, &cur, C11AstEmit.rawEnumSemaTy(rawCode))
        C11AstEmit.putTokWrap(src, tokens, b" ", tok: enToken, b";\n", &out, &cur)
        var prevTok: u32 = 0xFFFF_FFFF
        for i in 0..cCount {
            if cOffset +% i >= extra.count { break }
            let cn: u32 = extra[cOffset +% i]
            if AstArena.nodeKind(ast, cn) != AstKind.enumCase { continue }
            let ctok: u32 = AstArena.nodeToken(ast, cn)
            C11AstEmit.putTokWrap(src, tokens, b"#define ", tok: enToken, b"__", &out, &cur)
            C11AstEmit.putTokWrap(src, tokens, b"", tok: ctok, b" ((", &out, &cur)
            C11AstEmit.putTokWrap(src, tokens, b"", tok: enToken, b")(", &out, &cur)
            let valueE: u32 = AstArena.nodeA(ast, cn)
            if valueE != 0 { C11ExprEmit.emitExpression(src, tokens, ast, extra, valueE, &out, &cur) }
            else if prevTok == 0xFFFF_FFFF { C11Buf.putB(&out, &cur, 48) }
            else {
                C11AstEmit.putTokWrap(src, tokens, b"", tok: enToken, b"__", &out, &cur)
                C11AstEmit.putTokWrap(src, tokens, b"", tok: prevTok, b" + 1", &out, &cur)
            }
            C11ExprOps.putBytes(b"))\n", &out, &cur)
            C11OptWrap.emitDotMacro(src, tokens, enTok: enToken, caseTok: ctok, &out, &cur)
            prevTok = ctok
        }
    }

    private static fun emitEnumTypedef(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, enNode: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let rawCode: u32 = (AstArena.nodeAux(ast, enNode) >> 2) & 0xF
        if rawCode != 0 {
            C11AstEmit.emitRawEnumTypedef(src, tokens, ast, extra, enNode: enNode, rawCode: rawCode, &out, &cur)
            return
        }
        let cOffset = AstArena.nodeA(ast, enNode) as usize
        let cCount = AstArena.nodeB(ast, enNode) as usize
        let enToken: u32 = AstArena.nodeToken(ast, enNode)
        C11ExprOps.putBytes(b"typedef enum { ", &out, &cur)
        var emitted: u32 = 0
        for i in 0..cCount {
            if cOffset +% i >= extra.count { break }
            let cn: u32 = extra[cOffset +% i]
            if AstArena.nodeKind(ast, cn) != AstKind.enumCase { continue }
            if emitted > 0 { C11ExprOps.putBytes(b", ", &out, &cur) }
            C11AstEmit.putTokWrap(src, tokens, b"", tok: enToken, b"__", &out, &cur)
            C11Buf.putToken(src, tokens, AstArena.nodeToken(ast, cn), &out, &cur)
            let valueE: u32 = AstArena.nodeA(ast, cn)
            if valueE != 0 {
                C11ExprOps.putBytes(b" = ", &out, &cur)
                C11ExprEmit.emitExpression(src, tokens, ast, extra, valueE, &out, &cur)
            }
            emitted +%= 1
        }
        C11ExprOps.putBytes(b" } ", &out, &cur)
        C11Buf.putToken(src, tokens, enToken, &out, &cur)
        C11ExprOps.putBytes(b";\n", &out, &cur)
        for i in 0..cCount { if cOffset +% i < extra.count && AstArena.nodeKind(ast, extra[cOffset +% i]) == AstKind.enumCase { C11OptWrap.emitDotMacro(src, tokens, enTok: enToken, caseTok: AstArena.nodeToken(ast, extra[cOffset +% i]), &out, &cur) } }
    }

    private static fun seenExtern(_ src: Span<u8>, _ tokens: Span<u64>, functionToken: u32, cur: inout Span<u32>) -> bool {
        if cur.count < 30 || (functionToken as usize) >= tokens.count { return false }
        let h: u32 = (AstArena.tokenHash(src, tokens[functionToken as usize]) as u32) | 1
        for k in 10..30 {
            if cur[k] == h { return true }
            if cur[k] == 0 {
                cur[k] = h
                return false
            }
        }
        false
    }

    private static fun emitNativeExtern(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, functionNode: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        let fnTok: u32 = AstArena.nodeToken(ast, functionNode)
        if C11AstEmit.seenExtern(src, tokens, fnTok, &cur) { return }
        if (fnTok as usize) < tokens.count && (AstArena.tokenIsWord(src, tokens[fnTok as usize], 0x64697074696177, len: 7) || AstArena.tokenIsWord(src, tokens[fnTok as usize], 0x766E65746567, len: 6)) { return }
        if (fnTok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[fnTok as usize], 0x6E65706F, len: 4) {
            C11ExprOps.putBytes(b"extern int32_t open(const char *, int32_t, ...);\n", &out, &cur)
            return
        }
        C11ExprOps.putBytes(b"extern ", &out, &cur)
        let _r: u32 = C11AstEmit.emitFunctionSignature(src, tokens, ast, extra, functionNode: functionNode, ownerToken: 0xFFFF_FFFF, &out, &cur)
        C11ExprOps.putBytes(b";\n", &out, &cur)
    }

    private static fun emitMainEntry(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, body: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        C11AstEmit.beginTuGuard(&out, &cur, fixedTu: 0)
        C11ExprOps.hoistSpanLiteralsInFn(src, tokens, ast, extra, body: body, retTypeNode: 0, &out, &cur)
        C11ExprOps.putBytes(b"int main(int argc, char**v_) { const char*argv=(const char*)v_;\n(void)argc; (void)argv;\n", &out, &cur)
        if cur.count >= 32 {
            cur[30] = 0
            cur[31] = 0
        }
        C11Raii.resetScope(&cur, retTypeNode: 0xFFFF_FFFE)
        C11StmtEmit.emitBlockBody(src, tokens, ast, extra, body, tailReturn: true, &out, &cur)
        C11ExprOps.putBytes(b"}\n", &out, &cur)
        C11AstEmit.endTuGuard(&out, &cur)
    }

    private static fun isMainToken(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, fnTok: u32) -> bool { ownerToken == 0xFFFF_FFFF && (fnTok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[fnTok as usize], 0x6E69616D, len: 4) }
    private static fun retTypeNodeOf(_ ast: Span<u32>, _ extra: Span<u32>, functionNode: u32) -> u32 {
        let metaOff = AstArena.nodeA(ast, functionNode) as usize
        metaOff +% 2 < extra.count ? extra[metaOff +% 2] : 0
    }

    private static fun emitOneFunctionBody(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, functionNode: u32, ownerToken: u32, returnType: u32, body: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        if cur.count >= 32 {
            cur[30] = 0
            cur[31] = returnType == 0 ? 1 : 0
        }
        C11Raii.resetScope(&cur, retTypeNode: C11AstEmit.retTypeNodeOf(ast, extra, functionNode: functionNode))
        C11ExprOps.putBytes(b" {\n", &out, &cur)
        C11StmtEmit.emitBlockBody(src, tokens, ast, extra, body, tailReturn: returnType != 0, &out, &cur)
        C11ExprOps.putBytes(b"}\n", &out, &cur)
        if C11Prop.isInstanceGetter(ast, extra, functionNode: functionNode) {
            C11Prop.emitGetterByValTrampoline(src, tokens, ast, extra, functionNode: functionNode, ownerToken: ownerToken, prototypeOnly: false, &out, &cur)
        }
    }

    private static fun tryEmitSpecialFunction(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, functionNode: u32, ownerToken: u32, body: u32, prototypeOnly: bool, out: inout Span<u8>, cur: inout Span<u32>) -> bool {
        if C11ExprOps.isSkippableSynthOrOpFun(src, tokens, ast, extra, functionNode: functionNode) { return true }
        if body == 0 {
            if prototypeOnly && (AstArena.nodeAux(ast, functionNode) & 2) != 0 { C11AstEmit.emitNativeExtern(src, tokens, ast, extra, functionNode: functionNode, &out, &cur) }
            return true
        }
        let scalarExpr: u32 = C11Prop.scalarStaticLetExpr(ast, extra, functionNode: functionNode)
        if scalarExpr != 0 {
            if prototypeOnly { C11Prop.emitScalarStaticLetMacro(src, tokens, ast, extra, functionNode: functionNode, ownerToken: ownerToken, exprNode: scalarExpr, &out, &cur) }
            return true
        }
        if C11AstEmit.isMainToken(src, tokens, ownerToken: ownerToken, fnTok: AstArena.nodeToken(ast, functionNode)) {
            if !prototypeOnly { C11AstEmit.emitMainEntry(src, tokens, ast, extra, body: body, &out, &cur) }
            return true
        }
        false
    }

    private static fun emitOneFunction(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, functionNode: u32, ownerToken: u32, prototypeOnly: bool, out: inout Span<u8>, cur: inout Span<u32>) {
        let body: u32 = AstArena.nodeB(ast, functionNode)
        if C11AstEmit.tryEmitSpecialFunction(src, tokens, ast, extra, functionNode: functionNode, ownerToken: ownerToken, body: body, prototypeOnly: prototypeOnly, &out, &cur) { return }
        if !prototypeOnly {
            C11AstEmit.beginTuGuard(&out, &cur, fixedTu: 0xFFFF_FFFF)
            C11ExprOps.hoistSpanLiteralsInFn(src, tokens, ast, extra, body: body, retTypeNode: C11AstEmit.retTypeNodeOf(ast, extra, functionNode: functionNode), &out, &cur)
        }
        if ownerToken != 0xFFFF_FFFF || (AstArena.nodeAux(ast, functionNode) & 1) == 0 { C11ExprOps.putBytes(b"AL_FN ", &out, &cur) }
        let returnType: u32 = C11AstEmit.emitFunctionSignature(src, tokens, ast, extra, functionNode: functionNode, ownerToken: ownerToken, &out, &cur)
        if prototypeOnly {
            C11ExprOps.putBytes(b";\n", &out, &cur)
            if C11Prop.isInstanceGetter(ast, extra, functionNode: functionNode) { C11Prop.emitGetterByValTrampoline(src, tokens, ast, extra, functionNode: functionNode, ownerToken: ownerToken, prototypeOnly: true, &out, &cur) }
            return
        }
        C11AstEmit.emitOneFunctionBody(src, tokens, ast, extra, functionNode: functionNode, ownerToken: ownerToken, returnType: returnType, body: body, &out, &cur)
        C11AstEmit.endTuGuard(&out, &cur)
    }

    private static fun emitStructPass(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, stateNode: u32, prototypeOnly: bool, out: inout Span<u8>, cur: inout Span<u32>) {
        if prototypeOnly { C11AstEmit.emitStructTypedef(src, tokens, ast, extra, stateNode: stateNode, &out, &cur) }
        C11Prop.indexStructMembers(src, tokens, ast, extra, stateNode: stateNode, &cur)
        let protoMask: u32 = C11ExprOps.structProtoMask(src, tokens, ast, extra, stateNode: stateNode)
        if (protoMask & 1) != 0 { C11AstEmit.emitStructSynthEq(src, tokens, ast, extra, stateNode: stateNode, protoOnly: prototypeOnly, &out, &cur) }
        if (protoMask & 2) != 0 { C11AstEmit.emitStructSynthHash(src, tokens, ast, extra, stateNode: stateNode, protoOnly: prototypeOnly, &out, &cur) }
        if (protoMask & 4) != 0 { C11AstEmit.emitStructSynthDesc(src, tokens, ast, extra, stateNode: stateNode, protoOnly: prototypeOnly, &out, &cur) }
        let stateToken: u32 = AstArena.nodeToken(ast, stateNode)
        let mOff = AstArena.nodeA(ast, stateNode) as usize
        for j in 0..(AstArena.nodeB(ast, stateNode) as usize) {
            if mOff +% j < extra.count && AstArena.nodeKind(ast, extra[mOff +% j]) == AstKind.funDeclaration { C11AstEmit.emitOneFunction(src, tokens, ast, extra, functionNode: extra[mOff +% j], ownerToken: stateToken, prototypeOnly: prototypeOnly, &out, &cur) }
        }
    }
    private static fun preIndexModuleProps(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, cur: inout Span<u32>) {
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        for i in 0..(AstArena.nodeB(ast, moduleRoot) as usize) {
            if dOff +% i < extra.count && AstArena.nodeKind(ast, extra[dOff +% i]) == AstKind.structDeclaration { C11Prop.indexStructMembers(src, tokens, ast, extra, stateNode: extra[dOff +% i], &cur) }
        }
    }
    /// Emits a complete module's forward prototypes (`prototypeOnly == true`) or definitions into `out`.
    pub static fun emitModulePass(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, prototypeOnly: bool, out: inout Span<u8>, cur: inout Span<u32>) {
        if !prototypeOnly { C11AstEmit.preIndexModuleProps(src, tokens, ast, extra, moduleRoot: moduleRoot, &cur) }
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        for i in 0..(AstArena.nodeB(ast, moduleRoot) as usize) {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.enumDeclaration && prototypeOnly { C11AstEmit.emitEnumTypedef(src, tokens, ast, extra, enNode: d, &out, &cur) }
            else if dk == AstKind.funDeclaration { C11AstEmit.emitOneFunction(src, tokens, ast, extra, functionNode: d, ownerToken: 0xFFFF_FFFF, prototypeOnly: prototypeOnly, &out, &cur) }
            else if dk == AstKind.structDeclaration { C11AstEmit.emitStructPass(src, tokens, ast, extra, stateNode: d, prototypeOnly: prototypeOnly, &out, &cur) }
            else if dk == AstKind.testDeclaration && cur.count >= 8 && cur[7] != 0 { C11AstEmit.emitTestFunction(src, tokens, ast, extra, testNode: d, prototypeOnly: prototypeOnly, &out, &cur) }
        }
    }
}

/// Exported `al` C-ABI full-subset C11 emitter entry points (SH3/SH6/SH9/t621).
pub fun emitC11Prelude(out: inout Span<u8>, cur: inout Span<u32>) {
    C11Buf.putPrelude(&out, &cur)
    C11RtEmit.emitRuntimeHelpers(&out, &cur)
    C11OptWrap.emitPreludeHelpers(&out, &cur)
    C11ExprOps.putBytes(b"#if defined(AL_SEED_TU)\n#undef AL_FN\n#define AL_FN\nextern _Thread_local int64_t _al_tu_err_flag;\nextern _Thread_local int64_t _al_tu_err_code;\n#if AL_SEED_TU == 0\n_Thread_local int64_t _al_tu_err_flag = 0;\n_Thread_local int64_t _al_tu_err_code = 0;\n#endif\n#define _al_err_flag _al_tu_err_flag\n#define _al_err_code _al_tu_err_code\n#endif\n", &out, &cur)
}

pub fun emitC11ModulePass(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, prototypeOnly: u32, out: inout Span<u8>, cur: inout Span<u32>) { C11AstEmit.emitModulePass(src, tokens, ast, extra, moduleRoot: moduleRoot, prototypeOnly: prototypeOnly != 0, &out, &cur) }
test "C11AstEmit emits valid ANSI C11 prelude and handles empty module pass cleanly" {
    var out = Span<u8>(heap: 16_384)
    var cur = Span<u32>(stack: 8)
    emitC11Prelude(&out, &cur)
    expect(cur[0] > 500 && out[0] == '#')
    let src: Span<u8> = "mod m"
    var toks = Span<u64>(stack: 2)
    var ast = Span<u32>(stack: 16)
    var extra = Span<u32>(stack: 4)
    var st = Span<u32>(stack: 8)
    st[1] = 1
    let root: u32 = AstArena.alloc(&ast, &st, kind: AstKind.moduleNode, aux: 0, tok: 0, a: 0, b: 0)
    let before: u32 = cur[0]
    emitC11ModulePass(src, toks, ast, extra, moduleRoot: root, prototypeOnly: 1, &out, &cur)
    expect(cur[0] == before)
}
