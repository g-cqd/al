/// 100% `al` Zero-Text `libLLVM.dylib` C-API Table, Runtime Helpers & Test Runner.
///
/// Loads all 64 `LLVM*` C-API symbols once via `dlsym` into `api: Span<u64>`, builds the
/// module types (`%al_span`, `%al_obj`, `%LlvmTy`, `%LlvmOp`, `%LlvmVal`), defines internal
/// `UnsafeRawBuffer__*` / `HeapBuf__*` helpers, and builds the synthetic `@main` test runner directly
/// via `LLVMBuild*` — ZERO `.ll` text, ZERO C headers, ZERO Swift.
mod compiler.driver.al_capi_rt_buf

use compiler.driver.al_capi_rt_bench
use compiler.driver.al_capi_rt_core
use compiler.driver.al_capi_rt_interp

use compiler.driver.al_capi_simd
use compiler.driver.al_capi_simd2
use compiler.driver.al_fs

native fun dlsym(_ handle: Str, _ symbol: Str) -> Str

/// `al` LLVM C-API symbol loader, module type/runtime initializer, and test-main emitter.
pub struct DriverCapiRtBuf {
    pub static fun emitSplitDmpRawU64(_ api: Span<u64>, _ ct: Span<u64>, _ ps: Span<u64>) {
        let em: u64 = ""
        let b: u64 = ct[19]
        var idxA = Span<u64>(stack: 2)
        // UnsafeRawBuffer__load_u64: split 32+32-bit DMP-safe load & register reassembly
        let lf: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "UnsafeRawBuffer__load_u64", fty: DriverCapiRtCore.c4(api[13], ct[5], ps.rawPtr as u64, 2, 0))
        idxA[0] = DriverCapiRtCore.c2(api[5], lf, 1)
        let baseP: u64 = DriverCapiRtCore.c6(api[50], b, ct[5], DriverCapiRtCore.c2(api[5], lf, 0), idxA.rawPtr as u64, 1, em)
        let lo32: u64 = DriverCapiRtCore.c4(api[33], b, ct[4], baseP, em)
        idxA[0] = DriverCapiRtCore.c3(api[24], ct[5], 1, 0)
        let hiP: u64 = DriverCapiRtCore.c6(api[50], b, ct[4], baseP, idxA.rawPtr as u64, 1, em)
        let hi32: u64 = DriverCapiRtCore.c4(api[33], b, ct[4], hiP, em)
        let lo64: u64 = DriverCapiRtCore.c4(api[46], b, lo32, ct[5], em)
        let hi64: u64 = DriverCapiRtCore.c4(api[46], b, hi32, ct[5], em)
        let hiSh: u64 = DriverCapiRtCore.c4(api[43], b, hi64, DriverCapiRtCore.c3(api[24], ct[5], 32, 0), em)
        let _rl: u64 = DriverCapiRtCore.c2(api[55], b, DriverCapiRtCore.c4(api[41], b, lo64, hiSh, em))
        // UnsafeRawBuffer__store_u64: split 32+32-bit volatile DMP-safe half-stores
        var ps3 = Span<u64>(stack: 4)
        ps3[0] = ct[6]
        ps3[1] = ct[5]
        ps3[2] = ct[5]
        let sf: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "UnsafeRawBuffer__store_u64", fty: DriverCapiRtCore.c4(api[13], ct[0], ps3.rawPtr as u64, 3, 0))
        idxA[0] = DriverCapiRtCore.c2(api[5], sf, 1)
        let sBase: u64 = DriverCapiRtCore.c6(api[50], b, ct[5], DriverCapiRtCore.c2(api[5], sf, 0), idxA.rawPtr as u64, 1, em)
        let val64: u64 = DriverCapiRtCore.c2(api[5], sf, 2)
        let slo: u64 = DriverCapiRtCore.c4(api[47], b, val64, ct[4], em)
        let shi: u64 = DriverCapiRtCore.c4(api[47], b, DriverCapiRtCore.c4(api[44], b, val64, DriverCapiRtCore.c3(api[24], ct[5], 32, 0), em), ct[4], em)
        let stLo: u64 = DriverCapiRtCore.c3(api[34], b, slo, sBase)
        let _vl0: u64 = DriverCapiRtCore.c2(api[95], stLo, 1)
        idxA[0] = DriverCapiRtCore.c3(api[24], ct[5], 1, 0)
        let sHiP: u64 = DriverCapiRtCore.c6(api[50], b, ct[4], sBase, idxA.rawPtr as u64, 1, em)
        let stHi: u64 = DriverCapiRtCore.c3(api[34], b, shi, sHiP)
        let _vl1: u64 = DriverCapiRtCore.c2(api[95], stHi, 1)
        let _rs: u64 = DriverCapiRtCore.c1(api[56], b)
    }

    pub static fun emitRawLoadStoreOne(_ api: Span<u64>, _ ct: Span<u64>, ps: inout Span<u64>, k: usize) {
        let empty: u64 = ""
        var idxA = Span<u64>(stack: 2)
        let elemTy: u64 = k == 0 ? ct[2] : (k == 1 ? ct[4] : ct[5])
        let lNm: Str = k == 0 ? "UnsafeRawBuffer__load_u8" : (k == 1 ? "UnsafeRawBuffer__load_u32" : "UnsafeRawBuffer__load_u64")
        let sNm: Str = k == 0 ? "UnsafeRawBuffer__store_u8" : (k == 1 ? "UnsafeRawBuffer__store_u32" : "UnsafeRawBuffer__store_u64")
        let lf: u64 = DriverCapiRtCore.defineInternalFn(api, ct, lNm, fty: DriverCapiRtCore.c4(api[13], elemTy, ps.rawPtr as u64, 2, 0))
        idxA[0] = DriverCapiRtCore.c2(api[5], lf, 1)
        let lep: u64 = DriverCapiRtCore.c6(api[50], ct[19], elemTy, DriverCapiRtCore.c2(api[5], lf, 0), idxA.rawPtr as u64, 1, empty)
        let _r0: u64 = DriverCapiRtCore.c2(api[55], ct[19], DriverCapiRtCore.c4(api[33], ct[19], elemTy, lep, empty))

        ps[2] = elemTy
        let sf: u64 = DriverCapiRtCore.defineInternalFn(api, ct, sNm, fty: DriverCapiRtCore.c4(api[13], ct[0], ps.rawPtr as u64, 3, 0))
        idxA[0] = DriverCapiRtCore.c2(api[5], sf, 1)
        let sep: u64 = DriverCapiRtCore.c6(api[50], ct[19], elemTy, DriverCapiRtCore.c2(api[5], sf, 0), idxA.rawPtr as u64, 1, empty)
        let _st: u64 = DriverCapiRtCore.c3(api[34], ct[19], DriverCapiRtCore.c2(api[5], sf, 2), sep)
        let _rv: u64 = DriverCapiRtCore.c1(api[56], ct[19])
    }

    pub static fun initRawBufExt(_ api: Span<u64>, _ ct: Span<u64>, splitDmp: bool) {
        var ps = Span<u64>(stack: 4)
        ps[0] = ct[6]
        ps[1] = ct[5]
        let lim: usize = splitDmp ? 2 : 3
        for k in 0..lim { DriverCapiRtBuf.emitRawLoadStoreOne(api, ct, &ps, k: k) }
        if splitDmp { DriverCapiRtBuf.emitSplitDmpRawU64(api, ct, ps) }
    }

    pub static fun initRawBufCore(_ api: Span<u64>, _ ct: Span<u64>) {
        let empty: u64 = ""
        var ps = Span<u64>(stack: 4)
        var idxA = Span<u64>(stack: 2)
        ps[0] = ct[6]
        ps[1] = ct[5]
        let sbFn: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "UnsafeRawBuffer__stringByte", fty: DriverCapiRtCore.c4(api[13], ct[2], ps.rawPtr as u64, 2, 0))
        idxA[0] = DriverCapiRtCore.c2(api[5], sbFn, 1)
        let ep: u64 = DriverCapiRtCore.c6(api[50], ct[19], ct[2], DriverCapiRtCore.c2(api[5], sbFn, 0), idxA.rawPtr as u64, 1, empty)
        let _r0: u64 = DriverCapiRtCore.c2(api[55], ct[19], DriverCapiRtCore.c4(api[33], ct[19], ct[2], ep, empty))

        let avFn: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "UnsafeRawBuffer__argvAt", fty: DriverCapiRtCore.c4(api[13], ct[6], ps.rawPtr as u64, 2, 0))
        idxA[0] = DriverCapiRtCore.c2(api[5], avFn, 1)
        let aep: u64 = DriverCapiRtCore.c6(api[50], ct[19], ct[6], DriverCapiRtCore.c2(api[5], avFn, 0), idxA.rawPtr as u64, 1, empty)
        let _r1: u64 = DriverCapiRtCore.c2(api[55], ct[19], DriverCapiRtCore.c4(api[33], ct[19], ct[6], aep, empty))

        ps[0] = ct[6]
        let p2i: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "UnsafeRawBuffer__pointerToU64", fty: DriverCapiRtCore.c4(api[13], ct[5], ps.rawPtr as u64, 1, 0))
        let _r2: u64 = DriverCapiRtCore.c2(api[55], ct[19], DriverCapiRtCore.c4(api[48], ct[19], DriverCapiRtCore.c2(api[5], p2i, 0), ct[5], empty))

        ps[0] = ct[5]
        let i2p: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "UnsafeRawBuffer__u64ToPointer", fty: DriverCapiRtCore.c4(api[13], ct[6], ps.rawPtr as u64, 1, 0))
        let _r3: u64 = DriverCapiRtCore.c2(api[55], ct[19], DriverCapiRtCore.c4(api[49], ct[19], DriverCapiRtCore.c2(api[5], i2p, 0), ct[6], empty))
    }

    pub static fun emitTrapGuard(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, condVal: u64, trapTy: u64, trapFn: u64) {
        let okBb: u64 = DriverCapiRtCore.c3(api[4], ct[17], fnVal, "ok" as u64)
        let badBb: u64 = DriverCapiRtCore.c3(api[4], ct[17], fnVal, "trap" as u64)
        let _br: u64 = DriverCapiRtCore.c4(api[54], ct[19], condVal, okBb, badBb)
        let _p0: u64 = DriverCapiRtCore.c2(api[3], ct[19], badBb)
        let _tc: u64 = DriverCapiRtCore.c6(api[57], ct[19], trapTy, trapFn, 0, 0, "" as u64)
        let _ur: u64 = DriverCapiRtCore.c1(api[72], ct[19])
        let _p1: u64 = DriverCapiRtCore.c2(api[3], ct[19], okBb)
    }

    pub static fun initHeapMmap(_ api: Span<u64>, _ ct: Span<u64>, haTy: u64, trapTy: u64, trapFn: u64) {
        let empty: u64 = ""
        var ps = Span<u64>(stack: 8)
        var ca = Span<u64>(stack: 8)
        ps[0] = ct[6]
        ps[1] = ct[5]
        ps[2] = ct[4]
        ps[3] = ct[4]
        ps[4] = ct[4]
        ps[5] = ct[5]
        let mmTy: u64 = DriverCapiRtCore.c4(api[13], ct[6], ps.rawPtr as u64, 6, 0)
        let mmFn: u64 = DriverCapiRtCore.c3(api[10], ct[18], "mmap" as u64, mmTy)
        ps[0] = ct[6]
        ps[1] = ct[5]
        let muTy: u64 = DriverCapiRtCore.c4(api[13], ct[4], ps.rawPtr as u64, 2, 0)
        let muFn: u64 = DriverCapiRtCore.c3(api[10], ct[18], "munmap" as u64, muTy)
        let mapFail: u64 = DriverCapiRtCore.c4(api[49], ct[19], DriverCapiRtCore.c3(api[24], ct[5], 0xFFFF_FFFF_FFFF_FFFF, 0), ct[6], empty)
        for k in 0..2 {
            let mf: u64 = DriverCapiRtCore.defineInternalFn(api, ct, k == 0 ? "HeapBuf__mmap" : "HeapBuf__mmap_u64", fty: haTy)
            let n: u64 = DriverCapiRtCore.c2(api[5], mf, 0)
            let nz: u64 = DriverCapiRtCore.c5(api[45], ct[19], 33, n, DriverCapiRtCore.c3(api[24], ct[5], 0, 0), empty)
            let szOk: u64 = k == 0 ? nz : DriverCapiRtCore.c4(api[40], ct[19], nz, DriverCapiRtCore.c5(api[45], ct[19], 37, n, DriverCapiRtCore.c3(api[24], ct[5], 0x1FFF_FFFF_FFFF_FFFF, 0), empty), empty)
            DriverCapiRtBuf.emitTrapGuard(api, ct, fnVal: mf, condVal: szOk, trapTy: trapTy, trapFn: trapFn)
            let nBytes: u64 = k == 0 ? n : DriverCapiRtCore.c4(api[37], ct[19], n, DriverCapiRtCore.c3(api[24], ct[5], 8, 0), empty)
            ca[0] = DriverCapiRtCore.c1(api[25], ct[6])
            ca[1] = nBytes
            ca[2] = DriverCapiRtCore.c3(api[24], ct[4], 3, 0)
            let mmapFlags: u64 = Target.os == .linux ? 34 : 4098
            ca[3] = DriverCapiRtCore.c3(api[24], ct[4], mmapFlags, 0)
            ca[4] = DriverCapiRtCore.c3(api[24], ct[4], 0xFFFF_FFFF, 0)
            ca[5] = DriverCapiRtCore.c3(api[24], ct[5], 0, 0)
            let ptrV: u64 = DriverCapiRtCore.c6(api[57], ct[19], mmTy, mmFn, ca.rawPtr as u64, 6, empty)
            let notFail: u64 = DriverCapiRtCore.c5(api[45], ct[19], 33, ptrV, mapFail, empty)
            let notNull: u64 = DriverCapiRtCore.c5(api[45], ct[19], 33, ptrV, DriverCapiRtCore.c1(api[25], ct[6]), empty)
            DriverCapiRtBuf.emitTrapGuard(api, ct, fnVal: mf, condVal: DriverCapiRtCore.c4(api[40], ct[19], notFail, notNull, empty), trapTy: trapTy, trapFn: trapFn)
            let s0: u64 = DriverCapiRtCore.c5(api[52], ct[19], DriverCapiRtCore.c1(api[26], ct[7]), ptrV, 0, empty)
            let _rk: u64 = DriverCapiRtCore.c2(api[55], ct[19], DriverCapiRtCore.c5(api[52], ct[19], s0, n, 1, empty))
        }
        ps[0] = ct[7]
        let uTy: u64 = DriverCapiRtCore.c4(api[13], ct[0], ps.rawPtr as u64, 1, 0)
        for k in 0..2 {
            let uf: u64 = DriverCapiRtCore.defineInternalFn(api, ct, k == 0 ? "HeapBuf__munmap" : "HeapBuf__munmap_u64", fty: uTy)
            let sp: u64 = DriverCapiRtCore.c2(api[5], uf, 0)
            let rawN: u64 = DriverCapiRtCore.c4(api[51], ct[19], sp, 1, empty)
            ca[0] = DriverCapiRtCore.c4(api[51], ct[19], sp, 0, empty)
            ca[1] = k == 0 ? rawN : DriverCapiRtCore.c4(api[37], ct[19], rawN, DriverCapiRtCore.c3(api[24], ct[5], 8, 0), empty)
            let _cu: u64 = DriverCapiRtCore.c6(api[57], ct[19], muTy, muFn, ca.rawPtr as u64, 2, empty)
            let _rv: u64 = DriverCapiRtCore.c1(api[56], ct[19])
        }
    }

    pub static fun makeInternalZeroGlobal(_ api: Span<u64>, _ ct: Span<u64>, _ ty: u64, _ name: Str, align: u64) -> u64 {
        let g: u64 = DriverCapiRtCore.c3(api[27], ct[18], ty, name as u64)
        let _gi: u64 = DriverCapiRtCore.c2(api[28], g, DriverCapiRtCore.c3(api[24], ty, 0, 0))
        let _gl: u64 = DriverCapiRtCore.c2(api[6], g, 8)
        let _ga: u64 = DriverCapiRtCore.c2(api[68], g, align)
        g
    }

    pub static fun initTlsEnsureKey(_ api: Span<u64>, _ ct: Span<u64>, gKey: u64, gLock: u64, gReady: u64) -> u64 {
        let empty: u64 = ""
        let b: u64 = ct[19]
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        ps[0] = ct[6]
        ps[1] = ct[6]
        let pkcTy: u64 = DriverCapiRtCore.c4(api[13], ct[4], ps.rawPtr as u64, 2, 0)
        let pkcFn: u64 = DriverCapiRtCore.c3(api[10], ct[18], "pthread_key_create" as u64, pkcTy)
        let ekTy: u64 = DriverCapiRtCore.c4(api[13], ct[5], 0, 0, 0)
        let ekF: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "__al_tls_ensure_key", fty: ekTy)
        let bbInit: u64 = DriverCapiRtCore.c3(api[4], ct[17], ekF, "init" as u64)
        let bbCreate: u64 = DriverCapiRtCore.c3(api[4], ct[17], ekF, "create" as u64)
        let bbSpin: u64 = DriverCapiRtCore.c3(api[4], ct[17], ekF, "spin" as u64)
        let bbDone: u64 = DriverCapiRtCore.c3(api[4], ct[17], ekF, "done" as u64)
        let c0: u64 = DriverCapiRtCore.c3(api[24], ct[4], 0, 0)
        let c1: u64 = DriverCapiRtCore.c3(api[24], ct[4], 1, 0)
        let ld0: u64 = DriverCapiRtCore.c4(api[33], b, ct[4], gReady, empty)
        let _a0: u64 = DriverCapiRtCore.c2(api[68], ld0, 4)
        let _o0: u64 = DriverCapiRtCore.c2(api[92], ld0, 4)
        let _br0: u64 = DriverCapiRtCore.c4(api[54], b, DriverCapiRtCore.c5(api[45], b, 33, ld0, c0, empty), bbDone, bbInit)
        let _pi: u64 = DriverCapiRtCore.c2(api[3], b, bbInit)
        let prev: u64 = DriverCapiRtCore.c6(api[91], b, 0, gLock, c1, 6, 0)
        let _bri: u64 = DriverCapiRtCore.c4(api[54], b, DriverCapiRtCore.c5(api[45], b, 32, prev, c0, empty), bbCreate, bbSpin)
        let _pc: u64 = DriverCapiRtCore.c2(api[3], b, bbCreate)
        ca[0] = gKey
        ca[1] = DriverCapiRtCore.c1(api[25], ct[6])
        let _kc: u64 = DriverCapiRtCore.c6(api[57], b, pkcTy, pkcFn, ca.rawPtr as u64, 2, empty)
        let st1: u64 = DriverCapiRtCore.c3(api[34], b, c1, gReady)
        let _as: u64 = DriverCapiRtCore.c2(api[68], st1, 4)
        let _os: u64 = DriverCapiRtCore.c2(api[92], st1, 5)
        let _brc: u64 = DriverCapiRtCore.c2(api[53], b, bbDone)
        let _ps: u64 = DriverCapiRtCore.c2(api[3], b, bbSpin)
        let ld1: u64 = DriverCapiRtCore.c4(api[33], b, ct[4], gReady, empty)
        let _a1: u64 = DriverCapiRtCore.c2(api[68], ld1, 4)
        let _o1: u64 = DriverCapiRtCore.c2(api[92], ld1, 4)
        let _brs: u64 = DriverCapiRtCore.c4(api[54], b, DriverCapiRtCore.c5(api[45], b, 33, ld1, c0, empty), bbDone, bbSpin)
        let _pd: u64 = DriverCapiRtCore.c2(api[3], b, bbDone)
        let _rk: u64 = DriverCapiRtCore.c2(api[55], b, DriverCapiRtCore.c4(api[33], b, ct[5], gKey, empty))
        ekF
    }

    private static fun emitAtomicLoadStore(_ api: Span<u64>, _ ct: Span<u64>, ty: u64, aln: u64, demote: bool, _ ldNm: Str, _ stNm: Str) {
        let em: u64 = ""
        let b: u64 = ct[19]
        var ps = Span<u64>(stack: 2)
        ps[0] = ct[6]
        let ldF: u64 = DriverCapiRtCore.defineInternalFn(api, ct, ldNm, fty: DriverCapiRtCore.c4(api[13], ty, ps.rawPtr as u64, 1, 0))
        let ldV: u64 = DriverCapiRtCore.c4(api[33], b, ty, DriverCapiRtCore.c2(api[5], ldF, 0), em)
        let _la: u64 = DriverCapiRtCore.c2(api[68], ldV, aln)
        if !demote { let _lo: u64 = DriverCapiRtCore.c2(api[92], ldV, 7) }
        let _rl: u64 = DriverCapiRtCore.c2(api[55], b, ldV)
        ps[1] = ty
        let stF: u64 = DriverCapiRtCore.defineInternalFn(api, ct, stNm, fty: DriverCapiRtCore.c4(api[13], ct[0], ps.rawPtr as u64, 2, 0))
        let stV: u64 = DriverCapiRtCore.c3(api[34], b, DriverCapiRtCore.c2(api[5], stF, 1), DriverCapiRtCore.c2(api[5], stF, 0))
        let _sa: u64 = DriverCapiRtCore.c2(api[68], stV, aln)
        if !demote { let _so: u64 = DriverCapiRtCore.c2(api[92], stV, 7) }
        let _rs: u64 = DriverCapiRtCore.c1(api[56], b)
    }

    private static fun emitAtomicRmwCas(_ api: Span<u64>, _ ct: Span<u64>, ty: u64, demote: bool, _ addNm: Str, _ subNm: Str, _ casNm: Str) {
        let em: u64 = ""
        let b: u64 = ct[19]
        var ps = Span<u64>(stack: 3)
        ps[0] = ct[6]
        ps[1] = ty
        let rmwTy: u64 = DriverCapiRtCore.c4(api[13], ty, ps.rawPtr as u64, 2, 0)
        for k in 0..2 {
            let fnV: u64 = DriverCapiRtCore.defineInternalFn(api, ct, k == 0 ? addNm : subNm, fty: rmwTy)
            if demote {
                let pArg: u64 = DriverCapiRtCore.c2(api[5], fnV, 0)
                let oldV: u64 = DriverCapiRtCore.c4(api[33], b, ty, pArg, em)
                let _sw: u64 = DriverCapiRtCore.c3(api[34], b, DriverCapiRtCore.c4(k == 0 ? api[35] : api[36], b, oldV, DriverCapiRtCore.c2(api[5], fnV, 1), em), pArg)
                let _rr: u64 = DriverCapiRtCore.c2(api[55], b, oldV)
            } else {
                let _rr: u64 = DriverCapiRtCore.c2(api[55], b, DriverCapiRtCore.c6(api[91], b, k == 0 ? 1 : 2, DriverCapiRtCore.c2(api[5], fnV, 0), DriverCapiRtCore.c2(api[5], fnV, 1), 7, 0))
            }
        }
        ps[2] = ty
        let casF: u64 = DriverCapiRtCore.defineInternalFn(api, ct, casNm, fty: DriverCapiRtCore.c4(api[13], ct[1], ps.rawPtr as u64, 3, 0))
        if demote {
            let pArg: u64 = DriverCapiRtCore.c2(api[5], casF, 0)
            let curV: u64 = DriverCapiRtCore.c4(api[33], b, ty, pArg, em)
            let eqV: u64 = DriverCapiRtCore.c5(api[45], b, 32, curV, DriverCapiRtCore.c2(api[5], casF, 1), em)
            let _sw: u64 = DriverCapiRtCore.c3(api[34], b, DriverCapiRtCore.c5(api[61], b, eqV, DriverCapiRtCore.c2(api[5], casF, 2), curV, em), pArg)
            let _rc: u64 = DriverCapiRtCore.c2(api[55], b, eqV)
        } else {
            let pair: u64 = DriverCapiRtCore.c7(api[93], b, DriverCapiRtCore.c2(api[5], casF, 0), DriverCapiRtCore.c2(api[5], casF, 1), DriverCapiRtCore.c2(api[5], casF, 2), 7, 7, 0)
            let _rc: u64 = DriverCapiRtCore.c2(api[55], b, DriverCapiRtCore.c4(api[51], b, pair, 1, em))
        }
    }

    /// Emits `Atomic32__*` as hardware `seq_cst` atomics or demoted single-thread scalar ops.
    pub static fun initAtomicOps32(_ api: Span<u64>, _ ct: Span<u64>, demote: bool) {
        DriverCapiRtBuf.emitAtomicLoadStore(api, ct, ty: ct[4], aln: 4, demote: demote, "Atomic32__load", "Atomic32__store")
        DriverCapiRtBuf.emitAtomicRmwCas(api, ct, ty: ct[4], demote: demote, "Atomic32__fetchAdd", "Atomic32__fetchSubtract", "Atomic32__compareExchange")
    }

    pub static fun initAtomicOps(_ api: Span<u64>, _ ct: Span<u64>, demote: bool) {
        DriverCapiRtBuf.emitAtomicLoadStore(api, ct, ty: ct[5], aln: 8, demote: demote, "Atomic__load", "Atomic__store")
        DriverCapiRtBuf.emitAtomicRmwCas(api, ct, ty: ct[5], demote: demote, "Atomic__fetchAdd", "Atomic__fetchSubtract", "Atomic__compareExchange")
        let empty: u64 = ""
        let b: u64 = ct[19]
        var ps = Span<u64>(stack: 4)
        ps[0] = ct[6]
        ps[1] = ct[5]
        let alF: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "UnsafeRawBuffer__atomicLoad", fty: DriverCapiRtCore.c4(api[13], ct[5], ps.rawPtr as u64, 2, 0))
        var ca = Span<u64>(stack: 2)
        ca[0] = DriverCapiRtCore.c2(api[5], alF, 1)
        let alG: u64 = DriverCapiRtCore.c6(api[50], b, ct[5], DriverCapiRtCore.c2(api[5], alF, 0), ca.rawPtr as u64, 1, empty)
        let alV: u64 = DriverCapiRtCore.c4(api[33], b, ct[5], alG, empty)
        let _ala: u64 = DriverCapiRtCore.c2(api[68], alV, 8)
        if !demote { let _alo: u64 = DriverCapiRtCore.c2(api[92], alV, 2) }
        let _alr: u64 = DriverCapiRtCore.c2(api[55], b, alV)
        ps[2] = ct[5]
        let asF: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "UnsafeRawBuffer__atomicStore", fty: DriverCapiRtCore.c4(api[13], ct[0], ps.rawPtr as u64, 3, 0))
        ca[0] = DriverCapiRtCore.c2(api[5], asF, 1)
        let asG: u64 = DriverCapiRtCore.c6(api[50], b, ct[5], DriverCapiRtCore.c2(api[5], asF, 0), ca.rawPtr as u64, 1, empty)
        let asV: u64 = DriverCapiRtCore.c3(api[34], b, DriverCapiRtCore.c2(api[5], asF, 2), asG)
        let _asa: u64 = DriverCapiRtCore.c2(api[68], asV, 8)
        if !demote { let _aso: u64 = DriverCapiRtCore.c2(api[92], asV, 2) }
        let _asr: u64 = DriverCapiRtCore.c1(api[56], b)
    }

    pub static fun initRawBufTls(_ api: Span<u64>, _ ct: Span<u64>) {
        let empty: u64 = ""
        let b: u64 = ct[19]
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        let gKey: u64 = DriverCapiRtBuf.makeInternalZeroGlobal(api, ct, ct[5], "__al_tls_key", align: 8)
        let gLock: u64 = DriverCapiRtBuf.makeInternalZeroGlobal(api, ct, ct[4], "__al_tls_lock", align: 4)
        let gReady: u64 = DriverCapiRtBuf.makeInternalZeroGlobal(api, ct, ct[4], "__al_tls_ready", align: 4)
        let ekF: u64 = DriverCapiRtBuf.initTlsEnsureKey(api, ct, gKey: gKey, gLock: gLock, gReady: gReady)
        let ekTy: u64 = DriverCapiRtCore.c4(api[13], ct[5], 0, 0, 0)
        ps[0] = ct[5]
        let pgsTy: u64 = DriverCapiRtCore.c4(api[13], ct[6], ps.rawPtr as u64, 1, 0)
        let pgsFn: u64 = DriverCapiRtCore.c3(api[10], ct[18], "pthread_getspecific" as u64, pgsTy)
        ps[1] = ct[6]
        let pssTy: u64 = DriverCapiRtCore.c4(api[13], ct[4], ps.rawPtr as u64, 2, 0)
        let pssFn: u64 = DriverCapiRtCore.c3(api[10], ct[18], "pthread_setspecific" as u64, pssTy)
        let tgF: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "UnsafeRawBuffer__tlsGet", fty: ekTy)
        ca[0] = DriverCapiRtCore.c6(api[57], b, ekTy, ekF, 0, 0, empty)
        let _rg: u64 = DriverCapiRtCore.c2(api[55], b, DriverCapiRtCore.c4(api[48], b, DriverCapiRtCore.c6(api[57], b, pgsTy, pgsFn, ca.rawPtr as u64, 1, empty), ct[5], empty))
        let tsF: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "UnsafeRawBuffer__tlsSet", fty: DriverCapiRtCore.c4(api[13], ct[0], ps.rawPtr as u64, 1, 0))
        ca[0] = DriverCapiRtCore.c6(api[57], b, ekTy, ekF, 0, 0, empty)
        ca[1] = DriverCapiRtCore.c4(api[49], b, DriverCapiRtCore.c2(api[5], tsF, 0), ct[6], empty)
        let _ss: u64 = DriverCapiRtCore.c6(api[57], b, pssTy, pssFn, ca.rawPtr as u64, 2, empty)
        let _rs: u64 = DriverCapiRtCore.c1(api[56], b)
        let _keep: u64 = tgF
    }

    pub static fun initRawBufFloatAndU16(_ api: Span<u64>, _ ct: Span<u64>) {
        let empty: u64 = ""
        var ps = Span<u64>(stack: 4)
        var idxA = Span<u64>(stack: 2)
        ps[0] = ct[6]
        ps[1] = ct[5]
        for k in 0..3 {
            let elemTy: u64 = k == 0 ? ct[3] : (k == 1 ? ct[24] : ct[25])
            let lNm: Str = k == 0 ? "UnsafeRawBuffer__load_u16" : (k == 1 ? "UnsafeRawBuffer__load_f32" : "UnsafeRawBuffer__load_f64")
            let sNm: Str = k == 0 ? "UnsafeRawBuffer__store_u16" : (k == 1 ? "UnsafeRawBuffer__store_f32" : "UnsafeRawBuffer__store_f64")
            let lf: u64 = DriverCapiRtCore.defineInternalFn(api, ct, lNm, fty: DriverCapiRtCore.c4(api[13], elemTy, ps.rawPtr as u64, 2, 0))
            idxA[0] = DriverCapiRtCore.c2(api[5], lf, 1)
            let lep: u64 = DriverCapiRtCore.c6(api[50], ct[19], elemTy, DriverCapiRtCore.c2(api[5], lf, 0), idxA.rawPtr as u64, 1, empty)
            let _r0: u64 = DriverCapiRtCore.c2(api[55], ct[19], DriverCapiRtCore.c4(api[33], ct[19], elemTy, lep, empty))

            ps[2] = elemTy
            let sf: u64 = DriverCapiRtCore.defineInternalFn(api, ct, sNm, fty: DriverCapiRtCore.c4(api[13], ct[0], ps.rawPtr as u64, 3, 0))
            idxA[0] = DriverCapiRtCore.c2(api[5], sf, 1)
            let sep: u64 = DriverCapiRtCore.c6(api[50], ct[19], elemTy, DriverCapiRtCore.c2(api[5], sf, 0), idxA.rawPtr as u64, 1, empty)
            let _st: u64 = DriverCapiRtCore.c3(api[34], ct[19], DriverCapiRtCore.c2(api[5], sf, 2), sep)
            let _rv: u64 = DriverCapiRtCore.c1(api[56], ct[19])
        }
    }

    private static fun setColdTrapCc(_ api: Span<u64>, _ ct: Span<u64>, rbTrap: u64) {
        if ct.count >= 44 && ct[43] == 0 && api.count >= 118 && api[117] != 0 { let _cc: u64 = DriverCapiRtCore.c2(api[117], rbTrap, 14) }
    }

    private static fun heapBufAllocName(_ k: usize) -> Str { k == 0 ? "HeapBuf__alloc" : (k == 1 ? "HeapBuf__alloc_u32" : (k == 2 ? "HeapBuf__alloc_u64" : "HeapBuf__alloc_obj")) }
    private static fun heapBufAllocStride(_ k: usize) -> u64 { k == 0 ? 1 : (k == 1 ? 4 : (k == 2 ? 8 : 512)) }

    pub static fun initHeapBuf(_ api: Span<u64>, _ ct: Span<u64>, demoteAtomics: bool) {
        let empty: u64 = ""
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        let trapTy: u64 = DriverCapiRtCore.c4(api[13], ct[0], 0, 0, 0)
        let trapFn: u64 = DriverCapiRtCore.c3(api[10], ct[18], "llvm.trap" as u64, trapTy)
        let coldK: u64 = DriverCapiRtCore.c2(api[7], "cold" as u64, 4)
        let nrK: u64 = DriverCapiRtCore.c2(api[7], "noreturn" as u64, 8)
        let _tnw: u64 = DriverCapiRtCore.c3(api[9], trapFn, 0xFFFF_FFFF, ct[16])
        if coldK != 0 { let _tcold: u64 = DriverCapiRtCore.c3(api[9], trapFn, 0xFFFF_FFFF, DriverCapiRtCore.c3(api[8], ct[17], coldK, 0)) }
        if nrK != 0 { let _tnr: u64 = DriverCapiRtCore.c3(api[9], trapFn, 0xFFFF_FFFF, DriverCapiRtCore.c3(api[8], ct[17], nrK, 0)) }
        let rbTrap: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "UnsafeRawBuffer__trap", fty: trapTy)
        DriverCapiRtBuf.setColdTrapCc(api, ct, rbTrap: rbTrap)
        if coldK != 0 { let _rc: u64 = DriverCapiRtCore.c3(api[9], rbTrap, 0xFFFF_FFFF, DriverCapiRtCore.c3(api[8], ct[17], coldK, 0)) }
        if nrK != 0 { let _rn: u64 = DriverCapiRtCore.c3(api[9], rbTrap, 0xFFFF_FFFF, DriverCapiRtCore.c3(api[8], ct[17], nrK, 0)) }
        let _tc0: u64 = DriverCapiRtCore.c6(api[57], ct[19], trapTy, trapFn, 0, 0, empty)
        let _ur0: u64 = DriverCapiRtCore.c1(api[72], ct[19])
        ps[0] = ct[5]
        ps[1] = ct[5]
        let calTy: u64 = DriverCapiRtCore.c4(api[13], ct[6], ps.rawPtr as u64, 2, 0)
        let calFn: u64 = DriverCapiRtCore.c3(api[10], ct[18], "calloc" as u64, calTy)
        let noAliasK: u64 = DriverCapiRtCore.c2(api[7], "noalias" as u64, 7)
        let _cnw: u64 = DriverCapiRtCore.c3(api[9], calFn, 0xFFFF_FFFF, ct[16])
        if noAliasK != 0 { let _cna: u64 = DriverCapiRtCore.c3(api[9], calFn, 0, DriverCapiRtCore.c3(api[8], ct[17], noAliasK, 0)) }
        ps[0] = ct[6]
        let frTy: u64 = DriverCapiRtCore.c4(api[13], ct[0], ps.rawPtr as u64, 1, 0)
        let frFn: u64 = DriverCapiRtCore.c3(api[10], ct[18], "free" as u64, frTy)
        let _fnw: u64 = DriverCapiRtCore.c3(api[9], frFn, 0xFFFF_FFFF, ct[16])
        var bgs = Span<u64>(stack: 4)
        DriverCapiRtBench.initCounters(api, ct, &bgs)
        ps[0] = ct[5]
        let haTy: u64 = DriverCapiRtCore.c4(api[13], ct[7], ps.rawPtr as u64, 1, 0)
        for k in 0..4 {
            let nm: Str = DriverCapiRtBuf.heapBufAllocName(k)
            let sz: u64 = DriverCapiRtBuf.heapBufAllocStride(k)
            let hf: u64 = DriverCapiRtCore.defineInternalFn(api, ct, nm, fty: haTy)
            let n: u64 = DriverCapiRtCore.c2(api[5], hf, 0)
            ca[0] = n
            ca[1] = DriverCapiRtCore.c3(api[24], ct[5], sz, 0)
            let bBytes: u64 = DriverCapiRtCore.c4(api[37], ct[19], n, ca[1], empty)
            DriverCapiRtBench.emitRecordAlloc(api, ct, bgs, bytesVal: bBytes)
            let ptrV: u64 = DriverCapiRtCore.c6(api[57], ct[19], calTy, calFn, ca.rawPtr as u64, 2, empty)
            let isZero: u64 = DriverCapiRtCore.c5(api[45], ct[19], 32, n, DriverCapiRtCore.c3(api[24], ct[5], 0, 0), empty)
            let isNN: u64 = DriverCapiRtCore.c5(api[45], ct[19], 33, ptrV, DriverCapiRtCore.c1(api[25], ct[6]), empty)
            DriverCapiRtBuf.emitTrapGuard(api, ct, fnVal: hf, condVal: DriverCapiRtCore.c4(api[41], ct[19], isZero, isNN, empty), trapTy: trapTy, trapFn: trapFn)
            let s0: u64 = DriverCapiRtCore.c5(api[52], ct[19], DriverCapiRtCore.c1(api[26], ct[7]), ptrV, 0, empty)
            let _rk: u64 = DriverCapiRtCore.c2(api[55], ct[19], DriverCapiRtCore.c5(api[52], ct[19], s0, n, 1, empty))
        }
        DriverCapiRtBuf.initHeapMmap(api, ct, haTy: haTy, trapTy: trapTy, trapFn: trapFn)
        ps[0] = ct[7]
        let hfr: u64 = DriverCapiRtCore.defineInternalFn(api, ct, "HeapBuf__free", fty: DriverCapiRtCore.c4(api[13], ct[0], ps.rawPtr as u64, 1, 0))
        DriverCapiRtBench.emitRecordFree(api, ct, bgs)
        ca[0] = DriverCapiRtCore.c4(api[51], ct[19], DriverCapiRtCore.c2(api[5], hfr, 0), 0, empty)
        let _cf: u64 = DriverCapiRtCore.c6(api[57], ct[19], frTy, frFn, ca.rawPtr as u64, 1, empty)
        let _rv: u64 = DriverCapiRtCore.c1(api[56], ct[19])
        DriverCapiRtBench.initRawBufAllocAndStride(api, ct, bgs, calTy: calTy, calFn: calFn, frTy: frTy, frFn: frFn)
        DriverCapiRtBench.initStringEq(api, ct)
        DriverCapiRtInterp.initInterp(api, ct, calTy: calTy, calFn: calFn, frTy: frTy, frFn: frFn)
        DriverCapiRtBuf.initRawBufFloatAndU16(api, ct)
        DriverCapiRtBuf.initRawBufTls(api, ct)
        DriverCapiRtBuf.initAtomicOps(api, ct, demote: demoteAtomics)
        DriverCapiRtBuf.initAtomicOps32(api, ct, demote: demoteAtomics)
        let _keep: u64 = rbTrap
    }

    /// Emits `t732`+`t747` single test dispatch block (`AL_TEST_FILTER` guard + honest `[PASS]/[SKIP]/[FAIL]` accounting).
    pub static fun emitOneTestRun(
        _ api: Span<u64>, _ ct: Span<u64>, mFn: u64, t: usize, tfn: u64, titlePtr: u64,
        _ refs: Span<u64>, _ fmts: Span<u64>, _ slots: Span<u64>
    ) {
        let em: u64 = ""
        var ps = Span<u64>(stack: 4)
        let z0: u64 = DriverCapiRtCore.c3(api[24], ct[4], 0, 0)
        let z1: u64 = DriverCapiRtCore.c3(api[24], ct[4], 1, 0)
        let np: u64 = DriverCapiRtCore.c1(api[25], ct[6])
        let bbDo: u64 = DriverCapiRtCore.c3(api[4], ct[17], mFn, "t_do" as u64)
        let bbNext: u64 = DriverCapiRtCore.c3(api[4], ct[17], mFn, "t_nx" as u64)
        let bbMatch: u64 = DriverCapiRtCore.c3(api[4], ct[17], mFn, "t_mt" as u64)
        let bbSkip: u64 = DriverCapiRtCore.c3(api[4], ct[17], mFn, "t_sk" as u64)
        let bbRes: u64 = DriverCapiRtCore.c3(api[4], ct[17], mFn, "t_rs" as u64)
        let _b0: u64 = DriverCapiRtCore.c4(api[54], ct[19], refs[5], bbMatch, bbDo)
        let _pm: u64 = DriverCapiRtCore.c2(api[3], ct[19], bbMatch)
        ps[0] = titlePtr
        ps[1] = refs[4]
        let hit: u64 = DriverCapiRtCore.c6(api[57], ct[19], refs[2], refs[3], ps.rawPtr as u64, 2, em)
        let _b1: u64 = DriverCapiRtCore.c4(api[54], ct[19], DriverCapiRtCore.c5(api[45], ct[19], 33, hit, np, em), bbDo, bbNext)
        let _pd: u64 = DriverCapiRtCore.c2(api[3], ct[19], bbDo)
        if refs[6] != 0 { let _zfl: u64 = DriverCapiRtCore.c3(api[34], ct[19], z0, refs[6]) }
        if refs[7] != 0 { let _zsk: u64 = DriverCapiRtCore.c3(api[34], ct[19], np, refs[7]) }
        let ok: u64 = DriverCapiRtCore.c6(api[57], ct[19], DriverCapiRtCore.c1(api[12], tfn), tfn, 0, 0, em)
        let skP: u64 = refs[7] != 0 ? DriverCapiRtCore.c4(api[33], ct[19], ct[6], refs[7], em) : np
        let _b2: u64 = DriverCapiRtCore.c4(api[54], ct[19], DriverCapiRtCore.c5(api[45], ct[19], 33, skP, np, em), bbSkip, bbRes)
        let _psk: u64 = DriverCapiRtCore.c2(api[3], ct[19], bbSkip)
        let _incS: u64 = DriverCapiRtCore.c3(api[34], ct[19], DriverCapiRtCore.c4(api[35], ct[19], DriverCapiRtCore.c4(api[33], ct[19], ct[4], slots[2], em), z1, em), slots[2])
        ps[0] = fmts[4]
        ps[1] = DriverCapiRtCore.c3(api[24], ct[4], t as u64, 0)
        ps[2] = titlePtr
        ps[3] = skP
        let _pk: u64 = DriverCapiRtCore.c6(api[57], ct[19], refs[0], refs[1], ps.rawPtr as u64, 4, em)
        let _jk: u64 = DriverCapiRtCore.c2(api[53], ct[19], bbNext)
        let _prs: u64 = DriverCapiRtCore.c2(api[3], ct[19], bbRes)
        let _sr: u64 = DriverCapiRtCore.c3(api[34], ct[19], DriverCapiRtCore.c4(api[35], ct[19], DriverCapiRtCore.c4(api[33], ct[19], ct[4], slots[1], em), z1, em), slots[1])
        let _sp: u64 = DriverCapiRtCore.c3(api[34], ct[19], DriverCapiRtCore.c4(api[35], ct[19], DriverCapiRtCore.c4(api[33], ct[19], ct[4], slots[0], em), DriverCapiRtCore.c4(api[46], ct[19], ok, ct[4], em), em), slots[0])
        let failLn: u64 = refs[6] != 0 ? DriverCapiRtCore.c4(api[33], ct[19], ct[4], refs[6], em) : z0
        ps[0] = DriverCapiRtCore.c5(api[61], ct[19], ok, fmts[0], DriverCapiRtCore.c5(api[61], ct[19], DriverCapiRtCore.c5(api[45], ct[19], 33, failLn, z0, em), fmts[2], fmts[1], em), em)
        ps[1] = DriverCapiRtCore.c3(api[24], ct[4], t as u64, 0)
        ps[2] = titlePtr
        ps[3] = failLn
        let _pr: u64 = DriverCapiRtCore.c6(api[57], ct[19], refs[0], refs[1], ps.rawPtr as u64, 4, em)
        let _j1: u64 = DriverCapiRtCore.c2(api[53], ct[19], bbNext)
        let _pn: u64 = DriverCapiRtCore.c2(api[3], ct[19], bbNext)
    }

    /// Emits `al test: P/R` (or `al test: P/R (S skipped)`) and enforces `AL_TEST_STRICT_TARGETS=1` fail-closed exit (`t747`).
    pub static fun emitTestSummaryAndRet(
        _ api: Span<u64>, _ ct: Span<u64>, geTy: u64, geFn: u64, _ refs: Span<u64>, _ fmts: Span<u64>, _ slots: Span<u64>
    ) {
        let em: u64 = ""
        let z0: u64 = DriverCapiRtCore.c3(api[24], ct[4], 0, 0)
        let pass: u64 = DriverCapiRtCore.c4(api[33], ct[19], ct[4], slots[0], em)
        let ran: u64 = DriverCapiRtCore.c4(api[33], ct[19], ct[4], slots[1], em)
        let skipped: u64 = DriverCapiRtCore.c4(api[33], ct[19], ct[4], slots[2], em)
        let hasSkip: u64 = DriverCapiRtCore.c5(api[45], ct[19], 33, skipped, z0, em)
        var ps = Span<u64>(stack: 4)
        ps[0] = DriverCapiRtCore.c5(api[61], ct[19], hasSkip, fmts[5], fmts[3], em)
        ps[1] = pass
        ps[2] = ran
        ps[3] = skipped
        let _ps: u64 = DriverCapiRtCore.c6(api[57], ct[19], refs[0], refs[1], ps.rawPtr as u64, 4, em)
        ps[0] = DriverCapiRtCore.makeConstStrGlobal(api, ct, ".al_st", "AL_TEST_STRICT_TARGETS", length: 22)
        let stEnv: u64 = DriverCapiRtCore.c6(api[57], ct[19], geTy, geFn, ps.rawPtr as u64, 1, em)
        let strictOn: u64 = DriverCapiRtCore.c5(api[45], ct[19], 33, stEnv, DriverCapiRtCore.c1(api[25], ct[6]), em)
        let strictBad: u64 = DriverCapiRtCore.c4(api[40], ct[19], strictOn, hasSkip, em)
        let okAll: u64 = DriverCapiRtCore.c4(api[40], ct[19], DriverCapiRtCore.c5(api[45], ct[19], 32, pass, ran, em), DriverCapiRtCore.c4(api[42], ct[19], strictBad, DriverCapiRtCore.c3(api[24], ct[1], 1, 0), em), em)
        let _ret: u64 = DriverCapiRtCore.c2(api[55], ct[19], DriverCapiRtCore.c5(api[61], ct[19], okAll, z0, DriverCapiRtCore.c3(api[24], ct[4], 1, 0), em))
    }
}
