// style:disable:file lint file_length -- Stage-1 C-API RawBuf/HeapBuf/Atomic runtime builders (<= 500 lines).
/// 100% Pure-`al` Zero-Text `libLLVM.dylib` C-API Table, Runtime Helpers & Test Runner (SH24).
///
/// Loads all 64 `LLVM*` C-API symbols once via `dlsym` into `api: Span<u64>`, builds the
/// module types (`%al_span`, `%al_obj`, `%LlvmTy`, `%LlvmOp`, `%LlvmVal`), defines internal
/// `UnsafeRawBuffer__*` / `HeapBuf__*` helpers, and builds the synthetic `@main` test runner directly
/// via `LLVMBuild*` — ZERO `.ll` text, ZERO C headers, ZERO Swift!
mod bootstrap.driver.al_pure_capi_rt_buf

use bootstrap.driver.al_pure_capi_rt_core

use bootstrap.driver.al_pure_capi_simd
use bootstrap.driver.al_pure_capi_simd2
use bootstrap.driver.al_pure_fs

native fun dlsym(_ handle: Str, _ symbol: Str) -> Str

/// Pure-`al` LLVM C-API symbol loader, module type/runtime initializer, and test-main emitter.
pub struct PureCapiRtBuf {
    pub static fun emitSplitDmpRawU64(_ api: Span<u64>, _ ct: Span<u64>, _ ps: Span<u64>) {
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let b: u64 = ct[19]
        var idxA: Span<u64> = Span<u64>(stack: 2)
        // UnsafeRawBuffer__load_u64: split 32+32-bit DMP-safe load & register reassembly
        let lf: u64 = PureCapiRtCore.defineInternalFn(api, ct, "UnsafeRawBuffer__load_u64", fty: PureCapiRtCore.c4(api[13], ct[5], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        idxA[0] = PureCapiRtCore.c2(api[5], lf, 1)
        let baseP: u64 = PureCapiRtCore.c6(api[50], b, ct[5], PureCapiRtCore.c2(api[5], lf, 0), unsafe { UnsafeRawBuffer.pointerToU64(idxA.ptr) }, 1, em)
        let lo32: u64 = PureCapiRtCore.c4(api[33], b, ct[4], baseP, em)
        idxA[0] = PureCapiRtCore.c3(api[24], ct[5], 1, 0)
        let hiP: u64 = PureCapiRtCore.c6(api[50], b, ct[4], baseP, unsafe { UnsafeRawBuffer.pointerToU64(idxA.ptr) }, 1, em)
        let hi32: u64 = PureCapiRtCore.c4(api[33], b, ct[4], hiP, em)
        let lo64: u64 = PureCapiRtCore.c4(api[46], b, lo32, ct[5], em)
        let hi64: u64 = PureCapiRtCore.c4(api[46], b, hi32, ct[5], em)
        let hiSh: u64 = PureCapiRtCore.c4(api[43], b, hi64, PureCapiRtCore.c3(api[24], ct[5], 32, 0), em)
        let _rl: u64 = PureCapiRtCore.c2(api[55], b, PureCapiRtCore.c4(api[41], b, lo64, hiSh, em))
        // UnsafeRawBuffer__store_u64: split 32+32-bit volatile DMP-safe half-stores
        var ps3: Span<u64> = Span<u64>(stack: 4)
        ps3[0] = ct[6]
        ps3[1] = ct[5]
        ps3[2] = ct[5]
        let sf: u64 = PureCapiRtCore.defineInternalFn(api, ct, "UnsafeRawBuffer__store_u64", fty: PureCapiRtCore.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps3.ptr) }, 3, 0))
        idxA[0] = PureCapiRtCore.c2(api[5], sf, 1)
        let sBase: u64 = PureCapiRtCore.c6(api[50], b, ct[5], PureCapiRtCore.c2(api[5], sf, 0), unsafe { UnsafeRawBuffer.pointerToU64(idxA.ptr) }, 1, em)
        let val64: u64 = PureCapiRtCore.c2(api[5], sf, 2)
        let slo: u64 = PureCapiRtCore.c4(api[47], b, val64, ct[4], em)
        let shi: u64 = PureCapiRtCore.c4(api[47], b, PureCapiRtCore.c4(api[44], b, val64, PureCapiRtCore.c3(api[24], ct[5], 32, 0), em), ct[4], em)
        let stLo: u64 = PureCapiRtCore.c3(api[34], b, slo, sBase)
        let _vl0: u64 = PureCapiRtCore.c2(api[95], stLo, 1)
        idxA[0] = PureCapiRtCore.c3(api[24], ct[5], 1, 0)
        let sHiP: u64 = PureCapiRtCore.c6(api[50], b, ct[4], sBase, unsafe { UnsafeRawBuffer.pointerToU64(idxA.ptr) }, 1, em)
        let stHi: u64 = PureCapiRtCore.c3(api[34], b, shi, sHiP)
        let _vl1: u64 = PureCapiRtCore.c2(api[95], stHi, 1)
        let _rs: u64 = PureCapiRtCore.c1(api[56], b)
    }

    pub static fun emitRawLoadStoreOne(_ api: Span<u64>, _ ct: Span<u64>, ps: inout Span<u64>, k: usize) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var idxA: Span<u64> = Span<u64>(stack: 2)
        let elemTy: u64 = k == 0 ? ct[2] : (k == 1 ? ct[4] : ct[5])
        let lNm: Str = k == 0 ? "UnsafeRawBuffer__load_u8" : (k == 1 ? "UnsafeRawBuffer__load_u32" : "UnsafeRawBuffer__load_u64")
        let sNm: Str = k == 0 ? "UnsafeRawBuffer__store_u8" : (k == 1 ? "UnsafeRawBuffer__store_u32" : "UnsafeRawBuffer__store_u64")
        let lf: u64 = PureCapiRtCore.defineInternalFn(api, ct, lNm, fty: PureCapiRtCore.c4(api[13], elemTy, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        idxA[0] = PureCapiRtCore.c2(api[5], lf, 1)
        let lep: u64 = PureCapiRtCore.c6(api[50], ct[19], elemTy, PureCapiRtCore.c2(api[5], lf, 0), unsafe { UnsafeRawBuffer.pointerToU64(idxA.ptr) }, 1, empty)
        let _r0: u64 = PureCapiRtCore.c2(api[55], ct[19], PureCapiRtCore.c4(api[33], ct[19], elemTy, lep, empty))

        ps[2] = elemTy
        let sf: u64 = PureCapiRtCore.defineInternalFn(api, ct, sNm, fty: PureCapiRtCore.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, 0))
        idxA[0] = PureCapiRtCore.c2(api[5], sf, 1)
        let sep: u64 = PureCapiRtCore.c6(api[50], ct[19], elemTy, PureCapiRtCore.c2(api[5], sf, 0), unsafe { UnsafeRawBuffer.pointerToU64(idxA.ptr) }, 1, empty)
        let _st: u64 = PureCapiRtCore.c3(api[34], ct[19], PureCapiRtCore.c2(api[5], sf, 2), sep)
        let _rv: u64 = PureCapiRtCore.c1(api[56], ct[19])
    }

    pub static fun initRawBufExt(_ api: Span<u64>, _ ct: Span<u64>, splitDmp: bool) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ps: Span<u64> = Span<u64>(stack: 4)
        ps[0] = ct[6]
        ps[1] = ct[5]
        let lim: usize = splitDmp ? 2 : 3
        for k in 0..lim {
            PureCapiRtBuf.emitRawLoadStoreOne(api, ct, &ps, k: k)
        }
        if splitDmp {
            PureCapiRtBuf.emitSplitDmpRawU64(api, ct, ps)
        }

        let msTy: u64 = PureCapiRtCore.c4(api[13], ct[7], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0)
        for k in 0..3 {
            let nm: Str = k == 0 ? "UnsafeRawBuffer__makeSpan" : (k == 1 ? "UnsafeRawBuffer__makeSpanU32" : "UnsafeRawBuffer__makeSpanU64")
            let mf: u64 = PureCapiRtCore.defineInternalFn(api, ct, nm, fty: msTy)
            let s0: u64 = PureCapiRtCore.c5(api[52], ct[19], PureCapiRtCore.c1(api[26], ct[7]), PureCapiRtCore.c2(api[5], mf, 0), 0, empty)
            let _rm: u64 = PureCapiRtCore.c2(api[55], ct[19], PureCapiRtCore.c5(api[52], ct[19], s0, PureCapiRtCore.c2(api[5], mf, 1), 1, empty))
        }
    }

    pub static fun initRawBufCore(_ api: Span<u64>, _ ct: Span<u64>) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ps: Span<u64> = Span<u64>(stack: 4)
        var idxA: Span<u64> = Span<u64>(stack: 2)
        ps[0] = ct[6]
        ps[1] = ct[5]
        for k in 0..2 {
            let sbFn: u64 = PureCapiRtCore.defineInternalFn(api, ct, k == 0 ? "UnsafeRawBuffer__str_byte" : "UnsafeRawBuffer__stringByte", fty: PureCapiRtCore.c4(api[13], ct[2], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
            idxA[0] = PureCapiRtCore.c2(api[5], sbFn, 1)
            let ep: u64 = PureCapiRtCore.c6(api[50], ct[19], ct[2], PureCapiRtCore.c2(api[5], sbFn, 0), unsafe { UnsafeRawBuffer.pointerToU64(idxA.ptr) }, 1, empty)
            let _r0: u64 = PureCapiRtCore.c2(api[55], ct[19], PureCapiRtCore.c4(api[33], ct[19], ct[2], ep, empty))
        }

        let avFn: u64 = PureCapiRtCore.defineInternalFn(api, ct, "UnsafeRawBuffer__argvAt", fty: PureCapiRtCore.c4(api[13], ct[6], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        idxA[0] = PureCapiRtCore.c2(api[5], avFn, 1)
        let aep: u64 = PureCapiRtCore.c6(api[50], ct[19], ct[6], PureCapiRtCore.c2(api[5], avFn, 0), unsafe { UnsafeRawBuffer.pointerToU64(idxA.ptr) }, 1, empty)
        let _r1: u64 = PureCapiRtCore.c2(api[55], ct[19], PureCapiRtCore.c4(api[33], ct[19], ct[6], aep, empty))

        ps[0] = ct[6]
        let p2i: u64 = PureCapiRtCore.defineInternalFn(api, ct, "UnsafeRawBuffer__pointerToU64", fty: PureCapiRtCore.c4(api[13], ct[5], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        let _r2: u64 = PureCapiRtCore.c2(api[55], ct[19], PureCapiRtCore.c4(api[48], ct[19], PureCapiRtCore.c2(api[5], p2i, 0), ct[5], empty))

        ps[0] = ct[5]
        let i2p: u64 = PureCapiRtCore.defineInternalFn(api, ct, "UnsafeRawBuffer__u64ToPointer", fty: PureCapiRtCore.c4(api[13], ct[6], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        let _r3: u64 = PureCapiRtCore.c2(api[55], ct[19], PureCapiRtCore.c4(api[49], ct[19], PureCapiRtCore.c2(api[5], i2p, 0), ct[6], empty))
    }

    pub static fun emitTrapGuard(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, condVal: u64, trapTy: u64, trapFn: u64) {
        let okBb: u64 = PureCapiRtCore.c3(api[4], ct[17], fnVal, unsafe { UnsafeRawBuffer.pointerToU64("ok") })
        let badBb: u64 = PureCapiRtCore.c3(api[4], ct[17], fnVal, unsafe { UnsafeRawBuffer.pointerToU64("trap") })
        let _br: u64 = PureCapiRtCore.c4(api[54], ct[19], condVal, okBb, badBb)
        let _p0: u64 = PureCapiRtCore.c2(api[3], ct[19], badBb)
        let _tc: u64 = PureCapiRtCore.c6(api[57], ct[19], trapTy, trapFn, 0, 0, unsafe { UnsafeRawBuffer.pointerToU64("") })
        let _ur: u64 = PureCapiRtCore.c1(api[72], ct[19])
        let _p1: u64 = PureCapiRtCore.c2(api[3], ct[19], okBb)
    }

    pub static fun initHeapMmap(_ api: Span<u64>, _ ct: Span<u64>, haTy: u64, trapTy: u64, trapFn: u64) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ps: Span<u64> = Span<u64>(stack: 8)
        var ca: Span<u64> = Span<u64>(stack: 8)
        ps[0] = ct[6]
        ps[1] = ct[5]
        ps[2] = ct[4]
        ps[3] = ct[4]
        ps[4] = ct[4]
        ps[5] = ct[5]
        let mmTy: u64 = PureCapiRtCore.c4(api[13], ct[6], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 6, 0)
        let mmFn: u64 = PureCapiRtCore.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("mmap") }, mmTy)
        ps[0] = ct[6]
        ps[1] = ct[5]
        let muTy: u64 = PureCapiRtCore.c4(api[13], ct[4], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0)
        let muFn: u64 = PureCapiRtCore.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("munmap") }, muTy)
        let mapFail: u64 = PureCapiRtCore.c4(api[49], ct[19], PureCapiRtCore.c3(api[24], ct[5], 0xFFFF_FFFF_FFFF_FFFF, 0), ct[6], empty)
        for k in 0..2 {
            let mf: u64 = PureCapiRtCore.defineInternalFn(api, ct, k == 0 ? "HeapBuf__mmap" : "HeapBuf__mmap_u64", fty: haTy)
            let n: u64 = PureCapiRtCore.c2(api[5], mf, 0)
            let nz: u64 = PureCapiRtCore.c5(api[45], ct[19], 33, n, PureCapiRtCore.c3(api[24], ct[5], 0, 0), empty)
            let szOk: u64 = k == 0 ? nz : PureCapiRtCore.c4(api[40], ct[19], nz, PureCapiRtCore.c5(api[45], ct[19], 37, n, PureCapiRtCore.c3(api[24], ct[5], 0x1FFF_FFFF_FFFF_FFFF, 0), empty), empty)
            PureCapiRtBuf.emitTrapGuard(api, ct, fnVal: mf, condVal: szOk, trapTy: trapTy, trapFn: trapFn)
            let nBytes: u64 = k == 0 ? n : PureCapiRtCore.c4(api[37], ct[19], n, PureCapiRtCore.c3(api[24], ct[5], 8, 0), empty)
            ca[0] = PureCapiRtCore.c1(api[25], ct[6])
            ca[1] = nBytes
            ca[2] = PureCapiRtCore.c3(api[24], ct[4], 3, 0)
            ca[3] = PureCapiRtCore.c3(api[24], ct[4], 4098, 0)
            ca[4] = PureCapiRtCore.c3(api[24], ct[4], 0xFFFF_FFFF, 0)
            ca[5] = PureCapiRtCore.c3(api[24], ct[5], 0, 0)
            let ptrV: u64 = PureCapiRtCore.c6(api[57], ct[19], mmTy, mmFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 6, empty)
            let notFail: u64 = PureCapiRtCore.c5(api[45], ct[19], 33, ptrV, mapFail, empty)
            let notNull: u64 = PureCapiRtCore.c5(api[45], ct[19], 33, ptrV, PureCapiRtCore.c1(api[25], ct[6]), empty)
            PureCapiRtBuf.emitTrapGuard(api, ct, fnVal: mf, condVal: PureCapiRtCore.c4(api[40], ct[19], notFail, notNull, empty), trapTy: trapTy, trapFn: trapFn)
            let s0: u64 = PureCapiRtCore.c5(api[52], ct[19], PureCapiRtCore.c1(api[26], ct[7]), ptrV, 0, empty)
            let _rk: u64 = PureCapiRtCore.c2(api[55], ct[19], PureCapiRtCore.c5(api[52], ct[19], s0, n, 1, empty))
        }
        ps[0] = ct[7]
        let uTy: u64 = PureCapiRtCore.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0)
        for k in 0..2 {
            let uf: u64 = PureCapiRtCore.defineInternalFn(api, ct, k == 0 ? "HeapBuf__munmap" : "HeapBuf__munmap_u64", fty: uTy)
            let sp: u64 = PureCapiRtCore.c2(api[5], uf, 0)
            let rawN: u64 = PureCapiRtCore.c4(api[51], ct[19], sp, 1, empty)
            ca[0] = PureCapiRtCore.c4(api[51], ct[19], sp, 0, empty)
            ca[1] = k == 0 ? rawN : PureCapiRtCore.c4(api[37], ct[19], rawN, PureCapiRtCore.c3(api[24], ct[5], 8, 0), empty)
            let _cu: u64 = PureCapiRtCore.c6(api[57], ct[19], muTy, muFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 2, empty)
            let _rv: u64 = PureCapiRtCore.c1(api[56], ct[19])
        }
    }

    pub static fun makeInternalZeroGlobal(_ api: Span<u64>, _ ct: Span<u64>, _ ty: u64, _ name: Str, align: u64) -> u64 {
        let g: u64 = PureCapiRtCore.c3(api[27], ct[18], ty, unsafe { UnsafeRawBuffer.pointerToU64(name) })
        let _gi: u64 = PureCapiRtCore.c2(api[28], g, PureCapiRtCore.c3(api[24], ty, 0, 0))
        let _gl: u64 = PureCapiRtCore.c2(api[6], g, 8)
        let _ga: u64 = PureCapiRtCore.c2(api[68], g, align)
        g
    }

    pub static fun initTlsEnsureKey(_ api: Span<u64>, _ ct: Span<u64>, gKey: u64, gLock: u64, gReady: u64) -> u64 {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let b: u64 = ct[19]
        var ps: Span<u64> = Span<u64>(stack: 4)
        var ca: Span<u64> = Span<u64>(stack: 4)
        ps[0] = ct[6]
        ps[1] = ct[6]
        let pkcTy: u64 = PureCapiRtCore.c4(api[13], ct[4], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0)
        let pkcFn: u64 = PureCapiRtCore.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("pthread_key_create") }, pkcTy)
        let ekTy: u64 = PureCapiRtCore.c4(api[13], ct[5], 0, 0, 0)
        let ekF: u64 = PureCapiRtCore.defineInternalFn(api, ct, "__al_tls_ensure_key", fty: ekTy)
        let bbInit: u64 = PureCapiRtCore.c3(api[4], ct[17], ekF, unsafe { UnsafeRawBuffer.pointerToU64("init") })
        let bbCreate: u64 = PureCapiRtCore.c3(api[4], ct[17], ekF, unsafe { UnsafeRawBuffer.pointerToU64("create") })
        let bbSpin: u64 = PureCapiRtCore.c3(api[4], ct[17], ekF, unsafe { UnsafeRawBuffer.pointerToU64("spin") })
        let bbDone: u64 = PureCapiRtCore.c3(api[4], ct[17], ekF, unsafe { UnsafeRawBuffer.pointerToU64("done") })
        let c0: u64 = PureCapiRtCore.c3(api[24], ct[4], 0, 0)
        let c1: u64 = PureCapiRtCore.c3(api[24], ct[4], 1, 0)
        let ld0: u64 = PureCapiRtCore.c4(api[33], b, ct[4], gReady, empty)
        let _a0: u64 = PureCapiRtCore.c2(api[68], ld0, 4)
        let _o0: u64 = PureCapiRtCore.c2(api[92], ld0, 4)
        let _br0: u64 = PureCapiRtCore.c4(api[54], b, PureCapiRtCore.c5(api[45], b, 33, ld0, c0, empty), bbDone, bbInit)
        let _pi: u64 = PureCapiRtCore.c2(api[3], b, bbInit)
        let prev: u64 = PureCapiRtCore.c6(api[91], b, 0, gLock, c1, 6, 0)
        let _bri: u64 = PureCapiRtCore.c4(api[54], b, PureCapiRtCore.c5(api[45], b, 32, prev, c0, empty), bbCreate, bbSpin)
        let _pc: u64 = PureCapiRtCore.c2(api[3], b, bbCreate)
        ca[0] = gKey
        ca[1] = PureCapiRtCore.c1(api[25], ct[6])
        let _kc: u64 = PureCapiRtCore.c6(api[57], b, pkcTy, pkcFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 2, empty)
        let st1: u64 = PureCapiRtCore.c3(api[34], b, c1, gReady)
        let _as: u64 = PureCapiRtCore.c2(api[68], st1, 4)
        let _os: u64 = PureCapiRtCore.c2(api[92], st1, 5)
        let _brc: u64 = PureCapiRtCore.c2(api[53], b, bbDone)
        let _ps: u64 = PureCapiRtCore.c2(api[3], b, bbSpin)
        let ld1: u64 = PureCapiRtCore.c4(api[33], b, ct[4], gReady, empty)
        let _a1: u64 = PureCapiRtCore.c2(api[68], ld1, 4)
        let _o1: u64 = PureCapiRtCore.c2(api[92], ld1, 4)
        let _brs: u64 = PureCapiRtCore.c4(api[54], b, PureCapiRtCore.c5(api[45], b, 33, ld1, c0, empty), bbDone, bbSpin)
        let _pd: u64 = PureCapiRtCore.c2(api[3], b, bbDone)
        let _rk: u64 = PureCapiRtCore.c2(api[55], b, PureCapiRtCore.c4(api[33], b, ct[5], gKey, empty))
        ekF
    }

    /// Emits `Atomic__load/store/fetchAdd/fetchSubtract/compareExchange` as either hardware `seq_cst`
    /// atomics (`demote == false`) or single-thread scalar loads/stores/add/sub/select (`demote == true`,
    /// `--whole-program` atomic demotion).
    pub static fun initAtomicOps32(_ api: Span<u64>, _ ct: Span<u64>, demote: bool) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let b: u64 = ct[19]
        var ps: Span<u64> = Span<u64>(stack: 4)
        ps[0] = ct[6]
        let ldF: u64 = PureCapiRtCore.defineInternalFn(api, ct, "Atomic32__load", fty: PureCapiRtCore.c4(api[13], ct[4], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        let ldV: u64 = PureCapiRtCore.c4(api[33], b, ct[4], PureCapiRtCore.c2(api[5], ldF, 0), empty)
        let _la: u64 = PureCapiRtCore.c2(api[68], ldV, 4)
        if !demote {
            let _lo: u64 = PureCapiRtCore.c2(api[92], ldV, 7)
        }
        let _rl: u64 = PureCapiRtCore.c2(api[55], b, ldV)
        ps[1] = ct[4]
        let stF: u64 = PureCapiRtCore.defineInternalFn(api, ct, "Atomic32__store", fty: PureCapiRtCore.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        let stV: u64 = PureCapiRtCore.c3(api[34], b, PureCapiRtCore.c2(api[5], stF, 1), PureCapiRtCore.c2(api[5], stF, 0))
        let _sa: u64 = PureCapiRtCore.c2(api[68], stV, 4)
        if !demote {
            let _so: u64 = PureCapiRtCore.c2(api[92], stV, 7)
        }
        let _rs: u64 = PureCapiRtCore.c1(api[56], b)
        let rmwTy: u64 = PureCapiRtCore.c4(api[13], ct[4], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0)
        for k in 0..2 {
            let fnV: u64 = PureCapiRtCore.defineInternalFn(api, ct, k == 0 ? "Atomic32__fetchAdd" : "Atomic32__fetchSubtract", fty: rmwTy)
            if demote {
                let pArg: u64 = PureCapiRtCore.c2(api[5], fnV, 0)
                let oldV: u64 = PureCapiRtCore.c4(api[33], b, ct[4], pArg, empty)
                let nxtV: u64 = PureCapiRtCore.c4(k == 0 ? api[35] : api[36], b, oldV, PureCapiRtCore.c2(api[5], fnV, 1), empty)
                let _sw: u64 = PureCapiRtCore.c3(api[34], b, nxtV, pArg)
                let _rr: u64 = PureCapiRtCore.c2(api[55], b, oldV)
            } else {
                let oldV: u64 = PureCapiRtCore.c6(api[91], b, k == 0 ? 1 : 2, PureCapiRtCore.c2(api[5], fnV, 0), PureCapiRtCore.c2(api[5], fnV, 1), 7, 0)
                let _rr: u64 = PureCapiRtCore.c2(api[55], b, oldV)
            }
        }
        ps[2] = ct[4]
        let casF: u64 = PureCapiRtCore.defineInternalFn(api, ct, "Atomic32__compareExchange", fty: PureCapiRtCore.c4(api[13], ct[1], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, 0))
        if demote {
            let pArg: u64 = PureCapiRtCore.c2(api[5], casF, 0)
            let curV: u64 = PureCapiRtCore.c4(api[33], b, ct[4], pArg, empty)
            let eqV: u64 = PureCapiRtCore.c5(api[45], b, 32, curV, PureCapiRtCore.c2(api[5], casF, 1), empty)
            let selV: u64 = PureCapiRtCore.c5(api[61], b, eqV, PureCapiRtCore.c2(api[5], casF, 2), curV, empty)
            let _sw: u64 = PureCapiRtCore.c3(api[34], b, selV, pArg)
            let _rc: u64 = PureCapiRtCore.c2(api[55], b, eqV)
        } else {
            let pair: u64 = PureCapiRtCore.c7(api[93], b, PureCapiRtCore.c2(api[5], casF, 0), PureCapiRtCore.c2(api[5], casF, 1), PureCapiRtCore.c2(api[5], casF, 2), 7, 7, 0)
            let _rc: u64 = PureCapiRtCore.c2(api[55], b, PureCapiRtCore.c4(api[51], b, pair, 1, empty))
        }
    }

    pub static fun initAtomicOps(_ api: Span<u64>, _ ct: Span<u64>, demote: bool) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let b: u64 = ct[19]
        var ps: Span<u64> = Span<u64>(stack: 4)
        ps[0] = ct[6]
        let ldF: u64 = PureCapiRtCore.defineInternalFn(api, ct, "Atomic__load", fty: PureCapiRtCore.c4(api[13], ct[5], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        let ldV: u64 = PureCapiRtCore.c4(api[33], b, ct[5], PureCapiRtCore.c2(api[5], ldF, 0), empty)
        let _la: u64 = PureCapiRtCore.c2(api[68], ldV, 8)
        if !demote {
            let _lo: u64 = PureCapiRtCore.c2(api[92], ldV, 7)
        }
        let _rl: u64 = PureCapiRtCore.c2(api[55], b, ldV)
        ps[1] = ct[5]
        let stF: u64 = PureCapiRtCore.defineInternalFn(api, ct, "Atomic__store", fty: PureCapiRtCore.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        let stV: u64 = PureCapiRtCore.c3(api[34], b, PureCapiRtCore.c2(api[5], stF, 1), PureCapiRtCore.c2(api[5], stF, 0))
        let _sa: u64 = PureCapiRtCore.c2(api[68], stV, 8)
        if !demote {
            let _so: u64 = PureCapiRtCore.c2(api[92], stV, 7)
        }
        let _rs: u64 = PureCapiRtCore.c1(api[56], b)
        let rmwTy: u64 = PureCapiRtCore.c4(api[13], ct[5], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0)
        for k in 0..2 {
            let fnV: u64 = PureCapiRtCore.defineInternalFn(api, ct, k == 0 ? "Atomic__fetchAdd" : "Atomic__fetchSubtract", fty: rmwTy)
            if demote {
                let pArg: u64 = PureCapiRtCore.c2(api[5], fnV, 0)
                let oldV: u64 = PureCapiRtCore.c4(api[33], b, ct[5], pArg, empty)
                let nxtV: u64 = PureCapiRtCore.c4(k == 0 ? api[35] : api[36], b, oldV, PureCapiRtCore.c2(api[5], fnV, 1), empty)
                let _sw: u64 = PureCapiRtCore.c3(api[34], b, nxtV, pArg)
                let _rr: u64 = PureCapiRtCore.c2(api[55], b, oldV)
            } else {
                let oldV: u64 = PureCapiRtCore.c6(api[91], b, k == 0 ? 1 : 2, PureCapiRtCore.c2(api[5], fnV, 0), PureCapiRtCore.c2(api[5], fnV, 1), 7, 0)
                let _rr: u64 = PureCapiRtCore.c2(api[55], b, oldV)
            }
        }
        ps[2] = ct[5]
        let casF: u64 = PureCapiRtCore.defineInternalFn(api, ct, "Atomic__compareExchange", fty: PureCapiRtCore.c4(api[13], ct[1], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, 0))
        if demote {
            let pArg: u64 = PureCapiRtCore.c2(api[5], casF, 0)
            let curV: u64 = PureCapiRtCore.c4(api[33], b, ct[5], pArg, empty)
            let eqV: u64 = PureCapiRtCore.c5(api[45], b, 32, curV, PureCapiRtCore.c2(api[5], casF, 1), empty)
            let selV: u64 = PureCapiRtCore.c5(api[61], b, eqV, PureCapiRtCore.c2(api[5], casF, 2), curV, empty)
            let _sw: u64 = PureCapiRtCore.c3(api[34], b, selV, pArg)
            let _rc: u64 = PureCapiRtCore.c2(api[55], b, eqV)
        } else {
            let pair: u64 = PureCapiRtCore.c7(api[93], b, PureCapiRtCore.c2(api[5], casF, 0), PureCapiRtCore.c2(api[5], casF, 1), PureCapiRtCore.c2(api[5], casF, 2), 7, 7, 0)
            let _rc: u64 = PureCapiRtCore.c2(api[55], b, PureCapiRtCore.c4(api[51], b, pair, 1, empty))
        }
        ps[0] = ct[6]
        ps[1] = ct[5]
        let alF: u64 = PureCapiRtCore.defineInternalFn(api, ct, "UnsafeRawBuffer__atomicLoad", fty: PureCapiRtCore.c4(api[13], ct[5], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        var ca: Span<u64> = Span<u64>(stack: 2)
        ca[0] = PureCapiRtCore.c2(api[5], alF, 1)
        let alG: u64 = PureCapiRtCore.c6(api[50], b, ct[5], PureCapiRtCore.c2(api[5], alF, 0), unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, empty)
        let alV: u64 = PureCapiRtCore.c4(api[33], b, ct[5], alG, empty)
        let _ala: u64 = PureCapiRtCore.c2(api[68], alV, 8)
        if !demote {
            let _alo: u64 = PureCapiRtCore.c2(api[92], alV, 2)
        }
        let _alr: u64 = PureCapiRtCore.c2(api[55], b, alV)
        ps[2] = ct[5]
        let asF: u64 = PureCapiRtCore.defineInternalFn(api, ct, "UnsafeRawBuffer__atomicStore", fty: PureCapiRtCore.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, 0))
        ca[0] = PureCapiRtCore.c2(api[5], asF, 1)
        let asG: u64 = PureCapiRtCore.c6(api[50], b, ct[5], PureCapiRtCore.c2(api[5], asF, 0), unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, empty)
        let asV: u64 = PureCapiRtCore.c3(api[34], b, PureCapiRtCore.c2(api[5], asF, 2), asG)
        let _asa: u64 = PureCapiRtCore.c2(api[68], asV, 8)
        if !demote {
            let _aso: u64 = PureCapiRtCore.c2(api[92], asV, 2)
        }
        let _asr: u64 = PureCapiRtCore.c1(api[56], b)
    }

    pub static fun initRawBufTls(_ api: Span<u64>, _ ct: Span<u64>) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let b: u64 = ct[19]
        var ps: Span<u64> = Span<u64>(stack: 4)
        var ca: Span<u64> = Span<u64>(stack: 4)
        // Lock-free atomic-once pthread_key TLS (works in BOTH multi-threaded AOT AND macOS ORC LLJIT, RT-40!).
        let gKey: u64 = PureCapiRtBuf.makeInternalZeroGlobal(api, ct, ct[5], "__al_tls_key", align: 8)
        let gLock: u64 = PureCapiRtBuf.makeInternalZeroGlobal(api, ct, ct[4], "__al_tls_lock", align: 4)
        let gReady: u64 = PureCapiRtBuf.makeInternalZeroGlobal(api, ct, ct[4], "__al_tls_ready", align: 4)
        let ekF: u64 = PureCapiRtBuf.initTlsEnsureKey(api, ct, gKey: gKey, gLock: gLock, gReady: gReady)
        let ekTy: u64 = PureCapiRtCore.c4(api[13], ct[5], 0, 0, 0)
        ps[0] = ct[5]
        let pgsTy: u64 = PureCapiRtCore.c4(api[13], ct[6], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0)
        let pgsFn: u64 = PureCapiRtCore.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("pthread_getspecific") }, pgsTy)
        ps[1] = ct[6]
        let pssTy: u64 = PureCapiRtCore.c4(api[13], ct[4], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0)
        let pssFn: u64 = PureCapiRtCore.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("pthread_setspecific") }, pssTy)
        let tgF: u64 = PureCapiRtCore.defineInternalFn(api, ct, "UnsafeRawBuffer__tlsGet", fty: ekTy)
        ca[0] = PureCapiRtCore.c6(api[57], b, ekTy, ekF, 0, 0, empty)
        let pv: u64 = PureCapiRtCore.c6(api[57], b, pgsTy, pgsFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, empty)
        let _rg: u64 = PureCapiRtCore.c2(api[55], b, PureCapiRtCore.c4(api[48], b, pv, ct[5], empty))
        let tsF: u64 = PureCapiRtCore.defineInternalFn(api, ct, "UnsafeRawBuffer__tlsSet", fty: PureCapiRtCore.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        ca[0] = PureCapiRtCore.c6(api[57], b, ekTy, ekF, 0, 0, empty)
        ca[1] = PureCapiRtCore.c4(api[49], b, PureCapiRtCore.c2(api[5], tsF, 0), ct[6], empty)
        let _ss: u64 = PureCapiRtCore.c6(api[57], b, pssTy, pssFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 2, empty)
        let _rs: u64 = PureCapiRtCore.c1(api[56], b)
        let _keep: u64 = tgF
    }

    pub static fun initRawBufAllocAndStride(_ api: Span<u64>, _ ct: Span<u64>, calTy: u64, calFn: u64, frTy: u64, frFn: u64) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ps: Span<u64> = Span<u64>(stack: 4)
        var ca: Span<u64> = Span<u64>(stack: 4)
        // UnsafeRawBuffer__alloc(i64 bytes) -> i64 (calloc(bytes, 1) -> ptrtoint)
        ps[0] = ct[5]
        let af: u64 = PureCapiRtCore.defineInternalFn(api, ct, "UnsafeRawBuffer__alloc", fty: PureCapiRtCore.c4(api[13], ct[5], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        ca[0] = PureCapiRtCore.c2(api[5], af, 0)
        ca[1] = PureCapiRtCore.c3(api[24], ct[5], 1, 0)
        let ap: u64 = PureCapiRtCore.c6(api[57], ct[19], calTy, calFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 2, empty)
        let _ra: u64 = PureCapiRtCore.c2(api[55], ct[19], PureCapiRtCore.c4(api[48], ct[19], ap, ct[5], empty))
        // UnsafeRawBuffer__realloc(i64 ptr, i64 bytes) -> i64
        ps[0] = ct[6]
        ps[1] = ct[5]
        let reaCTy: u64 = PureCapiRtCore.c4(api[13], ct[6], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0)
        let reaCFn: u64 = PureCapiRtCore.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("realloc") }, reaCTy)
        ps[0] = ct[5]
        let rf: u64 = PureCapiRtCore.defineInternalFn(api, ct, "UnsafeRawBuffer__realloc", fty: PureCapiRtCore.c4(api[13], ct[5], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
        ca[0] = PureCapiRtCore.c4(api[49], ct[19], PureCapiRtCore.c2(api[5], rf, 0), ct[6], empty)
        ca[1] = PureCapiRtCore.c2(api[5], rf, 1)
        let rp: u64 = PureCapiRtCore.c6(api[57], ct[19], reaCTy, reaCFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 2, empty)
        let _rr: u64 = PureCapiRtCore.c2(api[55], ct[19], PureCapiRtCore.c4(api[48], ct[19], rp, ct[5], empty))
        // UnsafeRawBuffer__free(i64 ptr) -> void
        let ff: u64 = PureCapiRtCore.defineInternalFn(api, ct, "UnsafeRawBuffer__free", fty: PureCapiRtCore.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        ca[0] = PureCapiRtCore.c4(api[49], ct[19], PureCapiRtCore.c2(api[5], ff, 0), ct[6], empty)
        let _cf: u64 = PureCapiRtCore.c6(api[57], ct[19], frTy, frFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, empty)
        let _rv: u64 = PureCapiRtCore.c1(api[56], ct[19])
    }

    pub static fun initRawBufFloatAndU16(_ api: Span<u64>, _ ct: Span<u64>) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ps: Span<u64> = Span<u64>(stack: 4)
        var idxA: Span<u64> = Span<u64>(stack: 2)
        ps[0] = ct[6]
        ps[1] = ct[5]
        for k in 0..3 {
            let elemTy: u64 = k == 0 ? ct[3] : (k == 1 ? ct[24] : ct[25])
            let lNm: Str = k == 0 ? "UnsafeRawBuffer__load_u16" : (k == 1 ? "UnsafeRawBuffer__load_f32" : "UnsafeRawBuffer__load_f64")
            let sNm: Str = k == 0 ? "UnsafeRawBuffer__store_u16" : (k == 1 ? "UnsafeRawBuffer__store_f32" : "UnsafeRawBuffer__store_f64")
            let lf: u64 = PureCapiRtCore.defineInternalFn(api, ct, lNm, fty: PureCapiRtCore.c4(api[13], elemTy, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
            idxA[0] = PureCapiRtCore.c2(api[5], lf, 1)
            let lep: u64 = PureCapiRtCore.c6(api[50], ct[19], elemTy, PureCapiRtCore.c2(api[5], lf, 0), unsafe { UnsafeRawBuffer.pointerToU64(idxA.ptr) }, 1, empty)
            let _r0: u64 = PureCapiRtCore.c2(api[55], ct[19], PureCapiRtCore.c4(api[33], ct[19], elemTy, lep, empty))

            ps[2] = elemTy
            let sf: u64 = PureCapiRtCore.defineInternalFn(api, ct, sNm, fty: PureCapiRtCore.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, 0))
            idxA[0] = PureCapiRtCore.c2(api[5], sf, 1)
            let sep: u64 = PureCapiRtCore.c6(api[50], ct[19], elemTy, PureCapiRtCore.c2(api[5], sf, 0), unsafe { UnsafeRawBuffer.pointerToU64(idxA.ptr) }, 1, empty)
            let _st: u64 = PureCapiRtCore.c3(api[34], ct[19], PureCapiRtCore.c2(api[5], sf, 2), sep)
            let _rv: u64 = PureCapiRtCore.c1(api[56], ct[19])
        }
    }

    pub static fun initHeapBuf(_ api: Span<u64>, _ ct: Span<u64>, demoteAtomics: bool) {
        let empty: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ps: Span<u64> = Span<u64>(stack: 4)
        var ca: Span<u64> = Span<u64>(stack: 4)
        let trapTy: u64 = PureCapiRtCore.c4(api[13], ct[0], 0, 0, 0)
        let trapFn: u64 = PureCapiRtCore.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("llvm.trap") }, trapTy)
        let coldK: u64 = PureCapiRtCore.c2(api[7], unsafe { UnsafeRawBuffer.pointerToU64("cold") }, 4)
        let nrK: u64 = PureCapiRtCore.c2(api[7], unsafe { UnsafeRawBuffer.pointerToU64("noreturn") }, 8)
        let _tnw: u64 = PureCapiRtCore.c3(api[9], trapFn, 0xFFFF_FFFF, ct[16])
        if coldK != 0 {
            let _tcold: u64 = PureCapiRtCore.c3(api[9], trapFn, 0xFFFF_FFFF, PureCapiRtCore.c3(api[8], ct[17], coldK, 0))
        }
        if nrK != 0 {
            let _tnr: u64 = PureCapiRtCore.c3(api[9], trapFn, 0xFFFF_FFFF, PureCapiRtCore.c3(api[8], ct[17], nrK, 0))
        }
        let rbTrap: u64 = PureCapiRtCore.defineInternalFn(api, ct, "UnsafeRawBuffer__trap", fty: trapTy)
        let _tc0: u64 = PureCapiRtCore.c6(api[57], ct[19], trapTy, trapFn, 0, 0, empty)
        let _ur0: u64 = PureCapiRtCore.c1(api[72], ct[19])
        ps[0] = ct[5]
        ps[1] = ct[5]
        let calTy: u64 = PureCapiRtCore.c4(api[13], ct[6], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0)
        let calFn: u64 = PureCapiRtCore.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("calloc") }, calTy)
        let noAliasK: u64 = PureCapiRtCore.c2(api[7], unsafe { UnsafeRawBuffer.pointerToU64("noalias") }, 7)
        let _cnw: u64 = PureCapiRtCore.c3(api[9], calFn, 0xFFFF_FFFF, ct[16])
        if noAliasK != 0 {
            let _cna: u64 = PureCapiRtCore.c3(api[9], calFn, 0, PureCapiRtCore.c3(api[8], ct[17], noAliasK, 0))
        }
        ps[0] = ct[6]
        let frTy: u64 = PureCapiRtCore.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0)
        let frFn: u64 = PureCapiRtCore.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("free") }, frTy)
        let _fnw: u64 = PureCapiRtCore.c3(api[9], frFn, 0xFFFF_FFFF, ct[16])
        ps[0] = ct[5]
        let haTy: u64 = PureCapiRtCore.c4(api[13], ct[7], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0)
        for k in 0..3 {
            let nm: Str = k == 0 ? "HeapBuf__alloc" : (k == 1 ? "HeapBuf__alloc_u32" : "HeapBuf__alloc_u64")
            let sz: u64 = k == 0 ? 1 : (k == 1 ? 4 : 8)
            let hf: u64 = PureCapiRtCore.defineInternalFn(api, ct, nm, fty: haTy)
            let n: u64 = PureCapiRtCore.c2(api[5], hf, 0)
            ca[0] = n
            ca[1] = PureCapiRtCore.c3(api[24], ct[5], sz, 0)
            let ptrV: u64 = PureCapiRtCore.c6(api[57], ct[19], calTy, calFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 2, empty)
            let isZero: u64 = PureCapiRtCore.c5(api[45], ct[19], 32, n, PureCapiRtCore.c3(api[24], ct[5], 0, 0), empty)
            let isNN: u64 = PureCapiRtCore.c5(api[45], ct[19], 33, ptrV, PureCapiRtCore.c1(api[25], ct[6]), empty)
            PureCapiRtBuf.emitTrapGuard(api, ct, fnVal: hf, condVal: PureCapiRtCore.c4(api[41], ct[19], isZero, isNN, empty), trapTy: trapTy, trapFn: trapFn)
            let s0: u64 = PureCapiRtCore.c5(api[52], ct[19], PureCapiRtCore.c1(api[26], ct[7]), ptrV, 0, empty)
            let _rk: u64 = PureCapiRtCore.c2(api[55], ct[19], PureCapiRtCore.c5(api[52], ct[19], s0, n, 1, empty))
        }
        PureCapiRtBuf.initHeapMmap(api, ct, haTy: haTy, trapTy: trapTy, trapFn: trapFn)
        ps[0] = ct[7]
        let hfr: u64 = PureCapiRtCore.defineInternalFn(api, ct, "HeapBuf__free", fty: PureCapiRtCore.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
        ca[0] = PureCapiRtCore.c4(api[51], ct[19], PureCapiRtCore.c2(api[5], hfr, 0), 0, empty)
        let _cf: u64 = PureCapiRtCore.c6(api[57], ct[19], frTy, frFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, empty)
        let _rv: u64 = PureCapiRtCore.c1(api[56], ct[19])
        PureCapiRtBuf.initRawBufAllocAndStride(api, ct, calTy: calTy, calFn: calFn, frTy: frTy, frFn: frFn)
        PureCapiRtBuf.initRawBufFloatAndU16(api, ct)
        PureCapiRtBuf.initRawBufTls(api, ct)
        PureCapiRtBuf.initAtomicOps(api, ct, demote: demoteAtomics)
        PureCapiRtBuf.initAtomicOps32(api, ct, demote: demoteAtomics)
        let _keep: u64 = rbTrap
    }

}
