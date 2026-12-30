/// Wave 109 (`t1192` — `W109-B`) Verification Suite: High-Capacity `LlvmBuilder`, `LlvmBinPack` & `LlvmEgraphOpt`.
///
/// Proves 4x–32x raised SSA IR & e-graph capacities with 0 leaks (`--sanitize=all --check-leaks`):
/// 1. `LlvmEgraphOpt.rewriteAlgebraicStream`: saturates 4,096 SSA virtual registers (> legacy 1,024 alias cap,
///    heap-backed up to full 32,768 15-bit vreg space), folds commutative `2^k * x -> x << k`, collapses
///    multi-hop alias chains, and enforces CT-6 (`isConstantTime: true` -> 0 rewrites, stream untouched);
/// 2. `LlvmEgraphOpt.planStickyOobFusion`: fuses 1,024 consecutive Span loads -> 1,023 fused traps (CT-6 -> 0);
/// 3. `LlvmBuilder` + `LlvmBuilderCore` + `LlvmBinPack`: folds full 1..13 power-of-two multiplies (`x*16`,
///    `4096*x`, `x*8192`) and commutative `0 + x`, builds a 2,048-inst SSA stream, & packs a verified `0xA1F0` record;
/// 4. `LlvmBinPack`: detects `@inline(always)` & `@target(...)` across >64 preceding tokens (> legacy 32/48 caps)
///    and evaluates >40 comma-separated `@target(...)` predicates (> legacy 32 cap).
proven mod compiler.tests.t_w109_llvm_ir_egraph_caps

use compiler.emit.llvm_bin_pack
use compiler.emit.llvm_builder
use compiler.emit.llvm_builder_core
use compiler.emit.llvm_egraph_opt
use compiler.emit.llvm_ir_ty
use compiler.emit.synth_core
use compiler.lexer.lexer

fun packIrW0(_ op: u64, _ ty: u64, _ dst: u64, _ a: u64, _ b: u64) -> u64 {
    op | (ty << 8) | (dst << 16) | (a << 32) | (b << 48)
}

test "W109-B: LlvmEgraphOpt saturates 4,096 SSA vregs (>1,024 cap), folds 2^k*x, and enforces CT-6 firewall" {
    expect(LlvmEgraphOpt.maxAliasRegs() == 32_768)
    let nInst: usize = 4_096
    var ir = Span<u64>.allocate(count: nInst *% 2)
    defer { ir.deallocate() }

    // v1 = p0 + 0; v2 = v1 + 0; ...; v4094 = v4093 + 0 (4,094-deep alias chain past legacy 1,024 cap!)
    ir[0] = packIrW0(5, 5, 1, 0x8000, 0xC000)
    for k in 1..4_094 {
        let prev = k as u64
        let dst = (k +% 1) as u64
        ir[k *% 2] = packIrW0(5, 5, dst, prev, 0xC000)
    }
    // v4095 = 4096 * v4094 (commutative LHS 2^12 * x -> p0 << 12!)
    ir[4_094 *% 2] = packIrW0(7, 5, 4_095, 0xC000 | 4_096, 4_094)
    // v4096 = v4095 ^ v4095 -> aliased to 0xC000
    ir[4_095 *% 2] = packIrW0(12, 5, 4_096, 4_095, 4_095)

    // CT-6 firewall: constant_time MUST make 0 rewrites and leave ir[4094*2] untouched!
    let origTail: u64 = ir[4_094 *% 2]
    expect(LlvmEgraphOpt.rewriteAlgebraicStream(&ir, instOff: 0, instCnt: nInst, isConstantTime: true) == 0)
    expect(ir[4_094 *% 2] == origTail)

    // Non-CT saturation: resolves v4094 -> p0 (0x8000) and rewrites `4096 * v4094` -> `p0 << 12` (op=13)!
    let rw: u32 = LlvmEgraphOpt.rewriteAlgebraicStream(&ir, instOff: 0, instCnt: nInst, isConstantTime: false)
    let wTail: u64 = ir[4_094 *% 2]
    let opTail = (wTail & 0xFF) as u32
    let aTail = ((wTail >> 32) & 0xFFFF) as u32
    let bTail = ((wTail >> 48) & 0xFFFF) as u32
    expect(rw == 4_096 && opTail == 13 && aTail == 0x8000 && bTail == (0xC000 | 12))

    // Zero-alloc caller-provided scratch buffer path (`rewriteAlgebraicStreamInBuf`)
    var scratch = Span<u32>.allocate(count: 4_100)
    defer { scratch.deallocate() }
    ir[4_094 *% 2] = origTail
    let rwBuf: u32 = LlvmEgraphOpt.rewriteAlgebraicStreamInBuf(&ir, instOff: 0, instCnt: nInst, isConstantTime: false, &scratch)
    expect(rwBuf == 4_096 && (ir[4_094 *% 2] & 0xFF) == 13 && ((ir[4_094 *% 2] >> 32) & 0xFFFF) == 0x8000)
}

test "W109-B: LlvmEgraphOpt X1 sticky-OOB fusion scales to 1,024 loads & respects CT-6" {
    var oob = Span<u64>.allocate(count: 2_048)
    defer { oob.deallocate() }
    for k in 0..1_024 {
        oob[k *% 2] = packIrW0(46, 5, (k +% 1) as u64, 0x8000, 0xC000 | (k as u64))
    }
    expect(LlvmEgraphOpt.planStickyOobFusion(oob, instOff: 0, instCnt: 1_024, isConstantTime: false) == 1_023)
    expect(LlvmEgraphOpt.planStickyOobFusion(oob, instOff: 0, instCnt: 1_024, isConstantTime: true) == 0)
}

test "W109-B: LlvmBuilder folds full 1..13 pow2 shifts, builds 2,048-inst SSA stream & packs 0xA1F0 record" {
    expect(LlvmBuilderCore.maxInlineConst() == 16_383 && LlvmBuilderCore.maxVirtualRegs() == 32_767)
    var ir = Span<u64>.allocate(count: 8_192)
    var cpool = Span<u32>.allocate(count: 256)
    var out = Span<u64>.allocate(count: 8_400)
    var bst = Span<u32>(stack: 64)
    defer { ir.deallocate() }
    defer { cpool.deallocate() }
    defer { out.deallocate() }

    LlvmBuilder.initialize(&bst)
    expect(LlvmBuilderCore.hasRoom(ir, bst, insts: 2_048))
    let p0: LlvmVal = LlvmBuilder.parameterSSA(parameterIndex: 0, LlvmTy.i64)
    let z0: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0)
    // Commutative 0 + p0 -> p0 (0 IR instructions emitted!)
    let idL: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.add, z0, p0)
    expect(idL.reg == p0.reg && bst[0] == 0)

    // Power-of-two multiplies beyond legacy {2,4,8}: x*16 -> shl 4, 4096*x -> shl 12, x*8192 -> shl 13!
    let c16: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 16)
    let c4096: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 4_096)
    let c8192: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 8_192)
    let s4: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.mul, p0, c16)
    let s12: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.mul, c4096, s4)
    let s13: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.mul, s12, c8192)
    let shOk: bool = (ir[0] & 0xFF) == 13 && ((ir[0] >> 48) & 0xFFFF) == (0xC000 | 4)
        && (ir[2] & 0xFF) == 13 && ((ir[2] >> 48) & 0xFFFF) == (0xC000 | 12)
        && (ir[4] & 0xFF) == 13 && ((ir[4] >> 48) & 0xFFFF) == (0xC000 | 13)

    // Emit 2,045 more add instructions -> 2,048 total IR instructions + ret, then pack 0xA1F0 binary record
    var acc: LlvmVal = s13
    let c3: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 3)
    for _i in 0..2_044 {
        acc = LlvmBuilder.binop(&ir, &bst, LlvmOp.add, acc, c3)
    }
    LlvmBuilder.ret(&ir, &bst, acc, expected: LlvmTy.i64)
    let nInst: u32 = bst[0]
    let hdr: u64 = LlvmBinPack.packHeader(flags: 0, returnIdentifier: LlvmTy.i64.id, pCount: 20, testIdentifier: 0)
    var cur = Span<u32>(stack: 4)
    LlvmBinPack.writeRecordExt(hdr, 0xAAAA_BBBB, nInst as u64, 5, 5, 5, ir, cpool, &out, &cur)
    expect(shOk && bst[4] == 0 && nInst == 2_048 && cur[0] == (6 +% (nInst *% 2)) && (out[0] & 0xFFFF) == 0xA1F0)
}

test "W109-B: LlvmBinPack scans @inline(always) & @target across >64 preceding tokens & >40 predicates" {
    var src = Span<u8>.allocate(count: 4_096)
    var pos = Span<usize>(stack: 1)
    defer { src.deallocate() }
    // @inline(always) followed by @target(scalar, scalar, ... x42) = ~90 tokens before `pub fun bigAttrFn` (> legacy 32/48 caps!)
    SynthCore.pushBytes(b"@inline(always)\n@target(", &src, &pos)
    for i in 0..42 {
        if i > 0 { SynthCore.pushBytes(b", ", &src, &pos) }
        SynthCore.pushBytes(b"scalar", &src, &pos)
    }
    SynthCore.pushBytes(b")\npub fun bigAttrFn() -> u64 { 1 }\n", &src, &pos)
    var toks = Span<u64>.allocate(count: 512)
    var scratch = Span<u8>(stack: 64)
    defer { toks.deallocate() }
    let tn: usize = lexTokenize(src[0..pos[0]], &toks, &scratch)
    var nameTok: u32 = 0xFFFF_FFFF
    for ti in 0..tn {
        let tok: u64 = toks[ti]
        let off = (tok & 0xFFFF_FFFF) as usize
        let len = ((tok >> 32) & 0xFF_FFFF) as usize
        if len == 9 && off +% 9 <= pos[0] && src[off] == 'b' && src[off +% 8] == 'n' {
            nameTok = ti as u32
            break
        }
    }
    let hasInl: bool = nameTok != 0xFFFF_FFFF && LlvmBinPack.hasInlineAlwaysAttr(src[0..pos[0]], toks[0..tn], nameToken: nameTok)
    let tgtMatch: bool = nameTok != 0xFFFF_FFFF && LlvmBinPack.targetPredicatesMatch(src[0..pos[0]], toks[0..tn], nameToken: nameTok, targetCode: 0)
    let tgtCode: u32 = nameTok != 0xFFFF_FFFF ? LlvmBinPack.targetCodeForFun(src[0..pos[0]], toks[0..tn], nameToken: nameTok) : 0
    expect(nameTok > 85 && hasInl && tgtMatch && tgtCode == 10)
}
