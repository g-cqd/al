/// On-demand LLVM C-API Objective-C & Apple Silicon Metal runtime bridge (`ObjC.*`).
///
/// Emits `internal` `ObjC__*` helpers lazily ONLY when a module calls `ObjC.*`, keeping non-ObjC
/// and cross-target (Linux/WASM) builds 100% free of `@objc_msgSend` / `@MTLCreateSystemDefaultDevice` references.
mod compiler.driver.al_capi_objc

use compiler.driver.al_capi_core
use compiler.driver.al_fs

extern "C" fun dlopen(_ path: Str, _ mode: i32) -> Str

/// Lazily generates exact AAPCS64 `objc_msgSend` / Metal / HFA LLVM IR helpers via libLLVM C-API.
pub struct DriverCapiObjC {
    private static fun c1(_ fnAddr: u64, _ a: u64) -> u64 { DriverCapiCore.c1(fnAddr, a) }
    private static fun c2(_ fnAddr: u64, _ a: u64, _ b: u64) -> u64 { DriverCapiCore.c2(fnAddr, a, b) }
    private static fun c3(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64) -> u64 { DriverCapiCore.c3(fnAddr, a, b, c) }
    private static fun c4(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64) -> u64 { DriverCapiCore.c4(fnAddr, a, b, c, d) }
    private static fun c5(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64) -> u64 { DriverCapiCore.c5(fnAddr, a, b, c, d, e) }
    private static fun c6(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64, _ g: u64) -> u64 { DriverCapiCore.c6(fnAddr, a, b, c, d, e, g) }

    private static fun ensureExt(_ api: Span<u64>, _ ct: Span<u64>, _ name: Str, fty: u64, isVoid: bool) -> u64 {
        let ex: u64 = DriverCapiObjC.c2(api[11], ct[18], name as u64)
        if ex != 0 { return ex }
        let f: u64 = DriverCapiObjC.c3(api[10], ct[18], name as u64, fty)
        if Target.os != .macOS {
            let _l: u64 = DriverCapiObjC.c2(api[6], f, 8)
            let sb: u64 = DriverCapiObjC.c1(api[1], ct[17])
            let _p: u64 = DriverCapiObjC.c2(api[3], sb, DriverCapiObjC.c3(api[4], ct[17], f, "entry" as u64))
            let _r: u64 = isVoid ? DriverCapiObjC.c1(api[56], sb) : DriverCapiObjC.c2(api[55], sb, DriverCapiObjC.c1(api[25], ct[6]))
            let _d: u64 = DriverCapiObjC.c1(api[2], sb)
        }
        f
    }

    private static fun ensureMsgSend(_ api: Span<u64>, _ ct: Span<u64>) -> u64 {
        var ps = Span<u64>(stack: 2)
        ps[0] = ct[6]
        ps[1] = ct[6]
        DriverCapiObjC.ensureExt(api, ct, "objc_msgSend", fty: DriverCapiObjC.c4(api[13], ct[6], ps.rawPtr as u64, 2, 1), isVoid: false)
    }

    private static fun ensureSelReg(_ api: Span<u64>, _ ct: Span<u64>) -> u64 {
        var ps = Span<u64>(stack: 1)
        ps[0] = ct[6]
        DriverCapiObjC.ensureExt(api, ct, "sel_registerName", fty: DriverCapiObjC.c4(api[13], ct[6], ps.rawPtr as u64, 1, 0), isVoid: false)
    }
    private static fun ensureGetClass(_ api: Span<u64>, _ ct: Span<u64>) -> u64 {
        var ps = Span<u64>(stack: 1)
        ps[0] = ct[6]
        DriverCapiObjC.ensureExt(api, ct, "objc_getClass", fty: DriverCapiObjC.c4(api[13], ct[6], ps.rawPtr as u64, 1, 0), isVoid: false)
    }
    private static fun strConst(_ api: Span<u64>, _ ct: Span<u64>, _ gname: Str, _ text: Str, len: u64) -> u64 {
        let ex: u64 = DriverCapiObjC.c2(api[11], ct[18], gname as u64)
        if ex != 0 {
            return ex
        }
        let cstr: u64 = DriverCapiObjC.c4(api[30], ct[17], text as u64, len, 0)
        let g: u64 = DriverCapiObjC.c3(api[27], ct[18], DriverCapiObjC.c2(api[23], ct[2], len +% 1), gname as u64)
        let _i: u64 = DriverCapiObjC.c2(api[28], g, cstr)
        let _c: u64 = DriverCapiObjC.c2(api[29], g, 1)
        let _l: u64 = DriverCapiObjC.c2(api[6], g, 8)
        g
    }

    private static fun startFn(_ api: Span<u64>, _ ct: Span<u64>, ob: u64, _ name: Str, fty: u64) -> u64 {
        let f: u64 = DriverCapiObjC.c3(api[10], ct[18], name as u64, fty)
        let _l: u64 = DriverCapiObjC.c2(api[6], f, 8)
        let _a: u64 = DriverCapiObjC.c3(api[9], f, 0xFFFF_FFFF, ct[16])
        let _p: u64 = DriverCapiObjC.c2(api[3], ob, DriverCapiObjC.c3(api[4], ct[17], f, "entry" as u64))
        f
    }
    private static fun buildSel(_ api: Span<u64>, _ ct: Span<u64>, ob: u64, selStrPtr: u64) -> u64 {
        var p1 = Span<u64>(stack: 1)
        p1[0] = ct[6]
        let sTy: u64 = DriverCapiObjC.c4(api[13], ct[6], p1.rawPtr as u64, 1, 0)
        let sFn: u64 = DriverCapiObjC.ensureSelReg(api, ct)
        var ca = Span<u64>(stack: 1)
        ca[0] = selStrPtr
        DriverCapiObjC.c6(api[57], ob, sTy, sFn, ca.rawPtr as u64, 1, "" as u64)
    }

    private static fun defCore(_ api: Span<u64>, _ ct: Span<u64>, ob: u64, _ name: Str) -> u64 {
        let em: u64 = ""
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        if DriverFS.strEquals(name, "ObjC__cls") {
            ps[0] = ct[6]
            let f: u64 = DriverCapiObjC.startFn(api, ct, ob: ob, name, fty: DriverCapiObjC.c4(api[13], ct[5], ps.rawPtr as u64, 1, 0))
            let gTy: u64 = DriverCapiObjC.c4(api[13], ct[6], ps.rawPtr as u64, 1, 0)
            ca[0] = DriverCapiObjC.c2(api[5], f, 0)
            let p: u64 = DriverCapiObjC.c6(api[57], ob, gTy, DriverCapiObjC.ensureGetClass(api, ct), ca.rawPtr as u64, 1, em)
            let _r: u64 = DriverCapiObjC.c2(api[55], ob, DriverCapiObjC.c4(api[48], ob, p, ct[5], em))
            return f
        }
        if DriverFS.strEquals(name, "ObjC__metalDevice") || DriverFS.strEquals(name, "ObjC__autoreleasePush") {
            let isMtl: bool = DriverFS.strEquals(name, "ObjC__metalDevice")
            let f: u64 = DriverCapiObjC.startFn(api, ct, ob: ob, name, fty: DriverCapiObjC.c4(api[13], ct[5], 0, 0, 0))
            let eTy: u64 = DriverCapiObjC.c4(api[13], ct[6], 0, 0, 0)
            let eFn: u64 = DriverCapiObjC.ensureExt(api, ct, isMtl ? "MTLCreateSystemDefaultDevice" : "objc_autoreleasePoolPush", fty: eTy, isVoid: false)
            let p: u64 = DriverCapiObjC.c6(api[57], ob, eTy, eFn, 0, 0, em)
            let _r: u64 = DriverCapiObjC.c2(api[55], ob, DriverCapiObjC.c4(api[48], ob, p, ct[5], em))
            return f
        }
        if DriverFS.strEquals(name, "ObjC__autoreleasePop") {
            ps[0] = ct[5]
            let f: u64 = DriverCapiObjC.startFn(api, ct, ob: ob, name, fty: DriverCapiObjC.c4(api[13], ct[0], ps.rawPtr as u64, 1, 0))
            ps[0] = ct[6]
            let eTy: u64 = DriverCapiObjC.c4(api[13], ct[0], ps.rawPtr as u64, 1, 0)
            ca[0] = DriverCapiObjC.c4(api[49], ob, DriverCapiObjC.c2(api[5], f, 0), ct[6], em)
            let _c: u64 = DriverCapiObjC.c6(api[57], ob, eTy, DriverCapiObjC.ensureExt(api, ct, "objc_autoreleasePoolPop", fty: eTy, isVoid: true), ca.rawPtr as u64, 1, em)
            let _r: u64 = DriverCapiObjC.c1(api[56], ob)
            return f
        }
        if DriverFS.strEquals(name, "ObjC__nsstring") {
            ps[0] = ct[6]
            let f: u64 = DriverCapiObjC.startFn(api, ct, ob: ob, name, fty: DriverCapiObjC.c4(api[13], ct[5], ps.rawPtr as u64, 1, 0))
            let gTy: u64 = DriverCapiObjC.c4(api[13], ct[6], ps.rawPtr as u64, 1, 0)
            ca[0] = DriverCapiObjC.strConst(api, ct, "__al_oc_nsstr", "NSString", len: 8)
            let cls: u64 = DriverCapiObjC.c6(api[57], ob, gTy, DriverCapiObjC.ensureGetClass(api, ct), ca.rawPtr as u64, 1, em)
            let sel: u64 = DriverCapiObjC.buildSel(api, ct, ob: ob, selStrPtr: DriverCapiObjC.strConst(api, ct, "__al_oc_utf8", "stringWithUTF8String:", len: 21))
            ps[0] = ct[6]
            ps[1] = ct[6]
            ps[2] = ct[6]
            ca[0] = cls
            ca[1] = sel
            ca[2] = DriverCapiObjC.c2(api[5], f, 0)
            let obj: u64 = DriverCapiObjC.c6(api[57], ob, DriverCapiObjC.c4(api[13], ct[6], ps.rawPtr as u64, 3, 0), DriverCapiObjC.ensureMsgSend(api, ct), ca.rawPtr as u64, 3, em)
            let _r: u64 = DriverCapiObjC.c2(api[55], ob, DriverCapiObjC.c4(api[48], ob, obj, ct[5], em))
            return f
        }
        0
    }

    private static fun defMsgSend(
        _ api: Span<u64>, _ ct: Span<u64>, ob: u64, _ name: Str, nExtra: usize, isFloat: bool, retMode: u32
    ) -> u64 {
        let em: u64 = ""
        var ps = Span<u64>(stack: 8)
        var cp = Span<u64>(stack: 8)
        var ca = Span<u64>(stack: 8)
        let extraTy: u64 = isFloat ? ct[25] : ct[5]
        ps[0] = ct[5]
        ps[1] = ct[6]
        cp[0] = ct[6]
        cp[1] = ct[6]
        for i in 0..nExtra {
            ps[2 +% i] = extraTy
            cp[2 +% i] = extraTy
        }
        let nArgs = (2 +% nExtra) as u64
        let fnRet: u64 = retMode == 0 ? ct[0] : (retMode == 1 ? ct[25] : ct[5])
        let callRet: u64 = retMode == 0 ? ct[0] : (retMode == 1 ? ct[25] : ct[6])
        let f: u64 = DriverCapiObjC.startFn(api, ct, ob: ob, name, fty: DriverCapiObjC.c4(api[13], fnRet, ps.rawPtr as u64, nArgs, 0))
        ca[0] = DriverCapiObjC.c4(api[49], ob, DriverCapiObjC.c2(api[5], f, 0), ct[6], em)
        ca[1] = DriverCapiObjC.buildSel(api, ct, ob: ob, selStrPtr: DriverCapiObjC.c2(api[5], f, 1))
        for i in 0..nExtra {
            ca[2 +% i] = DriverCapiObjC.c2(api[5], f, (2 +% i) as u64)
        }
        let res: u64 = DriverCapiObjC.c6(api[57], ob, DriverCapiObjC.c4(api[13], callRet, cp.rawPtr as u64, nArgs, 0), DriverCapiObjC.ensureMsgSend(api, ct), ca.rawPtr as u64, nArgs, em)
        let _r: u64 = retMode == 0 ? DriverCapiObjC.c1(api[56], ob) : DriverCapiObjC.c2(api[55], ob, retMode == 1 ? res : DriverCapiObjC.c4(api[48], ob, res, ct[5], em))
        f
    }

    private static fun defHfaOut(_ api: Span<u64>, _ ct: Span<u64>, ob: u64, _ name: Str, lanes: usize) -> u64 {
        let em: u64 = ""
        var ps = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        ps[0] = ct[5]
        ps[1] = ct[6]
        ps[2] = ct[5]
        let f: u64 = DriverCapiObjC.startFn(api, ct, ob: ob, name, fty: DriverCapiObjC.c4(api[13], ct[0], ps.rawPtr as u64, 3, 0))
        let hfaTy: u64 = DriverCapiObjC.c2(api[23], ct[25], lanes as u64)
        ps[0] = ct[6]
        ps[1] = ct[6]
        ca[0] = DriverCapiObjC.c4(api[49], ob, DriverCapiObjC.c2(api[5], f, 0), ct[6], em)
        ca[1] = DriverCapiObjC.buildSel(api, ct, ob: ob, selStrPtr: DriverCapiObjC.c2(api[5], f, 1))
        let agg: u64 = DriverCapiObjC.c6(api[57], ob, DriverCapiObjC.c4(api[13], hfaTy, ps.rawPtr as u64, 2, 0), DriverCapiObjC.ensureMsgSend(api, ct), ca.rawPtr as u64, 2, em)
        let outI: u64 = DriverCapiObjC.c2(api[5], f, 2)
        let bbSt: u64 = DriverCapiObjC.c3(api[4], ct[17], f, "store" as u64)
        let bbDn: u64 = DriverCapiObjC.c3(api[4], ct[17], f, "done" as u64)
        let _br: u64 = DriverCapiObjC.c4(api[54], ob, DriverCapiObjC.c5(api[45], ob, 33, outI, DriverCapiObjC.c3(api[24], ct[5], 0, 0), em), bbSt, bbDn)
        let _ps: u64 = DriverCapiObjC.c2(api[3], ob, bbSt)
        let outP: u64 = DriverCapiObjC.c4(api[49], ob, outI, ct[6], em)
        for i in 0..lanes {
            ca[0] = DriverCapiObjC.c3(api[24], ct[5], i as u64, 0)
            let gep: u64 = DriverCapiObjC.c6(api[50], ob, ct[25], outP, ca.rawPtr as u64, 1, em)
            let _sv: u64 = DriverCapiObjC.c3(api[34], ob, DriverCapiObjC.c4(api[51], ob, agg, i as u64, em), gep)
        }
        let _bd: u64 = DriverCapiObjC.c2(api[53], ob, bbDn)
        let _pd: u64 = DriverCapiObjC.c2(api[3], ob, bbDn)
        let _rv: u64 = DriverCapiObjC.c1(api[56], ob)
        f
    }

    private static fun defMsgRect3(_ api: Span<u64>, _ ct: Span<u64>, ob: u64, _ name: Str) -> u64 {
        let em: u64 = ""
        var ps = Span<u64>(stack: 10)
        var cp = Span<u64>(stack: 10)
        var ca = Span<u64>(stack: 10)
        ps[0] = ct[5]
        ps[1] = ct[6]
        cp[0] = ct[6]
        cp[1] = ct[6]
        for i in 0..7 {
            let t: u64 = i < 4 ? ct[25] : ct[5]
            ps[2 +% i] = t
            cp[2 +% i] = t
        }
        let f: u64 = DriverCapiObjC.startFn(api, ct, ob: ob, name, fty: DriverCapiObjC.c4(api[13], ct[5], ps.rawPtr as u64, 9, 0))
        ca[0] = DriverCapiObjC.c4(api[49], ob, DriverCapiObjC.c2(api[5], f, 0), ct[6], em)
        ca[1] = DriverCapiObjC.buildSel(api, ct, ob: ob, selStrPtr: DriverCapiObjC.c2(api[5], f, 1))
        for i in 2..9 {
            ca[i] = DriverCapiObjC.c2(api[5], f, i as u64)
        }
        let p: u64 = DriverCapiObjC.c6(api[57], ob, DriverCapiObjC.c4(api[13], ct[6], cp.rawPtr as u64, 9, 0), DriverCapiObjC.ensureMsgSend(api, ct), ca.rawPtr as u64, 9, em)
        let _r: u64 = DriverCapiObjC.c2(api[55], ob, DriverCapiObjC.c4(api[48], ob, p, ct[5], em))
        f
    }

    private static fun storeMtlSize(_ api: Span<u64>, _ ct: Span<u64>, ob: u64, x: u64, y: u64) -> u64 {
        let em: u64 = ""
        let buf: u64 = DriverCapiObjC.c3(api[31], ob, DriverCapiObjC.c2(api[23], ct[5], 3), em)
        let _a: u64 = DriverCapiObjC.c2(api[68], buf, 8)
        let _s0: u64 = DriverCapiObjC.c3(api[34], ob, x, buf)
        var ix = Span<u64>(stack: 1)
        ix[0] = DriverCapiObjC.c3(api[24], ct[5], 1, 0)
        let _s1: u64 = DriverCapiObjC.c3(api[34], ob, y, DriverCapiObjC.c6(api[50], ob, ct[5], buf, ix.rawPtr as u64, 1, em))
        ix[0] = DriverCapiObjC.c3(api[24], ct[5], 2, 0)
        let _s2: u64 = DriverCapiObjC.c3(api[34], ob, DriverCapiObjC.c3(api[24], ct[5], 1, 0), DriverCapiObjC.c6(api[50], ob, ct[5], buf, ix.rawPtr as u64, 1, em))
        buf
    }

    private static fun defMetalDispatch(_ api: Span<u64>, _ ct: Span<u64>, ob: u64, _ name: Str, is2D: bool) -> u64 {
        let em: u64 = ""
        let nArgs: u64 = is2D ? 5 : 3
        var ps = Span<u64>(stack: 6)
        for i in 0..5 {
            ps[i] = ct[5]
        }
        let f: u64 = DriverCapiObjC.startFn(api, ct, ob: ob, name, fty: DriverCapiObjC.c4(api[13], ct[0], ps.rawPtr as u64, nArgs, 0))
        let one: u64 = DriverCapiObjC.c3(api[24], ct[5], 1, 0)
        let gBuf: u64 = DriverCapiObjC.storeMtlSize(api, ct, ob: ob, x: DriverCapiObjC.c2(api[5], f, 1), y: is2D ? DriverCapiObjC.c2(api[5], f, 2) : one)
        let tBuf: u64 = DriverCapiObjC.storeMtlSize(api, ct, ob: ob, x: DriverCapiObjC.c2(api[5], f, is2D ? 3 : 2), y: is2D ? DriverCapiObjC.c2(api[5], f, 4) : one)
        var cp = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        for i in 0..4 {
            cp[i] = ct[6]
        }
        ca[0] = DriverCapiObjC.c4(api[49], ob, DriverCapiObjC.c2(api[5], f, 0), ct[6], em)
        ca[1] = DriverCapiObjC.buildSel(api, ct, ob: ob, selStrPtr: DriverCapiObjC.strConst(api, ct, "__al_oc_disp", "dispatchThreadgroups:threadsPerThreadgroup:", len: 43))
        ca[2] = gBuf
        ca[3] = tBuf
        let _c: u64 = DriverCapiObjC.c6(api[57], ob, DriverCapiObjC.c4(api[13], ct[0], cp.rawPtr as u64, 4, 0), DriverCapiObjC.ensureMsgSend(api, ct), ca.rawPtr as u64, 4, em)
        let _r: u64 = DriverCapiObjC.c1(api[56], ob)
        f
    }

    private static fun defMetalMisc(_ api: Span<u64>, _ ct: Span<u64>, ob: u64, _ name: Str) -> u64 {
        let em: u64 = ""
        var ps = Span<u64>(stack: 6)
        var cp = Span<u64>(stack: 6)
        var ca = Span<u64>(stack: 6)
        if DriverFS.strEquals(name, "ObjC__setBytes") || DriverFS.strEquals(name, "ObjC__setBytesU32") {
            ps[0] = ct[5]
            ps[1] = ct[4]
            ps[2] = ct[5]
            let f: u64 = DriverCapiObjC.startFn(api, ct, ob: ob, name, fty: DriverCapiObjC.c4(api[13], ct[0], ps.rawPtr as u64, 3, 0))
            let slot: u64 = DriverCapiObjC.c3(api[31], ob, ct[4], em)
            let _st: u64 = DriverCapiObjC.c3(api[34], ob, DriverCapiObjC.c2(api[5], f, 1), slot)
            cp[0] = ct[6]
            cp[1] = ct[6]
            cp[2] = ct[6]
            cp[3] = ct[5]
            cp[4] = ct[5]
            ca[0] = DriverCapiObjC.c4(api[49], ob, DriverCapiObjC.c2(api[5], f, 0), ct[6], em)
            ca[1] = DriverCapiObjC.buildSel(api, ct, ob: ob, selStrPtr: DriverCapiObjC.strConst(api, ct, "__al_oc_sb", "setBytes:length:atIndex:", len: 24))
            ca[2] = slot
            ca[3] = DriverCapiObjC.c3(api[24], ct[5], 4, 0)
            ca[4] = DriverCapiObjC.c2(api[5], f, 2)
            let _c: u64 = DriverCapiObjC.c6(api[57], ob, DriverCapiObjC.c4(api[13], ct[0], cp.rawPtr as u64, 5, 0), DriverCapiObjC.ensureMsgSend(api, ct), ca.rawPtr as u64, 5, em)
            let _r: u64 = DriverCapiObjC.c1(api[56], ob)
            return f
        }
        if DriverFS.strEquals(name, "ObjC__compileLibrary") {
            ps[0] = ct[5]
            ps[1] = ct[5]
            let f: u64 = DriverCapiObjC.startFn(api, ct, ob: ob, name, fty: DriverCapiObjC.c4(api[13], ct[5], ps.rawPtr as u64, 2, 0))
            let errSlot: u64 = DriverCapiObjC.c3(api[31], ob, ct[6], em)
            let _se: u64 = DriverCapiObjC.c3(api[34], ob, DriverCapiObjC.c1(api[25], ct[6]), errSlot)
            cp[0] = ct[6]
            cp[1] = ct[6]
            cp[2] = ct[5]
            cp[3] = ct[5]
            cp[4] = ct[6]
            ca[0] = DriverCapiObjC.c4(api[49], ob, DriverCapiObjC.c2(api[5], f, 0), ct[6], em)
            ca[1] = DriverCapiObjC.buildSel(api, ct, ob: ob, selStrPtr: DriverCapiObjC.strConst(api, ct, "__al_oc_lib", "newLibraryWithSource:options:error:", len: 35))
            ca[2] = DriverCapiObjC.c2(api[5], f, 1)
            ca[3] = DriverCapiObjC.c3(api[24], ct[5], 0, 0)
            ca[4] = errSlot
            let lib: u64 = DriverCapiObjC.c6(api[57], ob, DriverCapiObjC.c4(api[13], ct[6], cp.rawPtr as u64, 5, 0), DriverCapiObjC.ensureMsgSend(api, ct), ca.rawPtr as u64, 5, em)
            let _r: u64 = DriverCapiObjC.c2(api[55], ob, DriverCapiObjC.c4(api[48], ob, lib, ct[5], em))
            return f
        }
        if DriverFS.strEquals(name, "ObjC__attachResizeDelegate") {
            ps[0] = ct[5]
            let f: u64 = DriverCapiObjC.startFn(api, ct, ob: ob, name, fty: DriverCapiObjC.c4(api[13], ct[5], ps.rawPtr as u64, 1, 0))
            let _r: u64 = DriverCapiObjC.c2(api[55], ob, DriverCapiObjC.c3(api[24], ct[5], 0, 0))
            return f
        }
        if DriverFS.strEquals(name, "ObjC__sendEventWithResize") {
            return DriverCapiObjC.defSendEventWithResize(api, ct, ob: ob, name)
        }
        if DriverFS.strEquals(name, "ObjC__invokeLiveResize") {
            return DriverCapiObjC.ensureResizeTrampoline(api, ct)
        }
        0
    }

    private static fun dispatchMsgName(_ api: Span<u64>, _ ct: Span<u64>, ob: u64, _ name: Str) -> u64 {
        if DriverFS.strEquals(name, "ObjC__msg0") {
            return DriverCapiObjC.defMsgSend(api, ct, ob: ob, name, nExtra: 0, isFloat: false, retMode: 2)
        }
        if DriverFS.strEquals(name, "ObjC__msg1") {
            return DriverCapiObjC.defMsgSend(api, ct, ob: ob, name, nExtra: 1, isFloat: false, retMode: 2)
        }
        if DriverFS.strEquals(name, "ObjC__msg2") {
            return DriverCapiObjC.defMsgSend(api, ct, ob: ob, name, nExtra: 2, isFloat: false, retMode: 2)
        }
        if DriverFS.strEquals(name, "ObjC__msg3") {
            return DriverCapiObjC.defMsgSend(api, ct, ob: ob, name, nExtra: 3, isFloat: false, retMode: 2)
        }
        if DriverFS.strEquals(name, "ObjC__msg4") {
            return DriverCapiObjC.defMsgSend(api, ct, ob: ob, name, nExtra: 4, isFloat: false, retMode: 2)
        }
        if DriverFS.strEquals(name, "ObjC__void0") {
            return DriverCapiObjC.defMsgSend(api, ct, ob: ob, name, nExtra: 0, isFloat: false, retMode: 0)
        }
        if DriverFS.strEquals(name, "ObjC__void1") {
            return DriverCapiObjC.defMsgSend(api, ct, ob: ob, name, nExtra: 1, isFloat: false, retMode: 0)
        }
        if DriverFS.strEquals(name, "ObjC__void2") {
            return DriverCapiObjC.defMsgSend(api, ct, ob: ob, name, nExtra: 2, isFloat: false, retMode: 0)
        }
        if DriverFS.strEquals(name, "ObjC__void3") {
            return DriverCapiObjC.defMsgSend(api, ct, ob: ob, name, nExtra: 3, isFloat: false, retMode: 0)
        }
        0
    }

    private static fun dispatchFpAndMetal(_ api: Span<u64>, _ ct: Span<u64>, ob: u64, _ name: Str) -> u64 {
        if DriverFS.strEquals(name, "ObjC__msgFloat0") {
            return DriverCapiObjC.defMsgSend(api, ct, ob: ob, name, nExtra: 0, isFloat: true, retMode: 1)
        }
        if DriverFS.strEquals(name, "ObjC__msgWithFloat1") {
            return DriverCapiObjC.defMsgSend(api, ct, ob: ob, name, nExtra: 1, isFloat: true, retMode: 2)
        }
        if DriverFS.strEquals(name, "ObjC__voidFloat1") {
            return DriverCapiObjC.defMsgSend(api, ct, ob: ob, name, nExtra: 1, isFloat: true, retMode: 0)
        }
        if DriverFS.strEquals(name, "ObjC__voidFloat2") {
            return DriverCapiObjC.defMsgSend(api, ct, ob: ob, name, nExtra: 2, isFloat: true, retMode: 0)
        }
        if DriverFS.strEquals(name, "ObjC__voidFloat4") {
            return DriverCapiObjC.defMsgSend(api, ct, ob: ob, name, nExtra: 4, isFloat: true, retMode: 0)
        }
        if DriverFS.strEquals(name, "ObjC__msgRect3") {
            return DriverCapiObjC.defMsgRect3(api, ct, ob: ob, name)
        }
        if DriverFS.strEquals(name, "ObjC__msgPoint0") {
            return DriverCapiObjC.defHfaOut(api, ct, ob: ob, name, lanes: 2)
        }
        if DriverFS.strEquals(name, "ObjC__msgRect0") {
            return DriverCapiObjC.defHfaOut(api, ct, ob: ob, name, lanes: 4)
        }
        if DriverFS.strEquals(name, "ObjC__dispatch1D") {
            return DriverCapiObjC.defMetalDispatch(api, ct, ob: ob, name, is2D: false)
        }
        if DriverFS.strEquals(name, "ObjC__dispatch2D") {
            return DriverCapiObjC.defMetalDispatch(api, ct, ob: ob, name, is2D: true)
        }
        DriverCapiObjC.defMetalMisc(api, ct, ob: ob, name)
    }

    private static fun ensureResizeGlobal(_ api: Span<u64>, _ ct: Span<u64>) -> u64 {
        let ex: u64 = (api.count >= 122 && api[121] != 0) ? DriverCapiObjC.c2(api[121], ct[18], "__al_resize_cb_fn" as u64) : 0
        if ex != 0 { return ex }
        let gFn: u64 = DriverCapiObjC.c3(api[27], ct[18], ct[6], "__al_resize_cb_fn" as u64)
        let _i0: u64 = DriverCapiObjC.c2(api[28], gFn, DriverCapiObjC.c1(api[25], ct[6]))
        let _l0: u64 = DriverCapiObjC.c2(api[6], gFn, 5)
        gFn
    }

    private static fun ensureResizeTrampoline(_ api: Span<u64>, _ ct: Span<u64>) -> u64 {
        let ex: u64 = DriverCapiObjC.c2(api[11], ct[18], "ObjC__invokeLiveResize" as u64)
        if ex != 0 { return ex }
        let gFn: u64 = DriverCapiObjC.ensureResizeGlobal(api, ct)
        let tb: u64 = DriverCapiObjC.c1(api[1], ct[17])
        let em: u64 = ""
        var ps = Span<u64>(stack: 1)
        let f: u64 = DriverCapiObjC.c3(api[10], ct[18], "ObjC__invokeLiveResize" as u64, DriverCapiObjC.c4(api[13], ct[0], ps.rawPtr as u64, 0, 0))
        let _l: u64 = DriverCapiObjC.c2(api[6], f, 5)
        let _a: u64 = DriverCapiObjC.c3(api[9], f, 0xFFFF_FFFF, ct[16])
        let _p0: u64 = DriverCapiObjC.c2(api[3], tb, DriverCapiObjC.c3(api[4], ct[17], f, "entry" as u64))
        let fnV: u64 = DriverCapiObjC.c4(api[33], tb, ct[6], gFn, em)
        let isNull: u64 = DriverCapiObjC.c5(api[45], tb, 32, fnV, DriverCapiObjC.c1(api[25], ct[6]), em)
        let callBb: u64 = DriverCapiObjC.c3(api[4], ct[17], f, "call" as u64)
        let doneBb: u64 = DriverCapiObjC.c3(api[4], ct[17], f, "done" as u64)
        let _br: u64 = DriverCapiObjC.c4(api[54], tb, isNull, doneBb, callBb)
        let _p1: u64 = DriverCapiObjC.c2(api[3], tb, callBb)
        let _cc: u64 = DriverCapiObjC.c6(api[57], tb, DriverCapiObjC.c4(api[13], ct[0], ps.rawPtr as u64, 0, 0), fnV, ps.rawPtr as u64, 0, em)
        let _j: u64 = DriverCapiObjC.c2(api[53], tb, doneBb)
        let _p2: u64 = DriverCapiObjC.c2(api[3], tb, doneBb)
        let _r: u64 = DriverCapiObjC.c1(api[56], tb)
        let _d: u64 = DriverCapiObjC.c1(api[2], tb)
        f
    }

    private static fun defSendEventWithResize(_ api: Span<u64>, _ ct: Span<u64>, ob: u64, _ name: Str) -> u64 {
        let em: u64 = ""
        let gFn: u64 = DriverCapiObjC.ensureResizeGlobal(api, ct)
        let _tr: u64 = DriverCapiObjC.ensureResizeTrampoline(api, ct)
        var ps = Span<u64>(stack: 3)
        ps[0] = ct[5]
        ps[1] = ct[5]
        ps[2] = ct[5]
        let f: u64 = DriverCapiObjC.startFn(api, ct, ob: ob, name, fty: DriverCapiObjC.c4(api[13], ct[0], ps.rawPtr as u64, 3, 0))
        let oldFn: u64 = DriverCapiObjC.c4(api[33], ob, ct[6], gFn, em)
        let _s0: u64 = DriverCapiObjC.c3(api[34], ob, DriverCapiObjC.c4(api[49], ob, DriverCapiObjC.c2(api[5], f, 2), ct[6], em), gFn)
        var cp = Span<u64>(stack: 3)
        var ca = Span<u64>(stack: 3)
        cp[0] = ct[6]
        cp[1] = ct[6]
        cp[2] = ct[6]
        ca[0] = DriverCapiObjC.c4(api[49], ob, DriverCapiObjC.c2(api[5], f, 0), ct[6], em)
        ca[1] = DriverCapiObjC.buildSel(api, ct, ob: ob, selStrPtr: DriverCapiObjC.strConst(api, ct, "__al_oc_se", "sendEvent:", len: 10))
        ca[2] = DriverCapiObjC.c4(api[49], ob, DriverCapiObjC.c2(api[5], f, 1), ct[6], em)
        let _c: u64 = DriverCapiObjC.c6(api[57], ob, DriverCapiObjC.c4(api[13], ct[0], cp.rawPtr as u64, 3, 0), DriverCapiObjC.ensureMsgSend(api, ct), ca.rawPtr as u64, 3, em)
        let _r0: u64 = DriverCapiObjC.c3(api[34], ob, oldFn, gFn)
        let _r: u64 = DriverCapiObjC.c1(api[56], ob)
        f
    }

    /// Defines an `ObjC__*` runtime helper on demand in `ct[18]` using an isolated builder, returning its `LLVMValueRef` (or `0`).
    pub static fun defineHelper(_ api: Span<u64>, _ ct: Span<u64>, _ name: Str) -> u64 {
        if Target.os == .macOS {
            let _fnd: Str = dlopen("/System/Library/Frameworks/Foundation.framework/Foundation", 9)
            let _mtl: Str = dlopen("/System/Library/Frameworks/Metal.framework/Metal", 9)
        }
        let ob: u64 = DriverCapiObjC.c1(api[1], ct[17])
        var fnVal: u64 = DriverCapiObjC.defCore(api, ct, ob: ob, name)
        if fnVal == 0 {
            fnVal = DriverCapiObjC.dispatchMsgName(api, ct, ob: ob, name)
        }
        if fnVal == 0 {
            fnVal = DriverCapiObjC.dispatchFpAndMetal(api, ct, ob: ob, name)
        }
        let _d: u64 = DriverCapiObjC.c1(api[2], ob)
        fnVal
    }
}
