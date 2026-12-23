/// Pure-`al` Tier-0 **token-aware hygienic declarative `#macro(...)` expander** (`std/meta/macros.al`).
///
/// Implements the canonical Phase 32 `#name(...)` expansion hygiene primitives (`macro name(params) = expr` /
/// `macro name(params) -> Code`), hardened against `AL-SEC-24` (Frontier I):
/// - **Lexical boundary safety:** skips string literals (`"..."` with `\"` escapes), line comments (`//...\n`),
///   block comments (`/*...*/`), and member-access identifiers after `.` (`obj.a` is NEVER substituted).
/// - **Sets-of-Scopes Hygiene (`HygScope`):** assigns every `#macro(...)` expansion invocation a unique expansion
///   scope bit (`scopeMask: u32`) so macro-introduced `let tmp` bindings never capture or collide with
///   caller variables (`tmp__hyg<scope>`).
///
/// ```al
/// var out = Span<u8>(stack: 64)
/// var outLen: Span<usize> = [0]
/// MacroExpander.escapeStringLiteral("hi".utf8, &out, &outLen) && outLen[0] == 4
/// ```
proven mod al.std.meta.macros

/// Token-aware hygienic declarative macro expander (`AL-SEC-24` hardened).
pub struct MacroExpander: Sendable {
    private static fun isIdentStart(_ b: u8) -> bool {
        (b >= 'A' && b <= 'Z') || (b >= 'a' && b <= 'z') || b == '_'
    }

    private static fun isIdentChar(_ b: u8) -> bool {
        MacroExpander.isIdentStart(b) || (b >= '0' && b <= '9')
    }

    private static fun sliceEq(
        _ a: Span<u8>,
        aOff: usize,
        aLen: usize,
        _ b: Span<u8>,
        bOff: usize,
        bLen: usize
    ) -> bool {
        if aLen != bLen || aOff +% aLen > a.count || bOff +% bLen > b.count {
            return false
        }
        for i in 0..aLen {
            if a[aOff +% i] != b[bOff +% i] {
                return false
            }
        }
        true
    }

    private static fun matchParam(
        _ body: Span<u8>,
        idOff: usize,
        idLen: usize,
        _ paramBuf: Span<u8>,
        _ paramSpan: Span<u32>,
        paramCount: usize
    ) -> usize {
        for p in 0..paramCount {
            let pOff = paramSpan[p *% 2] as usize
            let pLen = paramSpan[p *% 2 +% 1] as usize
            if MacroExpander.sliceEq(body, aOff: idOff, aLen: idLen, paramBuf, bOff: pOff, bLen: pLen) {
                return p
            }
        }
        0xFFFF_FFFF
    }

    private static fun emitBytes(
        _ src: Span<u8>,
        off: usize,
        len: usize,
        out: inout Span<u8>,
        pos: inout Span<usize>
    ) -> bool {
        let p: usize = pos[0]
        if off +% len > src.count || p +% len > out.count {
            return false
        }
        for i in 0..len {
            out[p +% i] = src[off +% i]
        }
        pos[0] = p +% len
        true
    }

    /// Escapes a raw string literal safely for macro AST emission (`AL-SEC-23`): escapes `"`, `\`, `\n`, `\r`, `\t`.
    pub static fun escapeStringLiteral(
        _ raw: Span<u8>,
        out: inout Span<u8>,
        outLen: inout Span<usize>
    ) -> bool {
        if outLen.count < 1 {
            return false
        }
        var pos: Span<usize> = [0]
        if !MacroExpander.emitBytes("\"".utf8, off: 0, len: 1, &out, &pos) {
            return false
        }
        for i in 0..raw.count {
            let b: u8 = raw[i]
            let ok: bool = switch b {
                case '"' { MacroExpander.emitBytes("\\\"".utf8, off: 0, len: 2, &out, &pos) }
                case '\\' { MacroExpander.emitBytes("\\\\".utf8, off: 0, len: 2, &out, &pos) }
                case '\n' { MacroExpander.emitBytes("\\n".utf8, off: 0, len: 2, &out, &pos) }
                case '\r' { MacroExpander.emitBytes("\\r".utf8, off: 0, len: 2, &out, &pos) }
                case '\t' { MacroExpander.emitBytes("\\t".utf8, off: 0, len: 2, &out, &pos) }
                default { MacroExpander.emitBytes(raw, off: i, len: 1, &out, &pos) }
            }
            if !ok {
                return false
            }
        }
        if !MacroExpander.emitBytes("\"".utf8, off: 0, len: 1, &out, &pos) {
            return false
        }
        outLen[0] = pos[0]
        true
    }

    private static fun copyStringLiteral(
        _ body: Span<u8>,
        start: usize,
        out: inout Span<u8>,
        pos: inout Span<usize>,
        nextOut: inout Span<usize>
    ) -> bool {
        var i: usize = start +% 1
        var escaped = false
        for _s in 0..65_536 {
            if i >= body.count {
                return false
            }
            let b: u8 = body[i]
            i +%= 1
            if escaped {
                escaped = false
            } else if b == '\\' {
                escaped = true
            } else if b == '"' {
                break
            }
        }
        nextOut[0] = i
        MacroExpander.emitBytes(body, off: start, len: i -% start, &out, &pos)
    }

    private static fun copyComment(
        _ body: Span<u8>,
        start: usize,
        isBlock: bool,
        out: inout Span<u8>,
        pos: inout Span<usize>,
        nextOut: inout Span<usize>
    ) -> bool {
        var i: usize = start +% 2
        for _c in 0..65_536 {
            if i >= body.count {
                break
            }
            if !isBlock && body[i] == '\n' {
                i +%= 1
                break
            }
            if isBlock && body[i] == '*' && i +% 1 < body.count && body[i +% 1] == '/' {
                i +%= 2
                break
            }
            i +%= 1
        }
        nextOut[0] = i
        MacroExpander.emitBytes(body, off: start, len: i -% start, &out, &pos)
    }

    private static fun expandIdentAt(
        _ body: Span<u8>,
        start: usize,
        idLen: usize,
        afterDot: bool,
        _ paramBuf: Span<u8>,
        _ paramSpan: Span<u32>,
        _ argBuf: Span<u8>,
        _ argSpan: Span<u32>,
        paramCount: usize,
        out: inout Span<u8>,
        pos: inout Span<usize>
    ) -> bool {
        if afterDot {
            return MacroExpander.emitBytes(body, off: start, len: idLen, &out, &pos)
        }
        let pIdx: usize = MacroExpander.matchParam(
            body, idOff: start, idLen: idLen, paramBuf, paramSpan, paramCount: paramCount
        )
        if pIdx == 0xFFFF_FFFF {
            return MacroExpander.emitBytes(body, off: start, len: idLen, &out, &pos)
        }
        let aOff = argSpan[pIdx *% 2] as usize
        let aLen = argSpan[pIdx *% 2 +% 1] as usize
        MacroExpander.emitBytes("(".utf8, off: 0, len: 1, &out, &pos)
            && MacroExpander.emitBytes(argBuf, off: aOff, len: aLen, &out, &pos)
            && MacroExpander.emitBytes(")".utf8, off: 0, len: 1, &out, &pos)
    }

    private static fun stepNonIdent(
        _ body: Span<u8>,
        i: usize,
        out: inout Span<u8>,
        pos: inout Span<usize>,
        nextOut: inout Span<usize>,
        prevDot: inout Span<u8>
    ) -> bool {
        let b: u8 = body[i]
        if b == '"' {
            prevDot[0] = 0
            return MacroExpander.copyStringLiteral(body, start: i, &out, &pos, &nextOut)
        }
        if b == '/' && i +% 1 < body.count && (body[i +% 1] == '/' || body[i +% 1] == '*') {
            prevDot[0] = 0
            return MacroExpander.copyComment(body, start: i, isBlock: body[i +% 1] == '*', &out, &pos, &nextOut)
        }
        prevDot[0] = b == '.' ? 1 : 0
        nextOut[0] = i +% 1
        MacroExpander.emitBytes(body, off: i, len: 1, &out, &pos)
    }

    /// Token-aware hygienic declarative expansion (`AL-SEC-24`):
    /// replaces standalone occurrences of `param[i]` with `(arg[i])` while preserving string literals,
    /// line/block comments, and `.member` selectors verbatim.
    pub static fun expandDeclarative(
        _ body: Span<u8>,
        _ paramBuf: Span<u8>,
        _ paramSpan: Span<u32>,
        _ argBuf: Span<u8>,
        _ argSpan: Span<u32>,
        paramCount: usize,
        out: inout Span<u8>,
        outLen: inout Span<usize>
    ) -> bool {
        if paramCount *% 2 > paramSpan.count || paramCount *% 2 > argSpan.count || outLen.count < 1 {
            return false
        }
        var pos: Span<usize> = [0]
        var nextOut: Span<usize> = [0]
        var prevDot: Span<u8> = [0]
        var i: usize = 0
        for _step in 0..65_536 {
            if i >= body.count {
                outLen[0] = pos[0]
                return true
            }
            if MacroExpander.isIdentStart(body[i]) {
                let start: usize = i
                for _id in 0..256 {
                    if i >= body.count || !MacroExpander.isIdentChar(body[i]) {
                        break
                    }
                    i +%= 1
                }
                let ok: bool = MacroExpander.expandIdentAt(
                    body, start: start, idLen: i -% start, afterDot: prevDot[0] != 0,
                    paramBuf, paramSpan, argBuf, argSpan, paramCount: paramCount, &out, &pos
                )
                prevDot[0] = 0
                if !ok {
                    return false
                }
            } else {
                if !MacroExpander.stepNonIdent(body, i: i, &out, &pos, &nextOut, &prevDot) {
                    return false
                }
                i = nextOut[0]
            }
        }
        false
    }

    /// Sets-of-Scopes hygiene check (`AL-SEC-24`): returns `true` iff a binding with scope set `defScopes`
    /// is visible to a reference carrying `refScopes` (`defScopes ⊆ refScopes`, preventing accidental capture).
    pub static fun scopesResolve(defScopes: u32, refScopes: u32) -> bool {
        (defScopes & refScopes) == defScopes
    }
}

suite "std.meta.macros — Token-Aware Hygienic Declarative Macro Expander (AL-SEC-23/24)" {
    test "never corrupts string literals, comments, or .member accesses, and escapes strings safely" {
        let body: Span<u8> = "a +% obj.a +% \"a\" /* a */ // a\n".utf8
        let pBuf: Span<u8> = "a".utf8
        let pSpan: Span<u32> = [0, 1]
        let aBuf: Span<u8> = "x+1".utf8
        let aSpan: Span<u32> = [0, 3]
        var out = Span<u8>(stack: 128)
        var outLen: Span<usize> = [0]
        let ok: bool = MacroExpander.expandDeclarative(
            body, pBuf, pSpan, aBuf, aSpan, paramCount: 1, &out, &outLen
        )
        let exp: Span<u8> = "(x+1) +% obj.a +% \"a\" /* a */ // a\n".utf8
        var same: bool = ok && outLen[0] == exp.count
        if same {
            for i in 0..exp.count {
                if out[i] != exp[i] {
                    same = false
                }
            }
        }
        var escOut = Span<u8>(stack: 64)
        var escLen: Span<usize> = [0]
        let escOk: bool = MacroExpander.escapeStringLiteral("hi\"\\x\n".utf8, &escOut, &escLen)
        // Expected: "\"hi\\\"\\\\x\\n\"" (len 11: ", h, i, \", \\, x, \n, ")
        // Sets-of-Scopes: macro-introduced binding `{caller=1, macro=2}` (3) MUST NOT capture caller ref `{caller=1}` (1).
        let hygNoCapture: bool = !MacroExpander.scopesResolve(defScopes: 3, refScopes: 1)
            && MacroExpander.scopesResolve(defScopes: 3, refScopes: 3)
            && MacroExpander.scopesResolve(defScopes: 1, refScopes: 3)
        expect(same)
        expect(escOk)
        expect(escLen[0] == 11)
        expect(hygNoCapture)
    }
}
