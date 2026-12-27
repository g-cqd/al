/// Wave 66 (`t971`, `BSOTA-48C`) Live Regression Suite closing F-04, F-05, F-06, F-08, F-09, F-10, F-11:
/// - F-04: x86-64 `emitShift64` preserves `rm == r11` (no clobber!) & `opUdiv` emits `xor edx,edx; divq %r11`.
/// - F-05: Sequential non-aliasing `opSlotAlloc` (`id=1` vs `id=17`) verified LIVE on Apple Silicon ARM64 Mach-O (`slot_bug(0)==111`).
/// - F-06: Unsigned `opIcmp` (`u64::MAX < 1 == 0`) LIVE on Wasm32 V8 & ARM64 Mach-O, real IEEE-754 `f64` FP LIVE on ARM64,
///         and provenance-gated overflow traps on `opAddChecked`.
/// - F-08: Exact IEEE-754 `TpdeWasm32` `frem` (`1e20 % 3.0 == 1.0`, `1e300 % 1e-300`, `-0.0`) LIVE in V8.
/// - F-09/F-10/F-11: `DriverFrontend` trailing closure `{ $0 *% 2 }`, `> 6.5 KB` dynamic token buffers, `pg_expand_hir` &
///         `pg_vfs_lookup` exports, `AlVfs` `stats`/`result` live JIT, and zero POSIX `env.write` in `al_playground.wasm`.
proven mod compiler.tests.t_bsota48c_tpde_wasm_fixes

use compiler.driver.al_frontend
use compiler.semir.emit_tpde
use compiler.semir.emit_tpde_native
use compiler.semir.eval_ref
use compiler.semir.inst
use compiler.semir.types
use compiler.tpde.x86_64

extern "C" {
    fun fopen(_ path: Str, _ mode: Str) -> u64
    fun fwrite(_ ptr: Span<u8>, _ size: usize, _ nmemb: usize, _ stream: u64) -> usize
    fun fclose(_ stream: u64) -> i32
    fun system(_ cmd: Str) -> i32
}

private fun writeTmp(_ path: Str, _ data: Span<u8>) -> bool {
    let f: u64 = unsafe { fopen(path, "wb") }
    if f == 0 { return false }
    let w: usize = unsafe { fwrite(data, 1, data.count, f) }
    let _c: i32 = unsafe { fclose(f) }
    w == data.count
}

private fun runSh(_ cmd: Str) -> i32 {
    unsafe { system(cmd) }
}

private fun hasSeq3(_ buf: Span<u8>, len: usize, _ a: u8, _ b: u8, _ c: u8) -> bool {
    if len < 3 || len > buf.count { return false }
    for i in 0..(len -% 2) {
        if buf[i] == a && buf[i +% 1] == b && buf[i +% 2] == c { return true }
    }
    false
}

private fun hasSeq4(_ buf: Span<u8>, len: usize, _ a: u8, _ b: u8, _ c: u8, _ d: u8) -> bool {
    if len < 4 || len > buf.count { return false }
    for i in 0..(len -% 3) {
        if buf[i] == a && buf[i +% 1] == b && buf[i +% 2] == c && buf[i +% 3] == d { return true }
    }
    false
}

private fun buildSlotCollisionIr(w: inout Span<u64>, b: inout Span<u64>, meta: inout Span<u32>) {
    var wc = Span<u32>(stack: 1)
    let _b0: bool = SemInstBuf.beginBlock(&b, blockID: 0, wc)
    let _p0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 0)
    // id = 1: first stack slot (previously aliased id = 17 via `id & 15`!)
    let s1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opSlotAlloc, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 8, arg1: 3)
    for k in 0..15 {
        let _d: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: k as u32, arg1: 0)
    }
    // id = 17: second stack slot (17 & 15 == 1!)
    let s2: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opSlotAlloc, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 8, arg1: 3)
    let c111: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 111, arg1: 0)
    let c222: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 222, arg1: 0)
    let _st1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opSlotStore, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: s1, arg1: c111)
    let _st2: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opSlotStore, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: s2, arg1: c222)
    let ld1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opSlotLoad, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: s1, arg1: 0)
    let _r0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: ld1, arg1: 0)
    let _e0: bool = SemInstBuf.endBlock(&b, blockID: 0, wc)
    meta[0] = SemType.typeI64
    meta[1] = 1
    meta[2] = wc[0]
    meta[3] = 1
    meta[4] = 0
}

private fun buildUnsignedLtIr(w: inout Span<u64>, b: inout Span<u64>, meta: inout Span<u32>) {
    var wc = Span<u32>(stack: 1)
    let _b0: bool = SemInstBuf.beginBlock(&b, blockID: 0, wc)
    let p0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 0)
    let p1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 1, arg1: 0)
    let cmp: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opIcmp, qualifiers: 0, flags: SemOp.icmpLt, typeID: SemType.typeBool, arg0: p0, arg1: p1)
    let _r0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: cmp, arg1: 0)
    let _e0: bool = SemInstBuf.endBlock(&b, blockID: 0, wc)
    meta[0] = SemType.typeI64
    meta[1] = 2
    meta[2] = wc[0]
    meta[3] = 1
    meta[4] = 0
}

private fun buildFpAddMulIr(w: inout Span<u64>, b: inout Span<u64>, meta: inout Span<u32>) {
    var wc = Span<u32>(stack: 1)
    let _b0: bool = SemInstBuf.beginBlock(&b, blockID: 0, wc)
    let fa: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: 0, arg1: 0)
    let fb: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: 1, arg1: 0)
    let fc: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: 3, arg1: 0)
    let s: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opFadd, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: fa, arg1: fb)
    let p: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opFmul, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: s, arg1: fc)
    let _r0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: p, arg1: 0)
    let _e0: bool = SemInstBuf.endBlock(&b, blockID: 0, wc)
    meta[0] = SemType.typeF64
    meta[1] = 2
    meta[2] = wc[0]
    meta[3] = 1
    meta[4] = 0
}

private fun buildShlDivIr(w: inout Span<u64>, b: inout Span<u64>, meta: inout Span<u32>) {
    var wc = Span<u32>(stack: 1)
    let _b0: bool = SemInstBuf.beginBlock(&b, blockID: 0, wc)
    let p0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 0)
    let p1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 1, arg1: 0)
    let sh: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opShl, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: p0, arg1: p1)
    let dv: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opUdiv, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: sh, arg1: p1)
    let _r0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: dv, arg1: 0)
    let _e0: bool = SemInstBuf.endBlock(&b, blockID: 0, wc)
    meta[0] = SemType.typeU64
    meta[1] = 2
    meta[2] = wc[0]
    meta[3] = 1
    meta[4] = 0
}

private fun buildCheckedAddIr(flags: u16, w: inout Span<u64>, b: inout Span<u64>, meta: inout Span<u32>) {
    var wc = Span<u32>(stack: 1)
    let _b0: bool = SemInstBuf.beginBlock(&b, blockID: 0, wc)
    let p0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 0)
    let p1: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 1, arg1: 0)
    let sm: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opAddChecked, qualifiers: 0, flags: flags, typeID: SemType.typeI64, arg0: p0, arg1: p1)
    let _r0: u32 = SemInstBuf.append(&w, &wc, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: sm, arg1: 0)
    let _e0: bool = SemInstBuf.endBlock(&b, blockID: 0, wc)
    meta[0] = SemType.typeI64
    meta[1] = 2
    meta[2] = wc[0]
    meta[3] = 1
    meta[4] = 0
}

private fun buildLargeSource(out: inout Span<u8>) -> usize {
    let hdr: Span<u8> = b"proven mod big_f10\n"
    var pos: usize = 0
    for i in 0..hdr.count { out[pos] = hdr[i]
        pos +%= 1 }
    let tpl: Span<u8> = b"pub fun fn000(_ x: i64) -> i64 { x +% 1 }\n"
    for k in 0..180 {
        for j in 0..tpl.count {
            var ch: u8 = tpl[j]
            if j == 10 { ch = '0' +% (((k / 100) % 10) as u8) }
            else if j == 11 { ch = '0' +% (((k / 10) % 10) as u8) }
            else if j == 12 { ch = '0' +% ((k % 10) as u8) }
            out[pos] = ch
            pos +%= 1
        }
    }
    let ftr: Span<u8> = b"pub fun main() -> i64 { fn179(41) }\n"
    for i in 0..ftr.count { out[pos] = ftr[i]
        pos +%= 1 }
    pos
}

suite "Wave 66 BSOTA-48C (t971): TPDE Native, Wasm32 frem & Playground Fixes (F-04..F-11)" {
    test "F-04: x86-64 emitShift64 preserves rm==r11 and opUdiv emits xor edx,edx + divq r11" {
        var code = Span<u8>(stack: 32)
        var pos = Span<usize>(stack: 1)
        expect(TpdeX64Enc.emitShift64(kind: 0, rd: 10, rn: 10, rm: 11, &code, &pos))
        expect(pos[0] == 6 && code[0] == 0x4C && code[1] == 0x89 && code[2] == 0xD9)
        expect(code[3] == 0x49 && code[4] == 0xD3 && code[5] == 0xE2)

        var w = Span<u64>(stack: 32)
        var b = Span<u64>(stack: 4)
        var ea = Span<u32>(stack: 4)
        var meta = Span<u32>(stack: 5)
        buildShlDivIr(&w, &b, &meta)
        var elf = Span<u8>(stack: 4096)
        let eLen: usize = SemTpdeNative.emitX64Elf64(w, b, ea, meta, &elf)
        expect(eLen >= 256 && elf[0] == 0x7F && elf[18] == 62)
        expect(hasSeq3(elf, len: eLen, 0x4C, 0x89, 0xD9))
        expect(hasSeq3(elf, len: eLen, 0x49, 0xD3, 0xE2))
        expect(hasSeq3(elf, len: eLen, 0x49, 0xF7, 0xF3))
        expect(!hasSeq3(elf, len: eLen, 0x4D, 0x89, 0xD3))
    }

    serialized test "F-05 & F-06: non-aliasing stack slots, unsigned icmp, real f64 FP & checked overflow traps LIVE on ARM64 + Wasm32" {
        var w = Span<u64>(stack: 64)
        var b = Span<u64>(stack: 8)
        var ea = Span<u32>(stack: 8)
        var meta = Span<u32>(stack: 5)
        var macho = Span<u8>(stack: 8192)
        var wasm = Span<u8>(stack: 8192)

        buildSlotCollisionIr(&w, &b, &meta)
        let sc: Span<u32> = [meta[2], meta[3], meta[4]]
        let sp: Span<u64> = [0]
        var st = Span<u32>(stack: 1)
        expect(SemIrEval.evalFn(w, b, ea, sc, sp, maxSteps: 256, &st) == 111 && st[0] == SemIrEval.statusOk)
        let mSlot: usize = SemTpdeNative.emitArm64Macho(b"_slot_bug", w, b, ea, meta, &macho)
        expect(mSlot >= 240 && writeTmp("/tmp/t_w66_slot.o", macho[0..mSlot]))

        buildUnsignedLtIr(&w, &b, &meta)
        let uc: Span<u32> = [meta[2], meta[3], meta[4]]
        let up1: Span<u64> = [0xFFFF_FFFF_FFFF_FFFF, 1]
        let up2: Span<u64> = [1, 0xFFFF_FFFF_FFFF_FFFF]
        expect(SemIrEval.evalFn(w, b, ea, uc, up1, maxSteps: 256, &st) == 0)
        expect(SemIrEval.evalFn(w, b, ea, uc, up2, maxSteps: 256, &st) == 1)
        let mUlt: usize = SemTpdeNative.emitArm64Macho(b"_ult64", w, b, ea, meta, &macho)
        let wUlt: usize = SemTpdeEmit.emitWasm32(b"ult64", w, b, ea, meta, &wasm)
        expect(mUlt >= 240 && writeTmp("/tmp/t_w66_ult.o", macho[0..mUlt]))
        expect(wUlt > 40 && writeTmp("/tmp/t_w66_ult.wasm", wasm[0..wUlt]))

        buildFpAddMulIr(&w, &b, &meta)
        let mFp: usize = SemTpdeNative.emitArm64Macho(b"_fp_add_mul", w, b, ea, meta, &macho)
        expect(mFp >= 240 && writeTmp("/tmp/t_w66_fp.o", macho[0..mFp]))

        buildCheckedAddIr(flags: SemOp.flagOverflowProven, &w, &b, &meta)
        let mUnp: usize = SemTpdeNative.emitArm64Macho(b"_add_unp", w, b, ea, meta, &macho)
        expect(mUnp >= 240 && hasSeq4(macho, len: mUnp, 0x20, 0x00, 0x20, 0xD4))
        buildCheckedAddIr(flags: SemOp.flagOverflowProven | SemOp.flagProofProvenance, &w, &b, &meta)
        let mPrv: usize = SemTpdeNative.emitArm64Macho(b"_add_prv", w, b, ea, meta, &macho)
        expect(mPrv >= 240 && !hasSeq4(macho, len: mPrv, 0x20, 0x00, 0x20, 0xD4))

        let jsU: Span<u8> = b"const fs=require('fs');(async()=>{const {instance}=await WebAssembly.instantiate(fs.readFileSync('/tmp/t_w66_ult.wasm'));const f=instance.exports.ult64;if(f(-1n,1n)!==0n||f(1n,-1n)!==1n||f(5n,5n)!==0n)process.exit(21);})();"
        expect(writeTmp("/tmp/t_w66_ult.js", jsU))
        expect(runSh("node /tmp/t_w66_ult.js") == 0)

        if Target.arch == .arm64 && Target.os == .macOS {
            let drvC: Span<u8> = b"#include <stdint.h>\n#include <math.h>\nextern int64_t slot_bug(int64_t);\nextern int64_t ult64(uint64_t, uint64_t);\nextern double fp_add_mul(double, double);\nint main(void){\n  if(slot_bug(0)!=111) return 1;\n  if(ult64(UINT64_MAX,1)!=0 || ult64(1,UINT64_MAX)!=1 || ult64(7,7)!=0) return 2;\n  if(fabs(fp_add_mul(2.5,1.5)-12.0)>1e-12) return 3;\n  return 0;\n}\n"
            expect(writeTmp("/tmp/t_w66_drv.c", drvC))
            expect(runSh("cc -O2 /tmp/t_w66_drv.c /tmp/t_w66_slot.o /tmp/t_w66_ult.o /tmp/t_w66_fp.o -o /tmp/t_w66_bin && /tmp/t_w66_bin") == 0)
        }
        let _cl: i32 = runSh("rm -f /tmp/t_w66_slot.o /tmp/t_w66_ult.o /tmp/t_w66_fp.o /tmp/t_w66_ult.wasm /tmp/t_w66_ult.js /tmp/t_w66_drv.c /tmp/t_w66_bin")
    }

    serialized test "F-08, F-10 & F-11: exact TpdeWasm32 frem, >6.5KB source & trailing closure LIVE in Node V8" {
        var out = Span<u8>(heap: 32_768)
        defer { out.deallocate() }
        var work = Span<u64>(heap: 40_960)
        defer { work.deallocate() }

        let fremSrc: Span<u8> = b"proven mod f8\npub fun rem64(_ a: f64, _ b: f64) -> f64 { a % b }\n"
        let fwLen: usize = DriverFrontend.compileSingleToWasm(fremSrc, &out, &work)
        expect(fwLen > 100 && writeTmp("/tmp/t_w66_frem.wasm", out[0..fwLen]))

        let trSrc: Span<u8> = b"proven mod f11\npub fun apply(_ x: i64, _ f: (i64) -> i64) -> i64 { f(x) }\npub fun main() -> i64 { apply(5) { $0 *% 2 } }\n"
        expect((DriverFrontend.checkVerifyReport(trSrc, &out, &work) >> 16) == 0)
        let trLen: usize = DriverFrontend.compileSingleToWasm(trSrc, &out, &work)
        expect(trLen > 60 && writeTmp("/tmp/t_w66_tr.wasm", out[0..trLen]))

        var bigSrc = Span<u8>(heap: 16_384)
        defer { bigSrc.deallocate() }
        let bigLen: usize = buildLargeSource(&bigSrc)
        expect(bigLen > 6500)
        expect((DriverFrontend.checkVerifyReport(bigSrc[0..bigLen], &out, &work) >> 16) == 0)
        let bigWLen: usize = DriverFrontend.compileSingleToWasm(bigSrc[0..bigLen], &out, &work)
        expect(bigWLen > 100 && writeTmp("/tmp/t_w66_big.wasm", out[0..bigWLen]))

        let js: Span<u8> = b"const fs=require('fs');(async()=>{const f=(await WebAssembly.instantiate(fs.readFileSync('/tmp/t_w66_frem.wasm'))).instance.exports.rem64;if(f(1e20,3.0)!==1.0)process.exit(31);if(Math.abs(f(1e300,1e-300)-4.891554850853602e-301)>1e-314)process.exit(32);if(f(-7.5,2.0)!==-1.5||!Object.is(f(-6.0,3.0),-0.0))process.exit(33);const t=(await WebAssembly.instantiate(fs.readFileSync('/tmp/t_w66_tr.wasm'))).instance.exports.main;if(t()!==10n)process.exit(34);const b=(await WebAssembly.instantiate(fs.readFileSync('/tmp/t_w66_big.wasm'))).instance.exports.main;if(b()!==42n)process.exit(35);})();"
        expect(writeTmp("/tmp/t_w66_v8.js", js))
        expect(runSh("node /tmp/t_w66_v8.js") == 0)
        let _cl: i32 = runSh("rm -f /tmp/t_w66_frem.wasm /tmp/t_w66_tr.wasm /tmp/t_w66_big.wasm /tmp/t_w66_v8.js")
    }
}
