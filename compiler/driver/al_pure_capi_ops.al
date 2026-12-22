/// 100% Pure-`al` Zero-Text Binary `LlvmBuilder` -> Direct `LLVMBuild*` Lowering Engine (SH24).
///
/// Consumes compact stride-2 binary word streams emitted by `al1_emit_llvm_bin` directly in pure
/// `al` and constructs verified LLVM IR in-memory via `libLLVM.dylib` C-API calls — ZERO `.ll`
/// text serialization, ZERO `LLVMParseIRInContext`, ZERO C code, ZERO Swift.
mod compiler.driver.al_pure_capi_ops

use compiler.driver.al_pure_capi_decl
use compiler.driver.al_pure_capi_names

use compiler.abi.wire
use compiler.driver.al_pure_capi_objc
use compiler.driver.al_pure_capi_rt
use compiler.driver.al_pure_fs
use compiler.emit.llvm_pco
use compiler.parser.cursor

/// Pure-`al` binary-IR to `LLVMModuleRef` builder (Pass A declarations + Pass B instruction lowering).
pub struct PureCapiOps {
    pub static fun declareFileFns(
        _ api: Span<u64>, _ ct: Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>,
        isShard: bool, renameMain: bool
    ) {
        PureCapiDecl.declareFileFns(api, ct, src, toks, bin, isShard: isShard, renameMain: renameMain)
    }

    private static fun isMmapOrMunmap(_ cname: Span<u8>) -> u32 {
        if cname[0] != 109 {
            return 0
        }
        if cname[1] == 109 && cname[2] == 97 && cname[3] == 112 && cname[4] == 0 {
            return 1
        }
        (cname[1] == 117 && cname[2] == 110 && cname[3] == 109 && cname[4] == 97 && cname[5] == 112 && cname[6] == 0) ? 2 : 0
    }

    private static fun isObjCPrefix(_ name: Span<u8>) -> bool {
        name.count >= 6 && name[0] == 79 && name[1] == 98 && name[2] == 106 && name[3] == 67 && name[4] == 95 && name[5] == 95
    }

    private static fun lookupOrDefineCallee(_ api: Span<u64>, _ ct: Span<u64>, ot: u32, nt: u32, _ cname: Span<u8>) -> u64 {
        if (ot & Wire.calleeTagMask()) == Wire.calleeTag() {
            return PureCapiDecl.fnMapGet(ct, ot: ot, nt: nt)
        }
        let ex: u64 = PureCapiNames.c2(api[11], ct[18], unsafe { UnsafeRawBuffer.pointerToU64(cname.ptr) })
        (ex == 0 && PureCapiOps.isObjCPrefix(cname)) ? PureCapiObjC.defineHelper(api, ct, cname.ptr) : ex
    }

    private static fun lowerIndirectCallInst(
        _ api: Span<u64>, ct: inout Span<u64>, fnVal: u64, _ vregs: Span<u64>,
        _ cpool: Span<u32>, off: usize, fnReg: u32, argc: usize, retTyId: u32
    ) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let callee: u64 = PureCapiDecl.resolveOp(api, ct, fnVal, vregs, fnReg, 6)
        if callee == 0 {
            ct[22] +%= 1
            return 0
        }
        let lim: usize = argc < 16 ? argc : 16
        var args = Span<u64>(stack: 16)
        var ptys = Span<u64>(stack: 16)
        for ai in 0..lim {
            let tid: u32 = cpool[off +% 4 +% ai *% 2]
            ptys[ai] = PureCapiNames.tyOf(ct, tid)
            args[ai] = PureCapiDecl.resolveOp(api, ct, fnVal, vregs, cpool[off +% 3 +% ai *% 2], tid)
        }
        let fnTy: u64 = PureCapiNames.c4(api[13], PureCapiNames.tyOf(ct, retTyId), lim > 0 ? unsafe { UnsafeRawBuffer.pointerToU64(ptys.ptr) } : 0, lim as u64, 0)
        PureCapiNames.c6(api[57], b, fnTy, callee, lim > 0 ? unsafe { UnsafeRawBuffer.pointerToU64(args.ptr) } : 0, lim as u64, em)
    }

    private static fun maybeMarkTrapCc(_ api: Span<u64>, _ ct: Span<u64>, ot: u32, nt: u32, callV: u64) {
        if ot == 0xFFFF_FFDF && nt == 0xFFFF_FF95 && ct.count >= 44 && ct[43] == 0 && api.count >= 119 && api[118] != 0 {
            let _cc: u64 = PureCapiNames.c2(api[118], callV, 14)
        }
    }

    private static fun lowerDirectCallInst(
        _ api: Span<u64>, ct: inout Span<u64>, _ src: Span<u8>, _ toks: Span<u64>,
        fnVal: u64, _ vregs: Span<u64>, _ cpool: Span<u32>, off: usize, ot: u32, nt: u32, argc: usize, retTyId: u32
    ) -> u64 {
        var cname = Span<u8>(stack: 192)
        if (ot & Wire.calleeTagMask()) != Wire.calleeTag() {
            PureCapiNames.buildFnName(src, toks, flags: 0, testId: 0, ownerTok: ot, nameTok: nt, renameMain: false, &cname)
        }
        let callee: u64 = PureCapiOps.lookupOrDefineCallee(api, ct, ot: ot, nt: nt, cname)
        if callee == 0 {
            PureFS.printStr("al-pure-capi: unresolved callee: ")
            PureFS.printStr(cname.ptr)
            PureFS.printStr("\n")
            ct[22] +%= 1
            return 0
        }
        let b: u64 = ct[19]
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let fnTy: u64 = PureCapiNames.c1(api[12], callee)
        let lim: usize = argc < 16 ? argc : 16
        var args = Span<u64>(stack: 16)
        for ai in 0..lim {
            args[ai] = PureCapiDecl.resolveOp(api, ct, fnVal, vregs, cpool[off +% 3 +% ai *% 2], cpool[off +% 4 +% ai *% 2])
        }
        let mmKind: u32 = PureCapiOps.isMmapOrMunmap(cname)
        if mmKind != 0 && lim >= 1 && cpool[off +% 4] != 6 {
            args[0] = PureCapiNames.c4(api[49], b, args[0], ct[6], em)
        }
        let callV: u64 = PureCapiNames.c6(api[57], b, fnTy, callee, lim > 0 ? unsafe { UnsafeRawBuffer.pointerToU64(args.ptr) } : 0, lim as u64, em)
        PureCapiOps.maybeMarkTrapCc(api, ct, ot: ot, nt: nt, callV: callV)
        (mmKind == 1 && retTyId != 6) ? PureCapiNames.c4(api[48], b, callV, ct[5], em) : callV
    }

    private static fun lowerCallInst(
        _ api: Span<u64>, ct: inout Span<u64>, _ src: Span<u8>, _ toks: Span<u64>,
        fnVal: u64, _ vregs: Span<u64>, _ cpool: Span<u32>, cpCnt: usize, off: usize, retTyId: u32
    ) -> u64 {
        if off +% 2 >= cpCnt {
            return 0
        }
        let ot: u32 = cpool[off]
        let nt: u32 = cpool[off +% 1]
        let argc = cpool[off +% 2] as usize
        if ot == 0xFFFF_FFDE {
            return PureCapiOps.lowerIndirectCallInst(api, &ct, fnVal: fnVal, vregs, cpool, off: off, fnReg: nt, argc: argc, retTyId: retTyId)
        }
        PureCapiOps.lowerDirectCallInst(api, &ct, src, toks, fnVal: fnVal, vregs, cpool, off: off, ot: ot, nt: nt, argc: argc, retTyId: retTyId)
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
        if tyId == 27 {
            return 512
        }
        if tyId == 9 || tyId == 24 || tyId == 26 {
            return 8
        }
        if tyId == 8 || tyId == 23 || tyId == 25 {
            return 4
        }
        (tyId == 41 || tyId == 42) ? 2 : 1
    }

    private static fun lowerSpanOps(
        _ api: Span<u64>, ct: inout Span<u64>, _ src: Span<u8>, _ toks: Span<u64>,
        fnVal: u64, _ vregs: Span<u64>, bbs: inout Span<u64>, op: u32, tyId: u32, lhs: u32, rhs: u32, aux: u64
    ) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        if op == 27 {
            let elemId: u32 = PureCapiOps.spanElemId(tyId)
            let eb: u64 = PureCapiOps.spanElemBytes(tyId)
            let aln: u64 = eb > 8 ? 8 : eb
            let allocN: u64 = aux > 0 ? aux : 1
            let arr: u64 = PureCapiDecl.buildEntryAlloca(api, ct, fnVal: fnVal, ty: PureCapiNames.tyOf(ct, elemId), count: allocN)
            if aux > 0 {
                let _ms: u64 = PureCapiNames.c5(api[60], b, arr, PureCapiNames.c3(api[24], ct[2], 0, 0), PureCapiNames.c3(api[24], ct[5], aux *% eb, 0), aln)
            }
            let s0: u64 = PureCapiNames.c5(api[52], b, PureCapiNames.c1(api[26], ct[7]), arr, 0, em)
            return PureCapiNames.c5(api[52], b, s0, PureCapiNames.c3(api[24], ct[5], aux, 0), 1, em)
        }
        if op == 45 {
            let g: u64 = PureCapiDecl.makeStrGlobal(api, ct, src, toks, ti: lhs, sid: rhs)
            let s0: u64 = PureCapiNames.c5(api[52], b, PureCapiNames.c1(api[26], ct[7]), g, 0, em)
            return PureCapiNames.c5(api[52], b, s0, PureCapiNames.c3(api[24], ct[5], aux, 0), 1, em)
        }
        if op == 46 {
            let sp: u64 = PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, 7)
            let loV: u64 = PureCapiDecl.resolveOp(api, ct, fnVal, vregs, rhs, 5)
            let newLenV: u64 = PureCapiDecl.resolveOp(api, ct, fnVal, vregs, aux as u32, 5)
            let baseLenV: u64 = PureCapiNames.c4(api[51], b, sp, 1, em)
            let loOk: u64 = PureCapiNames.c5(api[45], b, 37, loV, baseLenV, em)
            let remV: u64 = PureCapiNames.c4(api[36], b, baseLenV, loV, em)
            let lenOk: u64 = PureCapiNames.c5(api[45], b, 37, newLenV, remV, em)
            PureCapiDecl.emitTrapGuard(api, &ct, fnVal: fnVal, &bbs, condOk: PureCapiNames.c4(api[40], b, loOk, lenOk, em))
            var loA = Span<u64>(stack: 2)
            loA[0] = loV
            let ety: u64 = PureCapiNames.tyOf(ct, PureCapiOps.spanElemId(tyId))
            let np: u64 = PureCapiNames.c6(api[50], b, ety, PureCapiNames.c4(api[51], b, sp, 0, em), unsafe { UnsafeRawBuffer.pointerToU64(loA.ptr) }, 1, em)
            let s0: u64 = PureCapiNames.c5(api[52], b, PureCapiNames.c1(api[26], ct[7]), np, 0, em)
            return PureCapiNames.c5(api[52], b, s0, newLenV, 1, em)
        }
        0
    }

    private static fun lowerStructNew1(
        _ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, _ vregs: Span<u64>, tyId: u32, lhs: u32, rhs: u32, aux: u64
    ) -> u64 {
        let b: u64 = ct[19]
        let ty: u64 = PureCapiNames.tyOf(ct, tyId)
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        if tyId == 44 {
            let s0: u64 = PureCapiNames.c5(api[52], b, PureCapiNames.c1(api[26], ty), PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, 5), 0, em)
            let s1: u64 = PureCapiNames.c5(api[52], b, s0, PureCapiDecl.resolveOp(api, ct, fnVal, vregs, rhs, 5), 1, em)
            return PureCapiNames.c5(api[52], b, s1, PureCapiNames.c3(api[24], ct[1], aux & 1, 0), 2, em)
        }
        PureCapiNames.c5(api[52], b, PureCapiNames.c1(api[26], ty), PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, 4), 0, em)
    }

    private static fun lowerSpanOrObj(
        _ api: Span<u64>, ct: inout Span<u64>, _ src: Span<u8>, _ toks: Span<u64>,
        fnVal: u64, _ vregs: Span<u64>, bbs: inout Span<u64>, op: u32, tyId: u32, lhs: u32, rhs: u32, aux: u64
    ) -> u64 {
        if op == 27 || op == 45 || op == 46 {
            return PureCapiOps.lowerSpanOps(api, &ct, src, toks, fnVal, vregs, &bbs, op: op, tyId: tyId, lhs: lhs, rhs: rhs, aux: aux)
        }
        let b: u64 = ct[19]
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        if op == 35 {
            return (lhs & 0xFFFF_0000) == 0xFFFF_0000
            ? PureCapiDecl.makePackedStrGlobal(api, ct, packed: aux, n: (lhs & 15) as usize, sid: rhs)
            : PureCapiDecl.makeStrGlobal(api, ct, src, toks, ti: lhs, sid: rhs)
        }
        if op == 36 {
            return PureCapiOps.lowerStructNew1(api, ct, fnVal, vregs, tyId: tyId, lhs: lhs, rhs: rhs, aux: aux)
        }
        if op == 37 {
            let s0: u64 = PureCapiNames.c5(api[52], b, PureCapiNames.c1(api[26], ct[12]), PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, 4), 0, em)
            return PureCapiNames.c5(api[52], b, s0, PureCapiDecl.resolveOp(api, ct, fnVal, vregs, rhs, 10), 1, em)
        }
        if op == 38 {
            return PureCapiNames.c4(api[51], b, PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, tyId), rhs as u64, em)
        }
        if op == 41 {
            return PureCapiOps.objInitConst(api, ct, tyId: tyId, aux: aux)
        }
        if op == 42 {
            return PureCapiNames.c5(api[52], b, PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, tyId), PureCapiDecl.resolveOp(api, ct, fnVal, vregs, rhs, 5), aux, em)
        }
        if op == 43 {
            return PureCapiNames.c4(api[51], b, PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, PureCapiOps.resolveObjExtractTy(aux)), rhs as u64, em)
        }
        0
    }

    private static fun resolveObjExtractTy(_ aux: u64) -> u32 { (aux >= 45 && aux <= 48) ? (aux as u32) : 13 }

    private static fun objInitConst(_ api: Span<u64>, _ ct: Span<u64>, tyId: u32, aux: u64) -> u64 { PureCapiNames.c1(aux != 0 ? api[26] : api[25], PureCapiNames.tyOf(ct, tyId)) }

    private static fun lowerErrOp(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, _ vregs: Span<u64>, tyId: u32, lhs: u32, aux: u64) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let ety: u32 = tyId == 13 ? 13 : 5
        if aux == 0 {
            let _e0: u64 = PureCapiNames.c3(api[34], b, PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, ety), ct[15])
            let _e1: u64 = PureCapiNames.c3(api[34], b, PureCapiNames.c3(api[24], ct[1], 1, 0), ct[14])
            return 0
        }
        if aux == 1 {
            return PureCapiNames.c4(api[33], b, ct[1], ct[14], em)
        }
        if aux == 2 {
            let _e2: u64 = PureCapiNames.c3(api[34], b, PureCapiNames.c3(api[24], ct[1], 0, 0), ct[14])
            return 0
        }
        PureCapiNames.c4(api[33], b, PureCapiNames.tyOf(ct, ety), ct[15], em)
    }

    private static fun lowerErrOrCtrl(
        _ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, _ vregs: Span<u64>, _ bbs: Span<u64>,
        op: u32, tyId: u32, dst: u32, lhs: u32, rhs: u32, aux: u64
    ) -> u64 {
        let b: u64 = ct[19]
        if op == 28 {
            let _b: u64 = PureCapiNames.c2(api[53], b, bbs[dst as usize])
            return 0
        }
        if op == 29 {
            let _c: u64 = PureCapiNames.c4(api[54], b, PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, 1), bbs[dst as usize], bbs[rhs as usize])
            return 0
        }
        if op == 30 {
            let _p: u64 = PureCapiNames.c2(api[3], b, bbs[dst as usize])
            return 0
        }
        if op == 31 {
            let _r: u64 = PureCapiNames.c2(api[55], b, PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, tyId))
            return 0
        }
        if op == 32 {
            let _v: u64 = PureCapiNames.c1(api[56], b)
            return 0
        }
        if op == 39 {
            let _z: u64 = PureCapiNames.c2(api[55], b, PureCapiNames.c1(api[25], PureCapiNames.tyOf(ct, tyId)))
            return 0
        }
        if op == 44 {
            return PureCapiOps.lowerErrOp(api, ct, fnVal, vregs, tyId: tyId, lhs: lhs, aux: aux)
        }
        0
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
            vals[0] = PureCapiDecl.resolveOp(api, ct, fnVal, vregs, phis[pb +% 2] as u32, tyId)
            vals[1] = PureCapiDecl.resolveOp(api, ct, fnVal, vregs, phis[pb +% 3] as u32, tyId)
            let la = phis[pb +% 4] as u32
            let lb = phis[pb +% 5] as u32
            incBbs[0] = la == 0xFFFF_FFFF ? entryBb : bbs[1024 +% (la as usize)]
            incBbs[1] = lb == 0xFFFF_FFFF ? entryBb : bbs[1024 +% (lb as usize)]
            let _ai: u64 = PureCapiNames.c4(api[59], phis[pb], unsafe { UnsafeRawBuffer.pointerToU64(vals.ptr) }, unsafe { UnsafeRawBuffer.pointerToU64(incBbs.ptr) }, 2)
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
        let entryBb: u64 = PureCapiNames.c3(api[4], ct[17], fnVal, unsafe { UnsafeRawBuffer.pointerToU64("entry") })
        var maxDst: usize = 0
        for k in 0..instCnt {
            let iw: u64 = bin[k *% 2]
            let d = ((iw >> 16) & 0xFFFF) as usize
            if (iw & 0xFF) == 30 {
                if d < 1024 && 1024 +% d < bbs.count {
                    let bb: u64 = PureCapiNames.c3(api[4], ct[17], fnVal, unsafe { UnsafeRawBuffer.pointerToU64("L") })
                    bbs[d] = bb
                    bbs[1024 +% d] = bb
                }
            } else if d > maxDst && d < vregs.count {
                maxDst = d
            }
        }
        for r in 0..=maxDst {
            if r < vregs.count {
                vregs[r] = 0
            }
        }
        let _pe: u64 = PureCapiNames.c2(api[3], ct[19], entryBb)
        entryBb
    }

    private static fun isAluOrMemOp(_ op: u32) -> bool {
        (op >= 1 && op <= 25) || (op >= 47 && op <= 54)
    }
    private static fun isErrOrCtrlOp(_ op: u32) -> bool {
        (op >= 28 && op <= 32) || op == 39 || op == 44
    }

    private static fun lowerFnRefInst(
        _ api: Span<u64>, ct: inout Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, aux: u64
    ) -> u64 {
        let ot = ((aux >> 32) & 0xFFFF_FFFF) as u32
        let nt = (aux & 0xFFFF_FFFF) as u32
        var cname = Span<u8>(stack: 192)
        PureCapiNames.buildFnName(src, toks, flags: 0, testId: 0, ownerTok: ot, nameTok: nt, renameMain: false, &cname)
        let callee: u64 = PureCapiOps.lookupOrDefineCallee(api, ct, ot: ot, nt: nt, cname)
        if callee == 0 {
            ct[22] +%= 1
        }
        callee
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
        if op == 30 {
            ct[29] = dst as u64
        }
        if op == 69 {
            return PureCapiOps.lowerFnRefInst(api, &ct, src, toks, aux: aux)
        }
        if PureCapiOps.isAluOrMemOp(op) {
            return PureCapiDecl.lowerAluOrMem(api, &ct, fnVal, vregs, &bbs, op: op, tyId: tyId, lhs: lhs, rhs: rhs, aux: aux)
        }
        if op >= 55 && op <= 68 {
            return PureCapiDecl.lowerFloatOp(api, ct, src, toks, fnVal, vregs, op: op, tyId: tyId, lhs: lhs, rhs: rhs, aux: aux)
        }
        if op == 34 {
            return PureCapiOps.lowerCallInst(api, &ct, src, toks, fnVal, vregs, cpool, cpCnt: cpCnt, off: lhs as usize, retTyId: tyId)
        }
        if PureCapiOps.isErrOrCtrlOp(op) {
            return PureCapiOps.lowerErrOrCtrl(api, ct, fnVal, vregs, bbs, op: op, tyId: tyId, dst: dst, lhs: lhs, rhs: rhs, aux: aux)
        }
        if op != 0 {
            return PureCapiOps.lowerSpanOrObj(api, &ct, src, toks, fnVal, vregs, &bbs, op: op, tyId: tyId, lhs: lhs, rhs: rhs, aux: aux)
        }
        0
    }

    private static fun setCurBoundsPlan(ct: inout Span<u64>, _ bPlan: Span<u32>, k: usize) {
        if ct.count >= 45 {
            ct[44] = k < bPlan.count ? (bPlan[k] as u64) : 0
        }
    }

    private static fun emitOneBody(
        _ api: Span<u64>, ct: inout Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>,
        instCnt: usize, cpCnt: usize, fnVal: u64, vregs: inout Span<u64>, bbs: inout Span<u64>, cpool: inout Span<u32>, phis: inout Span<u64>
    ) {
        if PureCapiNames.c1(api[94], fnVal) != 0 {
            // Duplicate overloaded function body with identical mangled name -> reject cleanly (zero OOB LLVMGetParam SIGSEGV).
            ct[22] +%= 1
            return
        }
        let entryBb: u64 = PureCapiOps.initBlocks(api, ct, bin, instCnt: instCnt, cpCnt: cpCnt, fnVal: fnVal, &vregs, &bbs, &cpool)
        var bPlan = Span<u32>(stack: 1024)
        LlvmPco.computeBoundsPlan(bin, instOff: 0, instCnt: instCnt, &bPlan)
        ct[29] = 0xFFFF_FFFF
        ct[30] = entryBb
        var phiCnt: usize = 0
        for k in 0..instCnt {
            let iw: u64 = bin[k *% 2]
            let aux: u64 = bin[k *% 2 +% 1]
            let op = (iw & 0xFF) as u32
            let tyId = ((iw >> 8) & 0xFF) as u32
            let dst = ((iw >> 16) & 0xFFFF) as u32
            PureCapiOps.setCurBoundsPlan(&ct, bPlan, k: k)
            var res: u64 = 0
            if op == 40 {
                res = PureCapiNames.c3(api[58], ct[19], PureCapiNames.tyOf(ct, tyId), unsafe { UnsafeRawBuffer.pointerToU64("") })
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
                res = PureCapiOps.lowerInst(api, &ct, src, toks, fnVal, vregs, &bbs, cpool, cpCnt: cpCnt, iw: iw, aux: aux)
            }
            if (res != 0) && dst > 0 && (dst as usize) < vregs.count {
                vregs[dst as usize] = res
            }
            if ct[22] != 0 {
                return
            }
        }
        PureCapiOps.patchPhis(api, ct, fnVal, entryBb: ct[30], vregs, bbs, phis, phiCnt: phiCnt)
    }

    /// Pass B: lowers every non-external function body in one file's binary IR slice via `LLVMBuild*`.
    pub static fun emitFileBodies(
        _ api: Span<u64>, ct: inout Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>,
        renameMain: bool, vregs: inout Span<u64>, bbs: inout Span<u64>, cpool: inout Span<u32>, phis: inout Span<u64>
    ) {
        var pos: usize = 0
        var fname = Span<u8>(stack: 192)
        for pos +% 5 <= bin.count limit 4096 {
            let w0: u64 = bin[pos]
            let w1: u64 = bin[pos +% 1]
            let w2: u64 = bin[pos +% 2]
            if (w0 & 0xFFFF) != 0xA1F0 {
                break
            }
            let flags = ((w0 >> 16) & 0xFFFF) as u32
            let testId = ((w0 >> 48) & 0xFFFF) as u32
            let ownerTok = (w1 & 0xFFFF_FFFF) as u32
            let nameTok = (w1 >> 32) as u32
            let instCnt = (w2 & 0xFFFF_FFFF) as usize
            let cpCnt = (w2 >> 32) as usize
            let cpWords: usize = (cpCnt +% 1) / 2
            if (flags & 4) == 0 {
                PureCapiNames.buildFnName(src, toks, flags: flags, testId: testId, ownerTok: ownerTok, nameTok: nameTok, renameMain: renameMain, &fname)
                let fnVal: u64 = PureCapiNames.c2(api[11], ct[18], unsafe { UnsafeRawBuffer.pointerToU64(fname.ptr) })
                if fnVal != 0 {
                    PureCapiOps.emitOneBody(api, &ct, src, toks, bin[(pos +% 5)..bin.count], instCnt: instCnt, cpCnt: cpCnt, fnVal: fnVal, &vregs, &bbs, &cpool, &phis)
                }
            }
            pos = pos +% 5 +% instCnt *% 2 +% cpWords
        }
    }
}
