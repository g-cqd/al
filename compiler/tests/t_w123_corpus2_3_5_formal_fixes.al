/// Wave 123 (`t1281`+`t1282` — `W123-C`) Verification Suite: Corpus 2/3/5 Surgical Formal Verifier Fixes.
///
/// Proves all 5 exact ground-truth corpus reproducers are closed with zero false positives and `0` leaks:
/// 1. `GpuFaialWarp`: `thread_id`, `localId`, `local_id`, `global_id`, `lane_id` recognized for WarpDRF & affine MAP;
/// 2. `ProtocolAxiomVerifier`: collects constants from axiom `where` guard & predicate body (`a != 100000019` refuted!);
/// 3. `SimdEquiv`: exact 64-bit constant pool closes 16-bit XOR-fold collision (`x +% 65537` vs `x +% 4294967297` rejected);
/// 4. `LratChecker`: rejects `tag == 0` (`[0, 0, 1, 2, 0]`, tautology `tag == 0`) and active-CID overwrite (`offsets[cid] != 0`);
/// 5. `Octagon.solve`: Miné integer odd-parity contradiction catches `2*x0 == 1` & `2*x0 == -1` UNSAT over Z (`2*x0 == 2` SAT).
proven mod compiler.tests.t_w123_corpus2_3_5_formal_fixes

use al.std.formal.lrat
use al.std.formal.octagon
use compiler.ast.parse_mod
use compiler.lexer.lexer
use compiler.verify.gpu_faial_warp
use compiler.verify.protocol_axioms
use compiler.verify.simd_equiv

fun runVerifier(_ src: Span<u8>, kind: u32, deep: bool, repOut: inout Span<u32>) -> u32 {
    var toks = Span<u64>.allocate(count: 1024)
    var scratch = Span<u8>(stack: 64)
    var ast = Span<u32>.allocate(count: 2048)
    var extra = Span<u32>.allocate(count: 2048)
    var st = Span<u32>(stack: 16)
    defer { toks.deallocate() }
    defer { ast.deallocate() }
    defer { extra.deallocate() }
    let tn: usize = lexTokenize(src, &toks, &scratch)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    if root == 0 || st[3] != 0 { return 999 }
    for i in 0..12 { repOut[i] = 0 }
    repOut[5] = 2
    if kind == 1 { return GpuFaialWarp.verifyModuleGpu(src, toks[0..tn], ast, extra, moduleRoot: root, forceMetalAir: true, &repOut) }
    if kind == 2 { return ProtocolAxiomVerifier.verifyModuleAxioms(src, toks[0..tn], ast, extra, moduleRoot: root, &repOut) }
    SimdEquiv.verifyModuleEquiv(src, toks[0..tn], ast, extra, moduleRoot: root, deepMode: deep, &repOut)
}

test "W123-C Bug 1: GpuFaialWarp recognizes thread_id, localId, local_id, global_id, & lane_id aliases" {
    var rep = Span<u32>(stack: 12)

    let bThreadId: Span<u8> = b"proven mod g1\nextern \"C\" fun threadgroup_barrier()\npub fun k(thread_id: usize) {\n    if thread_id < 16 { threadgroup_barrier() }\n}\n"
    let bLocalId: Span<u8> = b"proven mod g2\nextern \"C\" fun threadgroup_barrier()\npub fun k(localId: usize) {\n    let f: bool = localId < 8\n    if f { threadgroup_barrier() }\n}\n"
    let bLocalSnake: Span<u8> = b"proven mod g3\nextern \"C\" fun simd_sum(_ x: u32) -> u32\npub fun k(local_id: usize) {\n    if local_id < 4 { let _s: u32 = simd_sum(1) }\n}\n"
    let bGlobalSnake: Span<u8> = b"proven mod g4\nextern \"C\" fun threadgroup_barrier()\npub fun k(global_id: usize) {\n    if global_id < 16 { threadgroup_barrier() }\n}\n"
    let bLaneSnake: Span<u8> = b"proven mod g5\nextern \"C\" fun simd_sum(_ x: u32) -> u32\npub fun k(lane_id: usize) {\n    if lane_id < 16 { let _s: u32 = simd_sum(1) }\n}\n"
    let okLocalSnake: Span<u8> = b"proven mod g6\nextern \"C\" fun threadgroup_barrier()\npub fun k(buf: inout Span<u32>, local_id: usize) {\n    if local_id < buf.count { buf[local_id] = 1 }\n    threadgroup_barrier()\n}\n"

    expect(runVerifier(bThreadId, kind: 1, deep: false, &rep) > 0 && rep[9] == 201)
    expect(runVerifier(bLocalId, kind: 1, deep: false, &rep) > 0 && rep[9] == 201)
    expect(runVerifier(bLocalSnake, kind: 1, deep: false, &rep) > 0 && rep[9] == 201)
    expect(runVerifier(bGlobalSnake, kind: 1, deep: false, &rep) > 0 && rep[9] == 201)
    expect(runVerifier(bLaneSnake, kind: 1, deep: false, &rep) > 0 && rep[9] == 201)
    expect(runVerifier(okLocalSnake, kind: 1, deep: false, &rep) == 0 && rep[3] >= 1)
}

test "W123-C Bug 2: ProtocolAxiomVerifier collects axiom guard & body literal needles (a != 100000019 refuted)" {
    var rep = Span<u32>(stack: 12)

    let badNeedle: Span<u8> = b"proven mod ax_needle\npub protocol NeedleP {\n    axiom noNeedle(a: u64) {\n        a != 100000019\n    }\n}\npub struct S: NeedleP { pub let x: u64 }\n"
    let badWhere: Span<u8> = b"proven mod ax_where\npub protocol GuardNeedleP {\n    axiom whereNeedle(a: u64) where a == 987654321 {\n        a == 0\n    }\n}\npub struct S: GuardNeedleP { pub let x: u64 }\n"
    let okLaw: Span<u8> = b"proven mod ax_ok\npub protocol GoodP {\n    axiom xorInv(a: u64) {\n        ((a ^ 100000019) ^ 100000019) == a\n    }\n}\npub struct S: GoodP { pub let x: u64 }\n"

    expect(runVerifier(badNeedle, kind: 2, deep: false, &rep) > 0)
    expect(runVerifier(badWhere, kind: 2, deep: false, &rep) > 0)
    expect(runVerifier(okLaw, kind: 2, deep: false, &rep) == 0 && rep[4] >= 1)
}

test "W123-C Bug 3: SimdEquiv exact 64-bit const pool rejects 65537 vs 4294967297 (no 16-bit fold collision)" {
    var rep = Span<u32>(stack: 12)

    // 65537 = 0x0001_0001 and 4294967297 = 0x1_0000_0001 formerly XOR-folded to identical 16-bit hashes!
    let badEq: Span<u8> = b"proven mod se_bad\npub fun sc(_ x: u64) -> u64 { x +% 65537 }\npub fun sm(_ x: u64) -> u64 spec { equiv(sc) } { x +% 4294967297 }\n"
    let badIsa: Span<u8> = b"proven mod se_isa\npub @target(scalar) fun addK(_ x: u64) -> u64 { x +% 65537 }\npub @target(neon) fun addK(_ x: u64) -> u64 { x +% 4294967297 }\n"
    let okBig: Span<u8> = b"proven mod se_ok\npub fun sc(_ x: u64) -> u64 { x +% 4294967297 }\npub fun sm(_ x: u64) -> u64 spec { equiv(sc) } { 4294967297 +% x }\n"
    let okMax: Span<u8> = b"proven mod se_max\npub fun sc(_ x: u64) -> u64 { x ^ 0xFFFF_FFFF_FFFF_FFFF }\npub fun sm(_ x: u64) -> u64 spec { equiv(sc) } { 0xFFFF_FFFF_FFFF_FFFF ^ x }\n"

    expect(runVerifier(badEq, kind: 3, deep: false, &rep) > 0 && rep[9] == 201)
    expect(runVerifier(badEq, kind: 3, deep: true, &rep) > 0 && rep[9] == 201)
    expect(runVerifier(badIsa, kind: 3, deep: false, &rep) > 0 && rep[9] == 201)
    expect(runVerifier(okBig, kind: 3, deep: false, &rep) == 0 && rep[3] >= 1)
    expect(runVerifier(okMax, kind: 3, deep: true, &rep) == 0 && rep[3] >= 1)
}

test "W123-C Bug 4: LratChecker rejects tag==0 (empty & tautology) and active-CID overwrite" {
    // 1. Empty clause with invalid tag == 0: `[0, 0, 1, 2, 0]` -> MUST REJECT!
    var c1: Span<u32> = [2, 0, 3, 0, 0, 0]
    var o1: Span<u32> = [0, 0, 0, 0]
    expect(!LratChecker.verifyUnsat(&c1, origCnfLen: 4, &o1, [0, 0, 1, 2, 0], proofLen: 5, numVars: 1))

    // 2. Tautology step with invalid tag == 0 -> MUST REJECT!
    var c2: Span<u32> = [2, 0, 3, 0, 0, 0, 0, 0]
    var o2: Span<u32> = [0, 0, 0, 0, 0]
    expect(!LratChecker.verifyUnsat(&c2, origCnfLen: 4, &o2, [0, 2, 3, 0, 0, 3, 0, 1, 2, 0], proofLen: 10, numVars: 1))

    // 3. Overwriting active CID 1 (both non-empty & empty derivation) -> MUST REJECT!
    var c3: Span<u32> = [2, 4, 0, 3, 4, 0, 2, 5, 0, 3, 5, 0, 0, 0, 0, 0, 0, 0]
    var o3: Span<u32> = [0, 0, 0, 0, 0, 0, 0]
    expect(!LratChecker.verifyUnsat(&c3, origCnfLen: 12, &o3, [1, 4, 0, 1, 2, 0, 5, 0, 1, 3, 4, 0], proofLen: 12, numVars: 2))
    var c4: Span<u32> = [2, 0, 3, 0, 0, 0]
    var o4: Span<u32> = [0, 0, 0, 0]
    expect(!LratChecker.verifyUnsat(&c4, origCnfLen: 4, &o4, [1, 0, 1, 2, 0], proofLen: 5, numVars: 1))

    // 4. Valid fresh CID 3 -> ACCEPTED!
    var c5: Span<u32> = [2, 0, 3, 0, 0, 0]
    var o5: Span<u32> = [0, 0, 0, 0]
    expect(LratChecker.verifyUnsat(&c5, origCnfLen: 4, &o5, [3, 0, 1, 2, 0], proofLen: 5, numVars: 1))
}

test "W123-C Bug 5: Octagon.solve detects Mine integer odd-parity UNSAT (2*x0 == 1 & 2*x0 == -1; 2*x0 == 2 SAT)" {
    var dist = Span<i64>(stack: 16)
    var pred = Span<u32>(stack: 16)
    var meta = Span<u32>(stack: 4)

    // 1. 2*x0 == 1 via x0 + x1 <= 1, x0 + x1 >= 1, x0 == x1 -> SAT over R, UNSAT over Z (1)!
    var s1 = Span<u32>(stack: 32)
    var d1 = Span<u32>(stack: 32)
    var w1 = Span<i64>(stack: 32)
    var ec1: Span<usize> = [0]
    expect(Octagon.addSumLe(u: 0, v: 1, bound: 1, &s1, &d1, &w1, &ec1))
    expect(Octagon.addSumGe(u: 0, v: 1, lo: 1, &s1, &d1, &w1, &ec1))
    expect(Octagon.addDiffLe(v: 0, u: 1, c: 0, &s1, &d1, &w1, &ec1))
    expect(Octagon.addDiffLe(v: 1, u: 0, c: 0, &s1, &d1, &w1, &ec1))
    expect(Octagon.solve(numVars: 2, edgeCount: ec1[0], s1, d1, w1, &dist, &pred, &meta) == 1)

    // 2. 2*x0 == -1 -> UNSAT over Z (1)!
    var s2 = Span<u32>(stack: 32)
    var d2 = Span<u32>(stack: 32)
    var w2 = Span<i64>(stack: 32)
    var ec2: Span<usize> = [0]
    expect(Octagon.addSumLe(u: 0, v: 1, bound: -1, &s2, &d2, &w2, &ec2))
    expect(Octagon.addSumGe(u: 0, v: 1, lo: -1, &s2, &d2, &w2, &ec2))
    expect(Octagon.addDiffLe(v: 0, u: 1, c: 0, &s2, &d2, &w2, &ec2))
    expect(Octagon.addDiffLe(v: 1, u: 0, c: 0, &s2, &d2, &w2, &ec2))
    expect(Octagon.solve(numVars: 2, edgeCount: ec2[0], s2, d2, w2, &dist, &pred, &meta) == 1)

    // 3. 2*x0 == 2 (x0 = x1 = 1 in Z) -> SAT (0)!
    var s3 = Span<u32>(stack: 32)
    var d3 = Span<u32>(stack: 32)
    var w3 = Span<i64>(stack: 32)
    var ec3: Span<usize> = [0]
    expect(Octagon.addSumLe(u: 0, v: 1, bound: 2, &s3, &d3, &w3, &ec3))
    expect(Octagon.addSumGe(u: 0, v: 1, lo: 2, &s3, &d3, &w3, &ec3))
    expect(Octagon.addDiffLe(v: 0, u: 1, c: 0, &s3, &d3, &w3, &ec3))
    expect(Octagon.addDiffLe(v: 1, u: 0, c: 0, &s3, &d3, &w3, &ec3))
    expect(Octagon.solve(numVars: 2, edgeCount: ec3[0], s3, d3, w3, &dist, &pred, &meta) == 0)
}
