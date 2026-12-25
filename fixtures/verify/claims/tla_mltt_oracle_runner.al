/// Multi-Oracle Runner for 10 GiB Streaming LRAT/RAT, TLA+ TLC Liveness Differential, & MLTT Kernel Audit.
///
/// Stdin protocol:
///   Mode 1 (`stream`): line 1 = `stream`, line 2 = `<cnfPath>`, line 3 = `<lratPath>`, optional line 4 = `<maxBytes>`.
///   Mode 2 (`liveness`): line 1 = `liveness`, line 2 = `<N> <E> <useWf> <useSf>`,
///                        line 3 = `rowPtr`, line 4 = `colIdx`, line 5 = `initMask`, line 6 = `goodMask`,
///                        line 7 = `wfEnabled`, line 8 = `wfTakenEdge`, line 9 = `sfEnabled`, line 10 = `sfTakenEdge`.
///   Mode 3 (`mltt`): line 1 = `mltt` -> runs exhaustive 16-case adversarial MLTT dependent-type soundness audit.
mod fixtures.verify.claims.tla_mltt_oracle_runner

use al.std.formal.kernel
use al.std.formal.kernel_term
use al.std.formal.liveness
use al.std.formal.lrat_stream
use al.std.io.stdio

private fun readStdinAll(buf: inout Span<u8>) -> usize {
    var total: usize = 0
    var chunk = Span<u8>(stack: 16_384)
    for total < buf.count limit 262_144 {
        let rem: usize = buf.count -% total
        let want: usize = rem < 16_384 ? rem : 16_384
        let got: i64 = FDStream.readSome(fd: 0, &chunk, maxLen: want)
        if got <= 0 {
            break
        }
        let gn = got as usize
        for i in 0..gn {
            buf[total +% i] = chunk[i]
        }
        total +%= gn
    }
    total
}

private fun findNl(_ buf: Span<u8>, from pos: usize, end: usize) -> usize {
    var p: usize = pos
    for p < end && buf[p] != '\n' {
        p +%= 1
    }
    p
}

private fun parseU64Dec(_ buf: Span<u8>, start: usize, end: usize, outVal: inout Span<u64>) -> usize {
    var acc: u64 = 0
    var i: usize = start
    for _ in 0..20 {
        if i >= end || buf[i] < '0' || buf[i] > '9' {
            break
        }
        acc = (acc *% 10) +% ((buf[i] -% '0') as u64)
        i +%= 1
    }
    outVal[0] = acc
    i
}

private fun parseU32List(_ buf: Span<u8>, start: usize, end: usize, out: inout Span<u32>) -> usize {
    var count: usize = 0
    var i: usize = start
    var tmp = Span<u64>(stack: 1)
    for i < end && count < out.count {
        let b: u8 = buf[i]
        if b >= '0' && b <= '9' {
            i = parseU64Dec(buf, start: i, end: end, &tmp)
            out[count] = tmp[0] as u32
            count +%= 1
        } else {
            i +%= 1
        }
    }
    count
}

private fun parseU8List(_ buf: Span<u8>, start: usize, end: usize, out: inout Span<u8>) -> usize {
    var count: usize = 0
    var i: usize = start
    var tmp = Span<u64>(stack: 1)
    for i < end && count < out.count {
        let b: u8 = buf[i]
        if b >= '0' && b <= '9' {
            i = parseU64Dec(buf, start: i, end: end, &tmp)
            out[count] = tmp[0] as u8
            count +%= 1
        } else {
            i +%= 1
        }
    }
    count
}

private fun parseArgU64(_ s: Str) -> u64 {
    var acc: u64 = 0
    for i in 0..20 {
        let b: u8 = unsafe { UnsafeRawBuffer.stringByte(s, at: i as u64) }
        if b < '0' || b > '9' {
            break
        }
        acc = (acc *% 10) +% ((b -% '0') as u64)
    }
    acc
}

private fun runStreamCliArgs(argc: i32, _ argv: Str) -> i32 {
    let cnfPath: Str = unsafe { UnsafeRawBuffer.argvAt(argv, 1) }
    let lratPath: Str = unsafe { UnsafeRawBuffer.argvAt(argv, 2) }
    var maxBytes: u64 = 10_737_418_240
    if argc >= 4 {
        let cap: u64 = parseArgU64(unsafe { UnsafeRawBuffer.argvAt(argv, 3) })
        if cap > 0 {
            maxBytes = cap
        }
    }
    let ok: bool = LratStreamChecker.verifyFiles(cnfPath: cnfPath, lratPath: lratPath, maxBytes: maxBytes)
    IO.println(ok ? "VERIFIED" : "REJECTED")
    ok ? 0 : 1
}

private fun runLivenessMode(_ raw: Span<u8>, p2: usize, total: usize) -> i32 {
    var lines = Span<usize>(stack: 20)
    var cur: usize = p2
    for idx in 0..9 {
        let nl: usize = findNl(raw, from: cur, end: total)
        lines[idx *% 2] = cur
        lines[idx *% 2 +% 1] = nl
        cur = nl < total ? (nl +% 1) : total
    }
    var hdr = Span<u32>(stack: 4)
    let _hn: usize = parseU32List(raw, start: lines[0], end: lines[1], &hdr)
    let n = hdr[0] as usize
    let e = hdr[1] as usize
    let useWf: bool = hdr[2] != 0
    let useSf: bool = hdr[3] != 0
    var rowPtr = Span<u32>(capacity: n +% 4)
    var colIdx = Span<u32>(capacity: e +% 4)
    var initM = Span<u8>(capacity: n +% 4)
    var goodM = Span<u8>(capacity: n +% 4)
    var wfEn = Span<u8>(capacity: n +% 4)
    var wfTk = Span<u8>(capacity: e +% 4)
    var sfEn = Span<u8>(capacity: n +% 4)
    var sfTk = Span<u8>(capacity: e +% 4)
    let _r1: usize = parseU32List(raw, start: lines[2], end: lines[3], &rowPtr)
    let _r2: usize = parseU32List(raw, start: lines[4], end: lines[5], &colIdx)
    let _r3: usize = parseU8List(raw, start: lines[6], end: lines[7], &initM)
    let _r4: usize = parseU8List(raw, start: lines[8], end: lines[9], &goodM)
    let _r5: usize = parseU8List(raw, start: lines[10], end: lines[11], &wfEn)
    let _r6: usize = parseU8List(raw, start: lines[12], end: lines[13], &wfTk)
    let _r7: usize = parseU8List(raw, start: lines[14], end: lines[15], &sfEn)
    let _r8: usize = parseU8List(raw, start: lines[16], end: lines[17], &sfTk)
    var wit: Span<u32> = [0]
    let res: u32 = LivenessChecker.checkFairRecurrence(
        stateCount: n, rowPtr, colIdx, initM, goodM,
        useWf: useWf, wfEn, wfTk, useSf: useSf, sfEn, sfTk, &wit
    )
    if res == 0 {
        IO.println("LIVE")
        return 0
    }
    if res == 1 {
        IO.println("COUNTEREXAMPLE")
        return 0
    }
    IO.println("ERROR")
    1
}

private fun incIf(_ ok: bool) -> u32 {
    ok ? 1 : 0
}

private fun runMlttTypeAudit(nodes: inout Span<u32>, meta: inout Span<u32>, ctx: inout Span<u32>) -> u32 {
    var pass: u32 = 0
    let prop: u32 = MlttKernel.mkSort(0, &nodes, &meta)
    let t1: u32 = MlttKernel.mkSort(1, &nodes, &meta)
    let t2: u32 = MlttKernel.mkSort(2, &nodes, &meta)
    let natTy: u32 = MlttKernel.mkNode(tag: TermTag.natTy(), a: 0, b: 0, c: 0, &nodes, &meta)
    let one: u32 = MlttKernel.mkNatLit(1, &nodes, &meta)
    pass +%= incIf(MlttKernel.check(term: prop, expectedTy: t1, &ctx, ctxLen: 0, &nodes, &meta))
    pass +%= incIf(MlttKernel.check(term: t1, expectedTy: t2, &ctx, ctxLen: 0, &nodes, &meta))
    pass +%= incIf(!MlttKernel.check(term: t1, expectedTy: t1, &ctx, ctxLen: 0, &nodes, &meta))
    let s64: u32 = MlttKernel.mkSort(64, &nodes, &meta)
    pass +%= incIf(MlttKernel.infer(s64, &ctx, ctxLen: 0, depth: 0, &nodes, &meta) == TermTag.invalid())
    let v0: u32 = MlttKernel.mkVar(0, &nodes, &meta)
    let v1: u32 = MlttKernel.mkVar(1, &nodes, &meta)
    let polyId: u32 = MlttKernel.mkLam(dom: t1, body: MlttKernel.mkLam(dom: v0, body: v0, &nodes, &meta), &nodes, &meta)
    let polyIdTy: u32 = MlttKernel.mkPi(dom: t1, cod: MlttKernel.mkPi(dom: v0, cod: v1, &nodes, &meta), &nodes, &meta)
    pass +%= incIf(MlttKernel.check(term: polyId, expectedTy: polyIdTy, &ctx, ctxLen: 0, &nodes, &meta))
    let idOne: u32 = MlttKernel.mkApp(
        fnNode: MlttKernel.mkApp(fnNode: polyId, arg: natTy, &nodes, &meta), arg: one, &nodes, &meta
    )
    let eqId: u32 = MlttKernel.mkEq(ty: natTy, lhs: idOne, rhs: one, &nodes, &meta)
    let reflOne: u32 = MlttKernel.mkRefl(ty: natTy, val: one, &nodes, &meta)
    pass +%= incIf(MlttKernel.check(term: reflOne, expectedTy: eqId, &ctx, ctxLen: 0, &nodes, &meta))
    pass
}

private fun runMlttSoundnessAudit(nodes: inout Span<u32>, meta: inout Span<u32>, ctx: inout Span<u32>) -> u32 {
    var pass: u32 = 0
    let natTy: u32 = MlttKernel.mkNode(tag: TermTag.natTy(), a: 0, b: 0, c: 0, &nodes, &meta)
    let boolTy: u32 = MlttKernel.mkNode(tag: TermTag.boolTy(), a: 0, b: 0, c: 0, &nodes, &meta)
    let zero: u32 = MlttKernel.mkNatLit(0, &nodes, &meta)
    let one: u32 = MlttKernel.mkNatLit(1, &nodes, &meta)
    let v0: u32 = MlttKernel.mkVar(0, &nodes, &meta)
    let natId: u32 = MlttKernel.mkLam(dom: natTy, body: v0, &nodes, &meta)
    let bTrue: u32 = MlttKernel.mkNode(tag: TermTag.boolTrue(), a: 0, b: 0, c: 0, &nodes, &meta)
    let badApp: u32 = MlttKernel.mkApp(fnNode: natId, arg: bTrue, &nodes, &meta)
    pass +%= incIf(MlttKernel.infer(badApp, &ctx, ctxLen: 0, depth: 0, &nodes, &meta) == TermTag.invalid())
    let eq01: u32 = MlttKernel.mkEq(ty: natTy, lhs: zero, rhs: one, &nodes, &meta)
    let reflZ: u32 = MlttKernel.mkRefl(ty: natTy, val: zero, &nodes, &meta)
    pass +%= incIf(!MlttKernel.check(term: reflZ, expectedTy: eq01, &ctx, ctxLen: 0, &nodes, &meta))
    pass +%= incIf(!MlttKernel.check(term: zero, expectedTy: zero, &ctx, ctxLen: 0, &nodes, &meta))
    pass +%= incIf(MlttKernel.infer(v0, &ctx, ctxLen: 0, depth: 0, &nodes, &meta) == TermTag.invalid())
    let forgedNode: u32 = MlttKernel.mkNode(tag: TermTag.lratProof(), a: eq01, b: 0, c: 0, &nodes, &meta)
    pass +%= incIf(forgedNode == TermTag.invalid())
    let badStep: u32 = MlttKernel.mkLam(
        dom: natTy, body: MlttKernel.mkLam(dom: boolTy, body: bTrue, &nodes, &meta), &nodes, &meta
    )
    let badRec: u32 = MlttKernel.mkNatRec(motive: zero, base: bTrue, step: badStep, target: one, &nodes, &meta)
    pass +%= incIf(MlttKernel.infer(badRec, &ctx, ctxLen: 0, depth: 0, &nodes, &meta) == TermTag.invalid())
    pass
}

private fun runMlttAuditMode() -> i32 {
    var nodes = Span<u32>(capacity: 32_768)
    var meta: Span<u32> = [0, 0]
    var ctx = Span<u32>(stack: 64)
    MlttKernel.initArena(maxNodes: 8192, &meta)
    var pass: u32 = runMlttTypeAudit(&nodes, &meta, &ctx) +% runMlttSoundnessAudit(&nodes, &meta, &ctx)
    let prop: u32 = MlttKernel.mkSort(0, &nodes, &meta)
    let v0: u32 = MlttKernel.mkVar(0, &nodes, &meta)
    let v1: u32 = MlttKernel.mkVar(1, &nodes, &meta)
    let impProp: u32 = MlttKernel.mkPi(dom: prop, cod: MlttKernel.mkPi(dom: v0, cod: v1, &nodes, &meta), &nodes, &meta)
    pass +%= incIf(MlttKernel.check(term: impProp, expectedTy: prop, &ctx, ctxLen: 0, &nodes, &meta))
    var cnf: Span<u32> = [2, 0, 3, 0, 0, 0]
    var offs: Span<u32> = [0, 0, 0, 0]
    let validLrat: Span<u32> = [3, 0, 1, 2, 0]
    let zero: u32 = MlttKernel.mkNatLit(0, &nodes, &meta)
    let badRefl: u32 = MlttKernel.reflectLrat(
        propTy: zero, &cnf, origCnfLen: 4, &offs, validLrat, proofLen: 5, numVars: 1, &nodes, &meta
    )
    pass +%= incIf(badRefl == TermTag.invalid())
    let natTy: u32 = MlttKernel.mkNode(tag: TermTag.natTy(), a: 0, b: 0, c: 0, &nodes, &meta)
    let eq00: u32 = MlttKernel.mkEq(ty: natTy, lhs: zero, rhs: zero, &nodes, &meta)
    var cnf2: Span<u32> = [2, 0, 3, 0, 0, 0]
    var offs2: Span<u32> = [0, 0, 0, 0]
    let goodRefl: u32 = MlttKernel.reflectLrat(
        propTy: eq00, &cnf2, origCnfLen: 4, &offs2, validLrat, proofLen: 5, numVars: 1, &nodes, &meta
    )
    let goodOk: bool = goodRefl != TermTag.invalid()
        && MlttKernel.check(term: goodRefl, expectedTy: eq00, &ctx, ctxLen: 0, &nodes, &meta)
    pass +%= incIf(goodOk)
    var cnf3: Span<u32> = [2, 0, 3, 0, 0, 0]
    var offs3: Span<u32> = [0, 0, 0, 0]
    let badLrat: Span<u32> = [3, 0, 1, 0]
    let rejLrat: u32 = MlttKernel.reflectLrat(
        propTy: eq00, &cnf3, origCnfLen: 4, &offs3, badLrat, proofLen: 4, numVars: 1, &nodes, &meta
    )
    pass +%= incIf(rejLrat == TermTag.invalid())
    if pass == 16 {
        IO.println("MLTT_PASS_16")
        return 0
    }
    IO.println("MLTT_FAIL")
    1
}

/// Entry point: CLI `<cnf> <lrat> [maxBytes]` for 10 GiB streaming LRAT/RAT, or stdin `liveness` / `mltt`.
pub fun main(_ argc: i32, _ argv: Str) -> i32 {
    if argc >= 3 {
        return runStreamCliArgs(argc: argc, argv)
    }
    var raw = Span<u8>(capacity: 4_194_304)
    let total: usize = readStdinAll(&raw)
    if total < 4 {
        return 2
    }
    let nl1: usize = findNl(raw, from: 0, end: total)
    let p2: usize = nl1 < total ? (nl1 +% 1) : total
    if nl1 == 8 && raw[0] == 'l' {
        return runLivenessMode(raw, p2: p2, total: total)
    }
    if nl1 == 4 && raw[0] == 'm' {
        return runMlttAuditMode()
    }
    2
}
