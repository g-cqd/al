/// Formally verified structured diagnostic code, message, and fix-it catalog (`proven mod`).
///
/// Maps compiler error kinds (`0..15`) and lint rule masks (`1..128`) to stable `E`/`W` codes,
/// concise diagnostic summaries, and actionable `help:` fix-it messages.
proven mod compiler.lint.diag_codes

use compiler.parser.cursor

/// Pure catalog of structured `E`/`W` diagnostic codes, messages, and fix-it hints.
pub struct DiagCodes {
    /// Returns the stable `E0xxx` code for compiler error `kind`.
    pub static fun errorCode(_ kind: u32) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch kind {
            case 1 { b"E0001" }
            case 2 { b"E0002" }
            case 3 { b"E0003" }
            case 4 { b"E0101" }
            case 5 { b"E0102" }
            case 6 { b"E0103" }
            case 7 { b"E0104" }
            case 8 { b"E0105" }
            case 9 { b"E0106" }
            case 10 { b"E0201" }
            case 11 { b"E0202" }
            case 12 { b"E0203" }
            case 13 { b"E0204" }
            case 14 { b"E0205" }
            case 15 { b"E0206" }
            default { b"E0100" }
        }
    }

    /// Returns the concise message for compiler error `kind`.
    pub static fun errorMessage(_ kind: u32) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch kind {
            case 1 { b"invalid lexical token" }
            case 2 { b"parse error: unexpected token" }
            case 3 { b"parse error: retired parameter modifier" }
            case 4 { b"invalid compile-time constant expression" }
            case 5 { b"ownership, linear-type, or immutability violation" }
            case 6 { b"non-escaping local value escapes function boundary" }
            case 7 { b"non-Sendable value crosses concurrency boundary" }
            case 8 { b"invalid type ownership, Sendable, or protocol conformance" }
            case 9 { b"ownership or Sendable violation in test block" }
            case 10 { b"spec contract or static safety obligation failed" }
            case 11 { b"type invariant obligation failed" }
            case 12 { b"protocol axiom verification failed" }
            case 13 { b"cross-module capability or proven-module trust boundary violation" }
            case 14 { b"verification failed (spec contract, effect, or capability check)" }
            case 15 { b"parse error: unexpected end of file" }
            default { b"semantic check failed (type, call, effect, or constant-time check)" }
        }
    }

    /// Returns the actionable `help:` fix-it hint for compiler error `kind`.
    pub static fun errorHelp(_ kind: u32) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch kind {
            case 1 { b"remove or quote unrecognized character(s)" }
            case 2 { b"check syntax around this token for missing delimiters or keywords" }
            case 3 { b"replace `mut T` with `inout T` or `move T` with `consuming T`" }
            case 4 { b"use only pure compile-time integer/boolean operations in const expressions" }
            case 5 { b"ensure linear values are consumed once on every path and bindings are mutable (`var`)" }
            case 6 { b"keep `local` values within the enclosing lexical scope; do not return or store them" }
            case 7 { b"pass immutable `Sendable` values across `async let`, `TaskGroup`, and `actor` boundaries" }
            case 8 { b"mark linear-containing structs `linear`, avoid `local` payloads, and honor `Sendable`/CT-6 rules" }
            case 9 { b"consume linear values and avoid capturing non-Sendable bindings in async test blocks" }
            case 10 { b"strengthen `requires` preconditions, guard arithmetic/bounds, or tighten the function body" }
            case 11 { b"re-establish every `invariant` clause before returning or mutating fields" }
            case 12 { b"verify that conformance methods satisfy all declared protocol `axiom` laws" }
            case 13 { b"declare required `effects io.*` or import only `proven mod` dependencies" }
            case 14 { b"run `al verify --auto` on the failing function to inspect counterexample witnesses" }
            case 15 { b"check for an unclosed `{`, `(`, or string literal earlier in the file" }
            default { b"check symbol names, parameter labels, types, and `constant_time` restrictions" }
        }
    }

    private static fun lintCodeHi(_ mask: u32) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        if (mask & 128) != 0 { return b"W0128" }
        if (mask & 256) != 0 { return b"W0206" }
        if (mask & 512) != 0 { return b"W0207" }
        if (mask & 1024) != 0 { return b"W0211" }
        if (mask & 2048) != 0 { return b"W0212" }
        if (mask & 4096) != 0 { return b"W0213" }
        b"W0000"
    }

    /// Returns the stable `W0xxx` warning code for lint bitmask `mask`.
    pub static fun lintCode(_ mask: u32) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        if (mask & 1) != 0 { return b"W0001" }
        if (mask & 2) != 0 { return b"W0002" }
        if (mask & 4) != 0 { return b"W0004" }
        if (mask & 8) != 0 { return b"W0008" }
        if (mask & 16) != 0 { return b"W0016" }
        if (mask & 32) != 0 { return b"W0032" }
        if (mask & 64) != 0 { return b"W0064" }
        DiagCodes.lintCodeHi(mask)
    }

    private static fun lintHelpHi(_ mask: u32) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        if (mask & 256) != 0 { return b"omit `constant_time` on private/@inline(always) helpers; keep DIT on outer secret entrypoints" }
        if (mask & 512) != 0 { return b"use `pub static fun` and `Span<T>(stack: N)` inside `compiler/` for C11 seed safety" }
        if (mask & 1024) != 0 { return b"remove `@inline(always)` on >80-line bodies or annotate `@inline(always, force)` for CT/hot kernels" }
        if (mask & 2048) != 0 { return b"convert pure O(1) 0-arg getter `fun foo() -> T` into a computed property `var foo: T { ... }`" }
        if (mask & 4096) != 0 { return b"read this private struct field or remove dead write-only state" }
        b"run `al format -i <file>` or inspect `docs/STYLE_GUIDE.md`"
    }

    /// Returns an actionable `help:` fix-it hint for lint bitmask `mask`.
    pub static fun lintHelp(_ mask: u32) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        if (mask & 1) != 0 { return b"split this module into focused files <= 500 lines each" }
        if (mask & 16) != 0 { return b"extract focused helper functions so cyclomatic complexity stays <= 12" }
        if (mask & 64) != 0 { return b"omit the redundant `as T` cast or infer the type directly" }
        if (mask & 128) != 0 { return b"conform via `: Protocol` instead of `@derive(...)`; reserve `@derive` for Codable/Observable" }
        DiagCodes.lintHelpHi(mask)
    }

    private static fun isCcBranchTok(_ k: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        k == 14 || k == 16 || k == 44 || k == 66 || k == 68
    }

    private static fun scanFunBodyCc(_ toks: Span<u64>, openIdx: usize, endIdxOut: inout Span<usize>) -> u32
    spec { effects no_alloc, no_recursion; requires endIdxOut.count >= 1 } {
        var depth: u32 = 1
        var cc: u32 = 1
        var j: usize = openIdx +% 1
        for j < toks.count && depth > 0 limit 8192 {
            let tk: u8 = tokenKind(toks[j])
            if tk == 0 { break }
            if tk == 33 { depth +%= 1 }
            else if tk == 34 { depth -%= 1 }
            else if DiagCodes.isCcBranchTok(tk) { cc +%= 1 }
            j +%= 1
        }
        endIdxOut[0] = j
        cc
    }

    private static fun isSpecKeyword(_ src: Span<u8>, _ tok: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        len == 4 && off +% 4 <= src.count
            && src[off] == 's' && src[off +% 1] == 'p' && src[off +% 2] == 'e' && src[off +% 3] == 'c'
    }

    private static fun findFunBodyBrace(_ src: Span<u8>, _ toks: Span<u64>, from start: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var j: usize = start
        var parenDepth: u32 = 0
        var endOut = Span<usize>(stack: 1)
        for j < toks.count limit 512 {
            let tk: u8 = tokenKind(toks[j])
            if tk == 0 { return toks.count }
            if tk == 35 { parenDepth +%= 1 }
            else if tk == 36 && parenDepth > 0 { parenDepth -%= 1 }
            else if tk == 33 && parenDepth == 0 {
                if j > 0 && DiagCodes.isSpecKeyword(src, toks[j -% 1]) {
                    let _skipSpec: u32 = DiagCodes.scanFunBodyCc(toks, openIdx: j, &endOut)
                    j = endOut[0]
                    continue
                }
                return j
            }
            j +%= 1
        }
        toks.count
    }

    /// Scans `toks` for the first `fun <name>` whose body exceeds cyclomatic complexity 12;
    /// writes the measured CC into `outCc[0]` and returns packed `(off << 32) | len` or `0`.
    pub static fun locateComplexFunSpanAndCc(_ src: Span<u8>, _ toks: Span<u64>, outCc: inout Span<u32>) -> u64
    spec { effects no_alloc, no_recursion; requires outCc.count >= 1 } {
        outCc[0] = 0
        var i: usize = 0
        var endOut = Span<usize>(stack: 1)
        for i < toks.count limit 262_144 {
            let k: u8 = tokenKind(toks[i])
            if k == 0 { break }
            if k == 4 && i +% 1 < toks.count {
                let nameTok: u64 = toks[i +% 1]
                let j: usize = DiagCodes.findFunBodyBrace(src, toks, from: i +% 2)
                if j < toks.count && tokenKind(toks[j]) == 33 {
                    let cc: u32 = DiagCodes.scanFunBodyCc(toks, openIdx: j, &endOut)
                    if cc > 12 {
                        outCc[0] = cc
                        return ((tokenOffset(nameTok) as u64) << 32) | ((tokenLength(nameTok) as u64) & 0xFFFF_FFFF)
                    }
                    i = endOut[0]
                    continue
                }
            }
            i +%= 1
        }
        0
    }

    /// Scans `toks` for the first `fun <name>` (top-level or struct/enum/actor method) whose body exceeds
    /// cyclomatic complexity 12; returns packed `(off << 32) | len` or `0`.
    pub static fun locateComplexFunSpan(_ src: Span<u8>, _ toks: Span<u64>) -> u64
    spec { effects no_alloc, no_recursion } {
        var cc = Span<u32>(stack: 1)
        DiagCodes.locateComplexFunSpanAndCc(src, toks, &cc)
    }

    /// Formats `"[cyclomatic_complexity] measured <cc> > limit 12"` into `out[0..result)`.
    pub static fun formatComplexMsg(cc: u32, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        let pfx: Span<u8> = b"[cyclomatic_complexity] measured "
        let sfx: Span<u8> = b" > limit 12"
        var p: usize = 0
        for i in 0..pfx.count {
            if p < out.count {
                out[p] = pfx[i]
                p +%= 1
            }
        }
        var d = Span<u8>(stack: 12)
        var dn: usize = 0
        var v: u32 = cc
        if v == 0 {
            d[0] = '0'
            dn = 1
        }
        for v > 0 && dn < 10 limit 10 {
            d[dn] = ('0' as u8) +% ((v % 10) as u8)
            v = v / 10
            dn +%= 1
        }
        for i in 0..dn {
            if p < out.count {
                out[p] = d[dn -% 1 -% i]
                p +%= 1
            }
        }
        for i in 0..sfx.count {
            if p < out.count {
                out[p] = sfx[i]
                p +%= 1
            }
        }
        p
    }

    /// Locates the byte offset of line 501 in `src` (or `0` if shorter).
    pub static fun locateLine501Offset(_ src: Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var ln: usize = 1
        for i in 0..src.count {
            if src[i] == 10 {
                ln +%= 1
                if ln == 501 {
                    return i +% 1 < src.count ? (i +% 1) : i
                }
            }
        }
        0
    }
    private static fun hasPrefixCap(_ src: Span<u8>, off: usize, len: usize, _ pfx: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires off <= src.count && len <= src.count - off } {
        if len <= pfx.count { return false }
        for k in 0..pfx.count {
            if src[off +% k] != pfx[k] { return false }
        }
        let next: u8 = src[off +% pfx.count]
        next >= 'A' && next <= 'Z'
    }

    private static fun isGetterExact(_ src: Span<u8>, _ tok: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        let len: usize = tokenLength(tok)
        let off: usize = tokenOffset(tok)
        if len == 0 || off > src.count || len > src.count -% off { return false }
        if DiagCodes.hasPrefixCap(src, off: off, len: len, b"is") { return true }
        if DiagCodes.hasPrefixCap(src, off: off, len: len, b"has") { return true }
        if DiagCodes.hasPrefixCap(src, off: off, len: len, b"get") { return true }
        DiagCodes.tokEqWord(src, tok, b"count") || DiagCodes.tokEqWord(src, tok, b"len")
    }

    private static fun tokEqWord(_ src: Span<u8>, _ tok: u64, _ pat: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        let l: usize = tokenLength(tok)
        let o: usize = tokenOffset(tok)
        if l != pat.count || o > src.count || l > src.count -% o { return false }
        for k in 0..pat.count {
            if src[o +% k] != pat[k] { return false }
        }
        true
    }

    private static fun isDisallowedModTok(_ src: Span<u8>, _ tok: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        let tk: u8 = tokenKind(tok)
        if tk == 32 { return DiagCodes.tokEqWord(src, tok, b"@export") }
        if tk != 25 { return false }
        DiagCodes.tokEqWord(src, tok, b"mutating")
            || DiagCodes.tokEqWord(src, tok, b"consuming")
            || DiagCodes.tokEqWord(src, tok, b"native")
    }

    private static fun hasDisallowedGetterMod(_ src: Span<u8>, _ toks: Span<u64>, funPos: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        let lo: usize = funPos > 8 ? (funPos -% 8) : 0
        var i: usize = funPos
        for _s in 0..8 {
            if i <= lo { break }
            i -%= 1
            let tk: u8 = tokenKind(toks[i])
            if tk == 33 || tk == 34 || tk == 40 || tk == 4 { break }
            if DiagCodes.isDisallowedModTok(src, toks[i]) { return true }
        }
        false
    }

    /// `W0212` (`prefer_computed_property`, advisory bit `2048`): returns `true` iff `toks[funPos]` is a pure
    /// 0-arg value-returning `isFoo()`/`hasFoo()`/`getFoo()`/`count()`/`len()` method (excluding `mutating`,
    /// `consuming`, `native`, `@export`, void, throwing, and parameterized methods).
    pub static fun isPreferComputedPropAt(_ src: Span<u8>, _ toks: Span<u64>, funPos: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if funPos +% 5 >= toks.count || tokenKind(toks[funPos]) != 4 { return false }
        if !DiagCodes.isGetterExact(src, toks[funPos +% 1]) { return false }
        if tokenKind(toks[funPos +% 2]) != 35 || tokenKind(toks[funPos +% 3]) != 36 { return false }
        if tokenKind(toks[funPos +% 4]) != 72 { return false }
        !DiagCodes.hasDisallowedGetterMod(src, toks, funPos: funPos)
    }

    /// Advisory scan for `W0212` (`prefer_computed_property`, bit `2048`): scans top-level/struct methods and
    /// returns `2048` when a pure 0-arg getter method is found, else `0`.
    pub static fun scanPreferComputedProps(_ src: Span<u8>, _ toks: Span<u64>) -> u64
    spec { effects no_alloc, no_recursion } {
        for i in 0..toks.count {
            if DiagCodes.isPreferComputedPropAt(src, toks, funPos: i) {
                return 2048
            }
        }
        0
    }

    private static fun isAssignOpTok(_ k: u8) -> bool
    spec { effects no_alloc, no_recursion } { k == 47 || (k >= 79 && k <= 84) }

    private static fun toksEqual(_ src: Span<u8>, _ a: u64, _ b: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        let la: usize = tokenLength(a)
        let lb: usize = tokenLength(b)
        if la == 0 || la != lb { return false }
        let oa: usize = tokenOffset(a)
        let ob: usize = tokenOffset(b)
        if oa > src.count || la > src.count -% oa || ob > src.count || lb > src.count -% ob { return false }
        for k in 0..la { if src[oa +% k] != src[ob +% k] { return false } }
        true
    }

    private static fun isFieldEndTok(_ src: Span<u8>, _ tok: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        let tk: u8 = tokenKind(tok)
        tk == 4 || tk == 11 || tk == 12 || tk == 34 || tk == 3 || DiagCodes.tokEqWord(src, tok, b"private")
    }

    /// Returns `true` iff `toks[varPos]` is a stored `private var <field>: T` (not a computed `{ ... }` property).
    private static fun isPrivateStoredVarAt(_ src: Span<u8>, _ toks: Span<u64>, varPos: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if varPos == 0 || varPos +% 3 >= toks.count || tokenKind(toks[varPos]) != 12 { return false }
        if !DiagCodes.tokEqWord(src, toks[varPos -% 1], b"private") || tokenKind(toks[varPos +% 1]) != 25 || tokenKind(toks[varPos +% 2]) != 41 { return false }
        var j: usize = varPos +% 3
        for _s in 0..8 {
            if j >= toks.count { break }
            if tokenKind(toks[j]) == 33 { return false }
            if DiagCodes.isFieldEndTok(src, toks[j]) { return true }
            j +%= 1
        }
        true
    }

    private static fun isMemberWriteAt(_ toks: Span<u64>, dotPos: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if dotPos +% 2 >= toks.count { return false }
        let k2: u8 = tokenKind(toks[dotPos +% 2])
        if DiagCodes.isAssignOpTok(k2) { return true }
        dotPos +% 3 < toks.count && (k2 == 57 || k2 == 58 || k2 == 59) && tokenKind(toks[dotPos +% 3]) == 47
    }

    /// Returns `true` iff `fieldTok` is written via `.field = ...` at least once in `toks` and NEVER read via `.field`.
    private static fun isFieldWriteOnly(_ src: Span<u8>, _ toks: Span<u64>, fieldTok: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        var sawWrite = false
        for j in 0..toks.count {
            if j +% 1 >= toks.count || tokenKind(toks[j]) != 42 { continue }
            if !DiagCodes.toksEqual(src, toks[j +% 1], fieldTok) { continue }
            if DiagCodes.isMemberWriteAt(toks, dotPos: j) { sawWrite = true }
            else { return false }
        }
        sawWrite
    }

    /// `W0213` (`write_only_private_field`, bit `4096`): detects `private var <field>: T` struct fields that are
    /// written inside the module (`self.field = ...`) but never read anywhere (catches dead protocol state).
    pub static fun scanWriteOnlyPrivateFields(_ src: Span<u8>, _ toks: Span<u64>) -> u64
    spec { effects no_alloc, no_recursion } {
        var depth: usize = 0
        var inStruct = false
        for i in 0..toks.count {
            let tk: u8 = tokenKind(toks[i])
            if depth == 0 && DiagCodes.tokEqWord(src, toks[i], b"struct") { inStruct = true }
            if tk == 33 { depth +%= 1 }
            else if tk == 34 && depth > 0 {
                depth -%= 1
                if depth == 0 { inStruct = false }
            } else if inStruct && depth == 1 && DiagCodes.isPrivateStoredVarAt(src, toks, varPos: i) {
                if DiagCodes.isFieldWriteOnly(src, toks, fieldTok: toks[i +% 1]) { return 4096 }
            }
        }
        0
    }

    private static fun isStackSpanDeclAt(_ src: Span<u8>, _ toks: Span<u64>, varPos: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if varPos +% 4 >= toks.count || tokenKind(toks[varPos]) != 12 { return false }
        tokenKind(toks[varPos +% 1]) == 25 && tokenKind(toks[varPos +% 2]) == 47
            && DiagCodes.tokEqWord(src, toks[varPos +% 3], b"Span")
    }

    private static fun isSlotIndexedWrite(_ toks: Span<u64>, lbrackPos: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        var k: usize = lbrackPos +% 1
        for _s in 0..16 {
            if k >= toks.count { return false }
            if tokenKind(toks[k]) == 38 {
                return k +% 1 < toks.count && DiagCodes.isAssignOpTok(tokenKind(toks[k +% 1]))
            }
            k +%= 1
        }
        false
    }

    private static fun classifySpanUse(_ toks: Span<u64>, at j: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        if j > 0 && tokenKind(toks[j -% 1]) == 65 { return 1 }
        if j +% 1 < toks.count && tokenKind(toks[j +% 1]) == 37 && DiagCodes.isSlotIndexedWrite(toks, lbrackPos: j +% 1) { return 2 }
        0
    }

    private static fun isOutSpanUnreadInBody(_ src: Span<u8>, _ toks: Span<u64>, nameTok: u64, from startPos: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        var passedInout = false
        var depth: usize = 1
        var j: usize = startPos
        for _s in 0..2048 {
            if j >= toks.count || depth == 0 { break }
            let tk: u8 = tokenKind(toks[j])
            if tk == 33 { depth +%= 1 }
            else if tk == 34 { depth -%= 1 }
            else if tk == 25 && DiagCodes.toksEqual(src, toks[j], nameTok) {
                let u: u32 = DiagCodes.classifySpanUse(toks, at: j)
                if u == 1 { passedInout = true }
                else if u == 0 { return false }
            }
            j +%= 1
        }
        passedInout
    }

    /// Detects `var out = Span<T>(stack: N)` status/out-slots passed by `&out` to a callee whose slot is never read afterwards.
    pub static fun scanUnreadOutSlot(_ src: Span<u8>, _ toks: Span<u64>) -> u64
    spec { effects no_alloc, no_recursion } {
        for i in 0..toks.count {
            if DiagCodes.isStackSpanDeclAt(src, toks, varPos: i)
                && DiagCodes.isOutSpanUnreadInBody(src, toks, nameTok: toks[i +% 1], from: i +% 4) { return 1 }
        }
        0
    }
}

test "DiagCodes maps error kinds and lint masks to stable E/W codes and hints" {
    let c3: Span<u8> = DiagCodes.errorCode(3)
    let m3: Span<u8> = DiagCodes.errorMessage(3)
    let h3: Span<u8> = DiagCodes.errorHelp(3)
    let w64: Span<u8> = DiagCodes.lintCode(64)
    let wh64: Span<u8> = DiagCodes.lintHelp(64)
    let w206: Span<u8> = DiagCodes.lintCode(256)
    let w207: Span<u8> = DiagCodes.lintCode(512)
    let w211: Span<u8> = DiagCodes.lintCode(1024)
    let w212: Span<u8> = DiagCodes.lintCode(2048)
    let w213: Span<u8> = DiagCodes.lintCode(4096)
    expect(c3.count == 5 && c3[0] == 69 && m3.count > 10 && h3.count > 10)
    expect(w64.count == 5 && w64[0] == 87 && wh64.count > 10)
    expect(w206[4] == '6' && w207[4] == '7' && w211[4] == '1' && w212[4] == '2' && w213[4] == '3')
    expect(DiagCodes.lintHelp(2048).count > 10 && DiagCodes.lintHelp(4096).count > 10)
}
