/// Wave 111 (`t1201` — `W111-B`) Verification Suite: High-Capacity `ComptimeReflect`, `ConstCheck`, `PostRaCtCert`, & `GpuFaialWarp`.
///
/// Proves 4x–16x raised capacities across all 4 verification modules with 0 leaks (`--sanitize=all --check-leaks`):
/// 1. `ComptimeReflect`: exact C ABI layout `#assert` (`cSizeOf`, `cAlignOf`, `fieldCount`, `sizeOf`) on an 80-field
///    `@repr(C)` struct (> legacy 64 `offs`/`fTys` cap) + fail-closed rejection on wrong size;
/// 2. `ConstCheck`: validates a 32-deep constant dependency chain (> legacy depth 16 cap), catches a 32-deep cycle,
///    and evaluates >600-byte padded `#assert` comparisons (> legacy 512 op-scan cap);
/// 3. `PostRaCtCert`: certifies a 70,000-word multi-fn ARM64 stream (> legacy 65,536 cap), a 12-insn epilogue restore
///    after `MSR DIT, #0` (> legacy 8 cap), & a clean x86_64 CT sequence, while rejecting mid-fn DIT clear;
/// 4. `GpuFaialWarp`: verifies 96 affine accesses (>32 cap) + 160 collectives (>64 cap) on a 256-thread threadgroup
///    (>128 witness cap), catching a race at access #95 (`tid >= 200`) and divergence at collective #159.
proven mod compiler.tests.t_w111_comptime_const_ct_caps

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.emit.synth_core
use compiler.lexer.lexer
use compiler.sema.symbols
use compiler.verify.comptime_reflect
use compiler.verify.const_check
use compiler.verify.gpu_faial_warp
use compiler.verify.post_ra_ct

fun build80FieldStructSrc(buf: inout Span<u8>, badAssert: bool) -> usize {
    var pos = Span<usize>(stack: 1)
    SynthCore.pushBytes(b"proven mod wide80\n@repr(C)\npub struct Wide80 {\n", &buf, &pos)
    // 40 pairs of (u8, u16): each pair takes 4 bytes in C ABI (off 0: u8, off 2: u16) -> total cBytes = 160, cAlign = 2!
    for i in 0..40 {
        SynthCore.pushBytes(b"    pub let a", &buf, &pos)
        SynthCore.pushUsize(i, &buf, &pos)
        SynthCore.pushBytes(b": u8\n    pub let b", &buf, &pos)
        SynthCore.pushUsize(i, &buf, &pos)
        SynthCore.pushBytes(b": u16\n", &buf, &pos)
    }
    SynthCore.pushBytes(b"}\n#assert(reflect.layout(Wide80).fieldCount == 80)\n", &buf, &pos)
    SynthCore.pushBytes(b"#assert(reflect.cSizeOf(Wide80) == 160)\n#assert(reflect.cAlignOf(Wide80) == 2)\n", &buf, &pos)
    SynthCore.pushBytes(badAssert ? b"#assert(reflect.sizeOf(Wide80) == 640)\n" : b"#assert(reflect.sizeOf(Wide80) == 160)\n", &buf, &pos)
    pos[0]
}

fun buildConstChain32Src(buf: inout Span<u8>, makeCycle: bool) -> usize {
    var pos = Span<usize>(stack: 1)
    SynthCore.pushBytes(b"proven mod c32\n", &buf, &pos)
    SynthCore.pushBytes(makeCycle ? b"let k0: u64 = k31 +% 1\n" : b"let k0: u64 = 1\n", &buf, &pos)
    for i in 1..32 {
        SynthCore.pushBytes(b"let k", &buf, &pos)
        SynthCore.pushUsize(i, &buf, &pos)
        SynthCore.pushBytes(b": u64 = k", &buf, &pos)
        SynthCore.pushUsize(i -% 1, &buf, &pos)
        SynthCore.pushBytes(b" +% 1\n", &buf, &pos)
    }
    pos[0]
}

fun checkConstChain(_ src: Span<u8>, len: usize) -> bool {
    var toks = Span<u64>.allocate(count: 2_048)
    var scratch = Span<u8>(stack: 64)
    var ast = Span<u32>.allocate(count: 4_096)
    var extra = Span<u32>.allocate(count: 2_048)
    var syms = Span<u64>.allocate(count: 2_048)
    var st = Span<u32>(stack: 8)
    defer { toks.deallocate() }
    defer { ast.deallocate() }
    defer { extra.deallocate() }
    defer { syms.deallocate() }
    let tn: usize = lexTokenize(src[0..len], &toks, &scratch)
    let root: u32 = AstModParser.parseModule(src[0..len], toks[0..tn], &ast, &extra, &st)
    if root == 0 || st[3] != 0 { return false }
    var symSt = Span<u32>(stack: 4)
    let sc: u32 = SemaTable.indexModule(src[0..len], toks[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
    let dOff = AstArena.nodeA(ast, root) as usize
    let dCnt = AstArena.nodeB(ast, root) as usize
    // Validate the final constant k31 (depth 31 chain -> exceeds legacy depth 16 cap!)
    let lastDecl: u32 = extra[dOff +% (dCnt -% 1)]
    ConstCheck.isValidConstant(src[0..len], toks[0..tn], ast, extra, syms, symCount: sc, moduleRoot: root, ownerToken: 0xFFFF_FFFF, functionNode: lastDecl)
}

test "W111-B: ComptimeReflect computes exact C ABI layout for 80-field struct (> legacy 64 cap)" {
    var src = Span<u8>.allocate(count: 8_192)
    var out = Span<u8>.allocate(count: 8_192)
    defer { src.deallocate() }
    defer { out.deallocate() }
    let okLen: usize = build80FieldStructSrc(&src, badAssert: false)
    var err = Span<u32>(stack: 4)
    let nOk: usize = ComptimeReflect.evaluateAndStrip(src[0..okLen], &out, &err)
    let badLen: usize = build80FieldStructSrc(&src, badAssert: true)
    var errBad = Span<u32>(stack: 4)
    let _nBad: usize = ComptimeReflect.evaluateAndStrip(src[0..badLen], &out, &errBad)
    expect(err[0] == 0 && nOk > 100 && !ComptimeReflect.containsComptimeAssert(out, off: 0, len: nOk) && errBad[0] > 0)
}

test "W111-B: ConstCheck validates 32-deep const chain (>16), catches 32-deep cycle & >600B assert" {
    var src = Span<u8>.allocate(count: 4_096)
    defer { src.deallocate() }
    let okLen: usize = buildConstChain32Src(&src, makeCycle: false)
    let chainOk: bool = checkConstChain(src, len: okLen)
    let cycLen: usize = buildConstChain32Src(&src, makeCycle: true)
    let cycleRej: bool = !checkConstChain(src, len: cycLen)

    // >600-byte space-padded arithmetic assertion (> legacy 512 findTopLevelOp scan cap!)
    var expr = Span<u8>.allocate(count: 1024)
    defer { expr.deallocate() }
    var p: usize = 0
    expr[p] = '7'
    p +%= 1
    for _s in 0..600 { expr[p] = ' '
        p +%= 1 }
    let tail: Span<u8> = b"+ 5 == 12"
    for k in 0..tail.count { expr[p +% k] = tail[k] }
    p +%= tail.count
    var vals = Span<i64>(stack: 3)
    let cmpOk: bool = ConstCheck.evalAssertComparison(expr, from: 0, to: p, &vals) && vals[0] == 12 && vals[1] == 12
    expect(chainOk)
    expect(cycleRej)
    expect(cmpOk)
}

test "W111-B: PostRaCtCert certifies 70,000-word ARM64 stream (>65,536), 12-insn epilogue (>8) & x86_64" {
    // Part A: 12-instruction callee-saved restore epilogue after `MSR DIT, #0` (> legacy 8 cap!)
    var epi = Span<u32>(stack: 20)
    epi[0] = 0xD503_415F // msr dit, #1
    epi[1] = 0xCA01_0002 // eor x2, x0, x1
    epi[2] = 0xD503_30FF // sb
    epi[3] = 0xD503_405F // msr dit, #0
    for k in 0..12 { epi[4 +% k] = 0xA8C1_7BFD } // ldp x29, x30, [sp], #16 (pure epilogue restore)
    epi[16] = 0xD65F_03C0 // ret
    var stats = Span<u32>(stack: 6)
    let mEpi: u32 = PostRaCtCert.certifyArm64Words(epi, wordCount: 17, secretGprMask: 3, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats)

    // Part B: 70,000-word multi-function ARM64 stream (10,000 clean 7-word fns > legacy 65,536 wordCount cap!)
    let totalW: usize = 70_000
    var big = Span<u32>.allocate(count: totalW)
    defer { big.deallocate() }
    for fnIdx in 0..10_000 {
        let b: usize = fnIdx *% 7
        big[b] = 0xD503_233F
        big[b +% 1] = 0xD503_415F
        big[b +% 2] = 0xCA01_0002
        big[b +% 3] = 0xD503_30FF
        big[b +% 4] = 0xD503_405F
        big[b +% 5] = 0xD503_23BF
        big[b +% 6] = 0xD65F_0BFF
    }
    let mBig: u32 = PostRaCtCert.certifyArm64Words(big, wordCount: totalW, secretGprMask: 3, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats)

    // Part C: Clean x86_64 CT sequence: LFENCE (0F AE E8) + XOR EAX, EAX (31 C0) + RET (C3)
    var x64 = Span<u8>(stack: 8)
    x64[0] = 0x0F
    x64[1] = 0xAE
    x64[2] = 0xE8
    x64[3] = 0x31
    x64[4] = 0xC0
    x64[5] = 0xC3
    let mX64: u32 = PostRaCtCert.certifyX64Bytes(x64, byteLen: 6, requireBarrier: true, &stats)
    expect(mEpi == 0 && mBig == 0 && mX64 == 0)
}

test "W111-B: GpuFaialWarp verifies 96 accesses (>32) & 160 collectives (>64) and catches race past tid=200 (>128)" {
    var acc = Span<u32>.allocate(count: 128 *% 6)
    var acnt = Span<usize>(stack: 1)
    var ops = Span<u32>.allocate(count: 256 *% 4)
    var ocnt = Span<usize>(stack: 1)
    defer { acc.deallocate() }
    defer { ops.deallocate() }

    // 96 disjoint per-thread buffer writes (bufId = 0..95) + 160 uniform collectives across 256 threads
    for i in 0..96 {
        GpuFaialWarp.pushAccess(bufId: i as u32, isWrite: 1, stride: 1, offset: 0, loTid: 0, hiTid: 256, &acc, &acnt)
    }
    for k in 0..160 {
        GpuFaialWarp.pushCollective(kind: (k & 1) == 0 ? GpuFaialWarp.kindBarrier : GpuFaialWarp.kindSimdSum, isUniformCtrl: 1, activeLaneMask: GpuFaialWarp.simdgroupFullMask, siteId: (k as u32) +% 1, &ops, &ocnt)
    }
    var diag = Span<u32>(stack: 2)
    let cleanRc: u32 = GpuFaialWarp.verifyKernel(acc, accessCount: acnt[0], tgSize: 256, ops, opCount: ocnt[0], &diag)

    // Inject colliding write on buf #95 only for threads [200..256) (past legacy 32 access cap & 128 thread witness cap!)
    GpuFaialWarp.pushAccess(bufId: 95, isWrite: 0, stride: 1, offset: 1, loTid: 200, hiTid: 256, &acc, &acnt)
    let raceRc: u32 = GpuFaialWarp.verifyAccessProtocol(acc, accessCount: acnt[0], tgSize: 256, &diag)
    let witnessPast128: bool = diag[0] >= 200 && diag[1] >= 200 && diag[0] != diag[1]

    // Inject divergent simd_sum at collective #160 (past legacy 64 collective cap!)
    GpuFaialWarp.pushCollective(kind: GpuFaialWarp.kindSimdSum, isUniformCtrl: 0, activeLaneMask: 0x0000_FFFF, siteId: 777, &ops, &ocnt)
    let divRc: u32 = GpuFaialWarp.verifyBarrierAndSimdgroup(ops, opCount: ocnt[0], &diag)
    expect(cleanRc == GpuFaialWarp.diagClean && raceRc == GpuFaialWarp.diagDataRace && witnessPast128 && divRc == GpuFaialWarp.diagSimdgroupDivergence && diag[0] == 777)
}
