/// 100% `al` Zero-Text Binary `LlvmBuilder` -> Direct `LLVMBuild*` Lowering Engine.
///
/// Consumes compact stride-2 binary word streams emitted by `driverEmitLlvmBin` directly in pure
/// `al` and constructs verified LLVM IR in-memory via `libLLVM.dylib` C-API calls — ZERO `.ll`
/// text serialization, ZERO `LLVMParseIRInContext`, ZERO C code, ZERO Swift.
mod compiler.driver.al_capi_ops

use compiler.driver.al_capi_decl
use compiler.driver.al_capi_fnmap
use compiler.driver.al_capi_names
use compiler.driver.al_capi_neon
use compiler.driver.al_capi_rt_core

use compiler.abi.wire
use compiler.driver.al_capi_objc
use compiler.driver.al_capi_rt
use compiler.driver.al_capi_simd3
use compiler.driver.al_diag_emit
use compiler.driver.al_fs
use compiler.driver.al_llvm_pco
use compiler.emit.llvm_pco
use compiler.parser.cursor
use compiler.verify.diff_graph

/// `al` binary-IR to `LLVMModuleRef` builder (Pass A declarations + Pass B instruction lowering).
pub struct DriverCapiOps {
    pub static fun declareFileFns(_ api: Span<u64>, _ ct: Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>, isShard: bool, renameMain: bool) { DriverCapiDecl.declareFileFns(api, ct, src, toks, bin, isShard: isShard, renameMain: renameMain) }

    private static fun isMmapOrMunmap(_ cname: Span<u8>) -> u32 {
        if cname[0] != 109 { return 0 }
        if cname[1] == 109 && cname[2] == 97 && cname[3] == 112 && cname[4] == 0 { return 1 }
        (cname[1] == 117 && cname[2] == 110 && cname[3] == 109 && cname[4] == 97 && cname[5] == 112 && cname[6] == 0) ? 2 : 0
    }

    private static fun isObjCPrefix(_ name: Span<u8>) -> bool { name.count >= 6 && name[0] == 79 && name[1] == 98 && name[2] == 106 && name[3] == 67 && name[4] == 95 && name[5] == 95 }

    private static fun lookupOrDefineCallee(_ api: Span<u64>, _ ct: Span<u64>, ot: u32, nt: u32, _ cname: Span<u8>) -> u64 {
        if (ot & Wire.calleeTagMask) == Wire.calleeTag { return DriverCapiDecl.fnMapGet(ct, ot: ot, nt: nt) }
        let wex: u64 = DriverCapiNames.lookupWasmInnerCallee(api, ct, cname)
        if wex != 0 { return wex }
        let ex: u64 = DriverCapiNames.c2(api[11], ct[18], cname.rawPtr as u64)
        (ex == 0 && DriverCapiOps.isObjCPrefix(cname)) ? DriverCapiObjC.defineHelper(api, ct, cname.ptr) : ex
    }

    private static fun lowerIndirectCallInst(
        _ api: Span<u64>, ct: inout Span<u64>, fnVal: u64, _ vregs: Span<u64>,
        _ cpool: Span<u32>, off: usize, fnReg: u32, argc: usize, retTyId: u32
    ) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = ""
        let callee: u64 = DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, fnReg, 6)
        if callee == 0 {
            ct[22] +%= 1
            return 0
        }
        let lim: usize = argc < 24 ? argc : 24
        var args = Span<u64>(stack: 24)
        var ptys = Span<u64>(stack: 24)
        for ai in 0..lim {
            let tid: u32 = cpool[off +% 4 +% ai *% 2]
            ptys[ai] = DriverCapiNames.tyOf(ct, tid)
            args[ai] = DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, cpool[off +% 3 +% ai *% 2], tid)
        }
        let fnTy: u64 = DriverCapiNames.c4(api[13], DriverCapiNames.tyOf(ct, retTyId), lim > 0 ? ptys.rawPtr as u64 : 0, lim as u64, 0)
        DriverCapiNames.c6(api[57], b, fnTy, callee, lim > 0 ? args.rawPtr as u64 : 0, lim as u64, em)
    }

    private static fun isFastCcEligible(_ ct: Span<u64>, retTyId: u32, flags: u32) -> bool {
        let isRegAbi: bool = retTyId >= 44 && retTyId <= 48
        let isInternal: bool = (flags & 128) != 0 || ((flags & 13) == 1)
        isRegAbi && isInternal && (ct.count < 44 || ct[43] == 0)
    }

    private static fun maybeMarkFastCcDef(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, retTyId: u32, flags: u32) {
        if !DriverCapiOps.isFastCcEligible(ct, retTyId: retTyId, flags: flags) || api.count < 118 || api[117] == 0 || api[105] == 0 { return }
        if (DriverCapiNames.c1(api[105], fnVal) & 0xFFFF_FFFF) == 8 {
            let rtldDef: u64 = Target.os == .linux ? 0 : (0 -% 2)
            let getFirstUse: u64 = DriverCapiRtCore.sym(rtldDef as Str, "LLVMGetFirstUse")
            if getFirstUse != 0 && DriverCapiNames.c1(getFirstUse, fnVal) != 0 { return }
            let _fc: u64 = DriverCapiNames.c2(api[117], fnVal, 8)
        }
    }

    private static fun isTrapCallee(ot: u32, nt: u32, _ cname: Span<u8>) -> bool {
        (ot == 0xFFFF_FFDF && nt == 0xFFFF_FF95) || ((ot & Wire.calleeTagMask) != Wire.calleeTag && DriverFS.strEquals(cname.ptr, "UnsafeRawBuffer__trap"))
    }

    private static fun maybeMarkCallCc(_ api: Span<u64>, _ ct: Span<u64>, ot: u32, nt: u32, _ cname: Span<u8>, callee: u64, callV: u64) {
        if (ct.count >= 44 && ct[43] != 0) || api.count < 119 || api[118] == 0 { return }
        if DriverCapiOps.isTrapCallee(ot: ot, nt: nt, cname) {
            let _cc: u64 = DriverCapiNames.c2(api[118], callV, 14)
            return
        }
        if api[105] == 0 || (DriverCapiNames.c1(api[105], callee) & 0xFFFF_FFFF) != 8 { return }
        let rtldDef: u64 = Target.os == .linux ? 0 : (0 -% 2)
        let getCc: u64 = DriverCapiRtCore.sym(rtldDef as Str, "LLVMGetFunctionCallConv")
        if getCc != 0 && (DriverCapiNames.c1(getCc, callee) & 0xFFFF_FFFF) == 8 {
            let _fc: u64 = DriverCapiNames.c2(api[118], callV, 8)
        }
    }

    private static fun finalizeCallResult(_ api: Span<u64>, _ ct: Span<u64>, callee: u64, callV: u64, mmKind: u32, retTyId: u32) -> u64 {
        let retV: u64 = (mmKind == 1 && retTyId != 6) ? DriverCapiNames.c4(api[48], ct[19], callV, ct[5], "" as u64) : callV
        let isExtFfi: bool = retTyId != 0 && (DriverCapiNames.c1(api[106], callee) & 0xFFFF_FFFF) != 0
        isExtFfi ? DriverCapiRtCore.freezeValue(api, ct, val: retV) : retV
    }

    private static fun lowerDirectCallInst(
        _ api: Span<u64>, ct: inout Span<u64>, _ src: Span<u8>, _ toks: Span<u64>,
        fnVal: u64, _ vregs: Span<u64>, _ cpool: Span<u32>, off: usize, ot: u32, nt: u32, argc: usize, retTyId: u32
    ) -> u64 {
        var cname = Span<u8>(stack: 192)
        if (ot & Wire.calleeTagMask) != Wire.calleeTag {
            DriverCapiNames.buildFnName(src, toks, flags: 0, testId: 0, ownerTok: ot, nameTok: nt, renameMain: false, &cname)
        }
        let callee: u64 = DriverCapiOps.lookupOrDefineCallee(api, ct, ot: ot, nt: nt, cname)
        if callee == 0 {
            DriverDiagEmit.printUnresolvedCallee(ct, src, toks, cname, nt: nt)
            DriverCapiFnMap.printDidYouMean(api, ct, cname)
            ct[22] +%= 1
            return 0
        }
        let b: u64 = ct[19]
        let em: u64 = ""
        let fnTy: u64 = DriverCapiNames.c1(api[12], callee)
        let lim: usize = argc < 24 ? argc : 24
        var args = Span<u64>(stack: 24)
        for ai in 0..lim {
            args[ai] = DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, cpool[off +% 3 +% ai *% 2], cpool[off +% 4 +% ai *% 2])
        }
        DriverCapiDecl.coerceHighCallArgs(api, ct, fnTy: fnTy, cpool, off: off, lim: lim, &args)
        let mmKind: u32 = DriverCapiOps.isMmapOrMunmap(cname)
        if mmKind != 0 && lim >= 1 && cpool[off +% 4] != 6 {
            args[0] = DriverCapiNames.c4(api[49], b, args[0], ct[6], em)
        }
        let callV: u64 = DriverCapiNames.c6(api[57], b, fnTy, callee, lim > 0 ? args.rawPtr as u64 : 0, lim as u64, em)
        DriverCapiOps.maybeMarkCallCc(api, ct, ot: ot, nt: nt, cname, callee: callee, callV: callV)
        DriverCapiOps.finalizeCallResult(api, ct, callee: callee, callV: callV, mmKind: mmKind, retTyId: retTyId)
    }

    private static fun lowerCallInst(_ api: Span<u64>, ct: inout Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, fnVal: u64, _ vregs: Span<u64>, _ cpool: Span<u32>, cpCnt: usize, off: usize, retTyId: u32) -> u64 {
        if off +% 2 >= cpCnt { return 0 }
        let ot: u32 = cpool[off]
        let nt: u32 = cpool[off +% 1]
        let argc = cpool[off +% 2] as usize
        if ot == 0xFFFF_FFDE { return DriverCapiOps.lowerIndirectCallInst(api, &ct, fnVal: fnVal, vregs, cpool, off: off, fnReg: nt, argc: argc, retTyId: retTyId) }
        DriverCapiOps.lowerDirectCallInst(api, &ct, src, toks, fnVal: fnVal, vregs, cpool, off: off, ot: ot, nt: nt, argc: argc, retTyId: retTyId)
    }

    private static fun spanElemId(_ tyId: u32) -> u32 {
        switch tyId {
            case 8, 25 { 4 }
            case 9, 26 { 5 }
            case 23 { 18 }
            case 24 { 19 }
            case 27 { 13 }
            case 41, 42 { 3 }
            default { 2 }
        }
    }

    private static fun spanElemBytes(_ tyId: u32) -> u64 {
        if tyId == 27 { return 512 }
        if tyId == 9 || tyId == 24 || tyId == 26 { return 8 }
        (tyId == 8 || tyId == 23 || tyId == 25) ? 4 : ((tyId == 41 || tyId == 42) ? 2 : 1)
    }

    private static fun lowerSpanOps(
        _ api: Span<u64>, ct: inout Span<u64>, _ src: Span<u8>, _ toks: Span<u64>,
        fnVal: u64, _ vregs: Span<u64>, bbs: inout Span<u64>, op: u32, tyId: u32, lhs: u32, rhs: u32, aux: u64
    ) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = ""
        if op == 27 {
            let eb: u64 = DriverCapiOps.spanElemBytes(tyId)
            let cnt: u64 = aux & 0x7FFF_FFFF_FFFF_FFFF
            let arr: u64 = DriverCapiDecl.buildEntryAlloca(api, ct, fnVal: fnVal, ty: DriverCapiNames.tyOf(ct, DriverCapiOps.spanElemId(tyId)), count: cnt > 0 ? cnt : 1)
            if cnt > 0 && (aux & 0x8000_0000_0000_0000) == 0 {
                let _ms: u64 = DriverCapiNames.c5(api[60], b, arr, DriverCapiNames.c3(api[24], ct[2], 0, 0), DriverCapiNames.c3(api[24], ct[5], cnt *% eb, 0), eb > 8 ? 8 : eb)
            }
            let s0: u64 = DriverCapiNames.c5(api[52], b, DriverCapiNames.c1(api[26], ct[7]), arr, 0, em)
            return DriverCapiNames.c5(api[52], b, s0, DriverCapiNames.c3(api[24], ct[5], cnt, 0), 1, em)
        }
        if op == 45 {
            let g: u64 = DriverCapiDecl.makeStrGlobal(api, ct, src, toks, ti: lhs, sid: rhs)
            let s0: u64 = DriverCapiNames.c5(api[52], b, DriverCapiNames.c1(api[26], ct[7]), g, 0, em)
            return DriverCapiNames.c5(api[52], b, s0, DriverCapiNames.c3(api[24], ct[5], aux, 0), 1, em)
        }
        if op == 46 {
            let sp: u64 = DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, 7)
            let loV: u64 = DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, rhs, 5)
            let newLenV: u64 = DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, aux as u32, 5)
            let baseLenV: u64 = DriverCapiNames.c4(api[51], b, sp, 1, em)
            let loOk: u64 = DriverCapiNames.c5(api[45], b, 37, loV, baseLenV, em)
            let remV: u64 = DriverCapiNames.c4(api[36], b, baseLenV, loV, em)
            let lenOk: u64 = DriverCapiNames.c5(api[45], b, 37, newLenV, remV, em)
            DriverCapiDecl.emitTrapGuard(api, &ct, fnVal: fnVal, &bbs, condOk: DriverCapiNames.c4(api[40], b, loOk, lenOk, em))
            var loA = Span<u64>(stack: 2)
            loA[0] = loV
            let ety: u64 = DriverCapiNames.tyOf(ct, DriverCapiOps.spanElemId(tyId))
            let np: u64 = DriverCapiNames.c6(api[50], b, ety, DriverCapiNames.c4(api[51], b, sp, 0, em), loA.rawPtr as u64, 1, em)
            DriverLlvmPco.markCheckedGepInBounds(gepV: np)
            let s0: u64 = DriverCapiNames.c5(api[52], b, DriverCapiNames.c1(api[26], ct[7]), np, 0, em)
            return DriverCapiNames.c5(api[52], b, s0, newLenV, 1, em)
        }
        0
    }

    private static fun lowerStructNew1(
        _ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, _ vregs: Span<u64>, op: u32, tyId: u32, lhs: u32, rhs: u32, aux: u64
    ) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = ""
        if op == 37 {
            let isSpan: bool = aux == 1
            let s0: u64 = DriverCapiNames.c5(api[52], b, DriverCapiNames.c1(api[26], isSpan ? ct[7] : ct[12]), DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, isSpan ? 6 : 4), 0, em)
            return DriverCapiNames.c5(api[52], b, s0, DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, rhs, isSpan ? 5 : 10), 1, em)
        }
        let ty: u64 = DriverCapiNames.tyOf(ct, tyId)
        if tyId == 44 {
            let s0: u64 = DriverCapiNames.c5(api[52], b, DriverCapiNames.c1(api[26], ty), DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, 5), 0, em)
            let s1: u64 = DriverCapiNames.c5(api[52], b, s0, DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, rhs, 5), 1, em)
            return DriverCapiNames.c5(api[52], b, s1, DriverCapiNames.c3(api[24], ct[1], aux & 1, 0), 2, em)
        }
        DriverCapiNames.c5(api[52], b, DriverCapiNames.c1(api[26], ty), DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, 4), 0, em)
    }

    private static fun lowerSpanOrObj(
        _ api: Span<u64>, ct: inout Span<u64>, _ src: Span<u8>, _ toks: Span<u64>,
        fnVal: u64, _ vregs: Span<u64>, bbs: inout Span<u64>, op: u32, tyId: u32, lhs: u32, rhs: u32, aux: u64
    ) -> u64 {
        if op == 27 || op == 45 || op == 46 {
            return DriverCapiOps.lowerSpanOps(api, &ct, src, toks, fnVal, vregs, &bbs, op: op, tyId: tyId, lhs: lhs, rhs: rhs, aux: aux)
        }
        let b: u64 = ct[19]
        let em: u64 = ""
        if op == 35 {
            return (lhs & 0xFFFF_0000) == 0xFFFF_0000
            ? DriverCapiDecl.makePackedStrGlobal(api, ct, packed: aux, n: (lhs & 15) as usize, sid: rhs)
            : DriverCapiDecl.makeStrGlobal(api, ct, src, toks, ti: lhs, sid: rhs)
        }
        if op == 36 || op == 37 {
            return DriverCapiOps.lowerStructNew1(api, ct, fnVal, vregs, op: op, tyId: tyId, lhs: lhs, rhs: rhs, aux: aux)
        }
        if op == 38 {
            return DriverCapiNames.c4(api[51], b, DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, tyId), rhs as u64, em)
        }
        if op == 41 {
            return DriverCapiOps.objInitConst(api, ct, tyId: tyId, aux: aux)
        }
        if op == 42 {
            return DriverCapiNames.c5(api[52], b, DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, tyId), DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, rhs, 5), aux, em)
        }
        if op == 43 {
            return DriverCapiNames.c4(api[51], b, DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, DriverCapiOps.resolveObjExtractTy(aux)), rhs as u64, em)
        }
        0
    }

    private static fun resolveObjExtractTy(_ aux: u64) -> u32 { (aux >= 45 && aux <= 48) ? (aux as u32) : 13 }

    private static fun objInitConst(_ api: Span<u64>, _ ct: Span<u64>, tyId: u32, aux: u64) -> u64 { DriverCapiNames.c1(aux != 0 ? api[26] : api[25], DriverCapiNames.tyOf(ct, tyId)) }

    private static fun lowerErrOp(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, _ vregs: Span<u64>, tyId: u32, lhs: u32, aux: u64) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = ""
        let ety: u32 = tyId == 13 ? 13 : 5
        if aux == 0 {
            let _e0: u64 = DriverCapiNames.c3(api[34], b, DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, ety), ct[15])
            let _e1: u64 = DriverCapiNames.c3(api[34], b, DriverCapiNames.c3(api[24], ct[1], 1, 0), ct[14])
            return 0
        }
        if aux == 1 {
            return DriverCapiNames.c4(api[33], b, ct[1], ct[14], em)
        }
        if aux == 2 {
            let _e2: u64 = DriverCapiNames.c3(api[34], b, DriverCapiNames.c3(api[24], ct[1], 0, 0), ct[14])
            return 0
        }
        DriverCapiNames.c4(api[33], b, DriverCapiNames.tyOf(ct, ety), ct[15], em)
    }

    private static fun lowerErrOrCtrl(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, _ vregs: Span<u64>, _ bbs: Span<u64>, op: u32, tyId: u32, dst: u32, lhs: u32, rhs: u32, aux: u64) -> u64 {
        let b: u64 = ct[19]
        if op == 28 { let _b: u64 = DriverCapiNames.c2(api[53], b, bbs[dst as usize])
            return 0 }
        if op == 29 { let _c: u64 = DriverCapiNames.c4(api[54], b, DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, 1), bbs[dst as usize], bbs[rhs as usize])
            return 0 }
        if op == 30 { let _p: u64 = DriverCapiNames.c2(api[3], b, bbs[dst as usize])
            return 0 }
        if op == 31 { let _r: u64 = DriverCapiNames.c2(api[55], b, DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, tyId))
            return 0 }
        if op == 32 { let _v: u64 = DriverCapiNames.c1(api[56], b)
            return 0 }
        if op == 39 { let _z: u64 = DriverCapiNames.c2(api[55], b, DriverCapiNames.c1(api[25], DriverCapiNames.tyOf(ct, tyId)))
            return 0 }
        op == 44 ? DriverCapiOps.lowerErrOp(api, ct, fnVal, vregs, tyId: tyId, lhs: lhs, aux: aux) : 0
    }

    private static fun patchPhis(
        _ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, entryBb: u64,
        _ vregs: Span<u64>, _ bbs: Span<u64>, _ phis: Span<u64>, phiCnt: usize
    ) {
        var vals = Span<u64>(stack: 2)
        var incBbs = Span<u64>(stack: 2)
        for pi in 0..phiCnt {
            let pb: usize = pi *% 6
            let tyId = phis[pb +% 1] as u32
            vals[0] = DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, phis[pb +% 2] as u32, tyId)
            vals[1] = DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, phis[pb +% 3] as u32, tyId)
            let la = phis[pb +% 4] as u32
            let lb = phis[pb +% 5] as u32
            incBbs[0] = la == 0xFFFF_FFFF ? entryBb : bbs[1024 +% (la as usize)]
            incBbs[1] = lb == 0xFFFF_FFFF ? entryBb : bbs[1024 +% (lb as usize)]
            let _ai: u64 = DriverCapiNames.c4(api[59], phis[pb], vals.rawPtr as u64, incBbs.rawPtr as u64, 2)
        }
    }

    private static fun initBlocks(
        _ api: Span<u64>, _ ct: Span<u64>, _ bin: Span<u64>, instCnt: usize, cpCnt: usize, fnVal: u64,
        vregs: inout Span<u64>, bbs: inout Span<u64>, cpool: inout Span<u32>
    ) -> u64 {
        let cpOff: usize = instCnt *% 2
        let cpWords: usize = (cpCnt +% 1) / 2
        for i in 0..cpWords {
            if i *% 2 +% 1 < cpool.count {
                let cw: u64 = bin[cpOff +% i]
                cpool[i *% 2] = (cw & 0xFFFF_FFFF) as u32
                cpool[i *% 2 +% 1] = (cw >> 32) as u32
            }
        }
        let entryBb: u64 = DriverCapiNames.c3(api[4], ct[17], fnVal, "entry" as u64)
        var maxDst: usize = 0
        for k in 0..instCnt {
            let iw: u64 = bin[k *% 2]
            let d = ((iw >> 16) & 0xFFFF) as usize
            if (iw & 0xFF) == 30 {
                if d < 1024 && 1024 +% d < bbs.count {
                    let bb: u64 = DriverCapiNames.c3(api[4], ct[17], fnVal, "L" as u64)
                    bbs[d] = bb
                    bbs[1024 +% d] = bb
                }
            } else if d > maxDst && d < vregs.count {
                maxDst = d
            }
        }
        for r in 0..=maxDst {
            if r < vregs.count { vregs[r] = 0 }
        }
        let _pe: u64 = DriverCapiNames.c2(api[3], ct[19], entryBb)
        entryBb
    }

    private static fun isAluOrMemOp(_ op: u32) -> bool { (op >= 1 && op <= 25) || (op >= 47 && op <= 54) }
    private static fun isErrOrCtrlOp(_ op: u32) -> bool { (op >= 28 && op <= 32) || op == 39 || op == 44 }

    private static fun lowerFnRefInst(
        _ api: Span<u64>, ct: inout Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, aux: u64
    ) -> u64 {
        let ot = ((aux >> 32) & 0xFFFF_FFFF) as u32
        let nt = (aux & 0xFFFF_FFFF) as u32
        var cname = Span<u8>(stack: 192)
        DriverCapiNames.buildFnName(src, toks, flags: 0, testId: 0, ownerTok: ot, nameTok: nt, renameMain: false, &cname)
        let callee: u64 = DriverCapiOps.lookupOrDefineCallee(api, ct, ot: ot, nt: nt, cname)
        if callee == 0 {
            DriverDiagEmit.printUnresolvedCallee(ct, src, toks, cname, nt: nt)
            DriverCapiFnMap.printDidYouMean(api, ct, cname)
            ct[22] +%= 1
        } else if api.count >= 118 && api[117] != 0 {
            let _rst: u64 = DriverCapiNames.c2(api[117], callee, 0)
        }
        callee
    }

    private static fun lowerFNegInst(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, _ vregs: Span<u64>, tyId: u32, lhs: u32) -> u64 {
        let rtldDef: u64 = Target.os == .linux ? 0 : (0 -% 2)
        let fnegFn: u64 = DriverCapiRtCore.sym(rtldDef as Str, "LLVMBuildFNeg")
        let v: u64 = DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, tyId)
        fnegFn != 0 ? DriverCapiNames.c3(fnegFn, ct[19], v, "" as u64) : DriverCapiNames.c4(api[79], ct[19], DriverCapiNames.c1(api[25], DriverCapiNames.tyOf(ct, tyId)), v, "" as u64)
    }

    private static fun lowerInst(
        _ api: Span<u64>, ct: inout Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, fnVal: u64,
        _ vregs: Span<u64>, bbs: inout Span<u64>, _ cpool: Span<u32>, cpCnt: usize, iw: u64, aux: u64
    ) -> u64 {
        let op = (iw & 0xFF) as u32
        let tyId = ((iw >> 8) & 0xFF) as u32
        let dst = ((iw >> 16) & 0xFFFF) as u32
        let lhs = ((iw >> 32) & 0xFFFF) as u32
        let rhs = ((iw >> 48) & 0xFFFF) as u32
        if op == 30 { ct[29] = dst as u64 }
        if op >= 69 { return op == 69 ? DriverCapiOps.lowerFnRefInst(api, &ct, src, toks, aux: aux) : DriverCapiOps.lowerFNegInst(api, ct, fnVal, vregs, tyId: tyId, lhs: lhs) }
        if DriverCapiOps.isAluOrMemOp(op) { return DriverCapiDecl.lowerAluOrMem(api, &ct, fnVal, vregs, &bbs, op: op, tyId: tyId, lhs: lhs, rhs: rhs, aux: aux) }
        if op >= 55 && op <= 68 { return DriverCapiDecl.lowerFloatOp(api, ct, src, toks, fnVal, vregs, op: op, tyId: tyId, lhs: lhs, rhs: rhs, aux: aux) }
        if op == 34 { return DriverCapiOps.lowerCallInst(api, &ct, src, toks, fnVal, vregs, cpool, cpCnt: cpCnt, off: lhs as usize, retTyId: tyId) }
        if DriverCapiOps.isErrOrCtrlOp(op) { return DriverCapiOps.lowerErrOrCtrl(api, ct, fnVal, vregs, bbs, op: op, tyId: tyId, dst: dst, lhs: lhs, rhs: rhs, aux: aux) }
        op != 0 ? DriverCapiOps.lowerSpanOrObj(api, &ct, src, toks, fnVal, vregs, &bbs, op: op, tyId: tyId, lhs: lhs, rhs: rhs, aux: aux) : 0
    }

    private static fun setCurBoundsPlan(ct: inout Span<u64>, _ bPlan: Span<u32>, k: usize) {
        if ct.count >= 45 { ct[44] = k < bPlan.count ? (bPlan[k] as u64) : 0 }
    }

    private static fun callArm64FeatBit(_ cpool: Span<u32>, cpCnt: usize, op: u32, iw: u64) -> u32 {
        let off = ((iw >> 32) & 0xFFFF) as usize
        (op == 34 && off +% 1 < cpCnt && cpool[off] == 0xFFFF_FFDF) ? DriverCapiSimd3.arm64FeatureBitForSynth(cpool[off +% 1]) : 0
    }

    private static fun emitOneBody(
        _ api: Span<u64>, ct: inout Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>,
        instCnt: usize, cpCnt: usize, fnVal: u64, vregs: inout Span<u64>, bbs: inout Span<u64>, cpool: inout Span<u32>, phis: inout Span<u64>
    ) {
        if DriverCapiNames.c1(api[94], fnVal) != 0 { ct[22] +%= 1
            return }
        let entryBb: u64 = DriverCapiOps.initBlocks(api, ct, bin, instCnt: instCnt, cpCnt: cpCnt, fnVal: fnVal, &vregs, &bbs, &cpool)
        var bPlan = Span<u32>(stack: 1024)
        LlvmPco.computeBoundsPlan(bin, instOff: 0, instCnt: instCnt, &bPlan)
        let _dg: u32 = DiffGraph.refineBoundsPlan(bin, instCnt: instCnt, &bPlan)
        var proofFlags = Span<u32>(stack: 1024)
        DriverLlvmPco.analyzeProofFlags(bin, instCnt: instCnt, bPlan, &proofFlags)
        var pcoFns = Span<u64>(stack: 4)
        DriverLlvmPco.loadPcoFns(&pcoFns)
        ct[29] = 0xFFFF_FFFF
        ct[30] = entryBb
        var phiCnt: usize = 0
        var featMask: u32 = 0
        for k in 0..instCnt {
            let iw: u64 = bin[k *% 2]
            let aux: u64 = bin[k *% 2 +% 1]
            let op = (iw & 0xFF) as u32
            let tyId = ((iw >> 8) & 0xFF) as u32
            let dst = ((iw >> 16) & 0xFFFF) as u32
            DriverCapiOps.setCurBoundsPlan(&ct, bPlan, k: k)
            featMask |= DriverCapiOps.callArm64FeatBit(cpool, cpCnt: cpCnt, op: op, iw: iw)
            var res: u64 = 0
            if op == 40 {
                res = DriverCapiNames.c3(api[58], ct[19], DriverCapiNames.tyOf(ct, tyId), "" as u64)
                if phiCnt *% 6 +% 5 < phis.count {
                    let pb: usize = phiCnt *% 6
                    phis[pb] = res
                    phis[pb +% 1] = tyId as u64
                    phis[pb +% 2] = (iw >> 32) & 0xFFFF
                    phis[pb +% 3] = (iw >> 48) & 0xFFFF
                    phis[pb +% 4] = aux & 0xFFFF_FFFF
                    phis[pb +% 5] = aux >> 32
                    phiCnt +%= 1
                }
            } else {
                res = DriverCapiNeon.tryFuseX64AesEnc(api, ct, bin, k: k, vregs, cpool, cpCnt: cpCnt, iw: iw)
                if res == 0 { res = DriverCapiOps.lowerInst(api, &ct, src, toks, fnVal, vregs, &bbs, cpool, cpCnt: cpCnt, iw: iw, aux: aux) }
                if k < proofFlags.count && proofFlags[k] != 0 { DriverLlvmPco.applyProofFlags(pcoFns, instV: res, pf: proofFlags[k]) }
            }
            if (res != 0) && dst > 0 && (dst as usize) < vregs.count { vregs[dst as usize] = res }
            if ct[22] != 0 { return }
        }
        DriverCapiOps.patchPhis(api, ct, fnVal, entryBb: ct[30], vregs, bbs, phis, phiCnt: phiCnt)
        DriverCapiSimd3.stampCallerFeatures(api, ct, fnVal: fnVal, featMask: featMask)
    }

    /// Pass B: lowers every non-external function body in one file's binary IR slice via `LLVMBuild*`.
    pub static fun emitFileBodies(
        _ api: Span<u64>, ct: inout Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>,
        renameMain: bool, vregs: inout Span<u64>, bbs: inout Span<u64>, cpool: inout Span<u32>, phis: inout Span<u64>
    ) {
        var pos: usize = 0
        var fname = Span<u8>(stack: 192)
        while pos +% 5 <= bin.count limit 4096 {
            let w0: u64 = bin[pos]
            let w1: u64 = bin[pos +% 1]
            let w2: u64 = bin[pos +% 2]
            if (w0 & 0xFFFF) != 0xA1F0 { break }
            let flags = ((w0 >> 16) & 0xFFFF) as u32
            let hdrW: usize = ((w0 >> 40) & 0xFF) > 16 ? 6 : 5
            let instCnt = (w2 & 0xFFFF_FFFF) as usize
            let cpCnt = (w2 >> 32) as usize
            let cpWords: usize = (cpCnt +% 1) / 2
            if (flags & 4) == 0 {
                DriverCapiNames.buildFnName(src, toks, flags: flags, testId: ((w0 >> 48) & 0xFFFF) as u32, ownerTok: (w1 & 0xFFFF_FFFF) as u32, nameTok: (w1 >> 32) as u32, renameMain: renameMain, &fname)
                let fnVal: u64 = DriverCapiNames.c2(api[11], ct[18], fname.rawPtr as u64)
                if fnVal != 0 {
                    if ct.count >= 53 { ct[52] = fname.rawPtr as u64 }
                    DriverLlvmPco.markNoAllocFn(ct, src, toks, nameTok: (w1 >> 32) as u32, fnVal: fnVal)
                    DriverCapiOps.maybeMarkFastCcDef(api, ct, fnVal: fnVal, retTyId: ((w0 >> 32) & 0xFF) as u32, flags: flags)
                    DriverCapiRtCore.guardWillReturn(api, fnVal: fnVal, bin[(pos +% hdrW)..bin.count], instCnt: instCnt)
                    DriverCapiOps.emitOneBody(api, &ct, src, toks, bin[(pos +% hdrW)..bin.count], instCnt: instCnt, cpCnt: cpCnt, fnVal: fnVal, &vregs, &bbs, &cpool, &phis)
                }
            }
            pos = pos +% hdrW +% instCnt *% 2 +% cpWords
        }
        DriverCapiNames.emitFileWasm32Shims(api, ct, src, toks, bin, renameMain: renameMain)
    }
}
