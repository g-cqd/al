// style:disable:file lint file_length -- multiline formatted
/// On-demand LLVM C-API Objective-C & Apple Silicon Metal runtime bridge (`ObjC.*`).
///
/// Emits `internal` `ObjC__*` helpers lazily ONLY when a module calls `ObjC.*`, keeping non-ObjC
/// and cross-target (Linux/WASM) builds 100% free of `@objc_msgSend` / `@MTLCreateSystemDefaultDevice` references.
mod bootstrap.driver.al_pure_capi_objc

use bootstrap.driver.al_pure_fs

native fun dlopen(_ path: Str, _ mode: i32) -> Str

/// Lazily generates exact AAPCS64 `objc_msgSend` / Metal / HFA LLVM IR helpers via libLLVM C-API.
pub struct PureCapiObjC {
    private static fun c1(_ fnAddr: u64, _ a: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call1(UnsafeRawBuffer.u64ToPointer(fnAddr), a) }
    }
    private static fun c2(_ fnAddr: u64, _ a: u64, _ b: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call2(UnsafeRawBuffer.u64ToPointer(fnAddr), a, b) }
    }
    private static fun c3(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call3(UnsafeRawBuffer.u64ToPointer(fnAddr), a, b, c) }
    }
    private static fun c4(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call4(UnsafeRawBuffer.u64ToPointer(fnAddr), a, b, c, d) }
    }
    private static fun c5(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call5(UnsafeRawBuffer.u64ToPointer(fnAddr), a, b, c, d, e) }
    }
    private static fun c6(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64, _ g: u64) -> u64 {
        unsafe { UnsafeRawBuffer.call6(UnsafeRawBuffer.u64ToPointer(fnAddr), a, b, c, d, e, g) }
    }

    private static fun ensureExt(_ api: Span<u64>, _ ct: Span<u64>, _ name: Str, fty: u64) -> u64 {
        let ex: u64 = PureCapiObjC.c2(api[11], ct[18], unsafe { UnsafeRawBuffer.pointerToU64(name) })
        ex != 0 ? ex : PureCapiObjC.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64(name) }, fty)
    }

    private static fun ensureMsgSend(_ api: Span<u64>, _ ct: Span<u64>) -> u64 {
        var ps: Span<u64> = Span<u64>(stack: 2)
        ps[0] = ct[6]
        ps[1] = ct[6]
        PureCapiObjC.ensureExt(api, ct, "objc_msgSend", fty: PureCapiObjC.c4(api[13], ct[6], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 1))
    }

    private static fun ensureSelReg(_ api: Span<u64>, _ ct: Span<u64>) -> u64 {
        var ps: Span<u64> = Span<u64>(stack: 1)
        ps[0] = ct[6]
        PureCapiObjC.ensureExt(api, ct, "sel_registerName", fty: PureCapiObjC.c4(api[13], ct[6], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
    }
    private static fun ensureGetClass(_ api: Span<u64>, _ ct: Span<u64>) -> u64 {
        var ps: Span<u64> = Span<u64>(stack: 1)
        ps[0] = ct[6]
        PureCapiObjC.ensureExt(api, ct, "objc_getClass", fty: PureCapiObjC.c4(api[13], ct[6], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
    }
    private static fun strConst(_ api: Span<u64>, _ ct: Span<u64>, _ gname: Str, _ text: Str, len: u64) -> u64 {
        let ex: u64 = PureCapiObjC.c2(api[11], ct[18], unsafe { UnsafeRawBuffer.pointerToU64(gname) })
        if ex != 0 {
            return ex
        }
        let cstr: u64 = PureCapiObjC.c4(api[30], ct[17], unsafe { UnsafeRawBuffer.pointerToU64(text) }, len, 0)
        let g: u64 = PureCapiObjC.c3(api[27], ct[18], PureCapiObjC.c2(api[23], ct[2], len +% 1), unsafe { UnsafeRawBuffer.pointerToU64(gname) })
        let _i: u64 = PureCapiObjC.c2(api[28], g, cstr)
        let _c: u64 = PureCapiObjC.c2(api[29], g, 1)
        let _l: u64 = PureCapiObjC.c2(api[6], g, 8)
        g
    }

    private static fun startFn(_ api: Span<u64>, _ ct: Span<u64>, ob: u64, _ name: Str, fty: u64) -> u64 {
        let f: u64 = PureCapiObjC.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64(name) }, fty)
        let _l: u64 = PureCapiObjC.c2(api[6], f, 8)
        let _a: u64 = PureCapiObjC.c3(api[9], f, 0xFFFF_FFFF, ct[16])
        let _p: u64 = PureCapiObjC.c2(api[3], ob, PureCapiObjC.c3(api[4], ct[17], f, unsafe { UnsafeRawBuffer.pointerToU64("entry") }))
        f
    }
    private static fun buildSel(_ api: Span<u64>, _ ct: Span<u64>, ob: u64, selStrPtr: u64) -> u64 {
        var p1: Span<u64> = Span<u64>(stack: 1)
        p1[0] = ct[6]
        let sTy: u64 = PureCapiObjC.c4(api[13], ct[6], unsafe { UnsafeRawBuffer.pointerToU64(p1.ptr) }, 1, 0)
        let sFn: u64 = PureCapiObjC.ensureSelReg(api, ct)
        var ca: Span<u64> = Span<u64>(stack: 1)
        ca[0] = selStrPtr
        PureCapiObjC.c6(api[57], ob, sTy, sFn, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, unsafe { UnsafeRawBuffer.pointerToU64("") })
    }

    private static fun defCore(_ api: Span<u64>, _ ct: Span<u64>, ob: u64, _ name: Str) -> u64 {
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ps: Span<u64> = Span<u64>(stack: 4)
        var ca: Span<u64> = Span<u64>(stack: 4)
        if PureFS.strEquals(name, "ObjC__cls") {
            ps[0] = ct[6]
            let f: u64 = PureCapiObjC.startFn(api, ct, ob: ob, name, fty: PureCapiObjC.c4(api[13], ct[5], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
            let gTy: u64 = PureCapiObjC.c4(api[13], ct[6], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0)
            ca[0] = PureCapiObjC.c2(api[5], f, 0)
            let p: u64 = PureCapiObjC.c6(api[57], ob, gTy, PureCapiObjC.ensureGetClass(api, ct), unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, em)
            let _r: u64 = PureCapiObjC.c2(api[55], ob, PureCapiObjC.c4(api[48], ob, p, ct[5], em))
            return f
        }
        if PureFS.strEquals(name, "ObjC__metalDevice") || PureFS.strEquals(name, "ObjC__autoreleasePush") {
            let isMtl: bool = PureFS.strEquals(name, "ObjC__metalDevice")
            let f: u64 = PureCapiObjC.startFn(api, ct, ob: ob, name, fty: PureCapiObjC.c4(api[13], ct[5], 0, 0, 0))
            let eTy: u64 = PureCapiObjC.c4(api[13], ct[6], 0, 0, 0)
            let eFn: u64 = PureCapiObjC.ensureExt(api, ct, isMtl ? "MTLCreateSystemDefaultDevice" : "objc_autoreleasePoolPush", fty: eTy)
            let p: u64 = PureCapiObjC.c6(api[57], ob, eTy, eFn, 0, 0, em)
            let _r: u64 = PureCapiObjC.c2(api[55], ob, PureCapiObjC.c4(api[48], ob, p, ct[5], em))
            return f
        }
        if PureFS.strEquals(name, "ObjC__autoreleasePop") {
            ps[0] = ct[5]
            let f: u64 = PureCapiObjC.startFn(api, ct, ob: ob, name, fty: PureCapiObjC.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
            ps[0] = ct[6]
            let eTy: u64 = PureCapiObjC.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0)
            ca[0] = PureCapiObjC.c4(api[49], ob, PureCapiObjC.c2(api[5], f, 0), ct[6], em)
            let _c: u64 = PureCapiObjC.c6(api[57], ob, eTy, PureCapiObjC.ensureExt(api, ct, "objc_autoreleasePoolPop", fty: eTy), unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, em)
            let _r: u64 = PureCapiObjC.c1(api[56], ob)
            return f
        }
        if PureFS.strEquals(name, "ObjC__nsstring") {
            ps[0] = ct[6]
            let f: u64 = PureCapiObjC.startFn(api, ct, ob: ob, name, fty: PureCapiObjC.c4(api[13], ct[5], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
            let gTy: u64 = PureCapiObjC.c4(api[13], ct[6], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0)
            ca[0] = PureCapiObjC.strConst(api, ct, "__al_oc_nsstr", "NSString", len: 8)
            let cls: u64 = PureCapiObjC.c6(api[57], ob, gTy, PureCapiObjC.ensureGetClass(api, ct), unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, em)
            let sel: u64 = PureCapiObjC.buildSel(api, ct, ob: ob, selStrPtr: PureCapiObjC.strConst(api, ct, "__al_oc_utf8", "stringWithUTF8String:", len: 21))
            ps[0] = ct[6]
            ps[1] = ct[6]
            ps[2] = ct[6]
            ca[0] = cls
            ca[1] = sel
            ca[2] = PureCapiObjC.c2(api[5], f, 0)
            let obj: u64 = PureCapiObjC.c6(api[57], ob, PureCapiObjC.c4(api[13], ct[6], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, 0), PureCapiObjC.ensureMsgSend(api, ct), unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 3, em)
            let _r: u64 = PureCapiObjC.c2(api[55], ob, PureCapiObjC.c4(api[48], ob, obj, ct[5], em))
            return f
        }
        0
    }

    private static fun defMsgSend(
        _ api: Span<u64>, _ ct: Span<u64>, ob: u64, _ name: Str, nExtra: usize, isFloat: bool, retMode: u32
    ) -> u64 {
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ps: Span<u64> = Span<u64>(stack: 8)
        var cp: Span<u64> = Span<u64>(stack: 8)
        var ca: Span<u64> = Span<u64>(stack: 8)
        let extraTy: u64 = isFloat ? ct[25] : ct[5]
        ps[0] = ct[5]
        ps[1] = ct[6]
        cp[0] = ct[6]
        cp[1] = ct[6]
        for i in 0..nExtra {
            ps[2 +% i] = extraTy
            cp[2 +% i] = extraTy
        }
        let nArgs: u64 = (2 +% nExtra) as u64
        let fnRet: u64 = retMode == 0 ? ct[0] : (retMode == 1 ? ct[25] : ct[5])
        let callRet: u64 = retMode == 0 ? ct[0] : (retMode == 1 ? ct[25] : ct[6])
        let f: u64 = PureCapiObjC.startFn(api, ct, ob: ob, name, fty: PureCapiObjC.c4(api[13], fnRet, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, nArgs, 0))
        ca[0] = PureCapiObjC.c4(api[49], ob, PureCapiObjC.c2(api[5], f, 0), ct[6], em)
        ca[1] = PureCapiObjC.buildSel(api, ct, ob: ob, selStrPtr: PureCapiObjC.c2(api[5], f, 1))
        for i in 0..nExtra {
            ca[2 +% i] = PureCapiObjC.c2(api[5], f, (2 +% i) as u64)
        }
        let res: u64 = PureCapiObjC.c6(api[57], ob, PureCapiObjC.c4(api[13], callRet, unsafe { UnsafeRawBuffer.pointerToU64(cp.ptr) }, nArgs, 0), PureCapiObjC.ensureMsgSend(api, ct), unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, nArgs, em)
        let _r: u64 = retMode == 0 ? PureCapiObjC.c1(api[56], ob) : PureCapiObjC.c2(api[55], ob, retMode == 1 ? res : PureCapiObjC.c4(api[48], ob, res, ct[5], em))
        f
    }

    private static fun defHfaOut(_ api: Span<u64>, _ ct: Span<u64>, ob: u64, _ name: Str, lanes: usize) -> u64 {
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ps: Span<u64> = Span<u64>(stack: 4)
        var ca: Span<u64> = Span<u64>(stack: 4)
        ps[0] = ct[5]
        ps[1] = ct[6]
        ps[2] = ct[5]
        let f: u64 = PureCapiObjC.startFn(api, ct, ob: ob, name, fty: PureCapiObjC.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, 0))
        let hfaTy: u64 = PureCapiObjC.c2(api[23], ct[25], lanes as u64)
        ps[0] = ct[6]
        ps[1] = ct[6]
        ca[0] = PureCapiObjC.c4(api[49], ob, PureCapiObjC.c2(api[5], f, 0), ct[6], em)
        ca[1] = PureCapiObjC.buildSel(api, ct, ob: ob, selStrPtr: PureCapiObjC.c2(api[5], f, 1))
        let agg: u64 = PureCapiObjC.c6(api[57], ob, PureCapiObjC.c4(api[13], hfaTy, unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0), PureCapiObjC.ensureMsgSend(api, ct), unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 2, em)
        let outI: u64 = PureCapiObjC.c2(api[5], f, 2)
        let bbSt: u64 = PureCapiObjC.c3(api[4], ct[17], f, unsafe { UnsafeRawBuffer.pointerToU64("store") })
        let bbDn: u64 = PureCapiObjC.c3(api[4], ct[17], f, unsafe { UnsafeRawBuffer.pointerToU64("done") })
        let _br: u64 = PureCapiObjC.c4(api[54], ob, PureCapiObjC.c5(api[45], ob, 33, outI, PureCapiObjC.c3(api[24], ct[5], 0, 0), em), bbSt, bbDn)
        let _ps: u64 = PureCapiObjC.c2(api[3], ob, bbSt)
        let outP: u64 = PureCapiObjC.c4(api[49], ob, outI, ct[6], em)
        for i in 0..lanes {
            ca[0] = PureCapiObjC.c3(api[24], ct[5], i as u64, 0)
            let gep: u64 = PureCapiObjC.c6(api[50], ob, ct[25], outP, unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 1, em)
            let _sv: u64 = PureCapiObjC.c3(api[34], ob, PureCapiObjC.c4(api[51], ob, agg, i as u64, em), gep)
        }
        let _bd: u64 = PureCapiObjC.c2(api[53], ob, bbDn)
        let _pd: u64 = PureCapiObjC.c2(api[3], ob, bbDn)
        let _rv: u64 = PureCapiObjC.c1(api[56], ob)
        f
    }

    private static fun defMsgRect3(_ api: Span<u64>, _ ct: Span<u64>, ob: u64, _ name: Str) -> u64 {
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ps: Span<u64> = Span<u64>(stack: 10)
        var cp: Span<u64> = Span<u64>(stack: 10)
        var ca: Span<u64> = Span<u64>(stack: 10)
        ps[0] = ct[5]
        ps[1] = ct[6]
        cp[0] = ct[6]
        cp[1] = ct[6]
        for i in 0..7 {
            let t: u64 = i < 4 ? ct[25] : ct[5]
            ps[2 +% i] = t
            cp[2 +% i] = t
        }
        let f: u64 = PureCapiObjC.startFn(api, ct, ob: ob, name, fty: PureCapiObjC.c4(api[13], ct[5], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 9, 0))
        ca[0] = PureCapiObjC.c4(api[49], ob, PureCapiObjC.c2(api[5], f, 0), ct[6], em)
        ca[1] = PureCapiObjC.buildSel(api, ct, ob: ob, selStrPtr: PureCapiObjC.c2(api[5], f, 1))
        for i in 2..9 {
            ca[i] = PureCapiObjC.c2(api[5], f, i as u64)
        }
        let p: u64 = PureCapiObjC.c6(api[57], ob, PureCapiObjC.c4(api[13], ct[6], unsafe { UnsafeRawBuffer.pointerToU64(cp.ptr) }, 9, 0), PureCapiObjC.ensureMsgSend(api, ct), unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 9, em)
        let _r: u64 = PureCapiObjC.c2(api[55], ob, PureCapiObjC.c4(api[48], ob, p, ct[5], em))
        f
    }

    private static fun storeMtlSize(_ api: Span<u64>, _ ct: Span<u64>, ob: u64, x: u64, y: u64) -> u64 {
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let buf: u64 = PureCapiObjC.c3(api[31], ob, PureCapiObjC.c2(api[23], ct[5], 3), em)
        let _a: u64 = PureCapiObjC.c2(api[68], buf, 8)
        let _s0: u64 = PureCapiObjC.c3(api[34], ob, x, buf)
        var ix: Span<u64> = Span<u64>(stack: 1)
        ix[0] = PureCapiObjC.c3(api[24], ct[5], 1, 0)
        let _s1: u64 = PureCapiObjC.c3(api[34], ob, y, PureCapiObjC.c6(api[50], ob, ct[5], buf, unsafe { UnsafeRawBuffer.pointerToU64(ix.ptr) }, 1, em))
        ix[0] = PureCapiObjC.c3(api[24], ct[5], 2, 0)
        let _s2: u64 = PureCapiObjC.c3(api[34], ob, PureCapiObjC.c3(api[24], ct[5], 1, 0), PureCapiObjC.c6(api[50], ob, ct[5], buf, unsafe { UnsafeRawBuffer.pointerToU64(ix.ptr) }, 1, em))
        buf
    }

    private static fun defMetalDispatch(_ api: Span<u64>, _ ct: Span<u64>, ob: u64, _ name: Str, is2D: bool) -> u64 {
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let nArgs: u64 = is2D ? 5 : 3
        var ps: Span<u64> = Span<u64>(stack: 6)
        for i in 0..5 {
            ps[i] = ct[5]
        }
        let f: u64 = PureCapiObjC.startFn(api, ct, ob: ob, name, fty: PureCapiObjC.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, nArgs, 0))
        let one: u64 = PureCapiObjC.c3(api[24], ct[5], 1, 0)
        let gBuf: u64 = PureCapiObjC.storeMtlSize(api, ct, ob: ob, x: PureCapiObjC.c2(api[5], f, 1), y: is2D ? PureCapiObjC.c2(api[5], f, 2) : one)
        let tBuf: u64 = PureCapiObjC.storeMtlSize(api, ct, ob: ob, x: PureCapiObjC.c2(api[5], f, is2D ? 3 : 2), y: is2D ? PureCapiObjC.c2(api[5], f, 4) : one)
        var cp: Span<u64> = Span<u64>(stack: 4)
        var ca: Span<u64> = Span<u64>(stack: 4)
        for i in 0..4 {
            cp[i] = ct[6]
        }
        ca[0] = PureCapiObjC.c4(api[49], ob, PureCapiObjC.c2(api[5], f, 0), ct[6], em)
        ca[1] = PureCapiObjC.buildSel(api, ct, ob: ob, selStrPtr: PureCapiObjC.strConst(api, ct, "__al_oc_disp", "dispatchThreadgroups:threadsPerThreadgroup:", len: 43))
        ca[2] = gBuf
        ca[3] = tBuf
        let _c: u64 = PureCapiObjC.c6(api[57], ob, PureCapiObjC.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(cp.ptr) }, 4, 0), PureCapiObjC.ensureMsgSend(api, ct), unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 4, em)
        let _r: u64 = PureCapiObjC.c1(api[56], ob)
        f
    }

    private static fun defMetalMisc(_ api: Span<u64>, _ ct: Span<u64>, ob: u64, _ name: Str) -> u64 {
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var ps: Span<u64> = Span<u64>(stack: 6)
        var cp: Span<u64> = Span<u64>(stack: 6)
        var ca: Span<u64> = Span<u64>(stack: 6)
        if PureFS.strEquals(name, "ObjC__setBytes") || PureFS.strEquals(name, "ObjC__setBytesU32") {
            ps[0] = ct[5]
            ps[1] = ct[4]
            ps[2] = ct[5]
            let f: u64 = PureCapiObjC.startFn(api, ct, ob: ob, name, fty: PureCapiObjC.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, 0))
            let slot: u64 = PureCapiObjC.c3(api[31], ob, ct[4], em)
            let _st: u64 = PureCapiObjC.c3(api[34], ob, PureCapiObjC.c2(api[5], f, 1), slot)
            cp[0] = ct[6]
            cp[1] = ct[6]
            cp[2] = ct[6]
            cp[3] = ct[5]
            cp[4] = ct[5]
            ca[0] = PureCapiObjC.c4(api[49], ob, PureCapiObjC.c2(api[5], f, 0), ct[6], em)
            ca[1] = PureCapiObjC.buildSel(api, ct, ob: ob, selStrPtr: PureCapiObjC.strConst(api, ct, "__al_oc_sb", "setBytes:length:atIndex:", len: 24))
            ca[2] = slot
            ca[3] = PureCapiObjC.c3(api[24], ct[5], 4, 0)
            ca[4] = PureCapiObjC.c2(api[5], f, 2)
            let _c: u64 = PureCapiObjC.c6(api[57], ob, PureCapiObjC.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(cp.ptr) }, 5, 0), PureCapiObjC.ensureMsgSend(api, ct), unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 5, em)
            let _r: u64 = PureCapiObjC.c1(api[56], ob)
            return f
        }
        if PureFS.strEquals(name, "ObjC__compileLibrary") {
            ps[0] = ct[5]
            ps[1] = ct[5]
            let f: u64 = PureCapiObjC.startFn(api, ct, ob: ob, name, fty: PureCapiObjC.c4(api[13], ct[5], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 2, 0))
            let errSlot: u64 = PureCapiObjC.c3(api[31], ob, ct[6], em)
            let _se: u64 = PureCapiObjC.c3(api[34], ob, PureCapiObjC.c1(api[25], ct[6]), errSlot)
            cp[0] = ct[6]
            cp[1] = ct[6]
            cp[2] = ct[5]
            cp[3] = ct[5]
            cp[4] = ct[6]
            ca[0] = PureCapiObjC.c4(api[49], ob, PureCapiObjC.c2(api[5], f, 0), ct[6], em)
            ca[1] = PureCapiObjC.buildSel(api, ct, ob: ob, selStrPtr: PureCapiObjC.strConst(api, ct, "__al_oc_lib", "newLibraryWithSource:options:error:", len: 35))
            ca[2] = PureCapiObjC.c2(api[5], f, 1)
            ca[3] = PureCapiObjC.c3(api[24], ct[5], 0, 0)
            ca[4] = errSlot
            let lib: u64 = PureCapiObjC.c6(api[57], ob, PureCapiObjC.c4(api[13], ct[6], unsafe { UnsafeRawBuffer.pointerToU64(cp.ptr) }, 5, 0), PureCapiObjC.ensureMsgSend(api, ct), unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 5, em)
            let _r: u64 = PureCapiObjC.c2(api[55], ob, PureCapiObjC.c4(api[48], ob, lib, ct[5], em))
            return f
        }
        if PureFS.strEquals(name, "ObjC__attachResizeDelegate") {
            ps[0] = ct[5]
            let f: u64 = PureCapiObjC.startFn(api, ct, ob: ob, name, fty: PureCapiObjC.c4(api[13], ct[5], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 1, 0))
            let _r: u64 = PureCapiObjC.c2(api[55], ob, PureCapiObjC.c3(api[24], ct[5], 0, 0))
            return f
        }
        if PureFS.strEquals(name, "ObjC__sendEventWithResize") {
            ps[0] = ct[5]
            ps[1] = ct[5]
            ps[2] = ct[13]
            let f: u64 = PureCapiObjC.startFn(api, ct, ob: ob, name, fty: PureCapiObjC.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(ps.ptr) }, 3, 0))
            cp[0] = ct[6]
            cp[1] = ct[6]
            cp[2] = ct[6]
            ca[0] = PureCapiObjC.c4(api[49], ob, PureCapiObjC.c2(api[5], f, 0), ct[6], em)
            ca[1] = PureCapiObjC.buildSel(api, ct, ob: ob, selStrPtr: PureCapiObjC.strConst(api, ct, "__al_oc_se", "sendEvent:", len: 10))
            ca[2] = PureCapiObjC.c4(api[49], ob, PureCapiObjC.c2(api[5], f, 1), ct[6], em)
            let _c: u64 = PureCapiObjC.c6(api[57], ob, PureCapiObjC.c4(api[13], ct[0], unsafe { UnsafeRawBuffer.pointerToU64(cp.ptr) }, 3, 0), PureCapiObjC.ensureMsgSend(api, ct), unsafe { UnsafeRawBuffer.pointerToU64(ca.ptr) }, 3, em)
            let _r: u64 = PureCapiObjC.c1(api[56], ob)
            return f
        }
        0
    }

    private static fun dispatchMsgName(_ api: Span<u64>, _ ct: Span<u64>, ob: u64, _ name: Str) -> u64 {
        if PureFS.strEquals(name, "ObjC__msg0") {
            return PureCapiObjC.defMsgSend(api, ct, ob: ob, name, nExtra: 0, isFloat: false, retMode: 2)
        }
        if PureFS.strEquals(name, "ObjC__msg1") {
            return PureCapiObjC.defMsgSend(api, ct, ob: ob, name, nExtra: 1, isFloat: false, retMode: 2)
        }
        if PureFS.strEquals(name, "ObjC__msg2") {
            return PureCapiObjC.defMsgSend(api, ct, ob: ob, name, nExtra: 2, isFloat: false, retMode: 2)
        }
        if PureFS.strEquals(name, "ObjC__msg3") {
            return PureCapiObjC.defMsgSend(api, ct, ob: ob, name, nExtra: 3, isFloat: false, retMode: 2)
        }
        if PureFS.strEquals(name, "ObjC__msg4") {
            return PureCapiObjC.defMsgSend(api, ct, ob: ob, name, nExtra: 4, isFloat: false, retMode: 2)
        }
        if PureFS.strEquals(name, "ObjC__void0") {
            return PureCapiObjC.defMsgSend(api, ct, ob: ob, name, nExtra: 0, isFloat: false, retMode: 0)
        }
        if PureFS.strEquals(name, "ObjC__void1") {
            return PureCapiObjC.defMsgSend(api, ct, ob: ob, name, nExtra: 1, isFloat: false, retMode: 0)
        }
        if PureFS.strEquals(name, "ObjC__void2") {
            return PureCapiObjC.defMsgSend(api, ct, ob: ob, name, nExtra: 2, isFloat: false, retMode: 0)
        }
        if PureFS.strEquals(name, "ObjC__void3") {
            return PureCapiObjC.defMsgSend(api, ct, ob: ob, name, nExtra: 3, isFloat: false, retMode: 0)
        }
        0
    }

    private static fun dispatchFpAndMetal(_ api: Span<u64>, _ ct: Span<u64>, ob: u64, _ name: Str) -> u64 {
        if PureFS.strEquals(name, "ObjC__msgFloat0") {
            return PureCapiObjC.defMsgSend(api, ct, ob: ob, name, nExtra: 0, isFloat: true, retMode: 1)
        }
        if PureFS.strEquals(name, "ObjC__msgWithFloat1") {
            return PureCapiObjC.defMsgSend(api, ct, ob: ob, name, nExtra: 1, isFloat: true, retMode: 2)
        }
        if PureFS.strEquals(name, "ObjC__voidFloat1") {
            return PureCapiObjC.defMsgSend(api, ct, ob: ob, name, nExtra: 1, isFloat: true, retMode: 0)
        }
        if PureFS.strEquals(name, "ObjC__voidFloat2") {
            return PureCapiObjC.defMsgSend(api, ct, ob: ob, name, nExtra: 2, isFloat: true, retMode: 0)
        }
        if PureFS.strEquals(name, "ObjC__voidFloat4") {
            return PureCapiObjC.defMsgSend(api, ct, ob: ob, name, nExtra: 4, isFloat: true, retMode: 0)
        }
        if PureFS.strEquals(name, "ObjC__msgRect3") {
            return PureCapiObjC.defMsgRect3(api, ct, ob: ob, name)
        }
        if PureFS.strEquals(name, "ObjC__msgPoint0") {
            return PureCapiObjC.defHfaOut(api, ct, ob: ob, name, lanes: 2)
        }
        if PureFS.strEquals(name, "ObjC__msgRect0") {
            return PureCapiObjC.defHfaOut(api, ct, ob: ob, name, lanes: 4)
        }
        if PureFS.strEquals(name, "ObjC__dispatch1D") {
            return PureCapiObjC.defMetalDispatch(api, ct, ob: ob, name, is2D: false)
        }
        if PureFS.strEquals(name, "ObjC__dispatch2D") {
            return PureCapiObjC.defMetalDispatch(api, ct, ob: ob, name, is2D: true)
        }
        PureCapiObjC.defMetalMisc(api, ct, ob: ob, name)
    }

    /// Defines an `ObjC__*` runtime helper on demand in `ct[18]` using an isolated builder, returning its `LLVMValueRef` (or `0`).
    pub static fun defineHelper(_ api: Span<u64>, _ ct: Span<u64>, _ name: Str) -> u64 {
        let _fnd: Str = dlopen("/System/Library/Frameworks/Foundation.framework/Foundation", 9)
        let _mtl: Str = dlopen("/System/Library/Frameworks/Metal.framework/Metal", 9)
        let ob: u64 = PureCapiObjC.c1(api[1], ct[17])
        var fnVal: u64 = PureCapiObjC.defCore(api, ct, ob: ob, name)
        if fnVal == 0 {
            fnVal = PureCapiObjC.dispatchMsgName(api, ct, ob: ob, name)
        }
        if fnVal == 0 {
            fnVal = PureCapiObjC.dispatchFpAndMetal(api, ct, ob: ob, name)
        }
        let _d: u64 = PureCapiObjC.c1(api[2], ob)
        fnVal
    }
}
