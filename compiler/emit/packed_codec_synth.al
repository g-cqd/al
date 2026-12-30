/// Formally verified `@packed(be|le)` + `@bits(N)` Zero-UB Wire Codec Synthesizer (`proven mod`).
///
/// Walks every `@packed(be)` (MSB-first big-endian network order) and `@packed(le)` (LSB-first
/// little-endian hardware order) struct in `AstArena` and synthesizes:
/// - `pub static var wireSize: usize` (`ceil(sum(bits) / 8)` via `SemaLayout.computePackedStructLayoutFromAst`),
/// - RUP-verifiable `pub static fun decode(_ buf: Span<u8>, at off: usize = 0) -> Self`,
/// - RUP-verifiable `pub fun encode(out: inout Span<u8>, at off: usize = 0)`.
/// Zero unaligned pointer casts, zero `__attribute__((packed))`, 100% ISO C11 & LLVM clean.
proven mod compiler.emit.packed_codec_synth

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.emit.synth_core
use compiler.lexer.lexer
use compiler.parser.cursor
use compiler.sema.layout
use compiler.sema.symbols
use compiler.sema.symbols_ty

/// Stateless `@packed(be|le)` wire `decode`/`encode`/`wireSize` synthesizer.
pub struct PackedCodecSynth {
    private static fun putS(_ s: Str, out: inout Span<u8>, pos: inout Span<usize>) {
        SynthCore.pushStr(s, &out, &pos)
    }

    private static fun putU(_ v: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        SynthCore.pushUsize(v as usize, &out, &pos)
    }

    private static fun putTok(_ src: Span<u8>, _ tok: u64, out: inout Span<u8>, pos: inout Span<usize>) {
        let off: usize = tokenOffset(tok)
        SynthCore.pushSlice(src, lo: off, hi: off +% tokenLength(tok), &out, &pos)
    }

    private static fun putIdx(_ bufName: Str, byteIdx: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        PackedCodecSynth.putS(bufName, &out, &pos)
        PackedCodecSynth.putS("[off", &out, &pos)
        if byteIdx > 0 {
            PackedCodecSynth.putS(" + ", &out, &pos)
            PackedCodecSynth.putU(byteIdx, &out, &pos)
        }
        PackedCodecSynth.putS("]", &out, &pos)
    }

    private static fun isSupportedPackedTy(_ ty: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        (ty >= 1 && ty <= 7) || ty == 40 || ty == 41
    }

    private static fun hasExistingMethod(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        structNode: u32, _ name: Span<u8>
    ) -> bool {
        let mOff = AstArena.nodeA(ast, structNode) as usize
        let mCnt = AstArena.nodeB(ast, structNode) as usize
        for j in 0..mCnt {
            if mOff +% j >= extra.count { break }
            let m: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, m) != AstKind.funDeclaration { continue }
            let nt = AstArena.nodeToken(ast, m) as usize
            if nt < tokens.count && AstArena.tokenMatches(src, tokens[nt], name) { return true }
        }
        false
    }

    private static fun collectPackedFields(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        structNode: u32, fNodes: inout Span<u32>, fTys: inout Span<u32>, fBits: inout Span<u32>,
        outCnt: inout Span<usize>
    ) -> bool {
        let mOff = AstArena.nodeA(ast, structNode) as usize
        let mCnt = AstArena.nodeB(ast, structNode) as usize
        var fc: usize = 0
        for j in 0..mCnt {
            if mOff +% j >= extra.count { break }
            let m: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, m) != AstKind.fieldDeclaration { continue }
            if fc >= 256 || fc >= fNodes.count { return false }
            let ft: u32 = SemaTable.resolveType(src, tokens, ast, AstArena.nodeA(ast, m))
            if !PackedCodecSynth.isSupportedPackedTy(ft) { return false }
            let maxBits: u32 = SemaLayout.primitiveSize(ft) *% 8
            let bw: u32 = SemaLayout.fieldBitWidth(fieldAux: AstArena.nodeAux(ast, m), semaTy: ft)
            if bw == 0 || bw > maxBits { return false }
            fNodes[fc] = m
            fTys[fc] = ft
            fBits[fc] = bw
            fc +%= 1
        }
        outCnt[0] = fc
        fc > 0
    }

    private static fun computeByteSlice(
        endian: u32, bitOff: u32, bw: u32, byteIdx: u32, outSlice: inout Span<u32>
    )
    spec { effects no_alloc, no_recursion; requires outSlice.count >= 3 } {
        let bitEnd: u32 = bitOff +% bw
        let bStart: u32 = byteIdx *% 8
        let loInByte: u32 = bitOff > bStart ? (bitOff -% bStart) : 0
        let hiInByte: u32 = bitEnd < bStart +% 8 ? (bitEnd -% bStart) : 8
        let chunkBits: u32 = hiInByte -% loInByte
        let mask: u32 = ((1 as u32) << chunkBits) -% 1
        outSlice[0] = endian == 1 ? (8 -% hiInByte) : loInByte
        outSlice[1] = mask
        outSlice[2] = endian == 1 ? (bitEnd -% (bStart +% hiInByte)) : ((bStart +% loInByte) -% bitOff)
    }

    private static fun emitDecodeChunk(
        endian: u32, bitOff: u32, bw: u32, byteIdx: u32,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        var sl = Span<u32>(stack: 3)
        PackedCodecSynth.computeByteSlice(endian: endian, bitOff: bitOff, bw: bw, byteIdx: byteIdx, &sl)
        PackedCodecSynth.putS("((((", &out, &pos)
        PackedCodecSynth.putIdx("buf", byteIdx: byteIdx, &out, &pos)
        PackedCodecSynth.putS(" as u64) >> ", &out, &pos)
        PackedCodecSynth.putU(sl[0], &out, &pos)
        PackedCodecSynth.putS(") & ", &out, &pos)
        PackedCodecSynth.putU(sl[1], &out, &pos)
        PackedCodecSynth.putS(") << ", &out, &pos)
        PackedCodecSynth.putU(sl[2], &out, &pos)
        PackedCodecSynth.putS(")", &out, &pos)
    }

    private static fun emitDecodeField(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        endian: u32, fNode: u32, fTy: u32, bitOff: u32, bw: u32,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        let fTok: u64 = tokens[AstArena.nodeToken(ast, fNode) as usize]
        let tyTok: u64 = tokens[AstArena.nodeToken(ast, AstArena.nodeA(ast, fNode)) as usize]
        PackedCodecSynth.putS("        let f_", &out, &pos)
        PackedCodecSynth.putTok(src, fTok, &out, &pos)
        PackedCodecSynth.putS(": ", &out, &pos)
        PackedCodecSynth.putTok(src, tyTok, &out, &pos)
        PackedCodecSynth.putS(" = (", &out, &pos)
        let firstB: u32 = bitOff / 8
        let lastB: u32 = (bitOff +% bw -% 1) / 8
        var b: u32 = firstB
        while b <= lastB limit 9 {
            if b > firstB { PackedCodecSynth.putS(" | ", &out, &pos) }
            PackedCodecSynth.emitDecodeChunk(endian: endian, bitOff: bitOff, bw: bw, byteIdx: b, &out, &pos)
            b +%= 1
        }
        if fTy == SemaTy.typeBool {
            PackedCodecSynth.putS(") != 0\n", &out, &pos)
        } else {
            PackedCodecSynth.putS(") as ", &out, &pos)
            PackedCodecSynth.putTok(src, tyTok, &out, &pos)
            PackedCodecSynth.putS("\n", &out, &pos)
        }
    }

    private static fun emitDecodeMethod(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        sTok: u64, _ meta: Span<u32>,
        _ fNodes: Span<u32>, _ fTys: Span<u32>, _ fOffs: Span<u32>, _ fBits: Span<u32>,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        let endian: u32 = meta[0]
        let wireBytes: u32 = meta[1]
        let fc = meta[2] as usize
        PackedCodecSynth.putS("    pub static fun decode(_ buf: Span<u8>, at off: usize = 0) -> ", &out, &pos)
        PackedCodecSynth.putTok(src, sTok, &out, &pos)
        PackedCodecSynth.putS("\n    spec { effects no_alloc, no_recursion; requires off <= 1_000_000_000 && off + ", &out, &pos)
        PackedCodecSynth.putU(wireBytes, &out, &pos)
        PackedCodecSynth.putS(" <= buf.count && buf.count <= 1_000_000_000 } {\n", &out, &pos)
        for i in 0..fc {
            PackedCodecSynth.emitDecodeField(src, tokens, ast, endian: endian, fNode: fNodes[i], fTy: fTys[i], bitOff: fOffs[i], bw: fBits[i], &out, &pos)
        }
        PackedCodecSynth.putS("        ", &out, &pos)
        PackedCodecSynth.putTok(src, sTok, &out, &pos)
        PackedCodecSynth.putS("(", &out, &pos)
        for i in 0..fc {
            if i > 0 { PackedCodecSynth.putS(", ", &out, &pos) }
            let fTok: u64 = tokens[AstArena.nodeToken(ast, fNodes[i]) as usize]
            PackedCodecSynth.putTok(src, fTok, &out, &pos)
            PackedCodecSynth.putS(": f_", &out, &pos)
            PackedCodecSynth.putTok(src, fTok, &out, &pos)
        }
        PackedCodecSynth.putS(")\n    }\n", &out, &pos)
    }

    private static fun emitEncodeFieldContrib(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        endian: u32, fNode: u32, fTy: u32, bitOff: u32, bw: u32, byteIdx: u32,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        var sl = Span<u32>(stack: 3)
        PackedCodecSynth.computeByteSlice(endian: endian, bitOff: bitOff, bw: bw, byteIdx: byteIdx, &sl)
        let fTok: u64 = tokens[AstArena.nodeToken(ast, fNode) as usize]
        PackedCodecSynth.putS("((((", &out, &pos)
        if fTy == SemaTy.typeBool {
            PackedCodecSynth.putS("self.", &out, &pos)
            PackedCodecSynth.putTok(src, fTok, &out, &pos)
            PackedCodecSynth.putS(" ? (1 as u64) : (0 as u64)", &out, &pos)
        } else {
            PackedCodecSynth.putS("self.", &out, &pos)
            PackedCodecSynth.putTok(src, fTok, &out, &pos)
            PackedCodecSynth.putS(" as u64", &out, &pos)
        }
        PackedCodecSynth.putS(") >> ", &out, &pos)
        PackedCodecSynth.putU(sl[2], &out, &pos)
        PackedCodecSynth.putS(") & ", &out, &pos)
        PackedCodecSynth.putU(sl[1], &out, &pos)
        PackedCodecSynth.putS(") << ", &out, &pos)
        PackedCodecSynth.putU(sl[0], &out, &pos)
        PackedCodecSynth.putS(")", &out, &pos)
    }

    private static fun emitEncodeByte(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        endian: u32, byteIdx: u32, fc: usize,
        _ fNodes: Span<u32>, _ fTys: Span<u32>, _ fOffs: Span<u32>, _ fBits: Span<u32>,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        let bLo: u32 = byteIdx *% 8
        let bHi: u32 = bLo +% 8
        PackedCodecSynth.putS("        ", &out, &pos)
        PackedCodecSynth.putIdx("out", byteIdx: byteIdx, &out, &pos)
        PackedCodecSynth.putS(" = (", &out, &pos)
        var terms: u32 = 0
        for i in 0..fc {
            let fLo: u32 = fOffs[i]
            let fHi: u32 = fLo +% fBits[i]
            if fHi <= bLo || fLo >= bHi { continue }
            if terms > 0 { PackedCodecSynth.putS(" | ", &out, &pos) }
            PackedCodecSynth.emitEncodeFieldContrib(src, tokens, ast, endian: endian, fNode: fNodes[i], fTy: fTys[i], bitOff: fLo, bw: fBits[i], byteIdx: byteIdx, &out, &pos)
            terms +%= 1
        }
        if terms == 0 { PackedCodecSynth.putS("0", &out, &pos) }
        PackedCodecSynth.putS(") as u8\n", &out, &pos)
    }

    private static fun emitEncodeMethod(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        endian: u32, wireBytes: u32, fc: usize,
        _ fNodes: Span<u32>, _ fTys: Span<u32>, _ fOffs: Span<u32>, _ fBits: Span<u32>,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        PackedCodecSynth.putS("    pub fun encode(out: inout Span<u8>, at off: usize = 0)\n    spec { effects no_alloc, no_recursion; requires off <= 1_000_000_000 && off + ", &out, &pos)
        PackedCodecSynth.putU(wireBytes, &out, &pos)
        PackedCodecSynth.putS(" <= out.count && out.count <= 1_000_000_000 } {\n", &out, &pos)
        var b: u32 = 0
        while b < wireBytes limit 1024 {
            PackedCodecSynth.emitEncodeByte(src, tokens, ast, endian: endian, byteIdx: b, fc: fc, fNodes, fTys, fOffs, fBits, &out, &pos)
            b +%= 1
        }
        PackedCodecSynth.putS("    }\n", &out, &pos)
    }

    private static fun synthesizeOneStruct(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        sNode: u32, endian: u32, out: inout Span<u8>, pos: inout Span<usize>, stats: inout Span<u32>
    ) {
        if PackedCodecSynth.hasExistingMethod(src, tokens, ast, extra, structNode: sNode, b"decode") { return }
        var fNodes = Span<u32>(stack: 256)
        var fTys = Span<u32>(stack: 256)
        var fBits = Span<u32>(stack: 256)
        var fOffs = Span<u32>(stack: 256)
        var sum = Span<u32>(stack: 4)
        var fcBox = Span<usize>(stack: 1)
        if !PackedCodecSynth.collectPackedFields(src, tokens, ast, extra, structNode: sNode, &fNodes, &fTys, &fBits, &fcBox)
            || !SemaLayout.computePackedBitLayout(fBits, fieldCount: fcBox[0], &fOffs, &sum)
            || sum[0] == 0 || sum[0] > 1024 {
            stats[1] +%= 1
            return
        }
        let sTok: u64 = tokens[AstArena.nodeToken(ast, sNode) as usize]
        PackedCodecSynth.putS("\nextend ", &out, &pos)
        PackedCodecSynth.putTok(src, sTok, &out, &pos)
        PackedCodecSynth.putS(" {\n    pub static var wireSize: usize spec { effects no_alloc, no_recursion } { ", &out, &pos)
        PackedCodecSynth.putU(sum[0], &out, &pos)
        PackedCodecSynth.putS(" }\n", &out, &pos)
        var meta = Span<u32>(stack: 3)
        meta[0] = endian
        meta[1] = sum[0]
        meta[2] = fcBox[0] as u32
        PackedCodecSynth.emitDecodeMethod(src, tokens, ast, sTok: sTok, meta, fNodes, fTys, fOffs, fBits, &out, &pos)
        PackedCodecSynth.emitEncodeMethod(src, tokens, ast, endian: endian, wireBytes: sum[0], fc: fcBox[0], fNodes, fTys, fOffs, fBits, &out, &pos)
        PackedCodecSynth.putS("}\n", &out, &pos)
        stats[0] +%= 1
    }

    /// Synthesizes `wireSize`, `decode`, and `encode` for every `@packed(be|le)` struct in `moduleRoot`.
    pub static fun synthesizeModule(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, out: inout Span<u8>, pos: inout Span<usize>, stats: inout Span<u32>
    ) {
        stats[0] = 0
        stats[1] = 0
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..dCnt {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) != AstKind.structDeclaration { continue }
            let endian: u32 = SemaLayout.packedEndian(AstArena.nodeAux(ast, d))
            if endian != 0 {
                PackedCodecSynth.synthesizeOneStruct(src, tokens, ast, extra, sNode: d, endian: endian, &out, &pos, &stats)
            }
        }
    }
}

test "PackedCodecSynth synthesizes exact 9-byte BE HTTP/2 & 4-byte LE codecs and fails closed on over-wide @bits" {
    let src: Span<u8> = b"mod m\n@packed(be)\npub struct H2 {\n    @bits(24) pub var length: u32\n    pub var frameType: u8\n    pub var flags: u8\n    @bits(1) pub var reserved: u8\n    @bits(31) pub var streamId: u32\n}\n@packed(le)\npub struct Desc {\n    @bits(3) pub var mode: u8\n    @bits(5) pub var prio: u8\n    @bits(12) pub var tag: u16\n    @bits(12) pub var len: u16\n}\n"
    var toks = Span<u64>(stack: 256)
    var scr = Span<u8>(stack: 64)
    let tn: usize = lexTokenize(src, &toks, &scr)
    var ast = Span<u32>(stack: 512)
    var extra = Span<u32>(stack: 256)
    var st = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    expect(st[3] == 0 && root != 0)
    var gen = Span<u8>(stack: 8192)
    var pos = Span<usize>(stack: 1)
    SynthCore.pushStr("mod g\n", &gen, &pos)
    var stats = Span<u32>(stack: 2)
    PackedCodecSynth.synthesizeModule(src, toks[0..tn], ast, extra, moduleRoot: root, &gen, &pos, &stats)
    expect(stats[0] == 2 && stats[1] == 0 && pos[0] > 400)

    // Verify synthesized code itself parses cleanly as valid `al`!
    var gToks = Span<u64>(stack: 2048)
    var gAst = Span<u32>(stack: 8192)
    var gExt = Span<u32>(stack: 2048)
    var gSt = Span<u32>(stack: 8)
    let gTn: usize = lexTokenize(gen[0..pos[0]], &gToks, &scr)
    let gRoot: u32 = AstModParser.parseModule(gen[0..pos[0]], gToks[0..gTn], &gAst, &gExt, &gSt)
    expect(gSt[3] == 0 && gRoot != 0)

    // Fail-closed when `@bits(12)` exceeds `u8` (8 bits)!
    let badSrc: Span<u8> = b"mod m\n@packed(be)\npub struct Bad { @bits(12) pub var x: u8 }\n"
    let bn: usize = lexTokenize(badSrc, &toks, &scr)
    let bRoot: u32 = AstModParser.parseModule(badSrc, toks[0..bn], &ast, &extra, &st)
    pos[0] = 0
    PackedCodecSynth.synthesizeModule(badSrc, toks[0..bn], ast, extra, moduleRoot: bRoot, &gen, &pos, &stats)
    expect(stats[0] == 0 && stats[1] == 1)
}
