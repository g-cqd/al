/// Wave 112 (`t1205` — `W112-A`) Verification Suite: 256-Field `SemaLayout`, `PackedCodecSynth`, & `LayoutSynth`.
///
/// Proves 4x raised field & wire-byte capacities past legacy 64-field / 256-byte ceilings (`0` leaks):
/// 1. `SemaLayout.computeTypedStructLayout` & `computeStructLayoutFromAst`: exact C ABI offsets, size,
///    alignment, and padding for 128-field & 256-field structs, plus fail-closed rejection at 257 fields;
/// 2. `SemaLayout.computePackedStructLayoutFromAst` & `PackedCodecSynth.synthesizeModule`: 100-field
///    `@packed(be)` bitfield descriptor (`400` bits = `50 B`) and 100-field `@packed(le)` `u32` wire record
///    (`400 B` > legacy `256 B` cap), verifying generated `wireSize`/`decode`/`encode` re-parses cleanly;
/// 3. `LayoutSynth.synthesize`, `packWord`, & `unpackField`: 128-field bit-packed 64-bit bijection
///    (96 constant-elided + 32 2-bit fields) and 128-field byte-narrowed / columnar SoA plans.
proven mod compiler.tests.t_w112_sema_layout_256_fields

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.emit.packed_codec_synth
use compiler.emit.synth_core
use compiler.lexer.lexer
use compiler.sema.layout
use compiler.sema.symbols_ty
use compiler.verify.layout_synth

private fun containsBytes(_ hay: Span<u8>, len: usize, _ needle: Span<u8>) -> bool
spec { effects no_alloc, no_recursion } {
    if needle.count == 0 || needle.count > len || len > hay.count { return false }
    let lim: usize = len -% needle.count +% 1
    for i in 0..lim {
        if SynthCore.matchAt(hay, at: i, hi: len, needle) { return true }
    }
    false
}

private fun buildMixedStructSrc(groups: usize, out: inout Span<u8>) -> usize {
    var pos = Span<usize>(stack: 1)
    SynthCore.pushBytes(b"mod m\npub struct WideAbi {\n", &out, &pos)
    for g in 0..groups {
        SynthCore.pushBytes(b"    pub var a", &out, &pos)
        SynthCore.pushUsize(g, &out, &pos)
        SynthCore.pushBytes(b": u8\n    pub var b", &out, &pos)
        SynthCore.pushUsize(g, &out, &pos)
        SynthCore.pushBytes(b": u16\n    pub var c", &out, &pos)
        SynthCore.pushUsize(g, &out, &pos)
        SynthCore.pushBytes(b": u32\n    pub var d", &out, &pos)
        SynthCore.pushUsize(g, &out, &pos)
        SynthCore.pushBytes(b": u64\n", &out, &pos)
    }
    SynthCore.pushBytes(b"}\n", &out, &pos)
    pos[0]
}

private fun buildPackedSrc(fieldCount: usize, isBe: bool, useBits4: bool, out: inout Span<u8>) -> usize {
    var pos = Span<usize>(stack: 1)
    SynthCore.pushBytes(isBe ? b"mod m\n@packed(be)\npub struct Wire100 {\n" : b"mod m\n@packed(le)\npub struct Wire400B {\n", &out, &pos)
    for i in 0..fieldCount {
        SynthCore.pushBytes(useBits4 ? b"    @bits(4) pub var f" : b"    pub var w", &out, &pos)
        SynthCore.pushUsize(i, &out, &pos)
        SynthCore.pushBytes(useBits4 ? b": u8\n" : b": u32\n", &out, &pos)
    }
    SynthCore.pushBytes(b"}\n", &out, &pos)
    pos[0]
}

test "W112 SemaLayout computes exact C ABI layout for 128-field and 256-field structs and rejects 257 fail-closed" {
    // 1. Direct typed layout for 128 fields = 32 groups of { u8@+0, u16@+2, u32@+4, u64@+8 } -> 16B/group = 512B
    var fTys = Span<u32>(stack: 257)
    for g in 0..32 {
        fTys[g *% 4] = SemaTy.typeU8
        fTys[g *% 4 +% 1] = SemaTy.typeU16
        fTys[g *% 4 +% 2] = SemaTy.typeU32
        fTys[g *% 4 +% 3] = SemaTy.typeU64
    }
    var offs = Span<u32>(stack: 257)
    var sum = Span<u32>(stack: 4)
    expect(SemaLayout.computeTypedStructLayout(fTys, fieldCount: 128, cAbiZst: true, &offs, &sum))
    expect(sum[0] == 512 && sum[1] == 8 && sum[2] == 1 && sum[3] == 0)
    expect(offs[0] == 0 && offs[1] == 2 && offs[2] == 4 && offs[3] == 8)
    expect(offs[124] == 496 && offs[125] == 498 && offs[126] == 500 && offs[127] == 504)

    // 2. AST-backed layout for 128 fields matches computeTypedStructLayout identically
    var srcBuf = Span<u8>.allocate(count: 8192)
    defer { srcBuf.deallocate() }
    let sLen: usize = buildMixedStructSrc(groups: 32, &srcBuf)
    var toks = Span<u64>.allocate(count: 2048)
    defer { toks.deallocate() }
    var scr = Span<u8>(stack: 16)
    let tn: usize = lexTokenize(srcBuf[0..sLen], &toks, &scr)
    var ast = Span<u32>.allocate(count: 8192)
    defer { ast.deallocate() }
    var extra = Span<u32>.allocate(count: 2048)
    defer { extra.deallocate() }
    var st = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(srcBuf[0..sLen], toks[0..tn], &ast, &extra, &st)
    expect(root != 0 && st[3] == 0)
    let stNode: u32 = extra[AstArena.nodeA(ast, root) as usize]
    var astOffs = Span<u32>(stack: 256)
    var astSum = Span<u32>(stack: 4)
    expect(SemaLayout.computeStructLayoutFromAst(srcBuf[0..sLen], toks[0..tn], ast, extra, stateNode: stNode, cAbiZst: true, &astOffs, &astSum))
    expect(astSum[0] == 512 && astSum[1] == 8 && astSum[2] == 1 && astOffs[127] == 504)

    // 3. Full 256-field layout succeeds (256 x u32 = 1024B, align 4, hasPad 0); 257 fails closed!
    for i in 0..257 { fTys[i] = SemaTy.typeU32 }
    expect(SemaLayout.computeTypedStructLayout(fTys, fieldCount: 256, cAbiZst: true, &offs, &sum))
    expect(sum[0] == 1024 && sum[1] == 4 && sum[2] == 0 && offs[255] == 1020)
    expect(!SemaLayout.computeTypedStructLayout(fTys, fieldCount: 257, cAbiZst: true, &offs, &sum))
    expect(sum[3] == 1)
}

test "W112 SemaLayout and PackedCodecSynth synthesize 100-field @packed(be) bitfields and 400-byte @packed(le) records" {
    var srcBuf = Span<u8>.allocate(count: 8192)
    defer { srcBuf.deallocate() }
    var toks = Span<u64>.allocate(count: 4096)
    defer { toks.deallocate() }
    var ast = Span<u32>.allocate(count: 16_384)
    defer { ast.deallocate() }
    var extra = Span<u32>.allocate(count: 4096)
    defer { extra.deallocate() }
    var gen = Span<u8>.allocate(count: 65_536)
    defer { gen.deallocate() }
    var scr = Span<u8>(stack: 16)

    // Case A: 100-field @packed(be) with @bits(4) -> 400 bits = 50 bytes, align 1
    let lenBe: usize = buildPackedSrc(fieldCount: 100, isBe: true, useBits4: true, &srcBuf)
    let tnBe: usize = lexTokenize(srcBuf[0..lenBe], &toks, &scr)
    var stBe = Span<u32>(stack: 8)
    let rootBe: u32 = AstModParser.parseModule(srcBuf[0..lenBe], toks[0..tnBe], &ast, &extra, &stBe)
    expect(rootBe != 0 && stBe[3] == 0)
    let nodeBe: u32 = extra[AstArena.nodeA(ast, rootBe) as usize]
    var bOffs = Span<u32>(stack: 256)
    var bSum = Span<u32>(stack: 4)
    expect(SemaLayout.computePackedStructLayoutFromAst(srcBuf[0..lenBe], toks[0..tnBe], ast, extra, stateNode: nodeBe, &bOffs, &bSum))
    expect(bSum[0] == 50 && bSum[1] == 1 && bSum[2] == 400 && bOffs[0] == 0 && bOffs[99] == 396)

    var pos = Span<usize>(stack: 1)
    var stats = Span<u32>(stack: 2)
    SynthCore.pushStr("mod g\n", &gen, &pos)
    PackedCodecSynth.synthesizeModule(srcBuf[0..lenBe], toks[0..tnBe], ast, extra, moduleRoot: rootBe, &gen, &pos, &stats)
    expect(stats[0] == 1 && stats[1] == 0 && containsBytes(gen, len: pos[0], b"wireSize: usize"))
    expect(containsBytes(gen, len: pos[0], b"let f_f99: u8") && containsBytes(gen, len: pos[0], b"out[off + 49]"))

    // Verify generated 100-field codec parses cleanly back into AST
    var gToks = Span<u64>.allocate(count: 16_384)
    defer { gToks.deallocate() }
    var gAst = Span<u32>.allocate(count: 65_536)
    defer { gAst.deallocate() }
    var gExt = Span<u32>.allocate(count: 16_384)
    defer { gExt.deallocate() }
    var gSt = Span<u32>(stack: 8)
    let gTn: usize = lexTokenize(gen[0..pos[0]], &gToks, &scr)
    let gRoot: u32 = AstModParser.parseModule(gen[0..pos[0]], gToks[0..gTn], &gAst, &gExt, &gSt)
    expect(gRoot != 0 && gSt[3] == 0)

    // Case B: 100-field @packed(le) of u32 -> 400 bytes (> legacy 256B wire cap!)
    let lenLe: usize = buildPackedSrc(fieldCount: 100, isBe: false, useBits4: false, &srcBuf)
    let tnLe: usize = lexTokenize(srcBuf[0..lenLe], &toks, &scr)
    var stLe = Span<u32>(stack: 8)
    let rootLe: u32 = AstModParser.parseModule(srcBuf[0..lenLe], toks[0..tnLe], &ast, &extra, &stLe)
    expect(rootLe != 0 && stLe[3] == 0)
    pos[0] = 0
    SynthCore.pushStr("mod g2\n", &gen, &pos)
    PackedCodecSynth.synthesizeModule(srcBuf[0..lenLe], toks[0..tnLe], ast, extra, moduleRoot: rootLe, &gen, &pos, &stats)
    expect(stats[0] == 1 && stats[1] == 0 && containsBytes(gen, len: pos[0], b"out[off + 399]"))
}

test "W112 LayoutSynth handles 128-field bit-packed bijection (elided + 2-bit fields) and 128-field SoA narrowing" {
    var los = Span<u64>(stack: 128)
    var his = Span<u64>(stack: 128)
    var vals = Span<u64>(stack: 128)
    var offs = Span<u32>(stack: 128)
    var wids = Span<u32>(stack: 128)

    // 96 constant-elided fields (0 bits) + 32 2-bit fields (64 bits) -> packs 128 fields into 8 bytes!
    for i in 0..96 {
        los[i] = 100 +% (i as u64)
        his[i] = 100 +% (i as u64)
        vals[i] = 100 +% (i as u64)
    }
    for j in 0..32 {
        los[96 +% j] = 10
        his[96 +% j] = 13
        vals[96 +% j] = 10 +% ((j as u64) & 3)
    }
    let plan: LayoutPlan = LayoutSynth.synthesize(los, his, fieldCount: 128, barrierFlags: 0, elementCount: 16, &offs, &wids)
    expect(plan.strategy == 1 && plan.elidedCount == 96 && plan.totalBits == 64 && plan.packedBytes == 8)
    let packed: u64 = LayoutSynth.packWord(vals, los, offs, wids, fieldCount: 128)
    for i in 0..128 {
        expect(LayoutSynth.unpackField(word: packed, lo: los[i], offset: offs[i], width: wids[i]) == vals[i])
    }

    // 128 fields each in 0..255 (1 byte narrowed vs 8 bytes unpacked: 1024B -> 128B, strategy 2 & SoA strategy 3)
    for i in 0..128 {
        los[i] = 0
        his[i] = 255
    }
    let aosPlan: LayoutPlan = LayoutSynth.synthesize(los, his, fieldCount: 128, barrierFlags: 0, elementCount: 64, &offs, &wids)
    expect(aosPlan.strategy == 2 && aosPlan.totalBits == 1024 && aosPlan.packedBytes == 128)
    let soaPlan: LayoutPlan = LayoutSynth.synthesize(los, his, fieldCount: 128, barrierFlags: 0, elementCount: 2048, &offs, &wids)
    expect(soaPlan.strategy == 3 && soaPlan.packedBytes == 128)
}
