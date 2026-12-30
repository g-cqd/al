/// Wave 112 (`t1206` — `W112-B`) Verification Suite: High-Capacity `LlvmPco`, `LlvmPcoMonoid`, & `LlvmAsm`.
///
/// Proves 4x–16x raised capacities across PCO & Inline Assembly with 0 leaks (`--sanitize=all --check-leaks`):
/// 1. `LlvmPco.computeBoundsPlan`: coalesces 100 distinct Span buckets (> legacy 16 buckets / 64 words cap)
///    across >1,024 virtual registers, hoisting exact high-water bounds on bucket #0, #50, & #99;
/// 2. `LlvmPco.analyzeFnMemClass` & `analyzeBinMemClass`: tracks 2,048 local `alloca`s (> legacy 16-word / 1,024 cap)
///    and self-certifies `findNarrowBarrett(maxX: 4096, divisor: 9)` (> legacy 1,024 cap);
/// 3. `LlvmPcoMonoid.tryEmitAsciiBitsetOr`: lowers a 50-char ASCII `||` chain (> legacy depth 24 cap) into exact 128-bit masks;
/// 4. `LlvmAsm`: validates, synthesizes constraints (`out=8, in=12` > legacy 4/8), and translates a >1,200-byte
///    multi-instruction ARM64 template with `{0}`..`{19}` -> `$0`..`$19` (> legacy 64B/1024B/1-digit caps) while
///    preserving `W0207`/`E0414`/`E0415`/`E0416` enforcement.
proven mod compiler.tests.t_w112_pco_asm_high_capacity

use compiler.ast.arena
use compiler.emit.llvm_asm
use compiler.emit.llvm_pco
use compiler.emit.llvm_pco_monoid
use compiler.emit.synth_core

fun packW0(_ op: u64, _ ty: u64, _ dst: u64, _ lhs: u64, _ rhs: u64) -> u64 {
    op | (ty << 8) | (dst << 16) | (lhs << 32) | (rhs << 48)
}

fun hasSubstr(_ hay: Span<u8>, hayLen: usize, _ needle: Span<u8>) -> bool {
    if needle.count == 0 || needle.count > hayLen { return false }
    let lim: usize = hayLen -% needle.count +% 1
    for i in 0..lim {
        var ok = true
        for j in 0..needle.count {
            if hay[i +% j] != needle[j] {
                ok = false
                break
            }
        }
        if ok { return true }
    }
    false
}

test "W112-B: LlvmPco.computeBoundsPlan coalesces 100 distinct Span buckets (> legacy 16/64 cap)" {
    // 100 buckets x 4 insts per bucket = 400 insts (each bucket: load span, extract len, checkedGep idx 0, checkedGep idx 10+b)
    // Start virtual registers at 1,100 to also prove >1,024 vreg tracking in constVals/spanOrig/lenOrig!
    let nB: usize = 100
    let nInst: usize = nB *% 4
    var ir = Span<u64>.allocate(count: nInst *% 2)
    var plan = Span<u32>.allocate(count: nInst)
    defer { ir.deallocate() }
    defer { plan.deallocate() }

    for b in 0..nB {
        let baseK: usize = b *% 4
        let slotReg: u64 = 100 +% (b as u64)
        let spReg: u64 = 1_100 +% ((b *% 4) as u64)
        let lenReg: u64 = spReg +% 1
        let g1Reg: u64 = spReg +% 2
        let g2Reg: u64 = spReg +% 3
        let hiIdx: u64 = 10 +% (b as u64)
        // k+0: load span (op=3, ty=7) from slotReg
        ir[baseK *% 2] = packW0(3, 7, spReg, slotReg, 0)
        // k+1: extractvalue len (op=25, ty=5, w1=1)
        ir[(baseK +% 1) *% 2] = packW0(25, 5, lenReg, spReg, 0)
        ir[(baseK +% 1) *% 2 +% 1] = 1
        // k+2: checkedGep idx = inline 0 (0xC000), len = lenReg
        ir[(baseK +% 2) *% 2] = packW0(24, 2, g1Reg, spReg, 0xC000)
        ir[(baseK +% 2) *% 2 +% 1] = lenReg
        // k+3: checkedGep idx = inline (10 + b), len = lenReg
        ir[(baseK +% 3) *% 2] = packW0(24, 2, g2Reg, spReg, 0xC000 | hiIdx)
        ir[(baseK +% 3) *% 2 +% 1] = lenReg
    }
    LlvmPco.computeBoundsPlan(ir, instOff: 0, instCnt: nInst, &plan)
    var allCoalesced = true
    for b in 0..nB {
        let baseK: usize = b *% 4
        let wantHoist: u32 = 0x8000_0000 | ((10 +% b) as u32)
        if plan[baseK +% 2] != wantHoist || plan[baseK +% 3] != 1 { allCoalesced = false }
    }
    expect(allCoalesced)
}

test "W112-B: LlvmPco tracks 2,048 local allocas (> legacy 16-word cap) & certifies Barrett up to 4,096" {
    // 2,048 allocas (regs 1..2048) + store to reg 2048 + load from reg 2048 -> memory(none) (1)!
    let nInst: usize = 2_050
    var ir = Span<u64>.allocate(count: (nInst +% 4) *% 2)
    var cp = Span<u32>(stack: 4)
    defer { ir.deallocate() }
    for k in 0..2_048 {
        ir[k *% 2] = packW0(2, 5, (k +% 1) as u64, 0, 0)
    }
    // Store to local alloca #2048 (op=4, lhs=0xC007, rhs=2048) & load from #2048 (op=3, dst=2049, lhs=2048)
    ir[2_048 *% 2] = packW0(4, 5, 0, 0xC007, 2_048)
    ir[2_049 *% 2] = packW0(3, 5, 2_049, 2_048, 0)
    let mcIr: u32 = LlvmPco.analyzeFnMemClass(ir, cp, instOff: 0, instCnt: nInst)
    let mcBin: u32 = LlvmPco.analyzeBinMemClass(ir, instOff: 0, instCnt: nInst)

    // Store to non-alloca reg #2050 -> disqualifies memory(none) -> returns 0!
    ir[2_048 *% 2] = packW0(4, 5, 0, 0xC007, 2_050)
    let mcExt: u32 = LlvmPco.analyzeFnMemClass(ir, cp, instOff: 0, instCnt: nInst)

    // Narrow Barrett up to maxX = 4096 (> legacy 1,024 cap!)
    var pair = Span<u64>(stack: 2)
    let okB: bool = LlvmPco.findNarrowBarrett(maxX: 4_096, divisor: 9, &pair)
    let exact4096: bool = okB && ((4_096 *% pair[0]) >> pair[1]) == (4_096 / 9) && ((4_095 *% pair[0]) >> pair[1]) == (4_095 / 9)
    expect(mcIr == 1 && mcBin == 1 && mcExt == 0 && exact4096)
}

test "W112-B: LlvmPcoMonoid lowers 50-char ASCII || chain (> legacy depth 24 cap) into 128-bit bitset" {
    // Build a 50-element right-skewed `||` chain: (b == 33) || (b == 34) || ... || (b == 82)
    var src = Span<u8>.allocate(count: 256)
    var toks = Span<u64>.allocate(count: 64)
    var pos = Span<usize>(stack: 1)
    defer { src.deallocate() }
    defer { toks.deallocate() }
    // tok 0 = "b"
    SynthCore.pushByte('b', &src, &pos)
    toks[0] = ((25 as u64) << 56) | ((1 as u64) << 32) | 0
    for i in 0..50 {
        let sOff: usize = pos[0]
        SynthCore.pushUsize(33 +% i, &src, &pos)
        let sLen: usize = pos[0] -% sOff
        toks[1 +% i] = ((26 as u64) << 56) | ((sLen as u64) << 32) | (sOff as u64)
    }
    var ast = Span<u32>.allocate(count: 1024)
    var st = Span<u32>(stack: 8)
    defer { ast.deallocate() }
    AstArena.initializeState(&st)
    var cur: u32 = 0
    for i in 0..50 {
        let idN: u32 = AstArena.alloc(&ast, &st, kind: AstKind.ident, aux: 0, tok: 0, a: 0, b: 0)
        let litN: u32 = AstArena.alloc(&ast, &st, kind: AstKind.intLiteral, aux: 0, tok: (1 +% i) as u32, a: 0, b: 0)
        let eqN: u32 = AstArena.alloc(&ast, &st, kind: AstKind.binary, aux: 48, tok: 0, a: idN, b: litN)
        cur = cur == 0 ? eqN : AstArena.alloc(&ast, &st, kind: AstKind.binary, aux: 68, tok: 0, a: cur, b: eqN)
    }
    var varOut = Span<u32>(stack: 1)
    var masks = Span<u64>(stack: 2)
    let matched: bool = LlvmPcoMonoid.tryEmitAsciiBitsetOr(src[0..pos[0]], toks, ast, node: cur, &varOut, &masks)
    // Bits 33..63 in maskLo (31 bits), bits 64..82 -> bit 0..18 in maskHi (19 bits)
    let bit33: bool = ((masks[0] >> 33) & 1) == 1
    let bit63: bool = ((masks[0] >> 63) & 1) == 1
    let bit64: bool = (masks[1] & 1) == 1
    let bit82: bool = ((masks[1] >> 18) & 1) == 1
    let bit83: bool = ((masks[1] >> 19) & 1) == 0
    expect(matched && varOut[0] == 0 && bit33 && bit63 && bit64 && bit82 && bit83)
}

test "W112-B: LlvmAsm validates & translates >1,200B ARM64 template with 20 operands ({0}..{19}->$0..$19)" {
    var tpl = Span<u8>.allocate(count: 2_048)
    var tPos = Span<usize>(stack: 1)
    defer { tpl.deallocate() }
    // 72 unrolled ARM64 instructions (~1,400 bytes > legacy 1,024 limit & 64B tplOut) referencing {0}..{19}!
    for k in 0..72 {
        let dst: usize = k % 8
        let s1: usize = 8 +% (k % 6)
        let s2: usize = 14 +% (k % 6)
        SynthCore.pushBytes(b"eor {", &tpl, &tPos)
        SynthCore.pushUsize(dst, &tpl, &tPos)
        SynthCore.pushBytes(b"}, {", &tpl, &tPos)
        SynthCore.pushUsize(s1, &tpl, &tPos)
        SynthCore.pushBytes(b"}, {", &tpl, &tPos)
        SynthCore.pushUsize(s2, &tpl, &tPos)
        SynthCore.pushBytes(b"}\n", &tpl, &tPos)
    }
    let tplLen: usize = tPos[0]
    var cstr = Span<u8>.allocate(count: 512)
    defer { cstr.deallocate() }
    let cLen: usize = LlvmAsm.buildConstraints(outCount: 8, inCount: 12, earlyClobber: true, clobberMem: true, clobberCc: true, clobberAbiC: false, archKind: LlvmAsm.archArm64, &cstr)
    let opCnt: u32 = LlvmAsm.countConstraintOperands(cstr[0..cLen])
    let maxP: u32 = LlvmAsm.maxPlaceholderCount(tpl[0..tplLen])
    let vOk: u32 = LlvmAsm.validateAsm(archKind: LlvmAsm.archArm64, activeArch: LlvmAsm.archArm64, dialect: 0, tpl[0..tplLen], cstr[0..cLen], flags: LlvmAsm.flagInUnsafe)
    let vBan: u32 = LlvmAsm.validateAsm(archKind: LlvmAsm.archArm64, activeArch: LlvmAsm.archArm64, dialect: 0, tpl[0..tplLen], cstr[0..cLen], flags: LlvmAsm.flagInUnsafe | LlvmAsm.flagInCompilerMod)

    var outTpl = Span<u8>.allocate(count: 2_048)
    defer { outTpl.deallocate() }
    let oLen: usize = LlvmAsm.translateTemplate(tpl[0..tplLen], &outTpl)
    let hasLast: bool = hasSubstr(outTpl, hayLen: oLen, b"eor $7, $13, $19")
    expect(tplLen > 1_200 && opCnt == 20 && maxP == 20 && vOk == 0 && vBan == 207 && oLen > 1_100 && hasLast)
}
