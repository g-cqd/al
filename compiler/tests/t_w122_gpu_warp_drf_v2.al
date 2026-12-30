/// Wave 122 (`t1256` — `W122-B` / `CRT-P1-1`) Verification Suite: `GpuFaialWarp` v2 — Transitive WarpDRF Taint,
/// Barrier-Phase MAP Splitting (`P0, P1, ...`), & Symbolic GCD Disjointness up to `hiTid <= 1024`.
///
/// Proves all 3 `CRT-P1-1` fixes live via `SelfHostCheck.verifyModule2` with `0` leaks (`--sanitize=all --check-leaks`):
/// 1. Probe 4B (Transitive WarpDRF Taint): 1-hop `let flag = tid < 16`, 2-hop `let a = laneId; let b = a < 8`,
///    reassignment taint, divergent `else` branch, & `simd_shuffle_down`/`simd_broadcast` -> REJECTED; uniform `if n > 0` -> PROVED;
/// 2. Barrier-Phase MAP Splitting: `shared[tid] = v; threadgroup_barrier(); let n = shared[tid +% 1]` -> PROVED (`0` errors!),
///    whereas same accesses WITHOUT `threadgroup_barrier()` or with a race in `P2` -> REJECTED;
/// 3. Symbolic GCD Disjointness + `hiTid <= 1024`: `buf[2 *% tid]` vs `buf[2 *% tid +% 1]` -> PROVED,
///    `buf[2 *% tid]` vs `buf[2 *% tid +% 2]` -> REJECTED, and `tgSize == 1024` race at `tid >= 900` caught in O(N).
proven mod compiler.tests.t_w122_gpu_warp_drf_v2

use compiler.ast.parse_mod
use compiler.lexer.lexer
use compiler.sema.symbols
use compiler.verify.checker
use compiler.verify.gpu_faial_warp

fun verifyGpuSrc(_ src: Span<u8>, repOut: inout Span<u32>) -> u32 {
    var toks = Span<u64>.allocate(count: 1024)
    var scratch = Span<u8>(stack: 64)
    var ast = Span<u32>.allocate(count: 2048)
    var extra = Span<u32>.allocate(count: 2048)
    var syms = Span<u64>.allocate(count: 2048)
    var st = Span<u32>(stack: 16)
    var symSt = Span<u32>(stack: 4)
    defer { toks.deallocate() }
    defer { ast.deallocate() }
    defer { extra.deallocate() }
    defer { syms.deallocate() }
    let tn: usize = lexTokenize(src, &toks, &scratch)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    if root == 0 || st[3] != 0 { return 999 }
    let symCnt: u32 = SemaTable.indexModule(src, toks[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
    for i in 0..12 { repOut[i] = 0 }
    repOut[10] = GpuFaialWarp.metalAirFlagBit
    SelfHostCheck.verifyModule2(src, toks[0..tn], ast, extra, syms, symbolCount: symCnt, moduleRoot: root, &repOut)
}

test "W122-B Probe 4B: transitive WarpDRF taint catches 1-hop, 2-hop, reassign & else divergence; uniform passes" {
    var rep = Span<u32>(stack: 12)

    // 1. Probe 4B: 1-hop `let flag = tid < 16; if flag { threadgroup_barrier() }` -> REJECTED!
    let hop1: Span<u8> = b"proven mod g_h1\nextern \"C\" fun threadgroup_barrier()\npub fun k1(tid: usize) {\n    let flag: bool = tid < 16\n    if flag { threadgroup_barrier() }\n}\n"
    expect(verifyGpuSrc(hop1, &rep) > 0 && rep[9] == 201)

    // 2. 2-hop transitive taint: `let a = laneId; let b = a < 8; if b { simd_sum(x) }` -> REJECTED!
    let hop2: Span<u8> = b"proven mod g_h2\nextern \"C\" fun simd_sum(_ x: u32) -> u32\npub fun k2(laneId: usize, x: u32) {\n    let a: usize = laneId\n    let b: bool = a < 8\n    if b { let _s: u32 = simd_sum(x) }\n}\n"
    expect(verifyGpuSrc(hop2, &rep) > 0 && rep[9] == 201)

    // 3. Reassignment taint + `simd_shuffle_down`: `var f = false; f = tid < 16; if f { simd_shuffle_down(...) }` -> REJECTED!
    let reas: Span<u8> = b"proven mod g_ra\nextern \"C\" fun simd_shuffle_down(_ x: u32, _ d: u32) -> u32\npub fun k3(tid: usize) {\n    var f: bool = false\n    f = tid < 16\n    if f { let _v: u32 = simd_shuffle_down(1, 2) }\n}\n"
    expect(verifyGpuSrc(reas, &rep) > 0 && rep[9] == 201)

    // 4. Divergent `else` branch + `simd_broadcast` -> REJECTED!
    let divElse: Span<u8> = b"proven mod g_el\nextern \"C\" fun threadgroup_barrier()\npub fun k4(tid: usize) {\n    let flag: bool = tid < 16\n    if flag { let _a: u32 = 1 } else { threadgroup_barrier() }\n}\n"
    expect(verifyGpuSrc(divElse, &rep) > 0 && rep[9] == 201)

    let divBcast: Span<u8> = b"proven mod g_bc\nextern \"C\" fun simd_broadcast(_ x: u32, _ lane: u32) -> u32\npub fun k5(tid: usize) {\n    let flag: bool = tid < 16\n    if flag { let _v: u32 = simd_broadcast(1, 0) }\n}\n"
    expect(verifyGpuSrc(divBcast, &rep) > 0 && rep[9] == 201)

    // 5. Uniform control flow (`let u = n > 0; if u { threadgroup_barrier(); simd_sum(1) }`) -> PROVED!
    let unifOk: Span<u8> = b"proven mod g_ok\nextern \"C\" fun threadgroup_barrier()\nextern \"C\" fun simd_sum(_ x: u32) -> u32\npub fun kOk(n: usize) {\n    let u: bool = n > 0\n    if u {\n        threadgroup_barrier()\n        let _s: u32 = simd_sum(1)\n    }\n}\n"
    expect(verifyGpuSrc(unifOk, &rep) == 0 && rep[3] >= 1)
}

test "W122-B Barrier-Phase MAP Splitting: barrier-separated reduction passes; unbarriered neighbor read fails" {
    var rep = Span<u32>(stack: 12)

    // 1. Safe reduction: P0 writes shared[tid], uniform threadgroup_barrier(), P1 reads shared[tid +% 1] -> PROVED!
    let safeRed: Span<u8> = b"proven mod g_bp_ok\nextern \"C\" fun threadgroup_barrier()\npub fun reduceOk(shared: inout Span<u32>, tid: usize, v: u32) {\n    if tid +% 1 < shared.count {\n        shared[tid] = v\n    }\n    threadgroup_barrier()\n    if tid +% 1 < shared.count {\n        let _n: u32 = shared[tid +% 1]\n    }\n}\n"
    expect(verifyGpuSrc(safeRed, &rep) == 0 && rep[3] >= 1)

    // 2. Same accesses WITHOUT threadgroup_barrier() (both in P0!) -> REJECTED (data race)!
    let raceNoBar: Span<u8> = b"proven mod g_bp_bad\npub fun reduceBad(shared: inout Span<u32>, tid: usize, v: u32) {\n    if tid +% 1 < shared.count {\n        shared[tid] = v\n        let _n: u32 = shared[tid +% 1]\n    }\n}\n"
    expect(verifyGpuSrc(raceNoBar, &rep) > 0 && rep[9] == 201)

    // 3. Multi-phase P0 -> barrier -> P1 -> barrier -> P2 with a race inside P2 -> REJECTED!
    let raceP2: Span<u8> = b"proven mod g_bp_p2\nextern \"C\" fun threadgroup_barrier()\npub fun reduceP2Bad(shared: inout Span<u32>, tid: usize, v: u32) {\n    if tid +% 1 < shared.count { shared[tid] = v }\n    threadgroup_barrier()\n    if tid +% 1 < shared.count { let _a: u32 = shared[tid +% 1] }\n    threadgroup_barrier()\n    if tid +% 1 < shared.count {\n        shared[tid] = v\n        let _b: u32 = shared[tid +% 1]\n    }\n}\n"
    expect(verifyGpuSrc(raceP2, &rep) > 0 && rep[9] == 201)
}

test "W122-B Symbolic GCD Disjointness & hiTid <= 1024 exact O(N) witness search" {
    var rep = Span<u32>(stack: 12)

    // 1. Live source: buf[2 *% tid] = 1 vs buf[2 *% tid +% 1] (gcd(2,2)=2 does not divide 1) -> PROVED!
    let gcdOk: Span<u8> = b"proven mod g_gcd_ok\npub fun strideOk(buf: inout Span<u32>, tid: usize) {\n    if 2 *% tid +% 1 < buf.count {\n        buf[2 *% tid] = 1\n        let _r: u32 = buf[2 *% tid +% 1]\n    }\n}\n"
    expect(verifyGpuSrc(gcdOk, &rep) == 0 && rep[3] >= 1)

    // 2. Live source: buf[2 *% tid] = 1 vs buf[2 *% tid +% 2] (gcd(2,2)=2 divides 2 -> collides!) -> REJECTED!
    let gcdBad: Span<u8> = b"proven mod g_gcd_bad\npub fun strideBad(buf: inout Span<u32>, tid: usize) {\n    if 2 *% tid +% 2 < buf.count {\n        buf[2 *% tid] = 1\n        let _r: u32 = buf[2 *% tid +% 2]\n    }\n}\n"
    expect(verifyGpuSrc(gcdBad, &rep) > 0 && rep[9] == 201)

    // 3. Direct symbolic GCD + 1024-thread witness test (tid >= 900 collision caught in O(N)!)
    expect(GpuFaialWarp.maxThreadgroupSize == 1024)
    expect(GpuFaialWarp.gcdU32(4, 6) == 2 && GpuFaialWarp.affineGcdDisjoint(s1: 4, o1: 0, s2: 6, o2: 1) && !GpuFaialWarp.affineGcdDisjoint(s1: 4, o1: 0, s2: 6, o2: 2))
    var acc = Span<u32>(stack: 24)
    var acnt = Span<usize>(stack: 1)
    var diag = Span<u32>(stack: 2)
    GpuFaialWarp.pushAccess(bufId: 7, isWrite: 1, stride: 4, offset: 0, loTid: 0, hiTid: 1024, &acc, &acnt)
    GpuFaialWarp.pushAccess(bufId: 7, isWrite: 0, stride: 6, offset: 1, loTid: 0, hiTid: 1024, &acc, &acnt)
    expect(GpuFaialWarp.verifyAccessProtocol(acc, accessCount: acnt[0], tgSize: 1024, &diag) == GpuFaialWarp.diagClean)

    // Inject race only for threads [900..1024) (> legacy 512 witness cap!)
    acnt[0] = 0
    GpuFaialWarp.pushAccess(bufId: 9, isWrite: 1, stride: 1, offset: 0, loTid: 900, hiTid: 1024, &acc, &acnt)
    GpuFaialWarp.pushAccess(bufId: 9, isWrite: 0, stride: 1, offset: 1, loTid: 900, hiTid: 1024, &acc, &acnt)
    let rc1024: u32 = GpuFaialWarp.verifyAccessProtocol(acc, accessCount: acnt[0], tgSize: 1024, &diag)
    expect(rc1024 == GpuFaialWarp.diagDataRace && diag[0] >= 900 && diag[1] >= 900 && diag[0] != diag[1])
}
