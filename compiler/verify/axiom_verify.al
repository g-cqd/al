/// Self-hosted AX-3 Relational Protocol Axiom Verifier (2-safety / 3-safety AST evaluator, purity & R1 non-vacuity).
///
/// `al`, zero heap allocations:
/// - Rejects impure axiom expressions (`try`, `mut` call arguments, statements, unknown calls).
/// - Inlines pure module/struct helper functions (1- or 2-arg) directly from the parsed `AstArena`.
/// - Relational grid search & R1 non-vacuity live in `bootstrap.verify.axiom_law`.
proven mod compiler.verify.axiom_verify

use compiler.ast.arena
use compiler.emit.llvm_obj
use compiler.lexer.token
use compiler.verify.axiom_env

/// Self-hosted relational 2-safety / 3-safety axiom verifier over flat `AstArena` trees (AX-3).
pub struct AxiomVerifier {
    /// FNV-1a hash of token `ti`.
    pub static fun hashTok(_ src: Span<u8>, _ tokens: Span<u64>, ti: u32) -> u32 {
        AxiomEnv.hashTok(src, tokens, ti: ti)
    }

    private static fun purityOfList(_ ast: Span<u32>, _ extra: Span<u32>, off: usize, n: usize, depth: u32) -> u32 {
        var errs: u32 = 0
        for i in 0..n {
            if off +% i < extra.count {
                errs +%= AxiomVerifier.checkPurity(ast, extra, node: extra[off +% i], depth: depth)
            }
        }
        errs
    }

    private static fun isForbiddenKind(_ k: u32) -> bool {
        k == AstKind.tryExpression || k == AstKind.deferStatement || k == AstKind.assignStatement
    }

    private static fun isUnaryLikeKind(_ k: u32) -> bool {
        k == AstKind.unary || k == AstKind.member || k == AstKind.castExpression
    }

    /// Returns `0` iff `node` is pure and wait-free (rejects `try`, `mut` call args, statements).
    pub static fun checkPurity(_ ast: Span<u32>, _ extra: Span<u32>, node: u32, depth: u32) -> u32 {
        if node == 0 || depth > 64 {
            return 0
        }
        let k: u32 = AstArena.nodeKind(ast, node)
        if AxiomVerifier.isForbiddenKind(k) {
            return 1
        }
        if k == AstKind.callArgument {
            if AstArena.nodeAux(ast, node) != 0 {
                return 1
            }
            return AxiomVerifier.checkPurity(ast, extra, node: AstArena.nodeA(ast, node), depth: depth +% 1)
        }
        if k == AstKind.binary {
            return AxiomVerifier.checkPurity(ast, extra, node: AstArena.nodeA(ast, node), depth: depth +% 1)
            +% AxiomVerifier.checkPurity(ast, extra, node: AstArena.nodeB(ast, node), depth: depth +% 1)
        }
        if AxiomVerifier.isUnaryLikeKind(k) {
            return AxiomVerifier.checkPurity(ast, extra, node: AstArena.nodeA(ast, node), depth: depth +% 1)
        }
        if k != AstKind.call {
            return 0
        }
        AxiomVerifier.checkPurity(ast, extra, node: AstArena.nodeA(ast, node), depth: depth +% 1)
        +% AxiomVerifier.purityOfList(ast, extra, off: AstArena.nodeB(ast, node) as usize, n: AstArena.nodeAux(ast, node) as usize, depth: depth +% 1)
    }

    /// Tagged key in `AxiomEnv` recording signedness (`1` = signed `i8..isize`) for variable or field key `h`.
    pub static fun signKey(_ h: u32) -> u32 spec { effects no_alloc, no_recursion } { h ^ 0x5349_474E }

    /// Returns `true` iff type token `typeNode` names a signed integer type (`i8`/`i16`/`i32`/`i64`/`isize`).
    pub static fun isSignedTypeNode(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, typeNode: u32) -> bool {
        let ti = AstArena.nodeToken(ast, typeNode) as usize
        if typeNode == 0 || ti >= tokens.count { return false }
        let tk: u64 = tokens[ti]
        AstArena.tokenIsWord(src, tk, 0x343669, len: 3) || AstArena.tokenIsWord(src, tk, 0x323369, len: 3)
            || AstArena.tokenIsWord(src, tk, 0x363169, len: 3) || AstArena.tokenIsWord(src, tk, 0x3869, len: 2)
            || AstArena.tokenIsWord(src, tk, 0x657A697369, len: 5)
    }

    private static fun evalEqOp(op: u32, l: u64, r: u64) -> u64 {
        if op == 48 { return l == r ? 1 : 0 }
        if op == 49 { return l != r ? 1 : 0 }
        if op == 66 { return (l != 0 && r != 0) ? 1 : 0 }
        (l != 0 || r != 0) ? 1 : 0
    }

    private static fun evalOrdSigned(op: u32, sl: i64, sr: i64) -> u64 {
        if op == 45 { return sl < sr ? 1 : 0 }
        if op == 50 { return sl <= sr ? 1 : 0 }
        if op == 46 { return sl > sr ? 1 : 0 }
        sl >= sr ? 1 : 0
    }

    private static fun evalOrdOp(op: u32, l: u64, r: u64, isSigned: bool) -> u64 {
        if isSigned { return AxiomVerifier.evalOrdSigned(op: op, sl: l as i64, sr: r as i64) }
        if op == 45 { return l < r ? 1 : 0 }
        if op == 50 { return l <= r ? 1 : 0 }
        if op == 46 { return l > r ? 1 : 0 }
        l >= r ? 1 : 0
    }

    private static fun evalBitOp(op: u32, l: u64, r: u64, ok: inout Span<u32>) -> u64 {
        if op == 65 { return l & r }
        if op == 67 { return l | r }
        if op == 69 { return l ^ r }
        ok[0] = 0
        0
    }

    private static fun evalDivOp(op: u32, l: u64, r: u64, isSigned: bool, ok: inout Span<u32>) -> u64 {
        if r == 0 {
            ok[0] = 0
            return 0
        }
        if isSigned {
            let sl = l as i64
            let sr = r as i64
            if sl == (-9_223_372_036_854_775_807 -% 1) && sr == -1 {
                ok[0] = 0
                return 0
            }
            return (op == 55 ? (sl / sr) : (sl % sr)) as u64
        }
        op == 55 ? l / r : l % r
    }

    private static fun evalArithOp(op: u32, l: u64, r: u64, isSigned: bool, ok: inout Span<u32>) -> u64 {
        if op == 52 || op == 57 { return l +% r }
        if op == 53 || op == 58 { return l -% r }
        if op == 54 || op == 59 { return l *% r }
        if op == 55 || op == 56 { return AxiomVerifier.evalDivOp(op: op, l: l, r: r, isSigned: isSigned, &ok) }
        AxiomVerifier.evalBitOp(op: op, l: l, r: r, &ok)
    }

    private static fun evalBinOp(op: u32, l: u64, r: u64, isSigned: bool, ok: inout Span<u32>) -> u64 {
        if op == 48 || op == 49 || op == 66 || op == 68 { return AxiomVerifier.evalEqOp(op: op, l: l, r: r) }
        if op == 45 || op == 46 || op == 50 || op == 51 { return AxiomVerifier.evalOrdOp(op: op, l: l, r: r, isSigned: isSigned) }
        AxiomVerifier.evalArithOp(op: op, l: l, r: r, isSigned: isSigned, &ok)
    }

    private static fun findFnInDecl(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, decl: u32, fnHash: u32) -> u32 {
        let dk: u32 = AstArena.nodeKind(ast, decl)
        if dk == AstKind.funDeclaration && AxiomVerifier.hashTok(src, tokens, AstArena.nodeToken(ast, decl)) == fnHash {
            return decl
        }
        if dk != AstKind.structDeclaration {
            return 0
        }
        let mOff = AstArena.nodeA(ast, decl) as usize
        let mCnt = AstArena.nodeB(ast, decl) as usize
        for j in 0..mCnt {
            if mOff +% j >= extra.count {
                break
            }
            let m: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, m) == AstKind.funDeclaration && AxiomVerifier.hashTok(src, tokens, AstArena.nodeToken(ast, m)) == fnHash {
                return m
            }
        }
        0
    }

    private static fun findFn(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, fnHash: u32) -> u32 {
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..dCnt {
            if dOff +% i >= extra.count {
                break
            }
            let found: u32 = AxiomVerifier.findFnInDecl(src, tokens, ast, extra, decl: extra[dOff +% i], fnHash: fnHash)
            if found != 0 {
                return found
            }
        }
        0
    }

    private static fun evalFnBody(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, blk: u32, _ fnEnv: Span<u64>, depth: u32, ok: inout Span<u32>
    ) -> u64 {
        if blk == 0 || AstArena.nodeKind(ast, blk) != AstKind.block {
            ok[0] = 0
            return 0
        }
        let off = AstArena.nodeA(ast, blk) as usize
        let n = AstArena.nodeB(ast, blk) as usize
        if n == 0 || off +% (n -% 1) >= extra.count {
            ok[0] = 0
            return 0
        }
        let last: u32 = extra[off +% (n -% 1)]
        let lk: u32 = AstArena.nodeKind(ast, last)
        let exprN: u32 = (lk == AstKind.returnStatement || lk == AstKind.expressionStatement) ? AstArena.nodeA(ast, last) : last
        AxiomVerifier.evalExpr(src, tokens, ast, extra, moduleRoot: moduleRoot, node: exprN, fnEnv, depth: depth +% 1, &ok)
    }

    private static fun bindCallArgs(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, callN: u32, fnNode: u32, pStart: usize,
        _ env: Span<u64>, depth: u32, subEnv: inout Span<u64>, ok: inout Span<u32>
    ) {
        let meta = AstArena.nodeA(ast, fnNode) as usize
        let pOff = extra[meta] as usize
        let pCnt = extra[meta +% 1] as usize
        let aOff = AstArena.nodeB(ast, callN) as usize
        let aCnt = AstArena.nodeAux(ast, callN) as usize
        var pIdx: usize = pStart
        for i in 0..aCnt {
            if aOff +% i >= extra.count || pIdx >= pCnt || pOff +% pIdx >= extra.count {
                break
            }
            let argN: u32 = AstArena.nodeA(ast, extra[aOff +% i])
            let pNode: u32 = extra[pOff +% pIdx]
            let pH: u32 = AxiomVerifier.hashTok(src, tokens, AstArena.nodeToken(ast, pNode))
            if !AxiomVerifier.bindRecordArg(src, tokens, ast, extra, argN: argN, toHash: pH, env, &subEnv) {
                let argV: u64 = AxiomVerifier.evalExpr(src, tokens, ast, extra, moduleRoot: moduleRoot, node: argN, env, depth: depth +% 1, &ok)
                AxiomEnv.push(&subEnv, h: pH, v: argV)
                if AxiomVerifier.isSignedTypeNode(src, tokens, ast, typeNode: AstArena.nodeA(ast, pNode)) {
                    AxiomEnv.push(&subEnv, h: AxiomVerifier.signKey(pH), v: 1)
                }
            }
            pIdx +%= 1
        }
    }

    private static fun copyRecordSigns(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, from: u32, to: u32, _ env: Span<u64>, dst: inout Span<u64>) {
        let sNode = env[1] as u32
        if sNode == 0 { return }
        let mOff = AstArena.nodeA(ast, sNode) as usize
        let mCnt = AstArena.nodeB(ast, sNode) as usize
        var tmp = Span<u64>(stack: 1)
        for j in 0..mCnt {
            if mOff +% j >= extra.count { break }
            let m: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, m) != AstKind.fieldDeclaration { continue }
            let fh: u32 = AxiomEnv.hashTok(src, tokens, ti: AstArena.nodeToken(ast, m))
            if AxiomEnv.lookup(env, h: AxiomVerifier.signKey(AxiomEnv.fieldKey(v: from, f: fh)), &tmp) && tmp[0] != 0 {
                AxiomEnv.push(&dst, h: AxiomVerifier.signKey(AxiomEnv.fieldKey(v: to, f: fh)), v: 1)
            }
        }
    }

    /// Binds a record-valued argument (`b` where `b: Self`) field by field; `false` when `argN` is not a record.
    private static fun bindRecordArg(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        argN: u32, toHash: u32, _ env: Span<u64>, subEnv: inout Span<u64>
    ) -> bool {
        if AstArena.nodeKind(ast, argN) != AstKind.ident { return false }
        let from: u32 = AxiomVerifier.hashTok(src, tokens, AstArena.nodeToken(ast, argN))
        let copied: bool = AxiomEnv.copyRecord(src, tokens, ast, extra, from: from, to: toHash, env, &subEnv)
        if copied { AxiomVerifier.copyRecordSigns(src, tokens, ast, extra, from: from, to: toHash, env, &subEnv) }
        copied
    }

    /// Methods resolve in the conforming struct (`env[1]`) first, then module-wide.
    private static fun resolveCallee(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, callee: u32, ctxStruct: u32) -> u32 {
        let ck: u32 = AstArena.nodeKind(ast, callee)
        if ck != AstKind.ident && ck != AstKind.member {
            return 0
        }
        let h: u32 = AxiomVerifier.hashTok(src, tokens, AstArena.nodeToken(ast, callee))
        let local: u32 = (ck == AstKind.member && ctxStruct != 0) ? AxiomVerifier.findInSameType(src, tokens, ast, extra, moduleRoot: moduleRoot, ctxStruct: ctxStruct, fnHash: h) : 0
        local != 0 ? local : AxiomVerifier.findFn(src, tokens, ast, extra, moduleRoot: moduleRoot, fnHash: h)
    }

    /// Finds method `fnHash` in any declaration of the context type (its `struct` and every `extend` of it).
    private static fun findInSameType(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, ctxStruct: u32, fnHash: u32) -> u32 {
        let typeHash: u32 = AxiomVerifier.hashTok(src, tokens, AstArena.nodeToken(ast, ctxStruct))
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..dCnt {
            if dOff +% i >= extra.count {
                break
            }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) == AstKind.structDeclaration && AxiomVerifier.hashTok(src, tokens, AstArena.nodeToken(ast, d)) == typeHash {
                let found: u32 = AxiomVerifier.findFnInDecl(src, tokens, ast, extra, decl: d, fnHash: fnHash)
                if found != 0 {
                    return found
                }
            }
        }
        0
    }

    private static fun evalCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, callN: u32, _ env: Span<u64>, depth: u32, ok: inout Span<u32>
    ) -> u64 {
        let callee: u32 = AstArena.nodeA(ast, callN)
        let fnNode: u32 = AxiomVerifier.resolveCallee(src, tokens, ast, extra, moduleRoot: moduleRoot, callee: callee, ctxStruct: env[1] as u32)
        let meta = AstArena.nodeA(ast, fnNode) as usize
        if fnNode == 0 || meta +% 1 >= extra.count {
            ok[0] = 0
            return 0
        }
        let pOff = extra[meta] as usize
        let pCnt = extra[meta +% 1] as usize
        var subEnv = Span<u64>(stack: 192)
        subEnv[0] = 0
        subEnv[1] = env[1]
        var pStart: usize = 0
        if AstArena.nodeKind(ast, callee) == AstKind.member && pCnt > 0 && pOff < extra.count {
            let recvN: u32 = AstArena.nodeA(ast, callee)
            let selfH: u32 = AxiomVerifier.hashTok(src, tokens, AstArena.nodeToken(ast, extra[pOff]))
            if !AxiomVerifier.bindRecordArg(src, tokens, ast, extra, argN: recvN, toHash: selfH, env, &subEnv) {
                let recvV: u64 = AxiomVerifier.evalExpr(src, tokens, ast, extra, moduleRoot: moduleRoot, node: recvN, env, depth: depth +% 1, &ok)
                AxiomEnv.push(&subEnv, h: selfH, v: recvV)
            }
            pStart = 1
        }
        AxiomVerifier.bindCallArgs(src, tokens, ast, extra, moduleRoot: moduleRoot, callN: callN, fnNode: fnNode, pStart: pStart, env, depth: depth, &subEnv, &ok)
        AxiomVerifier.evalFnBody(src, tokens, ast, extra, moduleRoot: moduleRoot, blk: AstArena.nodeB(ast, fnNode), subEnv, depth: depth, &ok)
    }

    private static fun evalUnary(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, node: u32, _ env: Span<u64>, depth: u32, ok: inout Span<u32>) -> u64 {
        let v: u64 = AxiomVerifier.evalExpr(src, tokens, ast, extra, moduleRoot: moduleRoot, node: AstArena.nodeA(ast, node), env, depth: depth +% 1, &ok)
        let op: u32 = AstArena.nodeAux(ast, node)
        if op == 53 {
            return 0 -% v
        }
        if op == 71 {
            return v == 0 ? 1 : 0
        }
        if op == 70 {
            return ~v
        }
        ok[0] = 0
        0
    }

    private static fun evalTernary(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, node: u32, _ env: Span<u64>, depth: u32, ok: inout Span<u32>) -> u64 {
        let cv: u64 = AxiomVerifier.evalExpr(src, tokens, ast, extra, moduleRoot: moduleRoot, node: AstArena.nodeA(ast, node), env, depth: depth +% 1, &ok)
        let p = AstArena.nodeB(ast, node) as usize
        if p +% 1 >= extra.count {
            ok[0] = 0
            return 0
        }
        AxiomVerifier.evalExpr(src, tokens, ast, extra, moduleRoot: moduleRoot, node: cv != 0 ? extra[p] : extra[p +% 1], env, depth: depth +% 1, &ok)
    }

    private static fun isCallSigned(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, callN: u32, _ env: Span<u64>) -> bool {
        let fnNode: u32 = AxiomVerifier.resolveCallee(src, tokens, ast, extra, moduleRoot: moduleRoot, callee: AstArena.nodeA(ast, callN), ctxStruct: env[1] as u32)
        let meta = AstArena.nodeA(ast, fnNode) as usize
        fnNode != 0 && meta +% 2 < extra.count && AxiomVerifier.isSignedTypeNode(src, tokens, ast, typeNode: extra[meta +% 2])
    }

    private static fun isMemberSigned(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, _ env: Span<u64>) -> bool {
        let base: u32 = AstArena.nodeA(ast, node)
        if AstArena.nodeKind(ast, base) != AstKind.ident { return false }
        let key: u32 = AxiomEnv.fieldKey(v: AxiomVerifier.hashTok(src, tokens, AstArena.nodeToken(ast, base)), f: AxiomVerifier.hashTok(src, tokens, AstArena.nodeToken(ast, node)))
        var tmp = Span<u64>(stack: 1)
        AxiomEnv.lookup(env, h: AxiomVerifier.signKey(key), &tmp) && tmp[0] != 0
    }

    private static fun isExprSigned(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, node: u32, _ env: Span<u64>, depth: u32) -> bool {
        if node == 0 || depth > 16 { return false }
        let k: u32 = AstArena.nodeKind(ast, node)
        var tmp = Span<u64>(stack: 1)
        if k == AstKind.ident { return AxiomEnv.lookup(env, h: AxiomVerifier.signKey(AxiomVerifier.hashTok(src, tokens, AstArena.nodeToken(ast, node))), &tmp) && tmp[0] != 0 }
        if k == AstKind.member { return AxiomVerifier.isMemberSigned(src, tokens, ast, node: node, env) }
        if k == AstKind.unary { return AstArena.nodeAux(ast, node) == 53 || AxiomVerifier.isExprSigned(src, tokens, ast, extra, moduleRoot: moduleRoot, node: AstArena.nodeA(ast, node), env, depth: depth +% 1) }
        if k == AstKind.call { return AxiomVerifier.isCallSigned(src, tokens, ast, extra, moduleRoot: moduleRoot, callN: node, env) }
        k == AstKind.binary && (AxiomVerifier.isExprSigned(src, tokens, ast, extra, moduleRoot: moduleRoot, node: AstArena.nodeA(ast, node), env, depth: depth +% 1) || AxiomVerifier.isExprSigned(src, tokens, ast, extra, moduleRoot: moduleRoot, node: AstArena.nodeB(ast, node), env, depth: depth +% 1))
    }

    private static fun evalBinary(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, node: u32, _ env: Span<u64>, depth: u32, ok: inout Span<u32>) -> u64 {
        let lhsN: u32 = AstArena.nodeA(ast, node)
        let rhsN: u32 = AstArena.nodeB(ast, node)
        let lv: u64 = AxiomVerifier.evalExpr(src, tokens, ast, extra, moduleRoot: moduleRoot, node: lhsN, env, depth: depth +% 1, &ok)
        let rv: u64 = AxiomVerifier.evalExpr(src, tokens, ast, extra, moduleRoot: moduleRoot, node: rhsN, env, depth: depth +% 1, &ok)
        if ok[0] == 0 { return 0 }
        let isSigned: bool = AxiomVerifier.isExprSigned(src, tokens, ast, extra, moduleRoot: moduleRoot, node: lhsN, env, depth: 0)
            || AxiomVerifier.isExprSigned(src, tokens, ast, extra, moduleRoot: moduleRoot, node: rhsN, env, depth: 0)
        AxiomVerifier.evalBinOp(op: AstArena.nodeAux(ast, node), l: lv, r: rv, isSigned: isSigned, &ok)
    }

    private static fun evalMember(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, _ env: Span<u64>, ok: inout Span<u32>) -> u64 {
        let base: u32 = AstArena.nodeA(ast, node)
        var tmp = Span<u64>(stack: 1)
        if AstArena.nodeKind(ast, base) == AstKind.ident {
            let key: u32 = AxiomEnv.fieldKey(v: AxiomVerifier.hashTok(src, tokens, AstArena.nodeToken(ast, base)), f: AxiomVerifier.hashTok(src, tokens, AstArena.nodeToken(ast, node)))
            if AxiomEnv.lookup(env, h: key, &tmp) {
                return tmp[0]
            }
        }
        ok[0] = 0
        0
    }

    private static fun evalIdent(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, _ env: Span<u64>, ok: inout Span<u32>) -> u64 {
        var tmp = Span<u64>(stack: 1)
        if AxiomEnv.lookup(env, h: AxiomVerifier.hashTok(src, tokens, AstArena.nodeToken(ast, node)), &tmp) {
            return tmp[0]
        }
        ok[0] = 0
        0
    }

    /// Evaluates pure expression `node` under parameter binding table `env`; sets `ok[0] = 0` on error.
    pub static fun evalExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, node: u32, _ env: Span<u64>, depth: u32, ok: inout Span<u32>
    ) -> u64 {
        if node == 0 || depth > 64 || ok[0] == 0 {
            ok[0] = 0
            return 0
        }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.intLiteral {
            return LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, node))
        }
        if k == AstKind.boolLiteral {
            return AstArena.nodeAux(ast, node) as u64
        }
        if k == AstKind.ident {
            return AxiomVerifier.evalIdent(src, tokens, ast, node: node, env, &ok)
        }
        if k == AstKind.unary {
            return AxiomVerifier.evalUnary(src, tokens, ast, extra, moduleRoot: moduleRoot, node: node, env, depth: depth, &ok)
        }
        if k == AstKind.binary {
            return AxiomVerifier.evalBinary(src, tokens, ast, extra, moduleRoot: moduleRoot, node: node, env, depth: depth, &ok)
        }
        if k == AstKind.call {
            return AxiomVerifier.evalCall(src, tokens, ast, extra, moduleRoot: moduleRoot, callN: node, env, depth: depth, &ok)
        }
        if k == AstKind.member {
            return AxiomVerifier.evalMember(src, tokens, ast, node: node, env, &ok)
        }
        if k == AstKind.ternary {
            return AxiomVerifier.evalTernary(src, tokens, ast, extra, moduleRoot: moduleRoot, node: node, env, depth: depth, &ok)
        }
        ok[0] = 0
        0
    }
}

test "AxiomVerifier evaluates integer, boolean, and binary arithmetic expressions deterministically" {
    let src: Span<u8> = "7 5"
    var toks = Span<u64>(stack: 2)
    toks[0] = ((26 as u64) << 56) | ((1 as u64) << 32) | 0
    toks[1] = ((26 as u64) << 56) | ((1 as u64) << 32) | 2
    var ast = Span<u32>(stack: 32)
    var extra = Span<u32>(stack: 4)
    var st = Span<u32>(stack: 8)
    st[1] = 1
    let n7: u32 = AstArena.alloc(&ast, &st, kind: AstKind.intLiteral, aux: 0, tok: 0, a: 0, b: 0)
    let n5: u32 = AstArena.alloc(&ast, &st, kind: AstKind.intLiteral, aux: 0, tok: 1, a: 0, b: 0)
    let sumN: u32 = AstArena.alloc(&ast, &st, kind: AstKind.binary, aux: 52, tok: 0, a: n7, b: n5)
    let env = Span<u64>(stack: 4)
    var ok: Span<u32> = [1]
    expect(AxiomVerifier.evalExpr(src, toks, ast, extra, moduleRoot: 0, node: sumN, env, depth: 0, &ok) == 12 && ok[0] == 1)
}
