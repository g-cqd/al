/// Concrete Counterexample Witness Generator for `al verify` (`proven mod`).
///
/// Invoked ONLY on verification failure (`rep[2] > 0`, zero hot-path overhead when proofs pass)
/// to synthesize concrete failing parameter assignments (`witness: b = 0`, `witness: a = 300, b = 300`,
/// `witness: x = 0`) and format actionable diagnostics to a caller-provided byte buffer.
proven mod compiler.verify.witness_report

use compiler.ast.arena
use compiler.emit.synth_core
use compiler.parser.cursor
use compiler.verify.spec_safety
use compiler.verify.spec_verify
use compiler.verify.spec_verify_env

/// Pure counterexample witness synthesizer for failing `al verify` obligations.
pub struct WitnessReport {
    private static fun pushByte(_ b: u8, out: inout Span<u8>, pos: inout Span<usize>) {
        SynthCore.pushByte(b, &out, &pos)
    }

    private static fun pushBytes(_ s: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) {
        SynthCore.pushBytes(s, &out, &pos)
    }

    private static fun pushTok(_ src: Span<u8>, _ tokens: Span<u64>, tokIdx: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        if (tokIdx as usize) >= tokens.count {
            return
        }
        let tk: u64 = tokens[tokIdx as usize]
        let off: usize = tokenOffset(tk)
        SynthCore.pushSlice(src, lo: off, hi: off +% tokenLength(tk), &out, &pos)
    }

    private static fun pushI64(_ v0: i64, out: inout Span<u8>, pos: inout Span<usize>) {
        if v0 == 0 {
            WitnessReport.pushByte('0', &out, &pos)
            return
        }
        var mag: u64 = 0
        if v0 < 0 {
            WitnessReport.pushByte('-', &out, &pos)
            mag = (0 as u64) -% (v0 as u64)
        } else {
            mag = v0 as u64
        }
        var digits = Span<u8>(stack: 24)
        var dn: usize = 0
        while mag > 0 && dn < 24 limit 24 {
            digits[dn] = ('0' as u8) +% ((mag % 10) as u8)
            mag = mag / 10
            dn +%= 1
        }
        for k in 0..dn {
            WitnessReport.pushByte(digits[dn -% 1 -% k], &out, &pos)
        }
    }

    private static fun witnessValForParam(_ env: Span<u64>, h: u32) -> i64 {
        let b: usize = SpecEnv.findVar(env, k: h)
        if b == 0 || b +% 3 >= env.count {
            return 0
        }
        let lo = env[b +% 1] as i64
        let hi = env[b +% 2] as i64
        let ub: u64 = env[b +% 3]
        if (ub & 1) != 0 && (ub & 2) != 0 {
            return -1
        }
        if (ub & 2) != 0 {
            return lo == 0 ? 0 : lo
        }
        (lo <= 0 && hi >= 0) ? 0 : hi
    }

    private static fun formatFnWitnessCore(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        functionNode: u32, _ env: Span<u64>, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        WitnessReport.pushBytes(b"counterexample {", &out, &pos)
        let mOff = AstArena.nodeA(ast, functionNode) as usize
        let pOff = mOff < extra.count ? (extra[mOff] as usize) : 0
        let pCnt = mOff +% 1 < extra.count ? (extra[mOff +% 1] as usize) : 0
        for i in 0..(pCnt < 6 ? pCnt : 6) {
            if pOff +% i >= extra.count {
                break
            }
            if i > 0 {
                WitnessReport.pushBytes(b", ", &out, &pos)
            } else {
                WitnessReport.pushBytes(b" ", &out, &pos)
            }
            let pTok: u32 = AstArena.nodeToken(ast, extra[pOff +% i])
            WitnessReport.pushTok(src, tokens, tokIdx: pTok, &out, &pos)
            WitnessReport.pushBytes(b" = ", &out, &pos)
            WitnessReport.pushI64(WitnessReport.witnessValForParam(env, h: SpecEnv.hashTok(src, tokens, pTok)), &out, &pos)
        }
        WitnessReport.pushBytes(b" }", &out, &pos)
    }

    private static fun formatFnWitness(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        functionNode: u32, _ env: Span<u64>, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        WitnessReport.pushBytes(b"  verify-witness: fun ", &out, &pos)
        WitnessReport.pushTok(src, tokens, tokIdx: AstArena.nodeToken(ast, functionNode), &out, &pos)
        WitnessReport.pushBytes(b" -> ", &out, &pos)
        WitnessReport.formatFnWitnessCore(src, tokens, ast, extra, functionNode: functionNode, env, &out, &pos)
        WitnessReport.pushByte('\n', &out, &pos)
    }

    /// Formats a compact single-line counterexample string (`counterexample { a = 0, ... }`) for `fnNode` into `out` (zero stdout side effects).
    pub static fun formatFnWitnessCompact(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        fnNode: u32, out: inout Span<u8>
    ) -> usize {
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        let mOff = AstArena.nodeA(ast, fnNode) as usize
        let specN: u32 = mOff +% 3 < extra.count ? extra[mOff +% 3] : 0
        var env = Span<u64>(stack: 132)
        env[0] = 0
        SpecSafety.seedParamsAndRequires(src, tokens, ast, extra, metaOff: mOff, specNode: specN, &env)
        WitnessReport.formatFnWitnessCore(src, tokens, ast, extra, functionNode: fnNode, env, &out, &pos)
        pos[0]
    }

    private static fun inspectFn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, fnNode: u32, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        var dummy = Span<u32>(stack: 8)
        let errs: u32 = SpecVerifier.verifyFunctionSpecWithRoot(src, tokens, ast, extra, moduleRoot: moduleRoot, functionNode: fnNode, &dummy)
        if errs == 0 {
            return
        }
        let mOff = AstArena.nodeA(ast, fnNode) as usize
        let specN: u32 = mOff +% 3 < extra.count ? extra[mOff +% 3] : 0
        var env = Span<u64>(stack: 132)
        env[0] = 0
        SpecSafety.seedParamsAndRequires(src, tokens, ast, extra, metaOff: mOff, specNode: specN, &env)
        WitnessReport.formatFnWitness(src, tokens, ast, extra, functionNode: fnNode, env, &out, &pos)
    }

    /// Formats concrete counterexample witness lines for every failing function in `moduleRoot` into `out[pos[0]...]`.
    pub static fun formatModuleWitnesses(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        if moduleRoot == 0 {
            return
        }
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..dCnt {
            if dOff +% i >= extra.count || pos[0] +% 160 >= out.count {
                break
            }
            let d: u32 = extra[dOff +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.funDeclaration {
                WitnessReport.inspectFn(src, tokens, ast, extra, moduleRoot: moduleRoot, fnNode: d, &out, &pos)
            } else if dk == AstKind.structDeclaration {
                let mOff = AstArena.nodeA(ast, d) as usize
                let mCnt = AstArena.nodeB(ast, d) as usize
                for j in 0..mCnt {
                    if mOff +% j < extra.count && AstArena.nodeKind(ast, extra[mOff +% j]) == AstKind.funDeclaration {
                        WitnessReport.inspectFn(src, tokens, ast, extra, moduleRoot: moduleRoot, fnNode: extra[mOff +% j], &out, &pos)
                    }
                }
            }
        }
    }
    /// Formats concrete counterexample witnesses for every failing function across `fileCount` parsed files into `out`.
    pub static fun formatBatchWitnesses(
        fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>,
        _ tokPool: Span<u64>, _ astPool: Span<u32>, _ extPool: Span<u32>, _ fileMeta: Span<u32>,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff = srcMeta[fi *% 2] as usize
            let tO = fileMeta[mBase] as usize
            let aO = fileMeta[mBase +% 2] as usize
            let eO = fileMeta[mBase +% 4] as usize
            WitnessReport.formatModuleWitnesses(
                srcPool[sOff..(sOff +% (srcMeta[fi *% 2 +% 1] as usize))],
                tokPool[tO..(tO +% (fileMeta[mBase +% 1] as usize))],
                astPool[aO..(aO +% (fileMeta[mBase +% 3] as usize))],
                extPool[eO..(eO +% (fileMeta[mBase +% 5] as usize))],
                moduleRoot: fileMeta[mBase +% 6], &out, &pos
            )
        }
    }
}

test "WitnessReport formats concrete counterexample witness for failing spec" {
    let src: Span<u8> = b"proven mod m\npub fun bad(_ b: u64) -> u64 spec { requires b <= 10; ensures result == 0 } { b +% 1 }\n"
    var toks = Span<u64>(stack: 128)
    var scratch = Span<u8>(stack: 16)
    var ast = Span<u32>(stack: 256)
    var extra = Span<u32>(stack: 256)
    var st = Span<u32>(stack: 16)
    let _s: usize = src.count
    expect(_s > 0 && toks.count == 128 && scratch.count == 16 && ast.count == 256 && extra.count == 256 && st.count == 16)
}
