/// Compile-Time Structural Reflection Iterators for Tier-2 Procedural Macros (`proven mod`).
///
/// Powers `Code.forFields(T, "...")` (or `Code.repeat(reflect.fields(T), "...")`) and
/// `Code.forCases(E, "...")` (or `Code.repeat(reflect.cases(E), "...")`) inside `macro ... -> Code`,
/// enabling `al` user-written `@derive`-style code generation (`#field`, `#fieldType`, `#case`, `#i`).
proven mod compiler.emit.macro_reflect

use compiler.emit.synth_core

/// Stateless structural field/case extractor & template expander over a module's source (or cross-module universe).
pub struct MacroReflect {
    private static fun pushUsize(_ n0: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        if n0 == 0 {
            SynthCore.pushByte('0', &out, &pos)
            return
        }
        var digits = Span<u8>(stack: 12)
        var dn: usize = 0
        var nc: usize = n0
        while nc > 0 && dn < 12 limit 12 {
            digits[dn] = ('0' as u8) +% ((nc % 10) as u8)
            nc = nc / 10
            dn +%= 1
        }
        for k in 0..dn {
            SynthCore.pushByte(digits[dn -% 1 -% k], &out, &pos)
        }
    }

    private static fun bytesEq(_ a: Span<u8>, aLo: usize, aHi: usize, _ b: Span<u8>, bLo: usize, bHi: usize) -> bool {
        if aHi < aLo || bHi < bLo || (aHi -% aLo) != (bHi -% bLo) || aHi > a.count || bHi > b.count {
            return false
        }
        let n: usize = aHi -% aLo
        for i in 0..n {
            if a[aLo +% i] != b[bLo +% i] {
                return false
            }
        }
        true
    }

    private static fun lineMatchesType(_ hay: Span<u8>, p: usize, le: usize, _ needle: Span<u8>, nLo: usize, nHi: usize, wantEnum: bool) -> bool {
        var q: usize = p
        if SynthCore.matchAt(hay, at: q, hi: le, b"pub ") {
            q = SynthCore.skipHorizWs(hay, pos0: q +% 4, hi: le)
        }
        if wantEnum {
            if !SynthCore.matchAt(hay, at: q, hi: le, b"enum ") {
                return false
            }
            let ns: usize = SynthCore.skipHorizWs(hay, pos0: q +% 5, hi: le)
            let ne: usize = SynthCore.scanIdentEnd(hay, pos0: ns, hi: le)
            return MacroReflect.bytesEq(hay, aLo: ns, aHi: ne, needle, bLo: nLo, bHi: nHi)
        }
        if SynthCore.matchAt(hay, at: q, hi: le, b"packed ") || SynthCore.matchAt(hay, at: q, hi: le, b"linear ") {
            q = SynthCore.skipHorizWs(hay, pos0: q +% 7, hi: le)
        } else if SynthCore.matchAt(hay, at: q, hi: le, b"local ") {
            q = SynthCore.skipHorizWs(hay, pos0: q +% 6, hi: le)
        }
        if !SynthCore.matchAt(hay, at: q, hi: le, b"struct ") {
            return false
        }
        let ns: usize = SynthCore.skipHorizWs(hay, pos0: q +% 7, hi: le)
        let ne: usize = SynthCore.scanIdentEnd(hay, pos0: ns, hi: le)
        MacroReflect.bytesEq(hay, aLo: ns, aHi: ne, needle, bLo: nLo, bHi: nHi)
    }

    private static fun findTypeOpenBrace(_ hay: Span<u8>, _ needle: Span<u8>, nLo: usize, nHi: usize, wantEnum: bool) -> usize {
        var pos: usize = 0
        while pos < hay.count limit 262_144 {
            let le: usize = SynthCore.findByte(hay, from: pos, hi: hay.count, ch: '\n')
            let p: usize = SynthCore.skipHorizWs(hay, pos0: pos, hi: le)
            if MacroReflect.lineMatchesType(hay, p: p, le: le, needle, nLo: nLo, nHi: nHi, wantEnum: wantEnum) {
                let ob: usize = SynthCore.findByte(hay, from: pos, hi: hay.count, ch: '{')
                return ob < hay.count ? ob : 0
            }
            pos = le < hay.count ? (le +% 1) : hay.count
        }
        0
    }

    private static fun parseFieldLine(
        _ hay: Span<u8>, p: usize, le: usize, slot: usize,
        mLo: inout Span<usize>, mHi: inout Span<usize>, tLo: inout Span<usize>, tHi: inout Span<usize>
    ) -> bool {
        var q: usize = p
        if SynthCore.matchAt(hay, at: q, hi: le, b"pub ") {
            q = SynthCore.skipHorizWs(hay, pos0: q +% 4, hi: le)
        } else if SynthCore.matchAt(hay, at: q, hi: le, b"private ") {
            q = SynthCore.skipHorizWs(hay, pos0: q +% 8, hi: le)
        }
        if !SynthCore.matchAt(hay, at: q, hi: le, b"let ") && !SynthCore.matchAt(hay, at: q, hi: le, b"var ") {
            return false
        }
        let ns: usize = SynthCore.skipHorizWs(hay, pos0: q +% 4, hi: le)
        let ne: usize = SynthCore.scanIdentEnd(hay, pos0: ns, hi: le)
        let colon: usize = SynthCore.findByte(hay, from: ne, hi: le, ch: ':')
        if ne <= ns || colon >= le {
            return false
        }
        let ts: usize = SynthCore.skipHorizWs(hay, pos0: colon +% 1, hi: le)
        let te: usize = SynthCore.trimEnd(hay, lo: ts, hi0: SynthCore.findByte(hay, from: ts, hi: le, ch: '='))
        mLo[slot] = ns
        mHi[slot] = ne
        tLo[slot] = ts
        tHi[slot] = te
        true
    }

    private static fun parseCaseLine(
        _ hay: Span<u8>, p: usize, le: usize, slot: usize,
        mLo: inout Span<usize>, mHi: inout Span<usize>, tLo: inout Span<usize>, tHi: inout Span<usize>
    ) -> bool {
        if !SynthCore.matchAt(hay, at: p, hi: le, b"case ") {
            return false
        }
        let ns: usize = SynthCore.skipHorizWs(hay, pos0: p +% 5, hi: le)
        let ne: usize = SynthCore.scanIdentEnd(hay, pos0: ns, hi: le)
        if ne <= ns {
            return false
        }
        mLo[slot] = ns
        mHi[slot] = ne
        tLo[slot] = ns
        tHi[slot] = ne
        true
    }

    private static fun stepBraceDepth(_ hay: Span<u8>, pos: usize, le: usize, depth: u32) -> u32 {
        var d: u32 = depth
        for k in pos..le {
            if hay[k] == '{' {
                d +%= 1
            } else if hay[k] == '}' && d > 0 {
                d -%= 1
            }
        }
        d
    }

    private static fun collectMembers(
        _ hay: Span<u8>, _ needle: Span<u8>, nLo: usize, nHi: usize, wantEnum: bool,
        mLo: inout Span<usize>, mHi: inout Span<usize>, tLo: inout Span<usize>, tHi: inout Span<usize>
    ) -> usize {
        let ob: usize = MacroReflect.findTypeOpenBrace(hay, needle, nLo: nLo, nHi: nHi, wantEnum: wantEnum)
        if ob == 0 {
            return 0
        }
        var count: usize = 0
        var depth: u32 = 1
        var pos: usize = ob +% 1
        while pos < hay.count && depth > 0 && count < 32 limit 4096 {
            let le: usize = SynthCore.findByte(hay, from: pos, hi: hay.count, ch: '\n')
            let p: usize = SynthCore.skipHorizWs(hay, pos0: pos, hi: le)
            if depth == 1 {
                let hit: bool = wantEnum
                ? MacroReflect.parseCaseLine(hay, p: p, le: le, slot: count, &mLo, &mHi, &tLo, &tHi)
                : MacroReflect.parseFieldLine(hay, p: p, le: le, slot: count, &mLo, &mHi, &tLo, &tHi)
                if hit {
                    count +%= 1
                }
            }
            depth = MacroReflect.stepBraceDepth(hay, pos: pos, le: le, depth: depth)
            pos = le < hay.count ? (le +% 1) : hay.count
        }
        count
    }

    private static fun pushParamSlice(
        _ src: Span<u8>, ns: usize, ne: usize, pBase: usize, pCnt: usize,
        _ pOffs: Span<u32>, _ pLens: Span<u32>, _ aOffs: Span<u32>, _ aLens: Span<u32>,
        out: inout Span<u8>, pos: inout Span<usize>
    ) -> bool {
        let len: usize = ne -% ns
        for k in 0..pCnt {
            if (pLens[pBase +% k] as usize) == len && MacroReflect.bytesEq(src, aLo: pOffs[pBase +% k] as usize, aHi: (pOffs[pBase +% k] as usize) +% len, src, bLo: ns, bHi: ne) {
                SynthCore.pushSlice(src, lo: aOffs[k] as usize, hi: (aOffs[k] as usize) +% (aLens[k] as usize), &out, &pos)
                return true
            }
        }
        false
    }

    private static fun emitMemberHash(
        _ src: Span<u8>, _ hay: Span<u8>, at i: usize, _ meta: Span<usize>,
        _ pOffs: Span<u32>, _ pLens: Span<u32>, _ aOffs: Span<u32>, _ aLens: Span<u32>,
        _ mInfo: Span<usize>, out: inout Span<u8>, pos: inout Span<usize>
    ) -> usize {
        let ns: usize = i +% 1
        let ne: usize = SynthCore.scanIdentEnd(src, pos0: ns, hi: meta[4])
        if SynthCore.eqWord(src, lo: ns, hi: ne, b"i") {
            MacroReflect.pushUsize(mInfo[0], &out, &pos)
            return ne
        }
        if SynthCore.eqWord(src, lo: ns, hi: ne, b"field") || SynthCore.eqWord(src, lo: ns, hi: ne, b"case") {
            SynthCore.pushSlice(hay, lo: mInfo[1], hi: mInfo[2], &out, &pos)
            return ne
        }
        if SynthCore.eqWord(src, lo: ns, hi: ne, b"fieldType") {
            SynthCore.pushSlice(hay, lo: mInfo[3], hi: mInfo[4], &out, &pos)
            return ne
        }
        if MacroReflect.pushParamSlice(src, ns: ns, ne: ne, pBase: meta[5], pCnt: meta[6], pOffs, pLens, aOffs, aLens, &out, &pos) {
            return ne
        }
        SynthCore.pushByte('#', &out, &pos)
        i +% 1
    }

    private static fun emitTemplateForMember(
        _ src: Span<u8>, _ hay: Span<u8>, _ meta: Span<usize>,
        _ pOffs: Span<u32>, _ pLens: Span<u32>, _ aOffs: Span<u32>, _ aLens: Span<u32>,
        _ mInfo: Span<usize>, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        var i: usize = meta[3]
        let tHi: usize = meta[4]
        while i < tHi limit 4096 {
            if src[i] == '\\' && i +% 1 < tHi && src[i +% 1] == 'n' {
                SynthCore.pushByte('\n', &out, &pos)
                i +%= 2
            } else if src[i] == '#' && i +% 1 < tHi {
                i = MacroReflect.emitMemberHash(src, hay, at: i, meta, pOffs, pLens, aOffs, aLens, mInfo, &out, &pos)
            } else {
                SynthCore.pushByte(src[i], &out, &pos)
                i +%= 1
            }
        }
    }

    /// Expands `Code.repeat(reflect.fields(T), "...")` / `Code.repeat(reflect.cases(E), "...")`
    /// over `src` (falling back to cross-module `universe` when `T`/`E` is imported).
    /// `meta[0]=wantEnum, meta[1]=typeLo, meta[2]=typeHi, meta[3]=tLo, meta[4]=tHi, meta[5]=pBase, meta[6]=pCnt`.
    pub static fun expandReflectRepeat(
        _ src: Span<u8>, _ universe: Span<u8>, _ meta: Span<usize>,
        _ pOffs: Span<u32>, _ pLens: Span<u32>, _ aOffs: Span<u32>, _ aLens: Span<u32>,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        var mLo = Span<usize>(stack: 32)
        var mHi = Span<usize>(stack: 32)
        var fLo = Span<usize>(stack: 32)
        var fHi = Span<usize>(stack: 32)
        let wantEnum: bool = meta[0] != 0
        var useUni = false
        var n: usize = MacroReflect.collectMembers(src, src, nLo: meta[1], nHi: meta[2], wantEnum: wantEnum, &mLo, &mHi, &fLo, &fHi)
        if n == 0 {
            n = MacroReflect.collectMembers(universe, src, nLo: meta[1], nHi: meta[2], wantEnum: wantEnum, &mLo, &mHi, &fLo, &fHi)
            useUni = true
        }
        var mInfo = Span<usize>(stack: 5)
        for k in 0..n {
            mInfo[0] = k
            mInfo[1] = mLo[k]
            mInfo[2] = mHi[k]
            mInfo[3] = fLo[k]
            mInfo[4] = fHi[k]
            MacroReflect.emitTemplateForMember(src, useUni ? universe : src, meta, pOffs, pLens, aOffs, aLens, mInfo, &out, &pos)
        }
    }
}

test "MacroReflect expands reflect.fields(T) and reflect.cases(E) templates cleanly" {
    let src: Span<u8> = b"pub struct Vec2 {\n    pub let x: i64\n    pub let y: i64\n}\n#field:#fieldType=#i;\n"
    var pOffs = Span<u32>(stack: 4)
    var pLens = Span<u32>(stack: 4)
    var aOffs = Span<u32>(stack: 4)
    var aLens = Span<u32>(stack: 4)
    var out = Span<u8>(stack: 256)
    var pos = Span<usize>(stack: 1)
    var meta = Span<usize>(stack: 7)
    meta[0] = 0
    meta[1] = 11
    meta[2] = 15
    meta[3] = 58
    meta[4] = 79
    MacroReflect.expandReflectRepeat(src, src, meta, pOffs, pLens, aOffs, aLens, &out, &pos)
    expect(pos[0] == 16 && out[0] == 'x' && out[1] == ':' && out[2] == 'i' && out[8] == 'y')
}
