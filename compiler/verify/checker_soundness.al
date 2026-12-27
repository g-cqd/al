/// Stage-2 Beginner Soundness & Exact Diagnostics Helpers (Wave 58, BSOTA-43 B2).
///
/// Enforces fail-closed `al check` checks before codegen:
/// 1. Scalar return-type mismatch (`E0101` — returning a `Str` literal or `Str` local from `-> i8..f64|bool`).
/// 2. Missing `&` on `inout` call arguments (`subKind = 107` / `E0102` — prevents `SIGSEGV` dereferencing a scalar value).
/// 3. Unimported `al.std.*` modules/types (`E0301` with actionable `use al.std.*` fix-it hint).
/// 4. Non-interpolatable user `struct` inside `"\(p)"` (`subKind = 106` / `E0101`).
proven mod compiler.verify.checker_soundness

use compiler.ast.arena
use compiler.ast.tok_hash
use compiler.parser.cursor
use compiler.sema.symbols

/// Stateless soundness helpers invoked by `SelfHostCheckWalk`.
pub struct CheckerSoundness {
    private static fun isStdIoType(_ src: Span<u8>, _ t: u64) -> bool {
        AstArena.tokenMatches(src, t, b"IO") || AstArena.tokenMatches(src, t, b"FDStream") || AstArena.tokenMatches(src, t, b"File")
            || AstArena.tokenMatches(src, t, b"Dir") || AstArena.tokenMatches(src, t, b"FS") || AstArena.tokenMatches(src, t, b"Path")
            || AstArena.tokenMatches(src, t, b"StagedFile")
    }

    /// Returns `true` iff `t` names a well-known `al.std.*` type/module whose unimported use reports `E0301` + fix-it.
    pub static fun isKnownStdlibType(_ src: Span<u8>, _ t: u64) -> bool {
        CheckerSoundness.isStdIoType(src, t) || AstArena.tokenMatches(src, t, b"String") || AstArena.tokenMatches(src, t, b"Substring")
            || AstArena.tokenMatches(src, t, b"GlobMatcher") || AstArena.tokenMatches(src, t, b"Array") || AstArena.tokenMatches(src, t, b"Dictionary")
            || AstArena.tokenMatches(src, t, b"Set") || AstArena.tokenMatches(src, t, b"Command") || AstArena.tokenMatches(src, t, b"Pipeline")
            || AstArena.tokenMatches(src, t, b"Process") || AstArena.tokenMatches(src, t, b"CSPRNG")
    }

    private static fun isUnimportedStdMember(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, otok: u32) -> bool {
        (otok as usize) < tokens.count && CheckerSoundness.isKnownStdlibType(src, tokens[otok as usize])
            && SemaTable.lookup(syms, symbolCount: symCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: otok)) == 0xFFFF_FFFF
    }

    /// Resolves `ovIdx != 0xFFFF_FFFF ? ovIdx : baseIdx` for a member call on owner `otok`.
    pub static fun resolveMemberSym(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symCount: u32, otok: u32, callTok: u32, callNode: u32, argc: u32, effArgc: u32) -> u32 {
        let lblH: u32 = SemaTable.callArgLabelsHash16(src, tokens, ast, extra, argOffset: AstArena.nodeB(ast, callNode) as usize, argc: argc as usize)
        let ovIdx: u32 = SemaTable.lookup(syms, symbolCount: symCount, SemaTable.overloadQualHash(src, tokens, ownerPrefix: SemaTable.ownerPrefixHash(src, tokens, ownerToken: otok), nameToken: callTok, pCount: effArgc, allLblHash: lblH))
        ovIdx != 0xFFFF_FFFF ? ovIdx : SemaTable.lookup(syms, symbolCount: symCount, SemaTable.qualHash(src, tokens, ownerToken: otok, nameToken: callTok))
    }

    /// Returns `true` iff a type-qualified member call (`IO.println`, `File.readText`, ...) targets an unimported `al.std.*` type.
    pub static fun isUnimportedMemberCall(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, isType: bool, symIdx: u32, intrOwner: u8, otok: u32) -> bool {
        isType && symIdx == 0xFFFF_FFFF && intrOwner == 0 && CheckerSoundness.isUnimportedStdMember(src, tokens, syms, symCount: symCount, otok: otok)
    }

    private static fun isSignedOrFloatRet(_ src: Span<u8>, _ rt: u64) -> bool {
        AstArena.tokenMatches(src, rt, b"i8") || AstArena.tokenMatches(src, rt, b"i16") || AstArena.tokenMatches(src, rt, b"i32")
            || AstArena.tokenMatches(src, rt, b"i64") || AstArena.tokenMatches(src, rt, b"isize") || AstArena.tokenMatches(src, rt, b"f32")
            || AstArena.tokenMatches(src, rt, b"f64")
    }

    private static fun isScalarRetTok(_ src: Span<u8>, _ rt: u64) -> bool {
        CheckerSoundness.isSignedOrFloatRet(src, rt) || AstArena.tokenMatches(src, rt, b"u8") || AstArena.tokenMatches(src, rt, b"u16")
            || AstArena.tokenMatches(src, rt, b"u32") || AstArena.tokenMatches(src, rt, b"u64") || AstArena.tokenMatches(src, rt, b"usize")
            || AstArena.tokenMatches(src, rt, b"bool")
    }

    private static fun stepBraceDepth(_ tk: u8, dep: u32) -> i32 {
        if tk == 34 || tk == 36 { return (dep +% 1) as i32 }
        if tk == 33 || tk == 35 { return dep == 0 ? -1 : ((dep -% 1) as i32) }
        dep as i32
    }

    private static fun retTokBeforeBrace(_ tokens: Span<u64>, bodyTok: u32) -> u32 {
        let hi = bodyTok as usize
        if hi == 0 || hi >= tokens.count || tokenKind(tokens[hi]) != 33 { return 0xFFFF_FFFF }
        let lo: usize = hi > 64 ? (hi -% 64) : 0
        var dep: u32 = 0
        var i: usize = hi
        while i > lo limit 64 {
            i -%= 1
            let tk: u8 = tokenKind(tokens[i])
            let nd: i32 = CheckerSoundness.stepBraceDepth(tk, dep: dep)
            if nd < 0 { return 0xFFFF_FFFF }
            dep = nd as u32
            if dep == 0 && tk == 4 { return 0xFFFF_FFFF }
            if dep == 0 && tk == 72 { return (i +% 1) as u32 }
        }
        0xFFFF_FFFF
    }

    /// Sets scalar-return bit `rep[6] |= 4` when `depth == 0` and the enclosing function returns a scalar type; returns saved `rep[6]`.
    pub static fun pushScalarRetFlag(_ src: Span<u8>, _ tokens: Span<u64>, bodyTok: u32, depth: u32, rep: inout Span<u32>) -> u32 {
        let saved: u32 = rep.count >= 7 ? rep[6] : 0
        if depth == 0 && rep.count >= 7 && CheckerSoundness.enclosingRetIsScalar(src, tokens, bodyTok: bodyTok) { rep[6] = saved | 4 }
        saved
    }

    /// Scans a function's header tokens before `{` (`bodyTok`) for a scalar return type (`-> i8..f64|bool`).
    pub static fun enclosingRetIsScalar(_ src: Span<u8>, _ tokens: Span<u64>, bodyTok: u32) -> bool {
        let rti: u32 = CheckerSoundness.retTokBeforeBrace(tokens, bodyTok: bodyTok)
        rti != 0xFFFF_FFFF && (rti as usize) < tokens.count && CheckerSoundness.isScalarRetTok(src, tokens[rti as usize])
    }

    private static fun skipGenericHead(_ tokens: Span<u64>, from i0: usize) -> usize {
        var i: usize = i0
        if i >= tokens.count || tokenKind(tokens[i]) != 45 { return i }
        var gd: u32 = 1
        i +%= 1
        while i < tokens.count && gd > 0 limit 32 {
            let tk: u8 = tokenKind(tokens[i])
            gd = tk == 45 ? (gd +% 1) : (tk == 46 ? (gd -% 1) : gd)
            i +%= 1
        }
        i
    }

    private static fun stepParamDepth(_ k: u8, dep: u32) -> u32 {
        if k == 35 || k == 45 { return dep +% 1 }
        if k == 36 || k == 46 { return dep > 0 ? (dep -% 1) : 0 }
        dep
    }

    private static fun parseDeclInoutMask(_ src: Span<u8>, _ tokens: Span<u64>, from i0: usize) -> u32 {
        var i: usize = CheckerSoundness.skipGenericHead(tokens, from: i0)
        if i >= tokens.count || tokenKind(tokens[i]) != 35 { return 0 }
        i +%= 1
        var mask: u32 = 0
        var pIdx: u32 = 0
        var dep: u32 = 0
        while i < tokens.count limit 256 {
            let k: u8 = tokenKind(tokens[i])
            if k == 36 && dep == 0 { break }
            let nd: u32 = CheckerSoundness.stepParamDepth(k, dep: dep)
            if dep == 0 && nd == 0 {
                if k == 39 { pIdx +%= 1 }
                else if pIdx < 16 && AstArena.tokenMatches(src, tokens[i], b"inout") { mask |= ((1 as u32) << pIdx) }
            }
            dep = nd
            i +%= 1
        }
        mask
    }

    private static fun sameFileInoutMask(_ src: Span<u8>, _ tokens: Span<u64>, callTok: u32) -> u32 {
        if (callTok as usize) >= tokens.count { return 0 }
        let ct: u64 = tokens[callTok as usize]
        let ch: u32 = TokHash.fnv32Token(src, ct)
        var found = false
        var acc: u32 = 0
        for i in 1..tokens.count {
            if tokenKind(tokens[i -% 1]) == 4 && tokenKind(tokens[i]) == 25 && tokenLength(tokens[i]) == tokenLength(ct) && TokHash.fnv32Token(src, tokens[i]) == ch {
                let m: u32 = CheckerSoundness.parseDeclInoutMask(src, tokens, from: i +% 1)
                acc = found ? (acc & m) : m
                found = true
                if acc == 0 { return 0 }
            }
        }
        found ? acc : 0
    }

    private static fun isNonStrStructOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, otok: u32) -> bool {
        if otok == 0xFFFF_FFFF || (otok as usize) >= tokens.count { return false }
        let t: u64 = tokens[otok as usize]
        if tokenKind(t) == 29 || AstArena.tokenMatches(src, t, b"Str") || AstArena.tokenMatches(src, t, b"Span")
            || AstArena.tokenMatches(src, t, b"Substring") || AstArena.tokenMatches(src, t, b"String") { return false }
        let s: u32 = SemaTable.lookup(syms, symbolCount: symCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: otok))
        s != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, s) == 0x20
    }

    private static fun isPointerLocal(_ src: Span<u8>, _ tokens: Span<u64>, _ lkeys: Span<u32>, _ lowners: Span<u32>, lcnt: usize, nameTok: u32) -> bool {
        if (nameTok as usize) >= tokens.count { return false }
        let h: u32 = TokHash.fnv32Token(src, tokens[nameTok as usize])
        var j: usize = lcnt
        while j > 0 limit 64 {
            j -%= 1
            if j < lkeys.count && lkeys[j] == h {
                let ot: u32 = lowners[j]
                return ot != 0xFFFF_FFFF && (ot as usize) < tokens.count
                    && (tokenKind(tokens[ot as usize]) == 54 || (ot > 0 && tokenKind(tokens[(ot -% 1) as usize]) == 54))
            }
        }
        false
    }

    private static fun checkOneArgInout(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ lkeys: Span<u32>, _ lowners: Span<u32>, lcnt: usize, mask: u32, arg: u32, idx: usize) -> u32 {
        if AstArena.nodeKind(ast, arg) == AstKind.callArgument && (AstArena.nodeAux(ast, arg) & 1) != 0 { return 0xFFFF_FFFF }
        let v: u32 = AstArena.nodeKind(ast, arg) == AstKind.callArgument ? AstArena.nodeA(ast, arg) : arg
        if idx >= 16 || (mask & ((1 as u32) << (idx as u32))) == 0 { return 0xFFFF_FFFF }
        if AstArena.nodeKind(ast, v) == AstKind.ident && CheckerSoundness.isPointerLocal(src, tokens, lkeys, lowners, lcnt: lcnt, nameTok: AstArena.nodeToken(ast, v)) { return 0xFFFF_FFFF }
        AstArena.nodeToken(ast, v)
    }

    /// Returns `true` iff `otok` is a recordable local owner token (uppercase type, string literal, or `*T` pointer).
    pub static fun isRecordableOwnerTok(_ src: Span<u8>, _ tokens: Span<u64>, otok: u32) -> bool {
        if otok == 0xFFFF_FFFF || (otok as usize) >= tokens.count { return false }
        let tk: u8 = tokenKind(tokens[otok as usize])
        if tk == 29 || tk == 54 { return true }
        let off: usize = tokenOffset(tokens[otok as usize])
        off < src.count && src[off] >= 65 && src[off] <= 90
    }

    /// Packs a 7-word call metadata slice `[symIdx, callNode, argc, isInst, effArgc, callTok, ownerTok]`.
    pub static fun packCallMeta(symIdx: u32, callNode: u32, argc: u32, isInst: u32, effArgc: u32, callTok: u32, ownerTok: u32, out: inout Span<u32>) {
        out[0] = symIdx
        out[1] = callNode
        out[2] = argc
        out[3] = isInst
        out[4] = effArgc
        out[5] = callTok
        out[6] = ownerTok
    }

    /// Checks a resolved same-file call (`meta = [symIdx, callNode, argc, isInst, effArgc, callTok, ownerTok]`) for missing `&` on an `inout` parameter.
    pub static fun checkCallMissingInout(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symCount: u32, _ lkeys: Span<u32>, _ lowners: Span<u32>, lcnt: usize, _ meta: Span<u32>, curFid: u32) -> u32 {
        let symIdx: u32 = meta[0]
        if symIdx == 0xFFFF_FFFF || SemaTable.symbolFileIdentifier(syms, symIdx) != curFid || (SemaTable.symbolFlags(syms, symIdx) & 0xE2) != 0 { return 0xFFFF_FFFF }
        let mask: u32 = CheckerSoundness.sameFileInoutMask(src, tokens, callTok: meta[5])
        if mask == 0 { return 0xFFFF_FFFF }
        let aOff = AstArena.nodeB(ast, meta[1]) as usize
        for i in 0..(meta[2] as usize) {
            if aOff +% i >= extra.count { break }
            let bt: u32 = CheckerSoundness.checkOneArgInout(src, tokens, ast, lkeys, lowners, lcnt: lcnt, mask: mask, arg: extra[aOff +% i], idx: i)
            if bt != 0xFFFF_FFFF { return bt }
        }
        0xFFFF_FFFF
    }

    private static fun isWordChar(_ c: u8) -> bool { (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || (c >= 48 && c <= 57) || c == 95 }

    private static fun checkInterpIdent(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, _ lkeys: Span<u32>, _ lowners: Span<u32>, lcnt: usize, e0: usize, e1: usize) -> bool {
        if e1 <= e0 { return false }
        for k in e0..e1 { if !CheckerSoundness.isWordChar(src[k]) { return false } }
        let h: u32 = TokHash.fnv32Slice(src, off: e0, len: e1 -% e0)
        var j: usize = lcnt
        while j > 0 limit 64 {
            j -%= 1
            if j < lkeys.count && lkeys[j] == h { return CheckerSoundness.isNonStrStructOwner(src, tokens, syms, symCount: symCount, otok: lowners[j]) }
        }
        false
    }

    private static fun scanInterpBounds(_ src: Span<u8>, from p0: usize, end: usize, out: inout Span<usize>) -> usize {
        var e0: usize = p0
        while e0 < end && (src[e0] == 32 || src[e0] == 9) limit 64 { e0 +%= 1 }
        var e1: usize = e0
        while e1 < end && src[e1] != 41 && src[e1] != 44 limit 128 { e1 +%= 1 }
        var t1: usize = e1
        while t1 > e0 && (src[t1 -% 1] == 32 || src[t1 -% 1] == 9) limit 64 { t1 -%= 1 }
        out[0] = e0
        out[1] = t1
        e1 +% 1
    }

    /// Returns `true` iff string literal `strTok` interpolates (`\(p)`) a non-string/non-numeric user `struct`.
    pub static fun hasNonInterpStruct(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, _ lkeys: Span<u32>, _ lowners: Span<u32>, lcnt: usize, strTok: u32) -> bool {
        if (strTok as usize) >= tokens.count { return false }
        let off: usize = tokenOffset(tokens[strTok as usize])
        let len: usize = tokenLength(tokens[strTok as usize])
        if len < 4 || off +% len > src.count { return false }
        let end: usize = off +% len
        var p: usize = off +% 1
        var bnd = Span<usize>(stack: 2)
        while p +% 2 < end limit 4096 {
            if src[p] == 92 && src[p +% 1] == 40 {
                p = CheckerSoundness.scanInterpBounds(src, from: p +% 2, end: end, &bnd)
                if CheckerSoundness.checkInterpIdent(src, tokens, syms, symCount: symCount, lkeys, lowners, lcnt: lcnt, e0: bnd[0], e1: bnd[1]) { return true }
            } else { p +%= 1 }
        }
        false
    }
}
