/// Bounded Transitive Target-Mask Inference & `E0419`/`E0420` Call-Site Gate (`proven mod`, BSOTA-17 / `t753`).
/// Reuses `TargetMask` & `TargetProp` (zero wrapper types, zero heap, zero recursion).
proven mod compiler.sema.symbols_target

use compiler.ast.arena
use compiler.checker.target_prop
use compiler.lexer.lexer
use compiler.parser.cursor
use compiler.sema.symbols_defaults
use compiler.sema.symbols_meta
use compiler.sema.target_mask
use compiler.verify.ast_walk
use compiler.verify.target_facts

/// Pure static namespace for declaration target extraction, transitive inference, and call-site gating.
pub struct SymbolsTarget {
    pub static var diagArchOsMismatch: u32 spec { effects no_alloc, no_recursion } { 419 }
    pub static var diagPtrWidthMismatch: u32 spec { effects no_alloc, no_recursion } { 420 }
    private static var allArchMask: u32 spec { effects no_alloc, no_recursion } { 0x0000_00FF }
    private static var allOsMask: u32 spec { effects no_alloc, no_recursion } { 0x0000_FF00 }
    private static var allPtrMask: u32 spec { effects no_alloc, no_recursion } { 0x0003_0000 }

    /// Maps a single predicate token inside `target(...)` to its `TargetMask` (`riscv64` includes `riscv64Rvv`).
    pub static fun predMaskFromTok(_ src: Span<u8>, _ tok: u64) -> u32 spec { effects no_alloc, no_recursion } {
        if AstArena.tokenMatches(src, tok, b"riscv64") { return TargetMask.archRiscv64 | TargetMask.archRiscv64Rvv | TargetMask.osAll | TargetMask.ptr64 }
        if AstArena.tokenMatches(src, tok, b"simd") { return (TargetMask.archArm64 | TargetMask.archX64 | TargetMask.archRiscv64Rvv | TargetMask.archWasm32) | TargetMask.osAll | TargetMask.ptrAll }
        if AstArena.tokenMatches(src, tok, b"wasm_simd") { return TargetMask.archWasm32 | TargetMask.osAll | TargetMask.ptr32 | TargetMask.featSimd128 }
        let m: u32 = TargetMask.fromName(src, off: tokenOffset(tok), len: tokenLength(tok))
        m != 0 ? m : TargetMask.portable
    }

    private static fun parseTargetParenMask(_ src: Span<u8>, _ tokens: Span<u64>, lpIdx: usize) -> u32 spec { effects no_alloc, no_recursion } {
        var archU: u32 = 0
        var osU: u32 = 0
        var ptrM: u32 = TargetMask.ptrAll
        var featM: u32 = 0
        var j: usize = lpIdx +% 1
        while j < tokens.count && tokenKind(tokens[j]) != 36 limit 128 {
            if tokenKind(tokens[j]) != 39 {
                let pm: u32 = SymbolsTarget.predMaskFromTok(src, tokens[j])
                let pa: u32 = pm & SymbolsTarget.allArchMask
                let po: u32 = pm & SymbolsTarget.allOsMask
                if pa != 0 && pa != TargetMask.archAll { archU |= pa }
                if po != 0 && po != TargetMask.osAll { osU |= po }
                ptrM &= (pm & SymbolsTarget.allPtrMask)
                featM |= (pm & 0x3FFC_0000)
            }
            j +%= 1
        }
        (archU != 0 ? archU : TargetMask.archAll) | (osU != 0 ? osU : TargetMask.osAll) | ptrM | featM
    }
    private static fun isDeclStopTok(_ tk: u8) -> bool spec { effects no_alloc, no_recursion } { tk == 33 || tk == 34 || tk == 40 || tk == 43 || tk == 47 }
    private static fun isTargetHeadAt(_ src: Span<u8>, _ tokens: Span<u64>, i: usize, hi: usize) -> bool spec { effects no_alloc, no_recursion } {
        i +% 2 < hi && tokenKind(tokens[i]) == 32 && AstArena.tokenMatches(src, tokens[i], b"@target") && tokenKind(tokens[i +% 1]) == 35
    }
    private static fun findTargetBeforeSimple(_ src: Span<u8>, _ tokens: Span<u64>, hi: usize, maxScan: usize) -> usize spec { effects no_alloc, no_recursion } {
        if hi == 0 || hi >= tokens.count { return 0xFFFF_FFFF }
        let lo: usize = hi > maxScan ? (hi -% maxScan) : 0
        var sawFun = false
        var i: usize = hi
        while i > lo limit 256 {
            i -%= 1
            let tk: u8 = tokenKind(tokens[i])
            if SymbolsTarget.isDeclStopTok(tk) { return 0xFFFF_FFFF }
            if tk == 4 { if sawFun { return 0xFFFF_FFFF }
                sawFun = true }
            if SymbolsTarget.isTargetHeadAt(src, tokens, i: i, hi: hi) { return i +% 1 }
        }
        0xFFFF_FFFF
    }
    private static fun findExternBeforeBrace(_ src: Span<u8>, _ tokens: Span<u64>, lbIdx: usize) -> usize spec { effects no_alloc, no_recursion } {
        let lo: usize = lbIdx > 4 ? (lbIdx -% 4) : 0
        var i: usize = lbIdx
        while i > lo limit 4 {
            i -%= 1
            if tokenKind(tokens[i]) == 25 && AstArena.tokenMatches(src, tokens[i], b"extern") { return i }
        }
        0xFFFF_FFFF
    }
    private static fun findEnclosingExternTarget(_ src: Span<u8>, _ tokens: Span<u64>, fromPos: usize) -> usize spec { effects no_alloc, no_recursion } {
        if fromPos == 0 || fromPos >= tokens.count { return 0xFFFF_FFFF }
        let lo: usize = fromPos > 1024 ? (fromPos -% 1024) : 0
        var depth: i32 = 0
        var i: usize = fromPos
        while i > lo limit 1024 {
            i -%= 1
            let tk: u8 = tokenKind(tokens[i])
            if tk == 34 { depth += 1 }
            else if tk == 33 {
                if depth == 0 { let extPos: usize = SymbolsTarget.findExternBeforeBrace(src, tokens, lbIdx: i)
                    return extPos != 0xFFFF_FFFF ? SymbolsTarget.findTargetBeforeSimple(src, tokens, hi: extPos, maxScan: 128) : 0xFFFF_FFFF }
                depth -= 1
            }
        }
        0xFFFF_FFFF
    }
    /// Extracts declared `TargetMask` of a `fun`, `extern "C"` member, `native fun`, or `test` (`TargetMask.portable` if unannotated).
    pub static fun declTargetMask(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> u32 spec { effects no_alloc, no_recursion } {
        let lp: usize = SymbolsTarget.findTargetBeforeSimple(src, tokens, hi: nameToken as usize, maxScan: 192)
        if lp != 0xFFFF_FFFF { return SymbolsTarget.parseTargetParenMask(src, tokens, lpIdx: lp) }
        let extLp: usize = SymbolsTarget.findEnclosingExternTarget(src, tokens, fromPos: nameToken as usize)
        extLp != 0xFFFF_FFFF ? SymbolsTarget.parseTargetParenMask(src, tokens, lpIdx: extLp) : TargetMask.portable
    }
    private static fun stepRevDepth(_ tk: u8, depths: inout Span<i32>) -> bool spec { effects no_alloc, no_recursion } {
        if tk == 36 { depths[0] += 1 }
        else if tk == 35 && depths[0] > 0 { depths[0] -= 1 }
        else if tk == 34 { depths[1] += 1 }
        else if tk == 33 { if depths[1] == 0 { return false }
            depths[1] -= 1 }
        true
    }
    /// Finds the enclosing function's `target(...)` mask from its body `{` token (`TargetMask.portable` if unannotated).
    pub static fun enclosingFunTargetMask(_ src: Span<u8>, _ tokens: Span<u64>, bodyLBraceTok: u32) -> u32 spec { effects no_alloc, no_recursion } {
        let hi = bodyLBraceTok as usize
        if hi == 0 || hi >= tokens.count || tokenKind(tokens[hi]) != 33 { return TargetMask.portable }
        let lo: usize = hi > 512 ? (hi -% 512) : 0
        var depths = Span<i32>(stack: 2)
        var i: usize = hi
        while i > lo limit 512 {
            i -%= 1
            let tk: u8 = tokenKind(tokens[i])
            if !SymbolsTarget.stepRevDepth(tk, &depths) { return TargetMask.portable }
            if depths[0] == 0 && depths[1] == 0 && tk == 4 && i +% 1 < hi { return SymbolsTarget.declTargetMask(src, tokens, nameToken: (i +% 1) as u32) }
        }
        TargetMask.portable
    }
    /// Joins two multi-versioned sibling target masks (unions allowed arch/OS/ptr sets, intersects required features).
    pub static fun joinMasks(_ a: u32, _ b: u32) -> u32 spec { effects no_alloc, no_recursion } { ((a | b) & 0x0003_FFFF) | ((a & b) & 0x3FFC_0000) }
    private static fun sameTokenText(_ src: Span<u8>, _ a: u64, _ b: u64) -> bool spec { effects no_alloc, no_recursion } {
        let la: usize = tokenLength(a)
        let oa: usize = tokenOffset(a)
        let ob: usize = tokenOffset(b)
        if la != tokenLength(b) || oa > src.count || ob > src.count || la > src.count -% oa || la > src.count -% ob { return false }
        for i in 0..la { if src[oa +% i] != src[ob +% i] { return false } }
        true
    }
    /// Computes effective availability mask for a same-file callee by its call-site identifier token `callTok`,
    /// unioning multi-versioned `target(...)` sibling `fun` overloads (`TargetMask.portable` if unannotated or not found).
    pub static fun effectiveCalleeTargetMask(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> u32 spec { effects no_alloc, no_recursion } {
        if (nameToken as usize) >= tokens.count { return TargetMask.portable }
        let targetTok: u64 = tokens[nameToken as usize]
        let tLen: usize = tokenLength(targetTok)
        var found = false
        var joined: u32 = 0
        var prevKind: u8 = 0
        for i in 0..tokens.count {
            let tok: u64 = tokens[i]
            let curKind: u8 = tokenKind(tok)
            if prevKind == 4 && curKind == 25 && tokenLength(tok) == tLen && SymbolsTarget.sameTokenText(src, tok, targetTok) {
                let dm: u32 = SymbolsTarget.declTargetMask(src, tokens, nameToken: i as u32)
                joined = found ? SymbolsTarget.joinMasks(joined, dm) : dm
                found = true
                if (joined & 0x0003_FFFF) == 0x0003_FFFF { return TargetMask.portable }
            }
            prevKind = curKind
        }
        found ? joined : TargetMask.portable
    }
    /// Converts a `TargetProp`-encoded `rep[10]` value into a full 32-bit `TargetMask` (with `ptr32`/`ptr64` bits).
    pub static fun ctxMaskFromRep10(_ rep10: u32) -> u32 spec { effects no_alloc, no_recursion } {
        var base: u32 = TargetProp.hostMask()
        if TargetProp.hasCtxMask(rep10) { base = TargetProp.decodeCtxMask(rep10) }
        else if (rep10 & 0x1000) != 0 {
            let feat: u32 = rep10 & 0xFF
            base = feat == 0 ? (TargetProp.wasm32 | TargetProp.osWasi) : (feat == 7 ? (TargetProp.x8664 | TargetProp.osLinux) : base)
        }
        let arches: u32 = base & TargetProp.allCpu
        let oses: u32 = base & TargetProp.allOs
        if arches == 0 || oses == 0 { return 0 }
        let p64: u32 = (arches & (TargetProp.arm64 | TargetProp.x8664 | TargetProp.riscv64 | TargetProp.riscv64Rvv)) != 0 ? TargetMask.ptr64 : 0
        let p32: u32 = (arches & (TargetProp.x86 | TargetProp.wasm32)) != 0 ? TargetMask.ptr32 : 0
        arches | oses | p64 | p32
    }
    /// Narrows `rep[10]` by a full `TargetMask` (e.g. from enclosing `target(arm64, macos)`), returning previous `rep[10]`.
    pub static fun pushEnclosingTargetRep(rep: inout Span<u32>, enclMask: u32) -> u32 spec { effects no_alloc, no_recursion } {
        if rep.count < 11 || enclMask == TargetMask.portable { return rep.count >= 11 ? rep[10] : 0 }
        let saved: u32 = rep[10]
        let cur: u32 = SymbolsTarget.ctxMaskFromRep10(saved)
        let archPart: u32 = (cur & TargetProp.allCpu) & (enclMask & TargetProp.allCpu)
        let osPart: u32 = (cur & TargetProp.allOs) & (enclMask & TargetProp.allOs)
        let ptrPart: u32 = (cur & SymbolsTarget.allPtrMask) & (enclMask & SymbolsTarget.allPtrMask)
        var narrowed: u32 = (archPart == 0 || osPart == 0 || ptrPart == 0) ? 0 : (archPart | osPart)
        if (enclMask & SymbolsTarget.allPtrMask) == TargetMask.ptr64 { narrowed &= (~(TargetProp.x86 | TargetProp.wasm32)) }
        if (enclMask & SymbolsTarget.allPtrMask) == TargetMask.ptr32 { narrowed &= (~(TargetProp.arm64 | TargetProp.x8664 | TargetProp.riscv64 | TargetProp.riscv64Rvv)) }
        rep[10] = TargetProp.encodeCtxMask(narrowed)
        saved
    }
    /// Validates that every active target in `ctxMask` satisfies `calleeMask`; returns `0`, `419` (`E0419`), or `420` (`E0420`).
    pub static fun checkCalleeTarget(ctxMask: u32, calleeMask: u32) -> u32 spec { effects no_alloc, no_recursion } {
        if calleeMask == TargetMask.portable || (ctxMask & TargetProp.allCpu) == 0 || (ctxMask & TargetProp.allOs) == 0 { return 0 }
        let badArch: bool = ((ctxMask & SymbolsTarget.allArchMask) & (~(calleeMask & SymbolsTarget.allArchMask))) != 0
        let badOs: bool = ((ctxMask & SymbolsTarget.allOsMask) & (~(calleeMask & SymbolsTarget.allOsMask))) != 0
        if badArch || badOs { return SymbolsTarget.diagArchOsMismatch }
        let cPtr: u32 = calleeMask & SymbolsTarget.allPtrMask
        (cPtr != SymbolsTarget.allPtrMask && ((ctxMask & SymbolsTarget.allPtrMask) & (~cPtr)) != 0) ? SymbolsTarget.diagPtrWidthMismatch : 0
    }
    private static fun symFileId(_ syms: Span<u64>, _ symIdx: u32) -> u32 spec { effects no_alloc, no_recursion } {
        let b: usize = (symIdx as usize) *% 10
        if b +% 1 >= syms.count { return 0 }
        SemaMeta.metadataFileIdentifier(syms[b +% 1]) | (b +% 9 < syms.count ? ((((syms[b +% 9] >> 24) & 0xFF) as u32) << 8) : 0)
    }
    /// Side-table key in `SemaTable` storing a declaration's resolved 32-bit `TargetMask` across modules.
    pub static fun targetMaskKey(_ fnKey: u64) -> u64 spec { effects no_alloc, no_recursion } {
        let h: u64 = ((14_695_981_039_346_656_037 ^ 0x5447_544D_4153_4B31) ^ fnKey) *% 1_099_511_628_211
        h != 0 ? h : 1
    }
    /// Looks up a cross-module function's stored `TargetMask` from `syms` (`TargetMask.portable` if unannotated).
    pub static fun lookupStoredTargetMask(_ syms: Span<u64>, symCount: u32, fnKey: u64) -> u32 spec { effects no_alloc, no_recursion } {
        let idx: u32 = SemaMeta.lookup(syms, symbolCount: symCount, SymbolsTarget.targetMaskKey(fnKey))
        if idx == 0xFFFF_FFFF { return TargetMask.portable }
        let b: usize = (idx as usize) *% 10
        b +% 3 < syms.count && syms[b +% 3] != 0 ? ((syms[b +% 3] & 0xFFFF_FFFF) as u32) : TargetMask.portable
    }
    /// Records or joins a declaration's `TargetMask` into `syms` under `targetMaskKey(fnKey)` for cross-module `E0419`/`E0420`.
    pub static fun recordStoredTargetMask(fnKey: u64, mask: u32, syms: inout Span<u64>, symbolState: inout Span<u32>) {
        let tk: u64 = SymbolsTarget.targetMaskKey(fnKey)
        let idx: u32 = SemaMeta.lookup(syms, symbolCount: symbolState[0], tk)
        if idx != 0xFFFF_FFFF {
            let b: usize = (idx as usize) *% 10
            if b +% 3 < syms.count { syms[b +% 3] = SymbolsTarget.joinMasks((syms[b +% 3] & 0xFFFF_FFFF) as u32, mask) as u64 }
        } else if mask != TargetMask.portable { SemaDefaults.registerEntry(tk, returnType: 0, parameterCount: 0, flags: 0x80, fileIdentifier: 0, ownerToken: 0xFFFF_FFFF, node: 0, nameToken: 0, packed: mask as u64, &syms, &symbolState) }
    }
    /// Checks a resolved call (same-file OR cross-module via `SemaTable`) against active `rep[10]`; returns `0`, `419`, or `420`.
    pub static fun checkCallTarget(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, symIdx: u32, ownerTok: u32, callTok: u32, curFileId: u32, rep10: u32) -> u32 spec { effects no_alloc, no_recursion } {
        if symIdx == 0xFFFF_FFFF { return 0 }
        var cm: u32 = TargetMask.portable
        if SymbolsTarget.symFileId(syms, symIdx) == curFileId { cm = SymbolsTarget.effectiveCalleeTargetMask(src, tokens, nameToken: callTok) }
        else {
            let fnKey: u64 = SemaMeta.qualHash(src, tokens, ownerToken: ownerTok, nameToken: callTok)
            cm = SymbolsTarget.lookupStoredTargetMask(syms, symCount: symCount, fnKey: fnKey)
            let sb: usize = (symIdx as usize) *% 10
            if cm == TargetMask.portable && sb < syms.count && syms[sb] != 0 && syms[sb] != fnKey { cm = SymbolsTarget.lookupStoredTargetMask(syms, symCount: symCount, fnKey: syms[sb]) }
        }
        cm == TargetMask.portable ? 0 : SymbolsTarget.checkCalleeTarget(ctxMask: SymbolsTarget.ctxMaskFromRep10(rep10), calleeMask: cm)
    }
    /// Legacy same-file wrapper retained for existing callers.
    pub static fun checkSameFileCallTarget(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symIdx: u32, callTok: u32, curFileId: u32, rep10: u32) -> u32 spec { effects no_alloc, no_recursion } { SymbolsTarget.symFileId(syms, symIdx) == curFileId ? SymbolsTarget.checkCallTarget(src, tokens, syms, symCount: 0, symIdx: symIdx, ownerTok: 0xFFFF_FFFF, callTok: callTok, curFileId: curFileId, rep10: rep10) : 0 }
    /// Narrows `rep[10]` by `predMask` in BOTH lifted `TargetMask` and legacy feature-mask modes, returning previous `rep[10]`.
    pub static fun pushNarrowedCtxRep(rep: inout Span<u32>, predMask: u32) -> u32 spec { effects no_alloc, no_recursion } {
        if rep.count < 11 { return 0 }
        let saved: u32 = rep[10]
        let cur: u32 = TargetProp.hasCtxMask(saved) ? TargetProp.decodeCtxMask(saved) : (SymbolsTarget.ctxMaskFromRep10(saved) & TargetProp.allTargets)
        rep[10] = TargetProp.encodeCtxMask(TargetProp.narrowMask(cur, predMask))
        saved
    }
    /// Applies early-return / `guard ... else` post-domination narrowing to `rep[10]` in BOTH lifted and legacy modes.
    pub static fun applyEarlyReturnCtxRep(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, st: u32, rep: inout Span<u32>) spec { effects no_alloc, no_recursion } {
        if rep.count < 11 || AstArena.nodeKind(ast, st) != AstKind.ifStatement { return }
        let pair = AstArena.nodeB(ast, st) as usize
        if pair +% 1 >= extra.count { return }
        let te: bool = TargetProp.blockAlwaysExits(ast, extra, blk: extra[pair])
        let ee: bool = TargetProp.blockAlwaysExits(ast, extra, blk: extra[pair +% 1])
        if te == ee { return }
        var pm = Span<u32>(stack: 2)
        TargetProp.evalPredicateMask(src, tokens, ast, condNode: AstArena.nodeA(ast, st), depth: 0, &pm)
        let _s: u32 = SymbolsTarget.pushNarrowedCtxRep(&rep, predMask: te ? pm[1] : pm[0])
    }
    /// Narrows `rep[10]` for one `switch Target.os|arch` arm in BOTH lifted and legacy (`rep[10] == 0`) modes.
    pub static fun pushSwitchArmCtxRep(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, fk: u32, armNode: u32, covered: inout Span<u32>, rep: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } {
        if rep.count < 11 { return 0 }
        if fk != 1 && fk != 2 { return rep[10] }
        let am: u32 = TargetProp.switchArmMask(src, tokens, ast, extra, fk: fk, armNode: armNode)
        if am != 0 { covered[0] |= (fk == 2 ? (am & TargetProp.allCpu) : (am & TargetProp.allOs))
            return SymbolsTarget.pushNarrowedCtxRep(&rep, predMask: am) }
        let rem: u32 = fk == 2 ? ((TargetProp.allCpu & (~covered[0])) | TargetProp.allOs) : (TargetProp.allCpu | (TargetProp.allOs & (~covered[0])))
        SymbolsTarget.pushNarrowedCtxRep(&rep, predMask: rem)
    }
    /// Narrows `rep[10]` when entering a function body block (`depth == 0`) annotated with `target(...)`.
    pub static fun narrowBodyEnclosingRep(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, blk: u32, depth: u32, rep: inout Span<u32>) spec { effects no_alloc, no_recursion } {
        if depth != 0 || rep.count < 11 { return }
        let em: u32 = SymbolsTarget.enclosingFunTargetMask(src, tokens, bodyLBraceTok: AstArena.nodeToken(ast, blk))
        if em != TargetMask.portable { let _s: u32 = SymbolsTarget.pushEnclosingTargetRep(&rep, enclMask: em) }
    }
    private static fun collectDeclNode(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, ownerTok: u32, declNodes: inout Span<u32>, declMasks: inout Span<u32>, declOwners: inout Span<u32>, count: usize) -> usize spec { effects no_alloc, no_recursion } {
        if count >= declNodes.count || count >= declMasks.count { return count }
        declNodes[count] = node
        declMasks[count] = SymbolsTarget.declTargetMask(src, tokens, nameToken: AstArena.nodeToken(ast, node))
        if count < declOwners.count { declOwners[count] = ownerTok }
        count +% 1
    }
    private static fun collectModuleDecls(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, declNodes: inout Span<u32>, declMasks: inout Span<u32>, declOwners: inout Span<u32>) -> usize spec { effects no_alloc, no_recursion } {
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        var n: usize = 0
        for i in 0..dCnt {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.funDeclaration || dk == AstKind.testDeclaration { n = SymbolsTarget.collectDeclNode(src, tokens, ast, node: d, ownerTok: 0xFFFF_FFFF, &declNodes, &declMasks, &declOwners, count: n) }
            else if dk == AstKind.structDeclaration || dk == AstKind.enumDeclaration {
                let ot: u32 = AstArena.nodeToken(ast, d)
                let mOff = AstArena.nodeA(ast, d) as usize
                for j in 0..(AstArena.nodeB(ast, d) as usize) {
                    if mOff +% j < extra.count && AstArena.nodeKind(ast, extra[mOff +% j]) == AstKind.funDeclaration { n = SymbolsTarget.collectDeclNode(src, tokens, ast, node: extra[mOff +% j], ownerTok: ot, &declNodes, &declMasks, &declOwners, count: n) }
                }
            }
        }
        n
    }
    private static fun lookupJoinedCalleeMask(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ declNodes: Span<u32>, _ declMasks: Span<u32>, count: usize, callTok: u32) -> u32 spec { effects no_alloc, no_recursion } {
        if (callTok as usize) >= tokens.count { return TargetMask.portable }
        let ct: u64 = tokens[callTok as usize]
        var found = false
        var joined: u32 = 0
        for i in 0..count {
            let nt: u32 = AstArena.nodeToken(ast, declNodes[i])
            if (nt as usize) < tokens.count && SymbolsTarget.sameTokenText(src, tokens[nt as usize], ct) {
                joined = found ? SymbolsTarget.joinMasks(joined, declMasks[i]) : declMasks[i]
                found = true
            }
        }
        found ? joined : TargetMask.portable
    }
    private static fun meetUnguardedCall(guardMask: u32, calleeMask: u32, curMask: u32) -> u32 spec { effects no_alloc, no_recursion } {
        if calleeMask == TargetMask.portable { return curMask }
        let gFull: u32 = SymbolsTarget.ctxMaskFromRep10(TargetProp.encodeCtxMask(guardMask))
        SymbolsTarget.checkCalleeTarget(ctxMask: gFull, calleeMask: calleeMask) == 0 ? curMask : TargetMask.meet(curMask, calleeMask)
    }
    private static fun inferExprIter(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ declNodes: Span<u32>, _ declMasks: Span<u32>, count: usize, guardMask: u32, rootExpr: u32, curMask: u32) -> u32 spec { effects no_alloc, no_recursion } {
        if rootExpr == 0 { return curMask }
        var stk = Span<u32>(stack: 512)
        var kids = Span<u32>(stack: 16)
        stk[0] = rootExpr
        var sp: usize = 1
        var acc: u32 = curMask
        while sp > 0 limit 2048 {
            sp -%= 1
            let n: u32 = stk[sp]
            let k: u32 = AstArena.nodeKind(ast, n)
            if k == AstKind.call {
                let callee: u32 = AstArena.nodeA(ast, n)
                let ck: u32 = AstArena.nodeKind(ast, callee)
                if ck == AstKind.ident || ck == AstKind.member { acc = SymbolsTarget.meetUnguardedCall(guardMask: guardMask, calleeMask: SymbolsTarget.lookupJoinedCalleeMask(src, tokens, ast, declNodes, declMasks, count: count, callTok: AstArena.nodeToken(ast, callee)), curMask: acc) }
            }
            let nk: usize = AstExprWalk.directChildren(ast, extra, node: n, includeCallee: k != AstKind.call, &kids)
            for i in 0..nk { if sp < stk.count { stk[sp] = kids[i]
                sp +%= 1 } }
        }
        acc
    }
    private static fun pushWork(wNodes: inout Span<u32>, wGuards: inout Span<u32>, sp: inout Span<usize>, node: u32, g: u32) spec { effects no_alloc, no_recursion } {
        if node != 0 && sp[0] < wNodes.count { wNodes[sp[0]] = node
            wGuards[sp[0]] = g
            sp[0] +%= 1 }
    }
    private static fun pushBlockStmts(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, blk: u32, gIn: u32, wNodes: inout Span<u32>, wGuards: inout Span<u32>, sp: inout Span<usize>) spec { effects no_alloc, no_recursion } {
        let off = AstArena.nodeA(ast, blk) as usize
        let cnt = AstArena.nodeB(ast, blk) as usize
        var g: u32 = gIn
        for i in 0..cnt {
            if off +% i >= extra.count { break }
            let st: u32 = extra[off +% i]
            SymbolsTarget.pushWork(&wNodes, &wGuards, &sp, node: st, g: g)
            if AstArena.nodeKind(ast, st) == AstKind.ifStatement {
                let pair = AstArena.nodeB(ast, st) as usize
                if pair +% 1 < extra.count && TargetProp.blockAlwaysExits(ast, extra, blk: extra[pair]) != TargetProp.blockAlwaysExits(ast, extra, blk: extra[pair +% 1]) {
                    var pm = Span<u32>(stack: 2)
                    TargetProp.evalPredicateMask(src, tokens, ast, condNode: AstArena.nodeA(ast, st), depth: 0, &pm)
                    g = TargetProp.narrowMask(g, TargetProp.blockAlwaysExits(ast, extra, blk: extra[pair]) ? pm[1] : pm[0])
                }
            }
        }
    }
    private static fun pushSwitchArms(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, sw: u32, g: u32, wNodes: inout Span<u32>, wGuards: inout Span<u32>, sp: inout Span<usize>) spec { effects no_alloc, no_recursion } {
        let fk: u32 = TargetFactsEval.targetMemberKind(src, tokens, ast, node: AstArena.nodeA(ast, sw))
        let off = AstArena.nodeB(ast, sw) as usize
        let cnt = AstArena.nodeAux(ast, sw) as usize
        var cov: u32 = 0
        for i in 0..cnt {
            if off +% i >= extra.count { break }
            let arm: u32 = extra[off +% i]
            var ag: u32 = g
            if fk == 1 || fk == 2 {
                let am: u32 = TargetProp.switchArmMask(src, tokens, ast, extra, fk: fk, armNode: arm)
                if am != 0 { cov |= (fk == 2 ? (am & TargetProp.allCpu) : (am & TargetProp.allOs))
                    ag = TargetProp.narrowMask(g, am) }
                else { ag = TargetProp.narrowMask(g, fk == 2 ? ((TargetProp.allCpu & (~cov)) | TargetProp.allOs) : (TargetProp.allCpu | (TargetProp.allOs & (~cov)))) }
            }
            SymbolsTarget.pushWork(&wNodes, &wGuards, &sp, node: AstArena.nodeB(ast, arm), g: ag)
        }
    }
    private static fun isCtrlStmt(_ ast: Span<u32>, n: u32) -> bool spec { effects no_alloc, no_recursion } {
        let k: u32 = AstArena.nodeKind(ast, n)
        k == AstKind.block || k == AstKind.switchStatement || k == AstKind.ifStatement
    }
    private static fun inferForRange(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ declNodes: Span<u32>, _ declMasks: Span<u32>, count: usize, g: u32, off: usize, curMask: u32) -> u32 spec { effects no_alloc, no_recursion } {
        let m0: u32 = off < extra.count ? SymbolsTarget.inferExprIter(src, tokens, ast, extra, declNodes, declMasks, count: count, guardMask: g, rootExpr: extra[off], curMask: curMask) : curMask
        off +% 1 < extra.count ? SymbolsTarget.inferExprIter(src, tokens, ast, extra, declNodes, declMasks, count: count, guardMask: g, rootExpr: extra[off +% 1], curMask: m0) : m0
    }
    private static fun pushIfArms(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, st: u32, g: u32, wNodes: inout Span<u32>, wGuards: inout Span<u32>, sp: inout Span<usize>) spec { effects no_alloc, no_recursion } {
        let pair = AstArena.nodeB(ast, st) as usize
        if pair +% 1 >= extra.count { return }
        var pm = Span<u32>(stack: 2)
        TargetProp.evalPredicateMask(src, tokens, ast, condNode: AstArena.nodeA(ast, st), depth: 0, &pm)
        SymbolsTarget.pushWork(&wNodes, &wGuards, &sp, node: extra[pair], g: TargetProp.narrowMask(g, pm[0]))
        SymbolsTarget.pushWork(&wNodes, &wGuards, &sp, node: extra[pair +% 1], g: TargetProp.narrowMask(g, pm[1]))
    }
    private static fun inferBodyIter(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ declNodes: Span<u32>, _ declMasks: Span<u32>, count: usize, body: u32, curMask: u32) -> u32 spec { effects no_alloc, no_recursion } {
        var wNodes = Span<u32>(stack: 512)
        var wGuards = Span<u32>(stack: 512)
        var sp = Span<usize>(stack: 1)
        SymbolsTarget.pushWork(&wNodes, &wGuards, &sp, node: body, g: TargetProp.allTargets)
        var acc: u32 = curMask
        while sp[0] > 0 limit 4096 {
            sp[0] -%= 1
            let st: u32 = wNodes[sp[0]]
            let g: u32 = wGuards[sp[0]]
            let k: u32 = AstArena.nodeKind(ast, st)
            if k == AstKind.block { SymbolsTarget.pushBlockStmts(src, tokens, ast, extra, blk: st, gIn: g, &wNodes, &wGuards, &sp) }
            else if k == AstKind.ifStatement {
                acc = SymbolsTarget.inferExprIter(src, tokens, ast, extra, declNodes, declMasks, count: count, guardMask: g, rootExpr: AstArena.nodeA(ast, st), curMask: acc)
                SymbolsTarget.pushIfArms(src, tokens, ast, extra, st: st, g: g, &wNodes, &wGuards, &sp)
            } else if k == AstKind.switchStatement { SymbolsTarget.pushSwitchArms(src, tokens, ast, extra, sw: st, g: g, &wNodes, &wGuards, &sp) }
            else if k == AstKind.forRange {
                acc = SymbolsTarget.inferForRange(src, tokens, ast, extra, declNodes, declMasks, count: count, g: g, off: AstArena.nodeA(ast, st) as usize, curMask: acc)
                SymbolsTarget.pushWork(&wNodes, &wGuards, &sp, node: AstArena.nodeB(ast, st), g: g)
            } else {
                let na: u32 = AstArena.nodeA(ast, st)
                if SymbolsTarget.isCtrlStmt(ast, n: na) { SymbolsTarget.pushWork(&wNodes, &wGuards, &sp, node: na, g: g) }
                else { acc = SymbolsTarget.inferExprIter(src, tokens, ast, extra, declNodes, declMasks, count: count, guardMask: g, rootExpr: na, curMask: acc) }
                let nb: u32 = AstArena.nodeB(ast, st)
                if k == 18 || SymbolsTarget.isCtrlStmt(ast, n: nb) { SymbolsTarget.pushWork(&wNodes, &wGuards, &sp, node: nb, g: g) }
                else if k == 11 || k == 12 || k == 13 { acc = SymbolsTarget.inferExprIter(src, tokens, ast, extra, declNodes, declMasks, count: count, guardMask: g, rootExpr: nb, curMask: acc) }
            }
        }
        acc
    }
    private static fun runFixedPoint(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ declNodes: Span<u32>, declMasks: inout Span<u32>, count: usize) spec { effects no_alloc, no_recursion } {
        for _iter in 0..8 {
            var changed = false
            for i in 0..count {
                let body: u32 = AstArena.nodeB(ast, declNodes[i])
                if body == 0 { continue }
                let nextM: u32 = SymbolsTarget.inferBodyIter(src, tokens, ast, extra, declNodes, declMasks, count: count, body: body, curMask: declMasks[i])
                if nextM != declMasks[i] { declMasks[i] = nextM
                    changed = true }
            }
            if !changed { break }
        }
    }
    /// Bounded 8-iteration fixed-point transitive target-mask inference over a module's call graph (zero heap, zero recursion).
    pub static fun computeTransitiveTargetMasks(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, declNodes: inout Span<u32>, declMasks: inout Span<u32>) -> usize spec { effects no_alloc, no_recursion } {
        var dummyOwners = Span<u32>(stack: 1)
        let count: usize = SymbolsTarget.collectModuleDecls(src, tokens, ast, extra, moduleRoot: moduleRoot, &declNodes, &declMasks, &dummyOwners)
        SymbolsTarget.runFixedPoint(src, tokens, ast, extra, declNodes, &declMasks, count: count)
        count
    }
    /// Registers every non-portable declaration's transitive `TargetMask` into `syms` for cross-module `E0419`/`E0420` gating.
    pub static fun registerModuleTargetMasks(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, syms: inout Span<u64>, symbolState: inout Span<u32>) {
        var dNodes = Span<u32>(stack: 1024)
        var dMasks = Span<u32>(stack: 1024)
        var dOwners = Span<u32>(stack: 1024)
        let cnt: usize = SymbolsTarget.collectModuleDecls(src, tokens, ast, extra, moduleRoot: moduleRoot, &dNodes, &dMasks, &dOwners)
        SymbolsTarget.runFixedPoint(src, tokens, ast, extra, dNodes, &dMasks, count: cnt)
        var keys = Span<u64>(stack: 1024)
        for i in 0..cnt { keys[i] = SemaMeta.qualHash(src, tokens, ownerToken: dOwners[i], nameToken: AstArena.nodeToken(ast, dNodes[i])) }
        for i in 0..cnt {
            if dMasks[i] == TargetMask.portable { continue }
            var joined: u32 = dMasks[i]
            for j in 0..cnt { if keys[j] == keys[i] { joined = SymbolsTarget.joinMasks(joined, dMasks[j]) } }
            if joined != TargetMask.portable { SymbolsTarget.recordStoredTargetMask(fnKey: keys[i], mask: joined, &syms, &symbolState) }
        }
    }

    /// Maps a `rep[9]` target-gating diagnostic code (`419`/`420`) to its code label (`b"E0419"` / `b"E0420"`).
    pub static fun diagCodeText(_ code: u32) -> Span<u8> spec { effects no_alloc, no_recursion } { code == SymbolsTarget.diagPtrWidthMismatch ? b"E0420" : b"E0419" }
    /// Maps a `rep[9]` target-gating diagnostic code (`419`/`420`) to its concise human/JSON diagnostic message.
    pub static fun diagMessageText(_ code: u32) -> Span<u8> spec { effects no_alloc, no_recursion } { code == SymbolsTarget.diagPtrWidthMismatch ? b"target pointer-width mismatch: calling ptr32/ptr64-gated declaration without a matching target(...) or Target.pointerBits guard" : b"target arch/OS mismatch: calling target-gated declaration without a matching target(...) or switch Target.os/arch guard" }
    /// Maps a `rep[9]` target-gating diagnostic code (`419`/`420`) to its actionable `help:` hint.
    pub static fun diagHelpText(_ code: u32) -> Span<u8> spec { effects no_alloc, no_recursion } { code == SymbolsTarget.diagPtrWidthMismatch ? b"annotate the caller with `target(ptr64)` / `target(ptr32)` or guard with `if Target.pointerBits == ...`" : b"annotate the caller with a matching `target(...)` modifier or guard with `switch Target.os` / `if Target.arch == ...`" }
}

test "SymbolsTarget parses composable target(...) modifiers, joins multi-version overloads, and enforces E0419/E0420" {
    let src: Span<u8> = b"@target(macos) extern \"C\" { fun macA() -> i32\n fun macB() -> i32 }\n@target(arm64, macos) pub fun onlyMacArm() -> i32 { 1 }\n@target(ptr64) extern \"C\" fun ptr64Op() -> u64\n@target(neon) pub fun mv() -> i32 { 1 }\n@target(scalar) pub fun mv() -> i32 { 2 }\n"
    var toks = Span<u64>(stack: 96)
    var scr = Span<u8>(stack: 16)
    var tIdx = Span<u32>(stack: 4)
    let tn: usize = lexTokenize(src, &toks, &scr)
    for i in 0..tn {
        if AstArena.tokenMatches(src, toks[i], b"macB") { tIdx[0] = i as u32 }
        if AstArena.tokenMatches(src, toks[i], b"onlyMacArm") { tIdx[1] = i as u32 }
        if AstArena.tokenMatches(src, toks[i], b"ptr64Op") { tIdx[2] = i as u32 }
        if tIdx[3] == 0 && AstArena.tokenMatches(src, toks[i], b"mv") { tIdx[3] = i as u32 }
    }
    let mMacB: u32 = SymbolsTarget.declTargetMask(src, toks[0..tn], nameToken: tIdx[0])
    let mOnly: u32 = SymbolsTarget.declTargetMask(src, toks[0..tn], nameToken: tIdx[1])
    let mPtr64: u32 = SymbolsTarget.declTargetMask(src, toks[0..tn], nameToken: tIdx[2])
    expect((mMacB & TargetMask.osMacos) != 0 && (mMacB & TargetMask.osLinux) == 0 && (mOnly & TargetMask.archArm64) != 0 && (mOnly & TargetMask.archX64) == 0)
    expect((mPtr64 & TargetMask.ptr64) != 0 && (mPtr64 & TargetMask.ptr32) == 0 && SymbolsTarget.effectiveCalleeTargetMask(src, toks[0..tn], nameToken: tIdx[3]) == TargetMask.portable)
    let allCtx: u32 = SymbolsTarget.ctxMaskFromRep10(TargetProp.encodeCtxMask(TargetProp.allMask()))
    let macArmCtx: u32 = SymbolsTarget.ctxMaskFromRep10(TargetProp.encodeCtxMask(TargetProp.arm64 | TargetProp.osMacos))
    let wasmCtx: u32 = SymbolsTarget.ctxMaskFromRep10(TargetProp.encodeCtxMask(TargetProp.wasm32 | TargetProp.osWasi))
    expect(SymbolsTarget.checkCalleeTarget(ctxMask: allCtx, calleeMask: mOnly) == SymbolsTarget.diagArchOsMismatch && SymbolsTarget.checkCalleeTarget(ctxMask: macArmCtx, calleeMask: mOnly) == 0)
    expect(SymbolsTarget.checkCalleeTarget(ctxMask: wasmCtx, calleeMask: mPtr64) == SymbolsTarget.diagPtrWidthMismatch && SymbolsTarget.checkCalleeTarget(ctxMask: macArmCtx, calleeMask: mPtr64) == 0)
}
