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
use compiler.emit.synth_core
use compiler.parser.cursor
use compiler.sema.symbols

/// Stateless soundness helpers invoked by `SelfHostCheckWalk`.
pub struct CheckerSoundness {
    private static fun isStdIoType(_ src: Span<u8>, _ t: u64) -> bool { AstArena.tokenMatches(src, t, b"IO") || AstArena.tokenMatches(src, t, b"FDStream") || AstArena.tokenMatches(src, t, b"File") || AstArena.tokenMatches(src, t, b"Dir") || AstArena.tokenMatches(src, t, b"FS") || AstArena.tokenMatches(src, t, b"Path") || AstArena.tokenMatches(src, t, b"StagedFile") }
    /// Returns `true` iff `t` names a well-known `al.std.*` type/module whose unimported use reports `E0301` + fix-it.
    pub static fun isKnownStdlibType(_ src: Span<u8>, _ t: u64) -> bool { CheckerSoundness.isStdIoType(src, t) || AstArena.tokenMatches(src, t, b"String") || AstArena.tokenMatches(src, t, b"Substring") || AstArena.tokenMatches(src, t, b"GlobMatcher") || AstArena.tokenMatches(src, t, b"Array") || AstArena.tokenMatches(src, t, b"Dictionary") || AstArena.tokenMatches(src, t, b"Set") || AstArena.tokenMatches(src, t, b"Command") || AstArena.tokenMatches(src, t, b"Pipeline") || AstArena.tokenMatches(src, t, b"Process") || AstArena.tokenMatches(src, t, b"CSPRNG") }
    private static fun isUnimportedStdMember(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, otok: u32) -> bool { (otok as usize) < tokens.count && CheckerSoundness.isKnownStdlibType(src, tokens[otok as usize]) && SemaTable.lookup(syms, symbolCount: symCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: otok)) == 0xFFFF_FFFF }
    /// Resolves `ovIdx != 0xFFFF_FFFF ? ovIdx : baseIdx` for a member call on owner `otok`.
    pub static fun resolveMemberSym(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symCount: u32, otok: u32, callTok: u32, callNode: u32, argc: u32, effArgc: u32) -> u32 {
        let pref: u64 = SemaTable.ownerPrefixHash(src, tokens, ownerToken: otok)
        let lblH: u32 = argc != 0 ? SemaTable.callArgLabelsHash16(src, tokens, ast, extra, argOffset: AstArena.nodeB(ast, callNode) as usize, argc: argc as usize) : 0
        let ovIdx: u32 = SemaTable.lookup(syms, symbolCount: symCount, SemaTable.overloadQualHash(src, tokens, ownerPrefix: pref, nameToken: callTok, pCount: effArgc, allLblHash: lblH))
        ovIdx != 0xFFFF_FFFF ? ovIdx : SemaTable.lookup(syms, symbolCount: symCount, SemaTable.qualHashFromPrefix(pref, src, tokens, nameToken: callTok))
    }
    /// Returns `true` iff a type-qualified member call (`IO.println`, `File.readText`, ...) targets an unimported `al.std.*` type.
    pub static fun isUnimportedMemberCall(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, isType: bool, symIdx: u32, intrOwner: u8, otok: u32) -> bool { isType && symIdx == 0xFFFF_FFFF && intrOwner == 0 && CheckerSoundness.isUnimportedStdMember(src, tokens, syms, symCount: symCount, otok: otok) }
    private static fun isSignedOrFloatRet(_ src: Span<u8>, _ rt: u64) -> bool { AstArena.tokenMatches(src, rt, b"i8") || AstArena.tokenMatches(src, rt, b"i16") || AstArena.tokenMatches(src, rt, b"i32") || AstArena.tokenMatches(src, rt, b"i64") || AstArena.tokenMatches(src, rt, b"isize") || AstArena.tokenMatches(src, rt, b"f32") || AstArena.tokenMatches(src, rt, b"f64") }
    private static fun isScalarRetTok(_ src: Span<u8>, _ rt: u64) -> bool { CheckerSoundness.isSignedOrFloatRet(src, rt) || AstArena.tokenMatches(src, rt, b"u8") || AstArena.tokenMatches(src, rt, b"u16") || AstArena.tokenMatches(src, rt, b"u32") || AstArena.tokenMatches(src, rt, b"u64") || AstArena.tokenMatches(src, rt, b"usize") || AstArena.tokenMatches(src, rt, b"bool") }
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
    /// Sets scalar-return bit `rep[6] |= 4` and proven-unsafe guard `rep[6] |= 8` at `depth == 0`; returns saved `rep[6]`.
    pub static fun pushScalarRetFlag(_ src: Span<u8>, _ tokens: Span<u64>, bodyTok: u32, depth: u32, rep: inout Span<u32>) -> u32 {
        let saved: u32 = rep.count >= 7 ? rep[6] : 0
        if depth == 0 && rep.count >= 7 {
            if CheckerSoundness.enclosingRetIsScalar(src, tokens, bodyTok: bodyTok) { rep[6] |= 4 }
            if CheckerSoundness.hasProvenUndeclaredUnsafe(src, tokens, bodyTok: bodyTok, rep5: rep[5]) { rep[6] |= 8 }
        }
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
    private static fun hasDescriptionMethod(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, otok: u32) -> bool {
        var h: u64 = SemaTable.ownerPrefixHash(src, tokens, ownerToken: otok)
        if h == 0 { return false }
        let name: Span<u8> = b"description"
        for i in 0..name.count { h = (h ^ (name[i] as u64)) *% 1_099_511_628_211 }
        SemaTable.lookup(syms, symbolCount: symCount, h != 0 ? h : 1) != 0xFFFF_FFFF
    }
    private static fun isNonStrStructOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, otok: u32) -> bool {
        if otok == 0xFFFF_FFFF || (otok as usize) >= tokens.count { return false }
        let t: u64 = tokens[otok as usize]
        if tokenKind(t) == 29 || AstArena.tokenMatches(src, t, b"Str") || AstArena.tokenMatches(src, t, b"Span")
            || AstArena.tokenMatches(src, t, b"Substring") || AstArena.tokenMatches(src, t, b"String") { return false }
        let s: u32 = SemaTable.lookup(syms, symbolCount: symCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: otok))
        s != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, s) == 0x20 && !CheckerSoundness.hasDescriptionMethod(src, tokens, syms, symCount: symCount, otok: otok)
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
    /// Returns `true` iff `otok` is a recordable local owner token (uppercase type, string literal, `*T` pointer, or `(...) -> ...` fn type).
    pub static fun isRecordableOwnerTok(_ src: Span<u8>, _ tokens: Span<u64>, otok: u32) -> bool {
        if otok == 0xFFFF_FFFF || (otok as usize) >= tokens.count { return false }
        let tk: u8 = tokenKind(tokens[otok as usize])
        if tk == 29 || tk == 54 || tk == 35 { return true }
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
    private static fun lookupCrossFileInoutMask(_ syms: Span<u64>, symCount: u32, symIdx: u32) -> u32 {
        let sb: usize = (symIdx as usize) *% 10
        if sb >= syms.count || syms[sb] == 0 { return 0 }
        let ik: u64 = ((14_695_981_039_346_656_037 ^ 0x494E_4F55_544D_534B) ^ syms[sb]) *% 1_099_511_628_211
        let idx: u32 = SemaTable.lookup(syms, symbolCount: symCount, ik != 0 ? ik : 1)
        if idx == 0xFFFF_FFFF { return 0 }
        let b: usize = (idx as usize) *% 10
        b +% 3 < syms.count ? ((syms[b +% 3] & 0xFFFF) as u32) : 0
    }
    /// Checks a resolved call (same-file OR cross-module via `SemaTable` `inoutMask` side-table) for missing `&` on an `inout` parameter.
    pub static fun checkCallMissingInout(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symCount: u32, _ lkeys: Span<u32>, _ lowners: Span<u32>, lcnt: usize, _ meta: Span<u32>, curFid: u32) -> u32 {
        let symIdx: u32 = meta[0]
        if symIdx == 0xFFFF_FFFF || (SemaTable.symbolFlags(syms, symIdx) & 0xE2) != 0 { return 0xFFFF_FFFF }
        var mask: u32 = CheckerSoundness.lookupCrossFileInoutMask(syms, symCount: symCount, symIdx: symIdx)
        if mask == 0 && SemaTable.symbolFileIdentifier(syms, symIdx) == curFid && SemaTable.symbolDefaultParameterCount(syms, symIdx) > 0 {
            mask = CheckerSoundness.sameFileInoutMask(src, tokens, callTok: meta[5])
        }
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
    private static fun hasSecretFieldDecl(_ src: Span<u8>, _ tokens: Span<u64>, fHash: u32, fLen: usize) -> bool {
        for i in 1..tokens.count {
            if i +% 2 < tokens.count && tokenLength(tokens[i]) == fLen && TokHash.fnv32Token(src, tokens[i]) == fHash && tokenKind(tokens[i +% 1]) == 41 && (AstArena.tokenMatches(src, tokens[i -% 1], b"var") || AstArena.tokenMatches(src, tokens[i -% 1], b"let")) && AstArena.tokenMatches(src, tokens[i +% 2], b"secret") { return true }
        }
        false
    }
    private static fun yieldEnclosingIsNonSecret(_ src: Span<u8>, _ tokens: Span<u64>, yTok: usize) -> bool {
        let lo: usize = yTok > 48 ? (yTok -% 48) : 0
        var i: usize = yTok
        while i > lo limit 48 {
            i -%= 1
            if AstArena.tokenMatches(src, tokens[i], b"var") || AstArena.tokenMatches(src, tokens[i], b"fun") {
                for j in (i +% 1)..yTok {
                    if tokenKind(tokens[j]) == 33 { return true }
                    if AstArena.tokenMatches(src, tokens[j], b"secret") { return false }
                }
                return true
            }
        }
        true
    }
    /// Returns `true` iff `yield self.field` yields a `secret`-typed field from a non-`secret` computed property (BSOTA-44C F-05).
    pub static fun isSecretYieldStrip(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, yieldStmt: u32, ownerTok: u32) -> bool {
        let place: u32 = AstArena.nodeA(ast, yieldStmt)
        if place == 0 || AstArena.nodeKind(ast, place) != AstKind.member || ownerTok == 0xFFFF_FFFF { return false }
        let recv: u32 = AstArena.nodeA(ast, place)
        if recv == 0 || AstArena.nodeKind(ast, recv) != AstKind.ident || !AstArena.tokenMatches(src, tokens[AstArena.nodeToken(ast, recv) as usize], b"self") { return false }
        let fTok = AstArena.nodeToken(ast, place) as usize
        let yTok = AstArena.nodeToken(ast, yieldStmt) as usize
        if fTok >= tokens.count || yTok >= tokens.count { return false }
        CheckerSoundness.hasSecretFieldDecl(src, tokens, fHash: TokHash.fnv32Token(src, tokens[fTok]), fLen: tokenLength(tokens[fTok])) && CheckerSoundness.yieldEnclosingIsNonSecret(src, tokens, yTok: yTok)
    }
    private static fun paramsHaveRawPtr(_ tokens: Span<u64>, from fnIdx: usize, hi: usize) -> bool {
        var i: usize = fnIdx +% 1
        while i < hi && tokenKind(tokens[i]) != 35 limit 32 { i +%= 1 }
        if i >= hi { return false }
        var dep: u32 = 1
        i +%= 1
        while i < hi && dep > 0 limit 64 {
            let tk: u8 = tokenKind(tokens[i])
            if tk == 35 { dep +%= 1 } else if tk == 36 { dep -%= 1 } else if tk == 54 { return true }
            i +%= 1
        }
        false
    }
    private static fun headerUnsafeFlags(_ src: Span<u8>, _ tokens: Span<u64>, attrLo: usize, fnIdx: usize, hi: usize) -> u32 {
        var bits: u32 = CheckerSoundness.paramsHaveRawPtr(tokens, from: fnIdx, hi: hi) ? 2 : 0
        for k in attrLo..hi {
            let t: u64 = tokens[k]
            if k < fnIdx && AstArena.tokenMatches(src, t, b"pub") { bits |= 1 }
            if AstArena.tokenMatches(src, t, b"unsafe") || AstArena.tokenMatches(src, t, b"@trustedBoundary") || AstArena.tokenMatches(src, t, b"trustedBoundary") || AstArena.tokenMatches(src, t, b"@trusted") || AstArena.tokenMatches(src, t, b"trusted") { bits |= 4 }
        }
        bits
    }
    /// Returns `true` iff a `proven mod` `pub fun` taking a raw `*T` pointer executes an `unsafe { ... }` block
    /// without declaring `effects unsafe` or `@trustedBoundary` (BSOTA-44C F-12).
    pub static fun hasProvenUndeclaredUnsafe(_ src: Span<u8>, _ tokens: Span<u64>, bodyTok: u32, rep5: u32) -> bool {
        let hi = bodyTok as usize
        if rep5 < 2 || hi == 0 || hi >= tokens.count || tokenKind(tokens[hi]) != 33 { return false }
        let lo: usize = hi > 64 ? (hi -% 64) : 0
        var fnIdx: usize = tokens.count
        var i: usize = hi
        while i > lo limit 64 {
            i -%= 1
            if tokenKind(tokens[i]) == 4 { fnIdx = i
                break }
        }
        if fnIdx >= hi { return false }
        let bits: u32 = CheckerSoundness.headerUnsafeFlags(src, tokens, attrLo: fnIdx > 12 ? (fnIdx -% 12) : 0, fnIdx: fnIdx, hi: hi)
        (bits & 3) == 3 && (bits & 4) == 0
    }
    pub static fun skipTrivia(_ src: Span<u8>, at i: usize, hi: usize) -> usize {
        if i >= hi { return i }
        let c: u8 = src[i]
        if c != '/' && c != '"' && c != '\'' { return i }
        if c == '/' {
            if i +% 1 < hi && src[i +% 1] == '/' {
                let nl: usize = SynthCore.findByte(src, from: i, hi: hi, ch: '\n')
                return nl < hi ? (nl +% 1) : hi
            }
            return i
        }
        var j: usize = i +% 1
        while j < hi limit 4096 {
            if src[j] == '\\' && j +% 1 < hi { j +%= 2 } else if src[j] == c { return j +% 1 } else { j +%= 1 }
        }
        hi
    }
    private static fun hasFnParamType(_ src: Span<u8>, from p0: usize, lim: usize) -> bool {
        let t0: usize = SynthCore.skipHorizWs(src, pos0: p0, hi: lim)
        if t0 >= lim || src[t0] != '(' { return false }
        let rp: usize = SynthCore.findMatchingDelim(src, openIdx: t0, hi: lim, openCh: '(', closeCh: ')')
        if rp >= lim { return false }
        let a0: usize = SynthCore.skipHorizWs(src, pos0: rp +% 1, hi: lim)
        a0 +% 2 <= lim && src[a0] == '-' && src[a0 +% 1] == '>'
    }
    private static fun findTopComma(_ src: Span<u8>, from p0: usize, hi: usize) -> usize {
        var dep: u32 = 0
        var i: usize = p0
        while i < hi limit 512 {
            let c: u8 = src[i]
            if c == '(' || c == '<' { dep +%= 1 } else if (c == ')' || c == '>') && dep > 0 { dep -%= 1 } else if c == ',' && dep == 0 { return i }
            i +%= 1
        }
        hi
    }
    private static fun bodyCallsIdent(_ src: Span<u8>, openOff: usize, closeOff: usize, nLo: usize, nHi: usize) -> bool {
        let nLen: usize = nHi -% nLo
        if nLen == 0 { return false }
        var i: usize = openOff +% 1
        while i +% nLen < closeOff limit 16_384 {
            let nxt: usize = CheckerSoundness.skipTrivia(src, at: i, hi: closeOff)
            if nxt != i { i = nxt }
            else if SynthCore.sliceEq(src, aLo: i, aHi: i +% nLen, bLo: nLo, bHi: nHi) && (i == openOff +% 1 || !SynthCore.isIdentByte(src[i -% 1])) && src[i +% nLen] == '(' { return true }
            else { i +%= 1 }
        }
        false
    }
    private static fun paramHasForwardedEffect(_ src: Span<u8>, hdrLo: usize, hdrHi: usize, nLo: usize, nHi: usize) -> bool {
        var i: usize = hdrLo
        while i +% 9 <= hdrHi limit 2048 {
            if SynthCore.matchAt(src, at: i, hi: hdrHi, b"effects(") {
                let p0: usize = SynthCore.skipHorizWs(src, pos0: i +% 8, hi: hdrHi)
                let p1: usize = SynthCore.scanIdentEnd(src, pos0: p0, hi: hdrHi)
                if SynthCore.sliceEq(src, aLo: p0, aHi: p1, bLo: nLo, bHi: nHi) { return true }
            }
            i +%= 1
        }
        false
    }
    private static fun isUnboundedFnParamSlice(_ src: Span<u8>, hdrLo: usize, hdrHi: usize, openOff: usize, closeOff: usize, p: usize, cm: usize) -> bool {
        let col: usize = SynthCore.findByte(src, from: p, hi: cm, ch: ':')
        if col >= cm || !CheckerSoundness.hasFnParamType(src, from: col +% 1, lim: cm) { return false }
        let nHi: usize = SynthCore.trimEnd(src, lo: p, hi0: col)
        var nLo: usize = nHi
        while nLo > p && SynthCore.isIdentByte(src[nLo -% 1]) limit 64 { nLo -%= 1 }
        nHi > nLo && !CheckerSoundness.paramHasForwardedEffect(src, hdrLo: hdrLo, hdrHi: hdrHi, nLo: nLo, nHi: nHi)
            && CheckerSoundness.bodyCallsIdent(src, openOff: openOff, closeOff: closeOff, nLo: nLo, nHi: nHi)
    }
    /// Returns `true` iff a `while` loop header between `whileTok` and `bodyTok` declares an explicit `invariant` clause.
    pub static fun whileHeaderHasInvariant(_ src: Span<u8>, _ tokens: Span<u64>, whileTok: u32, bodyTok: u32) -> bool {
        let lo = whileTok as usize
        let hi = bodyTok as usize
        if lo >= hi || hi > tokens.count { return false }
        let cap: usize = hi -% lo <= 64 ? hi : (lo +% 64)
        for i in lo..cap { if AstArena.tokenMatches(src, tokens[i], b"invariant") { return true } }
        false
    }
    /// Rejects calling an unbounded function-typed parameter `(_ f: (...) -> ...)` inside an `effects no_alloc` body (BSOTA-44C F-04).
    pub static fun hasUnboundedFnParamCall(_ src: Span<u8>, hdrLo: usize, hdrHi: usize, openOff: usize, closeOff: usize) -> bool {
        let lp: usize = SynthCore.findByte(src, from: hdrLo, hi: hdrHi, ch: '(')
        if lp >= hdrHi { return false }
        let rp: usize = SynthCore.findMatchingDelim(src, openIdx: lp, hi: hdrHi, openCh: '(', closeCh: ')')
        var p: usize = lp +% 1
        while p < rp limit 64 {
            let cm: usize = CheckerSoundness.findTopComma(src, from: p, hi: rp)
            if CheckerSoundness.isUnboundedFnParamSlice(src, hdrLo: hdrLo, hdrHi: hdrHi, openOff: openOff, closeOff: closeOff, p: p, cm: cm) { return true }
            p = cm < rp ? (cm +% 1) : rp
        }
        false
    }
    private static fun hasCtInterpOrDiv(_ src: Span<u8>, openOff: usize, closeOff: usize) -> bool {
        var i: usize = openOff +% 1
        while i +% 2 < closeOff limit 16_384 {
            if src[i] == '"' {
                var j: usize = i +% 1
                while j +% 1 < closeOff && src[j] != '"' limit 4096 {
                    if src[j] == '\\' && src[j +% 1] == '(' { return true }
                    j +%= (src[j] == '\\' ? 2 : 1)
                }
                i = j < closeOff ? (j +% 1) : closeOff
                continue
            }
            if (src[i] == '/' || src[i] == '%') && i > openOff +% 1 && src[i -% 1] == ' ' && src[i +% 1] == ')' { return true }
            i +%= 1
        }
        false
    }
    /// Returns `true` iff a `constant_time` function body locally instantiates an existential (`any P`/`AlAny`/`AlRefAny`),
    /// uses string interpolation (`"\(...)"`), or passes bare `/` / `%` operators (`BSOTA-44C F-05`, `BSOTA-48B F-13`).
    pub static fun hasBodyExistential(_ src: Span<u8>, openOff: usize, closeOff: usize) -> bool {
        if CheckerSoundness.hasCtInterpOrDiv(src, openOff: openOff, closeOff: closeOff) { return true }
        var i: usize = openOff +% 1
        while i +% 5 < closeOff limit 16_384 {
            let nxt: usize = CheckerSoundness.skipTrivia(src, at: i, hi: closeOff)
            if nxt != i { i = nxt }
            else if (i == openOff +% 1 || !SynthCore.isIdentByte(src[i -% 1]))
                && (SynthCore.matchAt(src, at: i, hi: closeOff, b"AlAny") || SynthCore.matchAt(src, at: i, hi: closeOff, b"AlRefAny")
                    || (SynthCore.matchAt(src, at: i, hi: closeOff, b"any ") && i > openOff +% 1 && (src[i -% 1] == ':' || src[i -% 1] == ' '))) {
                return true
            } else { i +%= 1 }
        }
        false
    }
    private static fun conformerLacksCt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ fnNodes: Span<u32>, _ fnOwnerToks: Span<u32>, fnCount: usize, tLo: usize, tHi: usize, mLo: usize, mHi: usize) -> bool {
        for j in 0..fnCount {
            if j >= fnNodes.count || j >= fnOwnerToks.count { break }
            let ot: u32 = fnOwnerToks[j]
            let nt = AstArena.nodeToken(ast, fnNodes[j]) as usize
            if ot == 0xFFFF_FFFF || (ot as usize) >= tokens.count || nt >= tokens.count { continue }
            let oLo: usize = tokenOffset(tokens[ot as usize])
            let nLo: usize = tokenOffset(tokens[nt])
            if SynthCore.sliceEq(src, aLo: oLo, aHi: oLo +% tokenLength(tokens[ot as usize]), bLo: tLo, bHi: tHi)
                && SynthCore.sliceEq(src, aLo: nLo, aHi: nLo +% tokenLength(tokens[nt]), bLo: mLo, bHi: mHi) {
                return (AstArena.nodeAux(ast, fnNodes[j]) & 1024) == 0
            }
        }
        false
    }
    private static fun ctGenericCalleeBad(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ fnNodes: Span<u32>, _ fnOwnerToks: Span<u32>, fnCount: usize, calleeIdx: usize, tLo: usize, tHi: usize) -> bool {
        let bTok = AstArena.nodeToken(ast, AstArena.nodeB(ast, fnNodes[calleeIdx])) as usize
        let openOff: usize = bTok < tokens.count ? tokenOffset(tokens[bTok]) : src.count
        if openOff >= src.count || src[openOff] != '{' { return false }
        let closeOff: usize = SynthCore.findMatchingDelim(src, openIdx: openOff, hi: src.count, openCh: '{', closeCh: '}')
        var i: usize = openOff +% 1
        while i +% 3 < closeOff limit 8192 {
            let nxt: usize = CheckerSoundness.skipTrivia(src, at: i, hi: closeOff)
            if nxt != i { i = nxt }
            else if src[i] == '.' && i > openOff +% 1 && SynthCore.isIdentByte(src[i -% 1]) {
                let mHi: usize = SynthCore.scanIdentEnd(src, pos0: i +% 1, hi: closeOff)
                if mHi > i +% 1 && mHi < closeOff && src[mHi] == '(' && CheckerSoundness.conformerLacksCt(src, tokens, ast, fnNodes, fnOwnerToks, fnCount: fnCount, tLo: tLo, tHi: tHi, mLo: i +% 1, mHi: mHi) { return true }
                i = mHi
            } else { i +%= 1 }
        }
        false
    }
    private static fun matchCtGenericCallAt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ fnNodes: Span<u32>, _ fnOwnerToks: Span<u32>, fnCount: usize, idLo: usize, idEnd: usize, closeOff: usize) -> bool {
        if idEnd +% 3 >= closeOff || src[idEnd] != '<' { return false }
        let tLo: usize = SynthCore.skipHorizWs(src, pos0: idEnd +% 1, hi: closeOff)
        let tHi: usize = SynthCore.scanIdentEnd(src, pos0: tLo, hi: closeOff)
        let gt: usize = SynthCore.skipHorizWs(src, pos0: tHi, hi: closeOff)
        if tHi <= tLo || gt +% 1 >= closeOff || src[gt] != '>' || src[gt +% 1] != '(' { return false }
        for k in 0..fnCount {
            if k >= fnNodes.count { break }
            let nt = AstArena.nodeToken(ast, fnNodes[k]) as usize
            if nt < tokens.count && SynthCore.sliceEq(src, aLo: idLo, aHi: idEnd, bLo: tokenOffset(tokens[nt]), bHi: tokenOffset(tokens[nt]) +% tokenLength(tokens[nt]))
                && CheckerSoundness.ctGenericCalleeBad(src, tokens, ast, fnNodes, fnOwnerToks, fnCount: fnCount, calleeIdx: k, tLo: tLo, tHi: tHi) { return true }
        }
        false
    }
    /// Rejects `<T: Protocol>` generic instantiations inside `effects constant_time` when the concrete conformer lacks `effects constant_time` (BSOTA-44B F-05).
    pub static fun auditCtGenericInBody(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ fnNodes: Span<u32>, _ fnOwnerToks: Span<u32>, fnCount: usize, openOff: usize, closeOff: usize) -> bool {
        var i: usize = openOff +% 1
        while i +% 4 < closeOff limit 16_384 {
            let nxt: usize = CheckerSoundness.skipTrivia(src, at: i, hi: closeOff)
            if nxt != i { i = nxt }
            else if SynthCore.isIdentByte(src[i]) && (i == openOff +% 1 || !SynthCore.isIdentByte(src[i -% 1])) {
                let idEnd: usize = SynthCore.scanIdentEnd(src, pos0: i, hi: closeOff)
                if CheckerSoundness.matchCtGenericCallAt(src, tokens, ast, fnNodes, fnOwnerToks, fnCount: fnCount, idLo: i, idEnd: idEnd, closeOff: closeOff) { return true }
                i = idEnd
            } else { i +%= 1 }
        }
        false
    }
    /// Scans `strTok` for `\(p)` interpolating a non-string/non-numeric user `struct`.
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
