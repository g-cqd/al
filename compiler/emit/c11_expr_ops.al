/// `al` Stage-1 C11 expression emitter over the flat SoA `AstArena` (SH3).
///
/// Emits all expressions in the `bootstrap/` language subset into strict `-std=c11 -Wall -Wextra -Werror`
/// C11: literals, identifiers, `Span` indexing (`s.ptr[i]`), `.count`, `Struct.fn` -> `Struct__fn`,
/// `StackBuf.alloc*` compound literals, casts, unary/binary/wrapping ops, and ternary `?:`.
proven mod compiler.emit.c11_expr_ops

use compiler.ast.arena
use compiler.emit.c11_buf
use compiler.parser.cursor
use compiler.sema.symbols
use compiler.verify.target_facts

/// Expression-level C11 code generator over `AstArena` nodes.
pub struct C11ExprOps {
    private static fun emitTargetMacro(_ name: Span<u8>, neg: bool, out: inout Span<u8>, cur: inout Span<u32>) -> bool {
        if neg {
            C11Buf.putB(&out, &cur, 33)
        }
        for i in 0..name.count {
            C11Buf.putB(&out, &cur, name[i])
        }
        true
    }

    private static fun emitTargetFactCase(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fk: u32, op: u32, caseNode: u32,
        out: inout Span<u8>, cur: inout Span<u32>
    ) -> bool {
        let cTok: u32 = TargetFactsEval.dotCaseToken(ast, node: caseNode)
        let ord: u32 = cTok != 0xFFFF_FFFF ? TargetFactsEval.caseOrdinal(src, tokens, fk: fk, caseTok: cTok) : 0
        if fk == 1 && (ord == 1 || ord == 3) {
            return C11ExprOps.emitTargetMacro(ord == 3 ? b"AL_TARGET_OS_LINUX" : b"AL_TARGET_OS_MACOS", neg: op == 49, &out, &cur)
        }
        if fk == 2 && (ord == 1 || ord == 2) {
            return C11ExprOps.emitTargetMacro(ord == 1 ? b"AL_TARGET_ARCH_ARM64" : b"AL_TARGET_ARCH_X86_64", neg: op == 49, &out, &cur)
        }
        false
    }

    private static fun pickOsOrArchFact(_ fl: u32, _ fr: u32) -> u32 {
        (fl == 1 || fl == 2) ? fl : ((fr == 1 || fr == 2) ? fr : 0)
    }

    /// Emits portable C11 target-macro checks for `Target.os == / != .linux/.macOS` and
    /// `Target.arch == / != .arm64/.x86_64` so a single `seed/al_seed.c` compiles natively on both macOS and Linux.
    /// Falls back to constant `0`/`1` when `TargetFactsEval.evalEnumCompare` evaluates any other target fact.
    pub static fun emitTargetCompare(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32,
        out: inout Span<u8>, cur: inout Span<u32>
    ) -> bool {
        let lhs: u32 = AstArena.nodeA(ast, node)
        let rhs: u32 = AstArena.nodeB(ast, node)
        let fl: u32 = TargetFactsEval.targetMemberKind(src, tokens, ast, node: lhs)
        let fr: u32 = TargetFactsEval.targetMemberKind(src, tokens, ast, node: rhs)
        let fk: u32 = C11ExprOps.pickOsOrArchFact(fl, fr)
        let op: u32 = AstArena.nodeAux(ast, node)
        if fk != 0 && (op == 48 || op == 49) {
            let caseN: u32 = (fl == 1 || fl == 2) ? rhs : lhs
            if C11ExprOps.emitTargetFactCase(src, tokens, ast, fk: fk, op: op, caseNode: caseN, &out, &cur) {
                return true
            }
        }
        let tf: u32 = TargetFactsEval.evalEnumCompare(src, tokens, ast, node: node, targetCode: 0)
        if tf == 1 || tf == 2 {
            C11Buf.putB(&out, &cur, tf == 2 ? 49 : 48)
            return true
        }
        false
    }

    /// Returns `true` iff `node` is a local struct identifier recorded in `cur[8..30]`.
    pub static fun isLocalStructIdent(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ cur: Span<u32>, node: u32) -> bool {
        AstArena.nodeKind(ast, node) == AstKind.ident()
            && C11ExprOps.lookupLocalStruct(src, tokens, cur, AstArena.nodeToken(ast, node)) != 0xFFFF_FFFF
    }

    /// Emits `(memcmp(&(` prefix for POD struct equality in C11.
    pub static fun emitMemcmpOpen(out: inout Span<u8>, cur: inout Span<u32>) {
        C11Buf.putW(&out, &cur, 0x6D636D656D28, len: 6)
        C11Buf.putW(&out, &cur, 0x28262870, len: 4)
    }

    /// Emits `), &(` separator for POD struct equality in C11.
    pub static fun emitMemcmpMid(out: inout Span<u8>, cur: inout Span<u32>) {
        C11Buf.putW(&out, &cur, 0x2826202C29, len: 5)
    }

    /// Emits `), sizeof(` separator for POD struct equality in C11.
    pub static fun emitMemcmpSizeof(out: inout Span<u8>, cur: inout Span<u32>) {
        C11Buf.putW(&out, &cur, 0x657A6973202C29, len: 7)
        C11Buf.putW(&out, &cur, 0x28666F, len: 3)
    }

    /// Emits `)) == 0)` or `)) != 0)` trailer for POD struct equality in C11.
    pub static fun emitMemcmpClose(isNeq: bool, out: inout Span<u8>, cur: inout Span<u32>) {
        C11Buf.putW(&out, &cur, 0x2929, len: 2)
        C11Buf.putW(&out, &cur, isNeq ? 0x203D2120 : 0x203D3D20, len: 4)
        C11Buf.putW(&out, &cur, 0x2930, len: 2)
    }

    pub static fun emitBinaryOpcode(_ op: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        switch op {
            case 45 { C11Buf.putW(&out, &cur, 0x203C20, len: 3) } // " < "
            case 46 { C11Buf.putW(&out, &cur, 0x203E20, len: 3) } // " > "
            case 48 { C11Buf.putW(&out, &cur, 0x203D3D20, len: 4) } // " == "
            case 49 { C11Buf.putW(&out, &cur, 0x203D2120, len: 4) } // " != "
            case 50 { C11Buf.putW(&out, &cur, 0x203D3C20, len: 4) } // " <= "
            case 51 { C11Buf.putW(&out, &cur, 0x203D3E20, len: 4) } // " >= "
            case 52, 57 { C11Buf.putW(&out, &cur, 0x202B20, len: 3) } // " + "
            case 53, 58 { C11Buf.putW(&out, &cur, 0x202D20, len: 3) } // " - "
            case 54, 59 { C11Buf.putW(&out, &cur, 0x202A20, len: 3) } // " * "
            case 55 { C11Buf.putW(&out, &cur, 0x202F20, len: 3) } // " / "
            case 56 { C11Buf.putW(&out, &cur, 0x202520, len: 3) } // " % "
            case 65 { C11Buf.putW(&out, &cur, 0x202620, len: 3) } // " & "
            case 66 { C11Buf.putW(&out, &cur, 0x20262620, len: 4) } // " && "
            case 67 { C11Buf.putW(&out, &cur, 0x207C20, len: 3) } // " | "
            case 68 { C11Buf.putW(&out, &cur, 0x207C7C20, len: 4) } // " || "
            case 69 { C11Buf.putW(&out, &cur, 0x205E20, len: 3) } // " ^ "
            case 90 { C11Buf.putW(&out, &cur, 0x203C3C20, len: 4) } // " << "
            case 91 { C11Buf.putW(&out, &cur, 0x203E3E20, len: 4) } // " >> "
            default { C11Buf.putW(&out, &cur, 0x202B20, len: 3) }
        }
    }

    pub static fun isStackbufIdentifier(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ node: u32) -> bool {
        if AstArena.nodeKind(ast, node) != AstKind.ident() {
            return false
        }
        let ti = AstArena.nodeToken(ast, node) as usize
        if ti >= tokens.count {
            return false
        }
        AstArena.tokenIsWord(src, tokens[ti], 0x6675426B63617453, len: 8) // "StackBuf"
    }

    pub static fun isUpperIdentifier(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ node: u32) -> bool {
        if AstArena.nodeKind(ast, node) != AstKind.ident() {
            return false
        }
        let ti = AstArena.nodeToken(ast, node) as usize
        if ti >= tokens.count {
            return false
        }
        let off: usize = tokenOffset(tokens[ti])
        off < src.count && src[off] >= 65 && src[off] <= 90
    }

    pub static fun isSelfIdentifier(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ node: u32) -> bool {
        if AstArena.nodeKind(ast, node) != AstKind.ident() {
            return false
        }
        let ti = AstArena.nodeToken(ast, node) as usize
        if ti >= tokens.count {
            return false
        }
        AstArena.tokenIsWord(src, tokens[ti], 0x666C6573, len: 4) // "self"
    }

    pub static fun lookupLocalStruct(_ src: Span<u8>, _ tokens: Span<u64>, _ cur: Span<u32>, _ variableToken: u32) -> u32 {
        if cur.count < 8 || (variableToken as usize) >= tokens.count {
            return 0xFFFF_FFFF
        }
        let vh: u64 = AstArena.tokenHash(src, tokens[variableToken as usize])
        let n = cur[6] as usize
        for i in 0..n {
            let slot: usize = 8 +% (i *% 2)
            if slot +% 1 < cur.count {
                let stateToken = cur[slot] as usize
                if stateToken < tokens.count && AstArena.tokenHash(src, tokens[stateToken]) == vh {
                    return cur[slot +% 1]
                }
            }
        }
        0xFFFF_FFFF
    }

    pub static fun c11SpanElemKind(_ src: Span<u8>, _ tokens: Span<u64>, etok: u32) -> u32 {
        if (etok as usize) >= tokens.count {
            return 0
        }
        let t: u64 = tokens[etok as usize]
        if AstArena.tokenIsWord(src, t, 0x343675, len: 3)
            || AstArena.tokenIsWord(src, t, 0x343669, len: 3)
            || AstArena.tokenIsWord(src, t, 0x657A697375, len: 5) { return 2 }
        if AstArena.tokenIsWord(src, t, 0x323375, len: 3)
            || AstArena.tokenIsWord(src, t, 0x323369, len: 3) { return 1 }
        0
    }

    private static fun parseSmallDec(_ src: Span<u8>, _ tok: u64) -> u64 {
        let off = (tok & 0xFFFF_FFFF) as usize
        let len = ((tok >> 32) & 0xF_FFFF) as usize
        var v: u64 = 0
        for i in 0..len {
            if off +% i >= src.count {
                break
            }
            let b: u8 = src[off +% i]
            if b == '_' {
                continue
            }
            if b < '0' || b > '9' {
                return 5000
            }
            v = v *% 10 +% ((b -% '0') as u64)
            if v > 4096 {
                return v
            }
        }
        v
    }

    pub static fun spanCtorMode(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, rawLbl: u32, countExpr: u32, forceHeap: bool) -> u32 {
        if forceHeap {
            return 1
        }
        let lblTok: u32 = rawLbl > 0 ? (rawLbl -% 1) : 0xFFFF_FFFF
        if (lblTok as usize) >= tokens.count {
            return 0
        }
        let lt: u64 = tokens[lblTok as usize]
        if AstArena.tokenIsWord(src, lt, 0x70616568, len: 4) {
            return 1
        }
        if AstArena.tokenIsWord(src, lt, 0x64657070616D, len: 6) {
            return 2
        }
        if AstArena.tokenIsWord(src, lt, 0x7974696361706163, len: 8) {
            if AstArena.nodeKind(ast, countExpr) != AstKind.intLiteral() {
                return 1
            }
            let ct: u32 = AstArena.nodeToken(ast, countExpr)
            return ((ct as usize) >= tokens.count || C11ExprOps.parseSmallDec(src, tokens[ct as usize]) > 4096) ? 1 : 0
        }
        0
    }

    pub static fun putRawBufElemSuffix(isMk: bool, ek: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        if isMk {
            if ek == 2 {
                C11Buf.putW(&out, &cur, 0x343655, len: 3)
            }
            else if ek == 1 {
                C11Buf.putW(&out, &cur, 0x323355, len: 3)
            }
            return
        }
        if ek == 2 {
            C11Buf.putW(&out, &cur, 0x3436755F, len: 4)
        }
        else if ek == 1 {
            C11Buf.putW(&out, &cur, 0x3233755F, len: 4)
        }
        else {
            C11Buf.putW(&out, &cur, 0x38755F, len: 3)
        }
    }
}

test "C11ExprOps emits exact C11 binary comparison, shift, and logical operators" {
    var out = Span<u8>(stack: 32)
    var cur = Span<u32>(stack: 1)
    cur[0] = 0
    C11ExprOps.emitBinaryOpcode(48, &out, &cur)
    C11ExprOps.emitBinaryOpcode(90, &out, &cur)
    C11ExprOps.emitBinaryOpcode(66, &out, &cur)
    expect(cur[0] == 12)
    expect(out[1] == '=' && out[2] == '=' && out[5] == '<' && out[6] == '<' && out[9] == '&' && out[10] == '&')
}
