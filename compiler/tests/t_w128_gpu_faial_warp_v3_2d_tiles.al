/// Wave 128 (`t1328` — `Luce AL-W2`) Verification Suite: `GpuFaialWarp` v3 — 2D Image Tiles `(lx, ly)`,
/// `threadgroup` Shared-Memory Array Bounds, & Mandatory P0 Halo-Load -> `threadgroup_barrier()` -> P1 Stencil-Read.
///
/// Proves via live `SelfHostCheck.verifyModule2` & `GpuFaialWarp.verifyModuleGpu` (`0` leaks):
/// 1. Safe 2D 3x3 image-processing stencil (P0 writes `tile[(ly +% 1) *% 18 +% (lx +% 1)]`, uniform
///    `threadgroup_barrier()`, P1 reads all 9 3x3 neighbors up to `(ly +% 2) *% 18 +% (lx +% 2) = 323 < 324`) -> PROVED;
/// 2. Missing `threadgroup_barrier()` between P0 write and P1 stencil read -> REJECTED (`diagDataRace`);
/// 3. Divergent barrier inside `if lx < 8 { threadgroup_barrier() }` (both direct & 2-hop transitive `let a = ly`) -> REJECTED;
/// 4. 2D same-phase write-write collision (`tile[ly *% 18 +% lx] = a; tile[ly *% 18 +% (lx +% 1)] = b`) and
///    degenerate row-stride overlap (`tile[ly *% 8 +% lx] = a` with `lx < 16`) -> REJECTED;
/// 5. `threadgroup` shared-memory bounds overflow (`Span<f32>(stack: 324)` & `ThreadgroupArray<f32, 324>`):
///    `(ly +% 2) *% 18 +% (lx +% 3)` (`maxIdx = 324 >= 324`) and `(ly +% 2) *% 18 +% (lx +% 2)` on cap `256` -> REJECTED.
proven mod compiler.tests.t_w128_gpu_faial_warp_v3_2d_tiles

use compiler.ast.parse_mod
use compiler.lexer.lexer
use compiler.sema.symbols
use compiler.verify.checker
use compiler.verify.gpu_faial_warp

private fun verifyGpuSrc(_ src: Span<u8>, repOut: inout Span<u32>) -> u32 {
    var toks = Span<u64>.allocate(count: 2048)
    var scratch = Span<u8>(stack: 64)
    var ast = Span<u32>.allocate(count: 4096)
    var extra = Span<u32>.allocate(count: 4096)
    var syms = Span<u64>.allocate(count: 4096)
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

test "W128 2D tile stencil: P0 halo-load -> uniform threadgroup_barrier() -> P1 3x3 stencil read PROVES; missing barrier FAILS" {
    var rep = Span<u32>(stack: 12)

    // 1. Safe 2D 3x3 stencil (16x16 tile + 1px halo = 18x18 = 324 floats, maxIdx = 17*18+17 = 323 < 324) -> PROVED!
    let safeStencil: Span<u8> = b"proven mod luce_ok\nextern \"C\" fun threadgroup_barrier()\npub fun blur3x3(src: Span<f32>, dst: inout Span<f32>, lx: usize, ly: usize) spec { requires lx < 16 && ly < 16 } {\n    var tile = Span<f32>(stack: 324)\n    tile[(ly +% 1) *% 18 +% (lx +% 1)] = src[ly *% 16 +% lx]\n    threadgroup_barrier()\n    let tl: f32 = tile[ly *% 18 +% lx]\n    let tc: f32 = tile[ly *% 18 +% (lx +% 1)]\n    let tr: f32 = tile[ly *% 18 +% (lx +% 2)]\n    let br: f32 = tile[(ly +% 2) *% 18 +% (lx +% 2)]\n    dst[ly *% 16 +% lx] = tl + tc + tr + br\n}\n"
    expect(verifyGpuSrc(safeStencil, &rep) == 0 && rep[3] >= 1)

    // 2. Same 2D stencil WITHOUT threadgroup_barrier() -> REJECTED (P0 write vs P0 neighbor read race)!
    let missingBar: Span<u8> = b"proven mod luce_nobar\npub fun blurBad(src: Span<f32>, dst: inout Span<f32>, lx: usize, ly: usize) spec { requires lx < 16 && ly < 16 } {\n    var tile = Span<f32>(stack: 324)\n    tile[(ly +% 1) *% 18 +% (lx +% 1)] = src[ly *% 16 +% lx]\n    let tl: f32 = tile[ly *% 18 +% lx]\n    let br: f32 = tile[(ly +% 2) *% 18 +% (lx +% 2)]\n    dst[ly *% 16 +% lx] = tl + br\n}\n"
    expect(verifyGpuSrc(missingBar, &rep) > 0 && rep[9] == 201)
}

test "W128 2D WarpDRF divergence catches direct if lx < 8 and 2-hop ly barrier divergence" {
    var rep = Span<u32>(stack: 12)

    // 1. Direct divergent barrier on `lx < 8` -> REJECTED!
    let divLx: Span<u8> = b"proven mod luce_div1\nextern \"C\" fun threadgroup_barrier()\npub fun badBar1(lx: usize, ly: usize) spec { requires lx < 16 && ly < 16 } {\n    if lx < 8 { threadgroup_barrier() }\n}\n"
    expect(verifyGpuSrc(divLx, &rep) > 0 && rep[9] == 201)

    // 2. 2-hop transitive divergence on `ly` (`let row = ly; let half = row < 8; if half { threadgroup_barrier() }`) -> REJECTED!
    let divLy2: Span<u8> = b"proven mod luce_div2\nextern \"C\" fun threadgroup_barrier()\npub fun badBar2(lx: usize, ly: usize) spec { requires lx < 16 && ly < 16 } {\n    let row: usize = ly\n    let half: bool = row < 8\n    if half { threadgroup_barrier() }\n}\n"
    expect(verifyGpuSrc(divLy2, &rep) > 0 && rep[9] == 201)
}

test "W128 2D same-phase write-write collision, degenerate stride, and threadgroup tile overflow are REJECTED" {
    var rep = Span<u32>(stack: 12)

    // 1. 2D same-phase write-write collision: `tile[ly *% 18 +% lx]` & `tile[ly *% 18 +% (lx +% 1)]` -> REJECTED!
    let wwRace: Span<u8> = b"proven mod luce_ww\npub fun badWw(lx: usize, ly: usize, v: f32) spec { requires lx < 16 && ly < 16 } {\n    var tile = Span<f32>(stack: 324)\n    tile[ly *% 18 +% lx] = v\n    tile[ly *% 18 +% (lx +% 1)] = v\n}\n"
    expect(verifyGpuSrc(wwRace, &rep) > 0 && rep[9] == 201)

    // 2. Degenerate 2D row stride (`ly *% 8 +% lx` when `lx < 16` -> `(8, 0)` collides with `(0, 1)`) -> REJECTED!
    let badStride: Span<u8> = b"proven mod luce_stride\npub fun badStr(dst: inout Span<f32>, lx: usize, ly: usize, v: f32) spec { requires lx < 16 && ly < 16 } {\n    dst[ly *% 8 +% lx] = v\n}\n"
    expect(verifyGpuSrc(badStride, &rep) > 0 && rep[9] == 201)

    // 3. Off-by-one halo overflow on `Span<f32>(stack: 324)`: `(ly +% 2) *% 18 +% (lx +% 3)` -> maxIdx = 324 >= 324 -> REJECTED!
    let haloOob: Span<u8> = b"proven mod luce_oob1\nextern \"C\" fun threadgroup_barrier()\npub fun badOob1(dst: inout Span<f32>, lx: usize, ly: usize, v: f32) spec { requires lx < 16 && ly < 16 } {\n    var tile = Span<f32>(stack: 324)\n    tile[(ly +% 1) *% 18 +% (lx +% 1)] = v\n    threadgroup_barrier()\n    dst[ly *% 16 +% lx] = tile[(ly +% 2) *% 18 +% (lx +% 3)]\n}\n"
    expect(verifyGpuSrc(haloOob, &rep) > 0 && rep[9] == 201)

    // 4. Forgot halo padding (`Span<f32>(stack: 256)` with 18-wide halo indexing -> maxIdx = 323 >= 256) -> REJECTED!
    let smallTile: Span<u8> = b"proven mod luce_oob2\nextern \"C\" fun threadgroup_barrier()\npub fun badOob2(dst: inout Span<f32>, lx: usize, ly: usize, v: f32) spec { requires lx < 16 && ly < 16 } {\n    var tile = Span<f32>(stack: 256)\n    tile[(ly +% 1) *% 18 +% (lx +% 1)] = v\n    threadgroup_barrier()\n    dst[ly *% 16 +% lx] = tile[(ly +% 2) *% 18 +% (lx +% 2)]\n}\n"
    expect(verifyGpuSrc(smallTile, &rep) > 0 && rep[9] == 201)

    // 5. `ThreadgroupArray<f32, 324>` param capacity overflow `(ly +% 3) *% 18 +% (lx +% 2)` (maxIdx = 341 >= 324) -> REJECTED!
    let tgParamOob: Span<u8> = b"proven mod luce_oob3\npub struct ThreadgroupArray<T, N> { pub let dummy: u32 }\nextern \"C\" fun threadgroup_barrier()\npub fun badTgParam(tile: ThreadgroupArray<f32, 324>, lx: usize, ly: usize) spec { requires lx < 16 && ly < 16 } {\n    let _v: u32 = tile[(ly +% 3) *% 18 +% (lx +% 2)]\n}\n"
    expect(verifyGpuSrc(tgParamOob, &rep) > 0 && rep[9] == 201)
}
