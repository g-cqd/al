/// Formally verified structured diagnostic code, message, and fix-it catalog (`proven mod`).
///
/// Maps compiler error kinds (`0..15`) and lint rule masks (`1..128`) to stable `E`/`W` codes,
/// concise diagnostic summaries, and actionable `help:` fix-it messages.
proven mod compiler.lint.diag_codes

use compiler.parser.cursor

/// Pure catalog of structured `E`/`W` diagnostic codes, messages, and fix-it hints.
pub struct DiagCodes {
    /// Maps compiler error kind (`0..15`) to `E0xxx` code, message, and fix-it hint.
    pub static fun errorCode(_ kind: u32) -> Span<u8> spec { effects no_alloc, no_recursion } {
        switch kind {
            case 1 { b"E0001" } case 2 { b"E0002" } case 3 { b"E0003" } case 4 { b"E0101" }
            case 5 { b"E0102" } case 6 { b"E0103" } case 7 { b"E0104" } case 8 { b"E0105" }
            case 9 { b"E0106" } case 10 { b"E0201" } case 11 { b"E0202" } case 12 { b"E0203" }
            case 13 { b"E0204" } case 14 { b"E0205" } case 15 { b"E0206" } default { b"E0100" }
        }
    }
    pub static fun errorMessage(_ kind: u32) -> Span<u8> spec { effects no_alloc, no_recursion } {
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
    pub static fun errorHelp(_ kind: u32) -> Span<u8> spec { effects no_alloc, no_recursion } {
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

    private static fun lintCodeCorrectness(_ mask: u32) -> Span<u8> spec { effects no_alloc, no_recursion } {
        if (mask & 16384) != 0 { return b"W0215" }
        if (mask & 32768) != 0 { return b"W0216" }
        if (mask & 65536) != 0 { return b"W0217" }
        if (mask & 131072) != 0 { return b"W0218" }
        if (mask & 262144) != 0 { return b"W0219" }
        if (mask & 524288) != 0 { return b"W0220" }
        (mask & 1048576) != 0 ? b"W0221" : b"W0000"
    }
    private static fun lintCodeHi(_ mask: u32) -> Span<u8> spec { effects no_alloc, no_recursion } {
        if (mask & 128) != 0 { return b"W0128" }
        if (mask & 256) != 0 { return b"W0206" }
        if (mask & 512) != 0 { return b"W0207" }
        if (mask & 1024) != 0 { return b"W0211" }
        if (mask & 2048) != 0 { return b"W0212" }
        if (mask & 4096) != 0 { return b"W0213" }
        (mask & 8192) != 0 ? b"W0214" : DiagCodes.lintCodeCorrectness(mask)
    }
    pub static fun lintCode(_ mask: u32) -> Span<u8> spec { effects no_alloc, no_recursion } {
        if (mask & 1) != 0 { return b"W0001" }
        if (mask & 2) != 0 { return b"W0002" }
        if (mask & 4) != 0 { return b"W0004" }
        if (mask & 8) != 0 { return b"W0008" }
        if (mask & 16) != 0 { return b"W0016" }
        if (mask & 32) != 0 { return b"W0032" }
        if (mask & 64) != 0 { return b"W0064" }
        DiagCodes.lintCodeHi(mask)
    }
    /// Returns the canonical human-readable kebab-case rule name for correctness lint bits `W0215..W0221` (and core bits).
    pub static fun lintRuleName(_ mask: u32) -> Span<u8> spec { effects no_alloc, no_recursion } {
        if (mask & 16384) != 0 { return b"unused-import" }
        if (mask & 32768) != 0 { return b"unused-must-use" }
        if (mask & 65536) != 0 { return b"dead-branch" }
        if (mask & 131072) != 0 { return b"dead-store" }
        if (mask & 262144) != 0 { return b"unsafe-missing-safety" }
        if (mask & 524288) != 0 { return b"float-eq-nan" }
        if (mask & 1048576) != 0 { return b"export-missing-spec" }
        b"lint"
    }
    private static fun lintHelpCorrectness(_ mask: u32) -> Span<u8> spec { effects no_alloc, no_recursion } {
        if (mask & 16384) != 0 { return b"remove unused `use` import or mark `pub use` if re-exporting" }
        if (mask & 32768) != 0 { return b"bind the `@mustUse` return value or discard explicitly with `let _ = ...`" }
        if (mask & 65536) != 0 { return b"remove constant `if true`/`if false` dead branch (use `Target.*` or `#if` for config)" }
        if (mask & 131072) != 0 { return b"remove overwritten initializer or read the variable before reassigning" }
        if (mask & 262144) != 0 { return b"document the invariant with a `// SAFETY: ...` comment immediately before `unsafe { ... }`" }
        if (mask & 524288) != 0 { return b"IEEE-754 `== NaN` is always false; use `.isNaN` or `x != x` instead" }
        (mask & 1048576) != 0 ? b"add a `spec { requires ...; ensures ... }` contract to `@export` FFI entrypoints" : b"run `al format -i <file>` or inspect `docs/STYLE_GUIDE.md`"
    }
    private static fun lintHelpHi(_ mask: u32) -> Span<u8> spec { effects no_alloc, no_recursion } {
        if (mask & 256) != 0 { return b"omit `constant_time` on private/@inline(always) helpers; keep DIT on outer secret entrypoints" }
        if (mask & 512) != 0 { return b"use `pub static fun` and `Span<T>(stack: N)` inside `compiler/` for C11 seed safety" }
        if (mask & 1024) != 0 { return b"remove `@inline(always)` on >80-line bodies or annotate `@inline(always, force)` for CT/hot kernels" }
        if (mask & 2048) != 0 { return b"convert pure O(1) 0-arg getter `fun foo() -> T` into a computed property `var foo: T { ... }`" }
        if (mask & 4096) != 0 { return b"read this private struct field or remove dead write-only state" }
        (mask & 8192) != 0 ? b"use CSPRNG instead of FastRandom/SplitMix64 in crypto or constant_time contexts (CWE-338)" : DiagCodes.lintHelpCorrectness(mask)
    }
    pub static fun lintHelp(_ mask: u32) -> Span<u8> spec { effects no_alloc, no_recursion } {
        if (mask & 1) != 0 { return b"split this module into focused files <= 500 lines each" }
        if (mask & 16) != 0 { return b"extract focused helper functions so cyclomatic complexity stays <= 12" }
        if (mask & 64) != 0 { return b"omit the redundant `as T` cast or infer the type directly" }
        if (mask & 128) != 0 { return b"conform via `: Protocol` instead of `@derive(...)`; reserve `@derive` for Codable/Observable" }
        DiagCodes.lintHelpHi(mask)
    }

    private static fun isCcBranchTok(_ k: u8) -> bool spec { effects no_alloc, no_recursion } { k == 14 || k == 16 || k == 44 || k == 66 || k == 68 }
    private static fun scanFunBodyCc(_ toks: Span<u64>, openIdx: usize, endIdxOut: inout Span<usize>) -> u32 spec { effects no_alloc, no_recursion; requires endIdxOut.count >= 1 } {
        var depth: u32 = 1
        var cc: u32 = 1
        var j: usize = openIdx +% 1
        while j < toks.count && depth > 0 limit 8192 {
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
    private static fun isSpecKeyword(_ src: Span<u8>, _ tok: u64) -> bool spec { effects no_alloc, no_recursion } { DiagCodes.tokEqWord(src, tok, b"spec") }
    private static fun findFunBodyBrace(_ src: Span<u8>, _ toks: Span<u64>, from start: usize) -> usize spec { effects no_alloc, no_recursion } {
        var j: usize = start
        var parenDepth: u32 = 0
        var endOut = Span<usize>(stack: 1)
        while j < toks.count limit 512 {
            let tk: u8 = tokenKind(toks[j])
            if tk == 0 { return toks.count }
            if tk == 35 { parenDepth +%= 1 }
            else if tk == 36 && parenDepth > 0 { parenDepth -%= 1 }
            else if tk == 33 && parenDepth == 0 {
                if j > 0 && DiagCodes.isSpecKeyword(src, toks[j -% 1]) { let _skipSpec: u32 = DiagCodes.scanFunBodyCc(toks, openIdx: j, &endOut)
                    j = endOut[0]
                    continue }
                return j
            }
            j +%= 1
        }
        toks.count
    }
    /// Scans `toks` for the first `fun <name>` with CC > 12; writes CC into `outCc[0]` and returns `(off << 32) | len` or `0`.
    pub static fun locateComplexFunSpanAndCc(_ src: Span<u8>, _ toks: Span<u64>, outCc: inout Span<u32>) -> u64 spec { effects no_alloc, no_recursion; requires outCc.count >= 1 } {
        outCc[0] = 0
        var i: usize = 0
        var endOut = Span<usize>(stack: 1)
        while i < toks.count limit 262_144 {
            let k: u8 = tokenKind(toks[i])
            if k == 0 { break }
            if k == 4 && i +% 1 < toks.count {
                let nameTok: u64 = toks[i +% 1]
                let j: usize = DiagCodes.findFunBodyBrace(src, toks, from: i +% 2)
                if j < toks.count && tokenKind(toks[j]) == 33 {
                    let cc: u32 = DiagCodes.scanFunBodyCc(toks, openIdx: j, &endOut)
                    if cc > 12 { outCc[0] = cc
                        return ((tokenOffset(nameTok) as u64) << 32) | ((tokenLength(nameTok) as u64) & 0xFFFF_FFFF) }
                    i = endOut[0]
                    continue
                }
            }
            i +%= 1
        }
        0
    }
    pub static fun locateComplexFunSpan(_ src: Span<u8>, _ toks: Span<u64>) -> u64 spec { effects no_alloc, no_recursion } {
        var cc = Span<u32>(stack: 1)
        DiagCodes.locateComplexFunSpanAndCc(src, toks, &cc)
    }
    private static fun pushBytes(_ s: Span<u8>, out: inout Span<u8>, p: usize) -> usize spec { effects no_alloc, no_recursion } {
        var cur: usize = p
        for i in 0..s.count { if cur >= out.count { break }
            out[cur] = s[i]
            cur +%= 1 }
        cur
    }
    /// Formats `"[cyclomatic_complexity] measured <cc> > limit 12"` into `out[0..result)`.
    pub static fun formatComplexMsg(cc: u32, out: inout Span<u8>) -> usize spec { effects no_alloc, no_recursion } {
        var p: usize = DiagCodes.pushBytes(b"[cyclomatic_complexity] measured ", &out, p: 0)
        var d = Span<u8>(stack: 12)
        var dn: usize = cc == 0 ? 1 : 0
        if cc == 0 { d[0] = '0' }
        var v: u32 = cc
        while v > 0 && dn < 10 limit 10 { d[dn] = ('0' as u8) +% ((v % 10) as u8)
            v = v / 10
            dn +%= 1 }
        for i in 0..dn { if p < out.count { out[p] = d[dn -% 1 -% i]
            p +%= 1 } }
        DiagCodes.pushBytes(b" > limit 12", &out, p: p)
    }
    /// Locates the byte offset of line 501 in `src` (or `0` if shorter).
    pub static fun locateLine501Offset(_ src: Span<u8>) -> usize spec { effects no_alloc, no_recursion } {
        var ln: usize = 1
        for i in 0..src.count { if src[i] == 10 { ln +%= 1
            if ln == 501 { return i +% 1 < src.count ? (i +% 1) : i } } }
        0
    }
    private static fun hasPrefixCap(_ src: Span<u8>, off: usize, len: usize, _ pfx: Span<u8>) -> bool spec { effects no_alloc, no_recursion; requires off <= src.count && len <= src.count - off } {
        if len <= pfx.count { return false }
        for k in 0..pfx.count { if src[off +% k] != pfx[k] { return false } }
        let next: u8 = src[off +% pfx.count]
        next >= 'A' && next <= 'Z'
    }
    private static fun isGetterExact(_ src: Span<u8>, _ tok: u64) -> bool spec { effects no_alloc, no_recursion } {
        let len: usize = tokenLength(tok)
        let off: usize = tokenOffset(tok)
        if len == 0 || off > src.count || len > src.count -% off { return false }
        DiagCodes.hasPrefixCap(src, off: off, len: len, b"is") || DiagCodes.hasPrefixCap(src, off: off, len: len, b"has") || DiagCodes.hasPrefixCap(src, off: off, len: len, b"get") || DiagCodes.tokEqWord(src, tok, b"count") || DiagCodes.tokEqWord(src, tok, b"len")
    }
    private static fun tokEqWord(_ src: Span<u8>, _ tok: u64, _ pat: Span<u8>) -> bool spec { effects no_alloc, no_recursion } {
        let l: usize = tokenLength(tok)
        let o: usize = tokenOffset(tok)
        if l != pat.count || o > src.count || l > src.count -% o { return false }
        for k in 0..pat.count { if src[o +% k] != pat[k] { return false } }
        true
    }
    private static fun isDisallowedModTok(_ src: Span<u8>, _ tok: u64) -> bool spec { effects no_alloc, no_recursion } {
        let tk: u8 = tokenKind(tok)
        if tk == 32 { return DiagCodes.tokEqWord(src, tok, b"@export") }
        tk == 25 && (DiagCodes.tokEqWord(src, tok, b"mutating") || DiagCodes.tokEqWord(src, tok, b"consuming") || DiagCodes.tokEqWord(src, tok, b"native") || DiagCodes.tokEqWord(src, tok, b"static"))
    }
    private static fun hasDisallowedGetterMod(_ src: Span<u8>, _ toks: Span<u64>, funPos: usize) -> bool spec { effects no_alloc, no_recursion } {
        let lo: usize = funPos > 8 ? (funPos -% 8) : 0
        var i: usize = funPos
        for _s in 0..8 { if i <= lo { break }
            i -%= 1
            let tk: u8 = tokenKind(toks[i])
            if tk == 33 || tk == 34 || tk == 40 || tk == 4 { break }
            if DiagCodes.isDisallowedModTok(src, toks[i]) { return true } }
        false
    }
    private static fun headerIsProtocolOrExtend(_ src: Span<u8>, _ toks: Span<u64>, lbraceIdx: usize) -> bool spec { effects no_alloc, no_recursion } {
        var j: usize = lbraceIdx
        for _h in 0..16 { if j == 0 { return false }
            j -%= 1
            let hk: u8 = tokenKind(toks[j])
            if hk == 34 || hk == 40 || hk == 6 { return false }
            if DiagCodes.tokEqWord(src, toks[j], b"protocol") || DiagCodes.tokEqWord(src, toks[j], b"extend") { return true } }
        false
    }
    private static fun isInProtocolOrExtend(_ src: Span<u8>, _ toks: Span<u64>, funPos: usize) -> bool spec { effects no_alloc, no_recursion } {
        var depth: u32 = 0
        var i: usize = funPos
        for _s in 0..4096 { if i == 0 { return false }
            i -%= 1
            let tk: u8 = tokenKind(toks[i])
            if tk == 34 { depth +%= 1 }
            else if tk == 33 { if depth == 0 { return DiagCodes.headerIsProtocolOrExtend(src, toks, lbraceIdx: i) }
                depth -%= 1 } }
        false
    }
    private static fun isNonLeafTok(_ src: Span<u8>, _ tok: u64) -> bool spec { effects no_alloc, no_recursion } {
        let tk: u8 = tokenKind(tok)
        tk == 9 || tk == 16 || DiagCodes.tokEqWord(src, tok, b"while")
    }
    private static fun isLeafBodySpan(_ src: Span<u8>, _ toks: Span<u64>, openIdx: usize) -> bool spec { effects no_alloc, no_recursion } {
        var depth: u32 = 1
        var j: usize = openIdx +% 1
        while j < toks.count && depth > 0 limit 512 { let tk: u8 = tokenKind(toks[j])
            if tk == 33 { depth +%= 1 } else if tk == 34 { depth -%= 1 } else if DiagCodes.isNonLeafTok(src, toks[j]) { return false }
            j +%= 1 }
        depth == 0
    }
    private static fun hasLeafO1GetterBody(_ src: Span<u8>, _ toks: Span<u64>, arrowPos: usize) -> bool spec { effects no_alloc, no_recursion } {
        let openIdx: usize = DiagCodes.findFunBodyBrace(src, toks, from: arrowPos +% 1)
        if openIdx >= toks.count || tokenKind(toks[openIdx]) != 33 { return false }
        for k in (arrowPos +% 1)..openIdx { let tk: u8 = tokenKind(toks[k])
            if tk == 4 || tk == 34 || tk == 40 { return false } }
        DiagCodes.isLeafBodySpan(src, toks, openIdx: openIdx)
    }
    /// `W0212` (`prefer_computed_property`, active bit `2048`): returns `true` iff `toks[funPos]` is a pure O(1) 0-arg instance getter outside `protocol`/`extend`.
    pub static fun isPreferComputedPropAt(_ src: Span<u8>, _ toks: Span<u64>, funPos: usize) -> bool spec { effects no_alloc, no_recursion } {
        if funPos +% 5 >= toks.count || tokenKind(toks[funPos]) != 4 || !DiagCodes.isGetterExact(src, toks[funPos +% 1]) { return false }
        if tokenKind(toks[funPos +% 2]) != 35 || tokenKind(toks[funPos +% 3]) != 36 || tokenKind(toks[funPos +% 4]) != 72 || DiagCodes.hasDisallowedGetterMod(src, toks, funPos: funPos) { return false }
        DiagCodes.hasLeafO1GetterBody(src, toks, arrowPos: funPos +% 4) && !DiagCodes.isInProtocolOrExtend(src, toks, funPos: funPos)
    }
    /// Scans for `W0212` (`prefer_computed_property`, bit `2048`); returns `2048` when found, else `0`.
    pub static fun scanPreferComputedProps(_ src: Span<u8>, _ toks: Span<u64>) -> u64 spec { effects no_alloc, no_recursion } {
        for i in 0..toks.count { if DiagCodes.isPreferComputedPropAt(src, toks, funPos: i) { return 2048 } }
        0
    }

    private static fun isAssignOpTok(_ k: u8) -> bool spec { effects no_alloc, no_recursion } {
        k == 47 || (k >= 79 && k <= 84) || (k >= 92 && k <= 96)
    }

    private static fun toksEqual(_ src: Span<u8>, _ a: u64, _ b: u64) -> bool spec { effects no_alloc, no_recursion } {
        let la: usize = tokenLength(a)
        let lb: usize = tokenLength(b)
        if la == 0 || la != lb { return false }
        let oa: usize = tokenOffset(a)
        let ob: usize = tokenOffset(b)
        if oa > src.count || la > src.count -% oa || ob > src.count || lb > src.count -% ob { return false }
        for k in 0..la { if src[oa +% k] != src[ob +% k] { return false } }
        true
    }

    private static fun isFieldEndTok(_ src: Span<u8>, _ tok: u64) -> bool spec { effects no_alloc, no_recursion } {
        let tk: u8 = tokenKind(tok)
        tk == 4 || tk == 11 || tk == 12 || tk == 34 || tk == 3 || tk == 47 || DiagCodes.tokEqWord(src, tok, b"private")
    }

    private static fun isPrivateStoredVarAt(_ src: Span<u8>, _ toks: Span<u64>, varPos: usize) -> bool spec { effects no_alloc, no_recursion } {
        if varPos == 0 || varPos +% 3 >= toks.count || tokenKind(toks[varPos]) != 12 { return false }
        if !DiagCodes.tokEqWord(src, toks[varPos -% 1], b"private") || tokenKind(toks[varPos +% 1]) != 25 || tokenKind(toks[varPos +% 2]) != 41 { return false }
        var j: usize = varPos +% 3
        for _s in 0..16 {
            if j >= toks.count { break }
            if tokenKind(toks[j]) == 33 { return false }
            if DiagCodes.isFieldEndTok(src, toks[j]) { return true }
            j +%= 1
        }
        true
    }

    private static fun isMemberWriteAt(_ toks: Span<u64>, dotPos: usize) -> bool spec { effects no_alloc, no_recursion } {
        if dotPos +% 2 >= toks.count { return false }
        let k2: u8 = tokenKind(toks[dotPos +% 2])
        DiagCodes.isAssignOpTok(k2) || (dotPos +% 3 < toks.count && (k2 == 57 || k2 == 58 || k2 == 59) && tokenKind(toks[dotPos +% 3]) == 47)
    }

    private static fun isFieldWriteOnly(_ src: Span<u8>, _ toks: Span<u64>, fieldTok: u64) -> bool spec { effects no_alloc, no_recursion } {
        var sawWrite = false
        for j in 0..toks.count {
            if j +% 1 >= toks.count || tokenKind(toks[j]) != 42 || !DiagCodes.toksEqual(src, toks[j +% 1], fieldTok) { continue }
            if DiagCodes.isMemberWriteAt(toks, dotPos: j) { sawWrite = true }
            else { return false }
        }
        sawWrite
    }

    /// Returns `true` iff `toks[varPos]` is a stored `private var` field that is written via `.field =` and never read.
    pub static fun isWriteOnlyPrivateFieldAt(_ src: Span<u8>, _ toks: Span<u64>, varPos: usize) -> bool spec { effects no_alloc, no_recursion } {
        DiagCodes.isPrivateStoredVarAt(src, toks, varPos: varPos) && DiagCodes.isFieldWriteOnly(src, toks, fieldTok: toks[varPos +% 1])
    }

    private static fun isTypeDeclTok(_ src: Span<u8>, _ tok: u64) -> bool spec { effects no_alloc, no_recursion } {
        DiagCodes.tokEqWord(src, tok, b"struct") || DiagCodes.tokEqWord(src, tok, b"actor")
    }

    /// Returns the token index of the next write-only `private var` field at or after `startPos`, or `toks.count` if none.
    pub static fun findWriteOnlyPrivateField(_ src: Span<u8>, _ toks: Span<u64>, from startPos: usize) -> usize spec { effects no_alloc, no_recursion } {
        var depth: usize = 0
        var inStruct = false
        for i in 0..toks.count {
            let tk: u8 = tokenKind(toks[i])
            if depth == 0 && DiagCodes.isTypeDeclTok(src, toks[i]) { inStruct = true }
            if tk == 33 { depth +%= 1 }
            else if tk == 34 && depth > 0 {
                depth -%= 1
                if depth == 0 { inStruct = false }
            } else if i >= startPos && inStruct && depth == 1 && DiagCodes.isWriteOnlyPrivateFieldAt(src, toks, varPos: i) { return i }
        }
        toks.count
    }

    /// `W0213` (`write_only_private_field`, bit `4096`): detects write-only `private var` struct/actor fields.
    pub static fun scanWriteOnlyPrivateFields(_ src: Span<u8>, _ toks: Span<u64>) -> u64 spec { effects no_alloc, no_recursion } {
        DiagCodes.findWriteOnlyPrivateField(src, toks, from: 0) < toks.count ? 4096 : 0
    }

    private static fun isStackSpanDeclAt(_ src: Span<u8>, _ toks: Span<u64>, varPos: usize) -> bool spec { effects no_alloc, no_recursion } {
        varPos +% 4 < toks.count && tokenKind(toks[varPos]) == 12 && tokenKind(toks[varPos +% 1]) == 25 && tokenKind(toks[varPos +% 2]) == 47 && DiagCodes.tokEqWord(src, toks[varPos +% 3], b"Span")
    }

    private static fun isSlotIndexedWrite(_ toks: Span<u64>, lbrackPos: usize) -> bool spec { effects no_alloc, no_recursion } {
        var k: usize = lbrackPos +% 1
        for _s in 0..16 {
            if k >= toks.count { return false }
            if tokenKind(toks[k]) == 38 { return k +% 1 < toks.count && DiagCodes.isAssignOpTok(tokenKind(toks[k +% 1])) }
            k +%= 1
        }
        false
    }

    private static fun classifySpanUse(_ toks: Span<u64>, at j: usize) -> u32 spec { effects no_alloc, no_recursion } {
        if j > 0 && tokenKind(toks[j -% 1]) == 65 { return 1 }
        (j +% 1 < toks.count && tokenKind(toks[j +% 1]) == 37 && DiagCodes.isSlotIndexedWrite(toks, lbrackPos: j +% 1)) ? 2 : 0
    }

    private static fun isOutSpanUnreadInBody(_ src: Span<u8>, _ toks: Span<u64>, nameTok: u64, from startPos: usize) -> bool spec { effects no_alloc, no_recursion } {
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

    private static fun lineContains(_ src: Span<u8>, lo: usize, hi: usize, _ pat: Span<u8>) -> bool spec { effects no_alloc, no_recursion } {
        if pat.count == 0 || hi > src.count || lo > hi || hi -% lo < pat.count { return false }
        let lim: usize = hi -% pat.count +% 1
        for i in lo..lim {
            var ok = true
            for k in 0..pat.count { if src[i +% k] != pat[k] { ok = false
                break } }
            if ok { return true }
        }
        false
    }
    private static fun lineBoundsAt(_ src: Span<u8>, at off: usize, outB: inout Span<usize>) spec { effects no_alloc, no_recursion; requires outB.count >= 3 } {
        let p: usize = off < src.count ? off : src.count
        var ls: usize = p
        while ls > 0 && src[ls -% 1] != 10 limit 4096 { ls -%= 1 }
        var le: usize = p
        while le < src.count && src[le] != 10 limit 4096 { le +%= 1 }
        var ps: usize = ls > 0 ? (ls -% 1) : 0
        while ps > 0 && src[ps -% 1] != 10 limit 4096 { ps -%= 1 }
        outB[0] = ps
        outB[1] = ls
        outB[2] = le
    }
    /// Returns `true` iff `// SAFETY:` appears on the same line or immediately preceding line of byte offset `off`.
    pub static fun hasSafetyCommentAt(_ src: Span<u8>, at off: usize) -> bool spec { effects no_alloc, no_recursion } {
        var b = Span<usize>(stack: 3)
        DiagCodes.lineBoundsAt(src, at: off, &b)
        DiagCodes.lineContains(src, lo: b[1], hi: b[2], b"// SAFETY:") || DiagCodes.lineContains(src, lo: b[0], hi: b[1], b"// SAFETY:")
    }
    private static fun lineHasIgnore(_ src: Span<u8>, lo: usize, hi: usize, _ code: Span<u8>) -> bool spec { effects no_alloc, no_recursion } {
        DiagCodes.lineContains(src, lo: lo, hi: hi, b"// al:ignore") && DiagCodes.lineContains(src, lo: lo, hi: hi, b"--")
            && (DiagCodes.lineContains(src, lo: lo, hi: hi, code) || DiagCodes.lineContains(src, lo: lo, hi: hi, b" all "))
    }
    /// Returns `true` iff an inline `// al:ignore <code|all> -- <reason>` directive suppresses `code` at byte offset `off`.
    pub static fun hasIgnoreDirectiveAt(_ src: Span<u8>, at off: usize, _ code: Span<u8>) -> bool spec { effects no_alloc, no_recursion } {
        var b = Span<usize>(stack: 3)
        DiagCodes.lineBoundsAt(src, at: off, &b)
        DiagCodes.lineHasIgnore(src, lo: b[1], hi: b[2], code) || DiagCodes.lineHasIgnore(src, lo: b[0], hi: b[1], code)
    }
    /// Detects `var out = Span<T>(stack: N)` status/out-slots passed by `&out` whose slot is never read afterwards.
    pub static fun scanUnreadOutSlot(_ src: Span<u8>, _ toks: Span<u64>) -> u64 spec { effects no_alloc, no_recursion } {
        for i in 0..toks.count { if DiagCodes.isStackSpanDeclAt(src, toks, varPos: i) && DiagCodes.isOutSpanUnreadInBody(src, toks, nameTok: toks[i +% 1], from: i +% 4) { return 1 } }
        0
    }
}
test "DiagCodes maps error kinds and lint masks to stable E/W codes and hints" {
    expect(DiagCodes.errorCode(3)[0] == 69 && DiagCodes.errorMessage(3).count > 10 && DiagCodes.errorHelp(3).count > 10)
    expect(DiagCodes.lintCode(64)[0] == 87 && DiagCodes.lintHelp(64).count > 10)
    expect(DiagCodes.lintCode(256)[4] == '6' && DiagCodes.lintCode(512)[4] == '7' && DiagCodes.lintCode(1024)[4] == '1' && DiagCodes.lintCode(2048)[4] == '2' && DiagCodes.lintCode(4096)[4] == '3' && DiagCodes.lintCode(8192)[4] == '4')
    expect(DiagCodes.lintCode(16384)[4] == '5' && DiagCodes.lintCode(524288)[4] == '0' && DiagCodes.lintCode(1048576)[4] == '1' && DiagCodes.lintRuleName(262144)[0] == 'u')
    expect(DiagCodes.lintHelp(2048).count > 10 && DiagCodes.lintHelp(4096).count > 10 && DiagCodes.lintHelp(8192).count > 10 && DiagCodes.lintHelp(524288).count > 10)
}
