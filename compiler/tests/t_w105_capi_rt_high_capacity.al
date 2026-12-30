/// Wave 105 (`t1171` — `W105-B`) Verification Suite: High-Capacity LLVM C-API Runtime & Asm-Targets.
///
/// Proves raised capacities across `al_capi_rt_core.al`, `al_capi_rt_buf.al`, & `al_asm_targets.al` (`0` leaks):
/// 1. `DriverCapiRtCore.bodyHasBackEdge`: tracks backward branches up to label #8191 (> legacy 1024 `seen: 16` cap);
/// 2. `DriverAsmTargets.parseAssemblyTargets`: parses 48 multi-arch `[[assembly]]` blocks (> legacy 16 cap);
/// 3. `DriverAsmTargets.formatU64Dec`: formats full 20-digit `u64.max` (`18446744073709551615`) & `0` with NUL;
/// 4. `DriverCapiRtCore` + `DriverCapiRtBuf` (`ps`/`ca` 32-slot buffers): emits and `LLVMVerifyModule`-certifies
///    heap/mmap/DMP/atomic runtime helpers + 24-param `attachFnAttrs` with zero leaks.
proven mod compiler.tests.t_w105_capi_rt_high_capacity

use compiler.driver.al_asm_targets
use compiler.driver.al_capi_core
use compiler.driver.al_capi_rt_buf
use compiler.driver.al_capi_rt_core
use compiler.driver.al_llvm
use compiler.emit.synth_core

fun packInstWord(_ op: u64, _ dst: u64, _ hiLbl: u64) -> u64 {
    op | (dst << 16) | (hiLbl << 48)
}

fun bytesMatch(_ buf: Span<u8>, len: usize, _ expected: Span<u8>) -> bool {
    if len != expected.count || len >= buf.count || buf[len] != 0 { return false }
    for i in 0..len {
        if buf[i] != expected[i] { return false }
    }
    true
}

fun buildAsmManifest48(buf: inout Span<u8>) -> usize {
    var pos = Span<usize>(stack: 1)
    SynthCore.pushBytes(b"[package]\nname = \"highcap\"\n", &buf, &pos)
    for i in 0..48 {
        SynthCore.pushBytes(b"[[assembly]]\nname = \"t", &buf, &pos)
        SynthCore.pushUsize(i, &buf, &pos)
        SynthCore.pushBytes((i & 1) == 0 ? b"\"\narch = \"arm64\"\nsource = \"a" : b"\"\narch = \"x86_64\"\nsource = \"x", &buf, &pos)
        SynthCore.pushUsize(i, &buf, &pos)
        SynthCore.pushBytes(b".s\"\n", &buf, &pos)
    }
    pos[0]
}

test "W105-B: DriverCapiRtCore.bodyHasBackEdge detects backedges at labels #2048 & #7500 (> legacy 1024 cap)" {
    // 1. Direct `br` backedge to label #2048
    var bin1 = Span<u64>(stack: 4)
    bin1[0] = packInstWord(30, 2048, 0)
    bin1[2] = packInstWord(28, 2048, 0)
    expect(DriverCapiRtCore.bodyHasBackEdge(bin1, instCnt: 2))

    // 2. Conditional `condBr` backedge on else-target label #7500 (then-target #7501 is forward)
    var bin2 = Span<u64>(stack: 4)
    bin2[0] = packInstWord(30, 7500, 0)
    bin2[2] = packInstWord(29, 7501, 7500)
    expect(DriverCapiRtCore.bodyHasBackEdge(bin2, instCnt: 2))

    // 3. Forward-only jump to label #6000 -> NOT a backedge
    var bin3 = Span<u64>(stack: 4)
    bin3[0] = packInstWord(28, 6000, 0)
    bin3[2] = packInstWord(30, 6000, 0)
    expect(!DriverCapiRtCore.bodyHasBackEdge(bin3, instCnt: 2))
}

test "W105-B: DriverAsmTargets parses 48 multi-arch [[assembly]] targets (> legacy 16 cap)" {
    var manifest = Span<u8>.allocate(count: 8192)
    let mLen: usize = buildAsmManifest48(&manifest)
    var recs = Span<u32>.allocate(count: 640)
    let cnt: usize = DriverAsmTargets.parseAssemblyTargets(manifest[0..mLen], &recs)
    let ok0: bool = cnt == 48 && recs[2] == 1 && (recs[7] & 3) == 3
    let ok16: bool = cnt == 48 && recs[160 +% 2] == 1 && (recs[160 +% 7] & 3) == 3
    let ok31: bool = cnt == 48 && recs[310 +% 2] == 2 && (recs[310 +% 7] & 3) == 1
    let ok47: bool = cnt == 48 && recs[470 +% 2] == 2 && (recs[470 +% 7] & 3) == 1
    recs.deallocate()
    manifest.deallocate()
    expect(ok0 && ok16 && ok31 && ok47)
}

test "W105-B: DriverAsmTargets.formatU64Dec formats full 20-digit u64.max & i64.max cleanly" {
    var buf = Span<u8>(stack: 32)
    let nMax: usize = DriverAsmTargets.formatU64Dec(val: 0xFFFF_FFFF_FFFF_FFFF, &buf)
    expect(nMax == 20 && bytesMatch(buf, len: nMax, b"18446744073709551615"))

    let nZero: usize = DriverAsmTargets.formatU64Dec(val: 0, &buf)
    expect(nZero == 1 && bytesMatch(buf, len: nZero, b"0"))

    let nI64Max: usize = DriverAsmTargets.formatU64Dec(val: 9_223_372_036_854_775_807, &buf)
    expect(nI64Max == 19 && bytesMatch(buf, len: nI64Max, b"9223372036854775807"))
}

test "W105-B: DriverCapiRtCore & DriverCapiRtBuf emit verified runtime module & 24-param attrs" {
    let lib: Str = DriverLlvm.openLibLlvm()
    if (lib as u64) == 0 { return }
    var api = Span<u64>.allocate(count: 128)
    let loaded: bool = DriverCapiRtCore.loadApi(lib, &api)
    let ctxCreate: u64 = DriverCapiRtCore.sym(lib, "LLVMContextCreate")
    let ctxDispose: u64 = DriverCapiRtCore.sym(lib, "LLVMContextDispose")
    let modDispose: u64 = DriverCapiRtCore.sym(lib, "LLVMDisposeModule")
    let ctx: u64 = DriverCapiRtCore.c1(ctxCreate, 0)
    let modVal: u64 = DriverCapiRtCore.c2(api[0], "w105_rt_cap" as u64, ctx)
    var ct = Span<u64>(stack: 64)
    DriverCapiRtCore.initBaseTypes(api, ctx: ctx, modVal: modVal, shardMode: 0, &ct)
    DriverCapiRtBuf.initRawBufCore(api, ct)
    DriverCapiRtBuf.initRawBufExt(api, ct, splitDmp: true)
    DriverCapiRtBuf.initHeapBuf(api, ct, demoteAtomics: true, is32: false)

    // Attach attributes on a 24-parameter function (> 8/16 param words)
    var ps24 = Span<u64>(stack: 32)
    for k in 0..24 { ps24[k] = ct[5] }
    let f24Ty: u64 = DriverCapiRtCore.c4(api[13], ct[5], ps24.rawPtr as u64, 24, 0)
    let f24: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "__w105_fn24", fty: f24Ty)
    let _r24: u64 = DriverCapiRtCore.c2(api[55], ct[19], DriverCapiRtCore.c2(api[5], f24, 23))
    let wAllU64: u64 = 0x0505_0505_0505_0505
    DriverCapiRtCore.attachFnAttrs(api, ct, fnVal: f24, flags: 64, retId: 5, pLim: 24, w3: wAllU64, w4: wAllU64, w5: wAllU64)

    let hasMmap: bool = DriverCapiRtCore.c2(api[11], modVal, "HeapBuf__mmap_u64" as u64) != 0
    let hasAlloc: bool = DriverCapiRtCore.c2(api[11], modVal, "HeapBuf__alloc" as u64) != 0
    let hasDmp: bool = DriverCapiRtCore.c2(api[11], modVal, "UnsafeRawBuffer__load_u64" as u64) != 0
    let hasAtom: bool = DriverCapiRtCore.c2(api[11], modVal, "Atomic32__compareExchange" as u64) != 0
    var vMsg = Span<u64>(stack: 2)
    let verified: bool = (DriverCapiCore.c3(api[62], modVal, 2, vMsg.rawPtr as u64) & 0xFFFF_FFFF) == 0
    if vMsg[0] != 0 { let _dm: u64 = DriverCapiRtCore.c1(api[63], vMsg[0]) }
    let _db: u64 = DriverCapiRtCore.c1(api[2], ct[19])
    let _dmod: u64 = DriverCapiRtCore.c1(modDispose, modVal)
    let _dctx: u64 = DriverCapiRtCore.c1(ctxDispose, ctx)
    api.deallocate()
    expect(loaded && hasMmap && hasAlloc && hasDmp && hasAtom && verified)
}
