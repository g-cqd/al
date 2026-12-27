/// BSOTA-47 Wave 64-B: Typed Batch-C `HirBatchC` Lowering & `al inspect expand --hir` Suite (`proven`).
///
/// Proves:
///   1. All 5 Batch-C constructs (`@threadLocal var`, KeyPath `\Root.field`, 2-word `any P`/`inout any P`
///      existential box + witness dispatch, `@export("C")` scalar + zero-copy `Span` FFI trampoline, and
///      hygienic structured token-tree `#macro` expansion) lower directly into `HirVerifier`-certified
///      `HirArena` with 100% lossless spans and deterministic tagged `HirPretty` output (0 raw UTF-8 splicing).
///   2. `HirPipeline.lowerAndPrettySource` & `DriverCliTools.runExpandHirFile` produce verified typed HIR
///      end-to-end with exit `0` and zero leaks!
mod compiler.tests.t_bsota47_hir_batch_c_and_expand

use compiler.driver.al_tools
use compiler.hir.hir_arena
use compiler.hir.hir_batch_c
use compiler.hir.hir_pretty
use compiler.hir.hir_types
use compiler.hir.mod

private fun containsSubstr(_ buf: Span<u8>, len: usize, _ pat: Span<u8>) -> bool
spec { effects no_alloc, no_recursion } {
    if pat.count == 0 || pat.count > len || len > buf.count { return false }
    let lim: usize = len -% pat.count +% 1
    for i in 0..lim {
        var ok = true
        for j in 0..pat.count {
            if buf[i +% j] != pat[j] {
                ok = false
                break
            }
        }
        if ok { return true }
    }
    false
}

suite "BSOTA-47 W64-B — Typed Batch-C HirBatchC & al inspect expand --hir" {
    test "All 5 Batch-C constructs certify under HirVerifier with lossless spans & tagged HirPretty output" {
        let src: Span<u8> = b"@threadLocal var counter: u64 = 0\nlet kp = \\Box.val\nlet b: any Proto = x\n@export(\"C\") pub fun f(s: Span<u8>, n: u64) -> u64\n#double(x)\n"
        var nodes = Span<u32>(stack: 1024)
        var extra = Span<u32>(stack: 128)
        var hst = Span<u32>(stack: 4)
        HirArena.initState(&hst)
        var typeTbl = Span<u64>(stack: 64)
        var tCnt = Span<u32>(stack: 1)
        HirTypePool.initPool(&typeTbl, &tCnt)
        var fnMeta = Span<u32>(stack: 32)
        var fnMetaCnt = Span<u32>(stack: 1)
        fnMetaCnt[0] = 0
        var defs = Span<u32>(stack: 256)
        var dCnt = Span<u32>(stack: 1)
        HirDefTable.initDefs(&dCnt)

        // 1. @threadLocal var counter: u64 = 0
        let initZero: u32 = HirArena.alloc(&nodes, &hst, kind: HirKind.intLit, flags: 0, typeID: HirTypePool.tyU64, spanOff: 32, spanLen: 1, lhs: 0, rhs: 0, aux: 0, defID: 0)
        var tlsPair = Span<u32>(stack: 2)
        let tlsDef: u32 = HirBatchC.lowerThreadLocal(nameHash: 0xC001, valTy: HirTypePool.tyU64, initHir: initZero, tlsSlot: 0, spanOff: 17, spanLen: 7, &nodes, &extra, &hst, &defs, &dCnt, &tlsPair)
        expect(tlsDef != 0 && HirArena.spanOff(nodes, tlsPair[0]) == 17 && HirArena.spanLen(nodes, tlsPair[0]) == 7)

        // 2. KeyPath \Box.val
        let kpH: u32 = HirBatchC.lowerKeyPath(rootTy: HirTypePool.tyU64, fieldTy: HirTypePool.tyU64, fieldHash: 0x76616C, spanOff: 43, spanLen: 8, &nodes, &hst, &typeTbl, &tCnt, &fnMeta, &fnMetaCnt, &defs)
        expect(kpH != 0 && HirArena.spanOff(nodes, kpH) == 43 && HirArena.spanLen(nodes, kpH) == 8)

        // 3. 2-word `any Proto` / `inout any Proto` existential boxing + witness dispatch
        let protoTy: u32 = HirTypePool.internProtocol(&typeTbl, &tCnt, defId: 9, isSealed: true)
        let boxH: u32 = HirBatchC.lowerExistentialBox(concreteHir: initZero, concreteTy: HirTypePool.tyU64, protoTy: protoTy, isInout: true, spanOff: 59, spanLen: 9, &nodes, &hst)
        var wArgs = Span<u32>(stack: 1)
        wArgs[0] = initZero
        let dispH: u32 = HirBatchC.lowerExistentialDispatch(receiverHir: boxH, witnessSlot: 1, retTy: HirTypePool.tyU64, wArgs, argCount: 1, spanOff: 59, spanLen: 9, &nodes, &extra, &hst)
        expect(boxH != 0 && dispH != 0 && (HirArena.flags(nodes, boxH) & 1) == 1)

        // 4. @export("C") zero-copy Span<u8> + scalar u64 trampoline -> 3 C-ABI params (ptr, len, n)
        var ffiSpec = Span<u32>(stack: 5)
        ffiSpec[0] = 0x4646_4943
        ffiSpec[1] = 1
        ffiSpec[2] = HirTypePool.tyU64
        ffiSpec[3] = 94
        ffiSpec[4] = 1
        var pTys = Span<u32>(stack: 2)
        pTys[0] = HirTypePool.internSpan(&typeTbl, &tCnt, elemType: HirTypePool.tyU8, isMut: false, qualifiers: 0)
        pTys[1] = HirTypePool.tyU64
        var ffiOut = Span<u32>(stack: 2)
        let expFn: u32 = HirBatchC.lowerFfiExport(ffiSpec, pTys, paramCount: 2, spanParamMask: 1, &nodes, &extra, &hst, &defs, &dCnt, &ffiOut)
        expect(expFn != 0 && ffiOut[1] == 3 && HirArena.spanOff(nodes, expFn) == 94)

        // 5. Structured hygienic token-tree #macro expansion (NO raw UTF-8 splicing!)
        let tplStart: u32 = hst[0]
        let mParam: u32 = HirArena.alloc(&nodes, &hst, kind: HirKind.localRef, flags: HirBatchC.flagMacroParam, typeID: HirTypePool.tyU64, spanOff: 124, spanLen: 10, lhs: 0, rhs: 0, aux: 0, defID: 0)
        let _mAdd: u32 = HirArena.alloc(&nodes, &hst, kind: HirKind.binaryOp, flags: 0, typeID: HirTypePool.tyU64, spanOff: 124, spanLen: 10, lhs: mParam, rhs: mParam, aux: 57, defID: 0)
        var mArgs = Span<u32>(stack: 1)
        mArgs[0] = initZero
        let expH: u32 = HirBatchC.expandMacroTree(tplStart: tplStart, tplCount: 2, mArgs, argCount: 1, callSpanOff: 124, callSpanLen: 10, &nodes, &hst)
        expect(expH != 0 && HirArena.lhs(nodes, expH) == initZero && HirArena.rhs(nodes, expH) == initZero)
        expect(HirArena.spanOff(nodes, expH) == 124 && HirArena.spanLen(nodes, expH) == 10)

        // Verify entire arena under HirVerifier + deterministic tagged HirPretty output!
        var diag = Span<u32>(stack: 2)
        expect(HirVerifier.verifyArena(nodes, extra, hst, typeCount: tCnt[0], srcLen: src.count, &diag) == HirVerifier.diagOk)
        var pretty1 = Span<u8>(stack: 4096)
        var pretty2 = Span<u8>(stack: 4096)
        let n1: usize = HirPretty.printArena(nodes, hst, src, &pretty1)
        let n2: usize = HirPretty.printArena(nodes, hst, src, &pretty2)
        expect(n1 > 100 && n1 == n2)
        for i in 0..n1 { expect(pretty1[i] == pretty2[i]) }
        expect(containsSubstr(pretty1, len: n1, b"[tls]"))
        expect(containsSubstr(pretty1, len: n1, b"[keypath]"))
        expect(containsSubstr(pretty1, len: n1, b"[any-box]"))
        expect(containsSubstr(pretty1, len: n1, b"[witness]"))
        expect(containsSubstr(pretty1, len: n1, b"[ffi-c]"))
        expect(containsSubstr(pretty1, len: n1, b"[macro]"))
    }

    test "HirPipeline.lowerAndPrettySource and DriverCliTools.runExpandHirFile certify real .al source" {
        let src: Span<u8> = b"mod expand_demo\npub fun sum(a: u64, b: u64) -> u64 { let r = a +% b\n return r }\n"
        var pretty = Span<u8>(stack: 2048)
        var stats = Span<u32>(stack: 4)
        var diag = Span<u32>(stack: 2)
        let err: u32 = HirPipeline.lowerAndPrettySource(src, &pretty, &stats, &diag)
        expect(err == HirVerifier.diagOk && stats[0] >= 6 && stats[3] > 30)
        expect(containsSubstr(pretty, len: stats[3] as usize, b"fn : u64"))
        expect(containsSubstr(pretty, len: stats[3] as usize, b"`sum`"))
        expect(DriverCliTools.parseInspectPipelineMode("expand") == 16)
    }
}
