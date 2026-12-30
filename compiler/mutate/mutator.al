/// Single-Build Mutant Schemata & `SpecMut` Contract Mutator (`compiler.mutate.mutator`, `QAL-P2-1`).
///
/// Implements 12 code mutation operators (`+`/`+%` <-> `-`/`-%`, `*`/`*%` -> `/`, `==` <-> `!=`,
/// `<` <-> `<=`, `>` <-> `>=`, `&&` <-> `||`, `0` <-> `1`), 3 `SpecMut` formal contract operators
/// (`requires ...` -> `requires true`, `ensures` comparator flip, `invariant` drop), PR-scoped
/// line-range filtering (`scanSitesInRange`), single-build runtime-switched schemata rewriting
/// (`((alMutantId == K) ? <mut> : <orig>)` + `AL_MUTANT_ID` hook), and zero-float reachability
/// & permille mutation scoring (`MutantScore`) — `no_alloc`, `no_recursion`.
proven mod compiler.mutate.mutator

use compiler.ast.arena
use compiler.lexer.lexer
use compiler.parser.cursor

/// Mutation operator kind constants (1..12 code operators, 13..15 `SpecMut` contract operators, `proven`).
pub struct MutantKind: Sendable {
    pub static var addToSub: u32 { 1 }
    pub static var subToAdd: u32 { 2 }
    pub static var mulToDiv: u32 { 3 }
    pub static var eqToNeq: u32 { 4 }
    pub static var neqToEq: u32 { 5 }
    pub static var ltToLe: u32 { 6 }
    pub static var leToLt: u32 { 7 }
    pub static var gtToGe: u32 { 8 }
    pub static var geToGt: u32 { 9 }
    pub static var andToOr: u32 { 10 }
    pub static var orToAnd: u32 { 11 }
    pub static var constBump: u32 { 12 }
    pub static var specWeakenRequires: u32 { 13 }
    pub static var specFlipEnsuresOp: u32 { 14 }
    pub static var specDropInvariant: u32 { 15 }
}

/// Discovered mutation site descriptor (`proven`).
pub struct MutantSite: Sendable {
    pub let id: u32
    pub let kind: u32
    pub let line: u32
    pub let exprStart: u32
    pub let exprEnd: u32
    pub let opStart: u32
    pub let opEnd: u32
}

/// Zero-float mutation score summary (`permille = killed * 1000 / effectiveTotal`, `proven`).
pub struct MutantScore: Sendable {
    pub let total: u32
    pub let reached: u32
    pub let killed: u32
    pub let survived: u32
    pub let equivalent: u32
    pub let scorePermille: u32
}

/// Zero-allocation single-build mutant schemata & `SpecMut` contract mutation kernel (`proven`).
pub struct MutatorKernel: Sendable {
    /// Returns the human-readable operator name for `kind`.
    pub static fun kindName(_ kind: u32) -> Str spec { effects no_alloc, no_recursion } {
        switch kind {
            case 1 { "add_to_sub" }
            case 2 { "sub_to_add" }
            case 3 { "mul_to_div" }
            case 4 { "eq_to_neq" }
            case 5 { "neq_to_eq" }
            case 6 { "lt_to_le" }
            case 7 { "le_to_lt" }
            case 8 { "gt_to_ge" }
            case 9 { "ge_to_gt" }
            case 10 { "and_to_or" }
            case 11 { "or_to_and" }
            case 12 { "const_bump" }
            case 13 { "spec_weaken_requires" }
            case 14 { "spec_flip_ensures_op" }
            default { "spec_drop_invariant" }
        }
    }

    /// Returns the mutated replacement text for code/spec operator `kind` (given original operator byte length `origLen` & first byte `origB0`).
    pub static fun replacementBytes(_ kind: u32, origLen: usize, origB0: u8) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch kind {
            case 1 { origLen == 2 ? b"-%" : b"-" }
            case 2 { origLen == 2 ? b"+%" : b"+" }
            case 3 { b"/" }
            case 4 { b"!=" }
            case 5 { b"==" }
            case 6 { b"<=" }
            case 7 { b"<" }
            case 8 { b">=" }
            case 9 { b">" }
            case 10 { b"||" }
            case 11 { b"&&" }
            case 12 { origB0 == '0' ? b"1" : b"0" }
            case 13 { b"true" }
            case 14 { origB0 == '=' ? b"!=" : (origB0 == '!' ? b"==" : (origB0 == '<' ? (origLen == 2 ? b">=" : b">") : (origLen == 2 ? b"<=" : b"<"))) }
            default { b"" }
        }
    }

    private static fun lineAt(_ src: Span<u8>, byteOff: usize) -> u32 spec { effects no_alloc, no_recursion } {
        let lim: usize = byteOff <= src.count ? byteOff : src.count
        var line: u32 = 1
        for i in 0..lim { if src[i] == '\n' && line < 0xFFFF_FFFF { line = line + 1 } }
        line
    }

    private static fun codeKindForOp(_ k: u8) -> u32 spec { effects no_alloc, no_recursion } {
        switch k {
            case 52, 57 { MutantKind.addToSub }
            case 53, 58 { MutantKind.subToAdd }
            case 54, 59 { MutantKind.mulToDiv }
            case 48 { MutantKind.eqToNeq }
            case 49 { MutantKind.neqToEq }
            case 45 { MutantKind.ltToLe }
            case 50 { MutantKind.leToLt }
            case 46 { MutantKind.gtToGe }
            case 51 { MutantKind.geToGt }
            case 66 { MutantKind.andToOr }
            case 68 { MutantKind.orToAnd }
            default { 0 }
        }
    }

    private static fun isSimpleAtomKind(_ k: u8) -> bool spec { effects no_alloc, no_recursion } {
        k == 25 || k == 26 || k == 27 || k == 19 || k == 20
    }

    private static fun isSpecBoundary(_ src: Span<u8>, tok: u64) -> bool spec { effects no_alloc, no_recursion } {
        let k: u8 = tokenKind(tok)
        k == 0 || k == 33 || k == 34 || k == 40
            || AstArena.tokenMatches(src, tok, b"requires") || AstArena.tokenMatches(src, tok, b"ensures")
            || AstArena.tokenMatches(src, tok, b"effects") || AstArena.tokenMatches(src, tok, b"invariant")
            || AstArena.tokenMatches(src, tok, b"limit")
    }

    private static fun isCmpOp(_ k: u8) -> bool spec { effects no_alloc, no_recursion } {
        k == 45 || k == 46 || k == 48 || k == 49 || k == 50 || k == 51
    }

    private static fun isGenericContext(_ tokens: Span<u64>, i: usize) -> bool spec { effects no_alloc, no_recursion } {
        let k: u8 = tokenKind(tokens[i])
        if k != 45 && k != 46 { return false }
        if k == 45 && i +% 2 < tokens.count && tokenKind(tokens[i +% 2]) == 46 { return true }
        if k == 46 && i >= 2 && tokenKind(tokens[i -% 2]) == 45 { return true }
        false
    }

    private static fun isUnaryContext(_ tokens: Span<u64>, i: usize) -> bool spec { effects no_alloc, no_recursion } {
        if i == 0 { return true }
        let pk: u8 = tokenKind(tokens[i -% 1])
        !(MutatorKernel.isSimpleAtomKind(pk) || pk == 36 || pk == 38)
    }

    private static fun pushSite(
        outSites: inout Span<u32>, sCount: usize, kind: u32, line: u32, eStart: usize, eEnd: usize, oStart: usize, oEnd: usize
    ) -> usize spec { effects no_alloc, no_recursion } {
        if sCount *% 7 +% 6 >= outSites.count { return sCount }
        let id = (sCount +% 1) as u32
        let b: usize = sCount *% 7
        outSites[b] = id
        outSites[b +% 1] = kind
        outSites[b +% 2] = line
        outSites[b +% 3] = eStart as u32
        outSites[b +% 4] = eEnd as u32
        outSites[b +% 5] = oStart as u32
        outSites[b +% 6] = oEnd as u32
        sCount +% 1
    }

    /// Reads the `idx`-th packed `MutantSite` (`7` `u32` words per site) from `sitesBuf`.
    pub static fun readSite(_ sitesBuf: Span<u32>, at idx: usize) -> MutantSite spec { effects no_alloc, no_recursion } {
        let b: usize = idx *% 7
        if b +% 6 >= sitesBuf.count { return MutantSite(id: 0, kind: 0, line: 0, exprStart: 0, exprEnd: 0, opStart: 0, opEnd: 0) }
        MutantSite(
            id: sitesBuf[b], kind: sitesBuf[b +% 1], line: sitesBuf[b +% 2],
            exprStart: sitesBuf[b +% 3], exprEnd: sitesBuf[b +% 4], opStart: sitesBuf[b +% 5], opEnd: sitesBuf[b +% 6]
        )
    }

    private static fun findClauseEnd(_ src: Span<u8>, _ tokens: Span<u64>, from start: usize) -> usize
    spec { effects no_alloc, no_recursion; ensures result >= start && result <= tokens.count } {
        var i: usize = start
        var pDepth: i32 = 0
        while i < tokens.count invariant i >= start && i <= tokens.count limit tokens.count -% start +% 1 {
            let k: u8 = tokenKind(tokens[i])
            if k == 35 || k == 37 { pDepth +%= 1 }
            else if k == 36 || k == 38 { pDepth -%= 1 }
            else if pDepth <= 0 && MutatorKernel.isSpecBoundary(src, tokens[i]) { return i }
            i +%= 1
        }
        tokens.count
    }

    private static fun findSpecFlipOp(_ tokens: Span<u64>, from start: usize, to end: usize) -> usize
    spec { effects no_alloc, no_recursion; ensures result <= tokens.count } {
        for j in start..end {
            if j < tokens.count && MutatorKernel.isCmpOp(tokenKind(tokens[j])) { return j }
        }
        tokens.count
    }

    private static fun scanSpecAt(
        _ src: Span<u8>, _ tokens: Span<u64>, i: usize, startLine: u32, endLine: u32, outSites: inout Span<u32>, sCount: usize
    ) -> usize spec { effects no_alloc, no_recursion } {
        let t: u64 = tokens[i]
        let line: u32 = MutatorKernel.lineAt(src, byteOff: tokenOffset(t))
        if line < startLine || line > endLine || i +% 1 >= tokens.count { return sCount }
        let ce: usize = MutatorKernel.findClauseEnd(src, tokens, from: i +% 1)
        if ce <= i +% 1 { return sCount }
        let cStart: usize = tokenOffset(tokens[i +% 1])
        let lastT: u64 = tokens[ce -% 1]
        let cEnd: usize = tokenOffset(lastT) +% tokenLength(lastT)
        if AstArena.tokenMatches(src, t, b"requires") {
            return MutatorKernel.pushSite(&outSites, sCount: sCount, kind: MutantKind.specWeakenRequires, line: line, eStart: cStart, eEnd: cEnd, oStart: cStart, oEnd: cEnd)
        }
        if AstArena.tokenMatches(src, t, b"ensures") {
            let opI: usize = MutatorKernel.findSpecFlipOp(tokens, from: i +% 1, to: ce)
            if opI < ce {
                let ot: u64 = tokens[opI]
                let oStart: usize = tokenOffset(ot)
                return MutatorKernel.pushSite(&outSites, sCount: sCount, kind: MutantKind.specFlipEnsuresOp, line: line, eStart: oStart, eEnd: oStart +% tokenLength(ot), oStart: oStart, oEnd: oStart +% tokenLength(ot))
            }
            return sCount
        }
        if AstArena.tokenMatches(src, t, b"invariant") {
            return MutatorKernel.pushSite(&outSites, sCount: sCount, kind: MutantKind.specDropInvariant, line: line, eStart: tokenOffset(t), eEnd: cEnd, oStart: tokenOffset(t), oEnd: cEnd)
        }
        sCount
    }

    private static fun isMutatableZeroOrOne(_ src: Span<u8>, _ tokens: Span<u64>, i: usize) -> bool spec { effects no_alloc, no_recursion } {
        let t: u64 = tokens[i]
        if tokenKind(t) != 26 || tokenLength(t) != 1 { return false }
        let off: usize = tokenOffset(t)
        if off >= src.count || (src[off] != '0' && src[off] != '1') { return false }
        i == 0 || (tokenKind(tokens[i -% 1]) != 41 && tokenKind(tokens[i -% 1]) != 37)
    }

    private static fun binaryExprBounds(_ tokens: Span<u64>, opIdx: usize) -> u64 spec { effects no_alloc, no_recursion } {
        if opIdx == 0 || opIdx +% 1 >= tokens.count { return 0 }
        let lk: u8 = tokenKind(tokens[opIdx -% 1])
        let rk: u8 = tokenKind(tokens[opIdx +% 1])
        if !MutatorKernel.isSimpleAtomKind(lk) || !MutatorKernel.isSimpleAtomKind(rk) { return 0 }
        let eStart: usize = tokenOffset(tokens[opIdx -% 1])
        let rt: u64 = tokens[opIdx +% 1]
        let eEnd: usize = tokenOffset(rt) +% tokenLength(rt)
        ((eStart as u64) << 32) | (eEnd as u64)
    }

    private static fun scanCodeAt(
        _ src: Span<u8>, _ tokens: Span<u64>, i: usize, startLine: u32, endLine: u32, outSites: inout Span<u32>, sCount: usize
    ) -> usize spec { effects no_alloc, no_recursion } {
        let t: u64 = tokens[i]
        let line: u32 = MutatorKernel.lineAt(src, byteOff: tokenOffset(t))
        if line < startLine || line > endLine { return sCount }
        if MutatorKernel.isMutatableZeroOrOne(src, tokens, i: i) {
            let off: usize = tokenOffset(t)
            return MutatorKernel.pushSite(&outSites, sCount: sCount, kind: MutantKind.constBump, line: line, eStart: off, eEnd: off +% 1, oStart: off, oEnd: off +% 1)
        }
        let mk: u32 = MutatorKernel.codeKindForOp(tokenKind(t))
        if mk == 0 || MutatorKernel.isGenericContext(tokens, i: i) || MutatorKernel.isUnaryContext(tokens, i: i) { return sCount }
        let bounds: u64 = MutatorKernel.binaryExprBounds(tokens, opIdx: i)
        if bounds == 0 { return sCount }
        let oStart: usize = tokenOffset(t)
        MutatorKernel.pushSite(&outSites, sCount: sCount, kind: mk, line: line, eStart: (bounds >> 32) as usize, eEnd: (bounds & 0xFFFF_FFFF) as usize, oStart: oStart, oEnd: oStart +% tokenLength(t))
    }

    private static fun stepBraceDepth(k: u8, st: inout Span<i32>) spec { effects no_alloc, no_recursion; requires st.count >= 3 } {
        if k == 33 {
            if st[0] != 0 { st[1] +%= 1 } else { st[2] +%= 1 }
            return
        }
        if st[0] != 0 {
            st[1] -%= 1
            if st[1] <= 0 { st[0] = 0 }
        } else if st[2] > 0 { st[2] -%= 1 }
    }

    /// Scans `src`/`tokens` for all 12 code + 3 `SpecMut` mutation sites within `[startLine, endLine]` (PR `--diff` filter).
    pub static fun scanSitesInRange(
        _ src: Span<u8>, _ tokens: Span<u64>, startLine: u32, endLine: u32, outSites: inout Span<u32>
    ) -> usize spec { effects no_alloc, no_recursion } {
        var sCount: usize = 0
        var st = Span<i32>(stack: 3)
        st[0] = 0
        st[1] = 0
        st[2] = 0
        var i: usize = 0
        while i < tokens.count limit tokens.count +% 1 {
            let t: u64 = tokens[i]
            let k: u8 = tokenKind(t)
            if k == 0 { break }
            if AstArena.tokenMatches(src, t, b"spec") && i +% 1 < tokens.count && tokenKind(tokens[i +% 1]) == 33 {
                st[0] = 1
                st[1] = 0
            } else if k == 33 || k == 34 {
                MutatorKernel.stepBraceDepth(k: k, &st)
            } else if st[0] != 0 || AstArena.tokenMatches(src, t, b"invariant") {
                sCount = MutatorKernel.scanSpecAt(src, tokens, i: i, startLine: startLine, endLine: endLine, &outSites, sCount: sCount)
            } else if st[2] > 0 {
                sCount = MutatorKernel.scanCodeAt(src, tokens, i: i, startLine: startLine, endLine: endLine, &outSites, sCount: sCount)
            }
            i +%= 1
        }
        sCount
    }

    private static fun pushBytes(out: inout Span<u8>, pos: usize, _ bytes: Span<u8>) -> usize spec { effects no_alloc, no_recursion } {
        var p: usize = pos
        for i in 0..bytes.count { if p < out.count { out[p] = bytes[i]
            p +%= 1 } }
        p
    }

    private static fun pushU32(out: inout Span<u8>, pos: usize, val: u32) -> usize spec { effects no_alloc, no_recursion } {
        var digs = Span<u8>(stack: 12)
        var n: usize = 0
        var v: u32 = val
        if v == 0 { digs[0] = '0'
            n = 1 }
        while v > 0 && n < 12 limit 12 { digs[n] = (48 +% (v % 10)) as u8
            v = v / 10
            n +%= 1 }
        var p: usize = pos
        while n > 0 limit 12 { n -%= 1
            if p < out.count { out[p] = digs[n]
                p +%= 1 } }
        p
    }

    /// Emits a single-build mutant schemata file into `out` switching code sites on `alMutantId` (1..12)
    /// so ONE compilation executes ALL `N` code mutants (`AL_MUTANT_ID=0` original, `1..N` mutated).
    pub static fun emitMutantSchemata(_ src: Span<u8>, _ sitesBuf: Span<u32>, siteCount: usize, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var p: usize = 0
        var cursor: usize = 0
        for s in 0..siteCount {
            let site: MutantSite = MutatorKernel.readSite(sitesBuf, at: s)
            if site.kind == 0 || site.kind > 12 { continue }
            let es = site.exprStart as usize
            let ee = site.exprEnd as usize
            let os = site.opStart as usize
            let oe = site.opEnd as usize
            if es < cursor || ee > src.count || os < es || oe > ee || os >= src.count { continue }
            p = MutatorKernel.pushBytes(&out, pos: p, src[cursor..es])
            p = MutatorKernel.pushBytes(&out, pos: p, b"((alMutantId == ")
            p = MutatorKernel.pushU32(&out, pos: p, val: site.id)
            p = MutatorKernel.pushBytes(&out, pos: p, b") ? (")
            p = MutatorKernel.pushBytes(&out, pos: p, src[es..os])
            p = MutatorKernel.pushBytes(&out, pos: p, MutatorKernel.replacementBytes(site.kind, origLen: oe -% os, origB0: src[os]))
            p = MutatorKernel.pushBytes(&out, pos: p, src[oe..ee])
            p = MutatorKernel.pushBytes(&out, pos: p, b") : (")
            p = MutatorKernel.pushBytes(&out, pos: p, src[es..ee])
            p = MutatorKernel.pushBytes(&out, pos: p, b"))")
            cursor = ee
        }
        if cursor <= src.count { p = MutatorKernel.pushBytes(&out, pos: p, src[cursor..src.count]) }
        p
    }

    /// Emits a single `SpecMut` mutated source file into `out` applying contract site `siteIdx` (`13..15`) to test `al verify`.
    pub static fun emitSpecMutant(_ src: Span<u8>, _ sitesBuf: Span<u32>, siteIdx: usize, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        let site: MutantSite = MutatorKernel.readSite(sitesBuf, at: siteIdx)
        let es = site.exprStart as usize
        let ee = site.exprEnd as usize
        let os = site.opStart as usize
        let oe = site.opEnd as usize
        if site.kind < 13 || ee > src.count || os >= src.count || es > os || oe > ee { return MutatorKernel.pushBytes(&out, pos: 0, src) }
        var p: usize = MutatorKernel.pushBytes(&out, pos: 0, src[0..os])
        p = MutatorKernel.pushBytes(&out, pos: p, MutatorKernel.replacementBytes(site.kind, origLen: oe -% os, origB0: src[os]))
        MutatorKernel.pushBytes(&out, pos: p, src[oe..src.count])
    }

    /// Sets bit `mutantId - 1` in `bitset` (`u64` words) when a test reaches or kills a mutant (`no_alloc`).
    pub static fun markBit(bitset: inout Span<u64>, mutantId: u32) spec { effects no_alloc, no_recursion } {
        if mutantId == 0 { return }
        let idx = ((mutantId -% 1) >> 6) as usize
        if idx < bitset.count { bitset[idx] |= (1 as u64) << (((mutantId -% 1) & 63) as u64) }
    }

    /// Computes zero-float `MutantScore` (`scorePermille = killed * 1000 / (total - equivalent)`) from reach/kill/equiv bitsets.
    pub static fun computeScore(total: u32, _ reachedBits: Span<u64>, _ killedBits: Span<u64>, _ equivBits: Span<u64>) -> MutantScore
    spec { effects no_alloc, no_recursion } {
        var reached: u32 = 0
        var killed: u32 = 0
        var equiv: u32 = 0
        for id in 1..(total +% 1) {
            let w = ((id -% 1) >> 6) as usize
            let m: u64 = (1 as u64) << (((id -% 1) & 63) as u64)
            let isEq: bool = w < equivBits.count && (equivBits[w] & m) != 0
            let isR: bool = w < reachedBits.count && (reachedBits[w] & m) != 0
            let isK: bool = w < killedBits.count && (killedBits[w] & m) != 0
            if isEq { equiv +%= 1 }
            else {
                if isR { reached +%= 1 }
                if isK { killed +%= 1 }
            }
        }
        let denom: u32 = total > equiv ? (total -% equiv) : 0
        let survived: u32 = denom > killed ? (denom -% killed) : 0
        let permille: u32 = denom > 0 ? ((killed *% 1000) / denom) : 1000
        MutantScore(total: total, reached: reached, killed: killed, survived: survived, equivalent: equiv, scorePermille: permille)
    }
}

test "MutatorKernel discovers code + SpecMut sites, emits single-build schemata, and scores reachability bitsets" {
    let src: Span<u8> = b"mod m\npub fun addCheck(_ a: u32, _ b: u32) -> u32\nspec { requires a < 100; ensures result >= a } {\n    let s: u32 = a +% b\n    s > 0 ? s : 1\n}\n"
    var toks = Span<u64>(stack: 128)
    var scratch = Span<u8>(stack: 128)
    let tn: usize = lexTokenize(src, &toks, &scratch)
    var sites = Span<u32>(stack: 256)
    let n: usize = MutatorKernel.scanSitesInRange(src, toks[0..tn], startLine: 1, endLine: 100, &sites)
    expect(n >= 5)
    var schemata = Span<u8>(stack: 1024)
    let sLen: usize = MutatorKernel.emitMutantSchemata(src, sites, siteCount: n, &schemata)
    expect(sLen > src.count)
    var rBits = Span<u64>(stack: 2)
    var kBits = Span<u64>(stack: 2)
    var eBits = Span<u64>(stack: 2)
    MutatorKernel.markBit(&rBits, mutantId: 1)
    MutatorKernel.markBit(&rBits, mutantId: 2)
    MutatorKernel.markBit(&kBits, mutantId: 1)
    MutatorKernel.markBit(&eBits, mutantId: 3)
    let sc: MutantScore = MutatorKernel.computeScore(total: 3, rBits, kBits, eBits)
    expect(sc.total == 3 && sc.reached == 2 && sc.killed == 1 && sc.survived == 1 && sc.equivalent == 1 && sc.scorePermille == 500)
}
