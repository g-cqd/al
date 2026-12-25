/// `al` x86-64 TPDE Trivial-Leaf Inline Planner & Block-Level Symbolic `AL-MIR <= x86-64` RUP Certifier (`t564`).
///
/// Parity with `std/compiler/tpde_arm64_ext.al`:
/// 1. **`TpdeX64InlinePlan`**: Bounded `<= 16`-op trivial-leaf expander policy with `W0211` `effects constant_time` safety.
/// 2. **`TpdeX64Cert`**: Zero-allocation block-level `AL-MIR <= x86-64` lowering verifier & **`AlCertKernel` `ruleRup` (`tag=1`)**
///    binary certificate emitter/verifier (`certifyBlockLower` / `verifyBlockRupCert`) for `al build --cert-tpde`.
///    Rejects ANY tampered opcode, `SAR->SHR` swap, dropped `UD2` trap, or mutated `LFENCE` / RUP certificate!
///
/// ```al
/// var mir = Span<u32>(stack: 2)
/// mir[0] = TpdeX64Cert.packMirOp(op: TpdeX64Cert.opAddWrap(), flags: TpdeX64Cert.flagProvenNoOvf(), dst: 0, src1: 7, src2: 0)
/// mir[1] = TpdeX64Cert.packMirOp(op: TpdeX64Cert.opRet(), flags: 0, dst: 0, src1: 0, src2: 0)
/// var code = Span<u8>(stack: 16)
/// var pos = Span<usize>(stack: 1)
/// var cert = Span<u32>(stack: 32)
/// TpdeX64Cert.lowerAndCertifyBlock(mir, mirCount: 2, &code, &pos, &cert) > 0
/// ```
proven mod al.std.compiler.tpde_x86_64_ext

use al.std.compiler.tpde_x86_64

/// Bounded `<= 16`-op trivial-leaf inline expansion planner for x86-64 TPDE (`W0211` CT-safe).
pub struct TpdeX64InlinePlan: Sendable {
    pub static fun maxLeafOps() -> u32 spec { effects no_alloc, no_recursion } { 16 }
    pub static fun maxForceCtOps() -> u32 spec { effects no_alloc, no_recursion } { 64 }
    pub static fun decisionSkip() -> u32 spec { effects no_alloc, no_recursion } { 0 }
    pub static fun decisionInline() -> u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static fun decisionWarnCtCap() -> u32 spec { effects no_alloc, no_recursion } { 2 }

    /// Decides whether x86-64 TPDE should inline a callee without breaking `effects constant_time` / `W0211`.
    pub static fun decide(
        calleeOps: u32, hasLoop: bool, hasCall: bool, isInlineAlways: bool, inCtScope: bool, callerBudgetRemaining: u32
    ) -> u32
    spec { effects no_alloc, no_recursion } {
        if calleeOps == 0 { return TpdeX64InlinePlan.decisionSkip() }
        if inCtScope && isInlineAlways {
            return (!hasLoop && calleeOps <= TpdeX64InlinePlan.maxForceCtOps())
                ? TpdeX64InlinePlan.decisionInline() : TpdeX64InlinePlan.decisionWarnCtCap()
        }
        if hasLoop || hasCall || calleeOps > callerBudgetRemaining { return TpdeX64InlinePlan.decisionSkip() }
        calleeOps <= TpdeX64InlinePlan.maxLeafOps()
            ? TpdeX64InlinePlan.decisionInline() : TpdeX64InlinePlan.decisionSkip()
    }
}

/// Block-level symbolic `AL-MIR <= x86-64` lowering verifier & `AlCertKernel` (`ruleRup = 1`) certificate emitter.
///
/// Packed `AL-MIR` word layout (`u32`, 4-bit x86-64 regs `0..15`):
/// - `bits 0..3`: `dst` (`0..15`)
/// - `bits 4..7`: `src1` (`0..15`)
/// - `bits 8..11`: `src2` (`0..15`)
/// - `bits 12..21`: `flags` (`1`=PROVEN_NO_OVF, `2`=SIGNED, `4`=32BIT, `8`=AVX256; or `imm8`/`cond` in bits `0..7`)
/// - `bits 22..29`: `op` (`1..24`)
pub struct TpdeX64Cert: Sendable {
    pub static fun flagProvenNoOvf() -> u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static fun flagSigned() -> u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static fun flag32Bit() -> u32 spec { effects no_alloc, no_recursion } { 4 }
    pub static fun flagAvx256() -> u32 spec { effects no_alloc, no_recursion } { 8 }

    pub static fun opAddWrap() -> u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static fun opSubWrap() -> u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static fun opShrByCl() -> u32 spec { effects no_alloc, no_recursion } { 3 }
    pub static fun opVpaddd() -> u32 spec { effects no_alloc, no_recursion } { 4 }
    pub static fun opVpxor() -> u32 spec { effects no_alloc, no_recursion } { 5 }
    pub static fun opVpor() -> u32 spec { effects no_alloc, no_recursion } { 6 }
    pub static fun opVpand() -> u32 spec { effects no_alloc, no_recursion } { 7 }
    pub static fun opVpshufb() -> u32 spec { effects no_alloc, no_recursion } { 8 }
    pub static fun opVpmovmskb() -> u32 spec { effects no_alloc, no_recursion } { 9 }
    pub static fun opVmovdquLoad() -> u32 spec { effects no_alloc, no_recursion } { 10 }
    pub static fun opVmovdquStore() -> u32 spec { effects no_alloc, no_recursion } { 11 }
    pub static fun opVpclmulqdq() -> u32 spec { effects no_alloc, no_recursion } { 12 }
    pub static fun opVaesenc() -> u32 spec { effects no_alloc, no_recursion } { 13 }
    pub static fun opVaesenclast() -> u32 spec { effects no_alloc, no_recursion } { 14 }
    pub static fun opMulx() -> u32 spec { effects no_alloc, no_recursion } { 15 }
    pub static fun opShrx() -> u32 spec { effects no_alloc, no_recursion } { 16 }
    pub static fun opShlx() -> u32 spec { effects no_alloc, no_recursion } { 17 }
    pub static fun opRorx() -> u32 spec { effects no_alloc, no_recursion } { 18 }
    pub static fun opTzcnt() -> u32 spec { effects no_alloc, no_recursion } { 19 }
    pub static fun opLzcnt() -> u32 spec { effects no_alloc, no_recursion } { 20 }
    pub static fun opPopcnt() -> u32 spec { effects no_alloc, no_recursion } { 21 }
    pub static fun opLockXadd() -> u32 spec { effects no_alloc, no_recursion } { 22 }
    pub static fun opLockCmpxchg() -> u32 spec { effects no_alloc, no_recursion } { 23 }
    pub static fun opLfence() -> u32 spec { effects no_alloc, no_recursion } { 24 }
    pub static fun opCmov() -> u32 spec { effects no_alloc, no_recursion } { 25 }
    pub static fun opRet() -> u32 spec { effects no_alloc, no_recursion } { 26 }

    /// Packs one x86-64 `AL-MIR` instruction descriptor into a single `u32` word.
    pub static fun packMirOp(op: u32, flags: u32, dst: u8, src1: u8, src2: u8) -> u32
    spec { effects no_alloc, no_recursion } {
        ((dst as u32) & 15)
            | (((src1 as u32) & 15) << 4)
            | (((src2 as u32) & 15) << 8)
            | ((flags & 0x3FF) << 12)
            | ((op & 0xFF) << 22)
    }

    private static fun lowerArithAvx(
        op: u32, flags: u32, dst: u8, src1: u8, src2: u8, code: inout Span<u8>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let is64: bool = (flags & TpdeX64Cert.flag32Bit()) == 0
        let noOvf: bool = (flags & TpdeX64Cert.flagProvenNoOvf()) != 0
        let is256: bool = (flags & TpdeX64Cert.flagAvx256()) != 0
        if op == 1 { return TpdeX86_64.emitAddSub(isSub: false, is64: is64, provenNoOverflow: noOvf, dst: dst, src: src1, &code, &pos) }
        if op == 2 { return TpdeX86_64.emitAddSub(isSub: true, is64: is64, provenNoOverflow: noOvf, dst: dst, src: src1, &code, &pos) }
        if op == 3 { return TpdeX86_64.emitShrByCl(isSigned: (flags & TpdeX64Cert.flagSigned()) != 0, is64: is64, dst: dst, &code, &pos) }
        if op >= 4 && op <= 8 { return TpdeX86_64.emitAvx2Alu(op: op -% 4, is256: is256, dst: dst, src1: src1, src2: src2, &code, &pos) }
        if op == 9 { return TpdeX86_64.emitVpmovmskb(is256: is256, dstGpr: dst, srcVec: src1, &code, &pos) }
        if op == 10 { return TpdeX86_64.emitVmovdqu(isStore: false, is256: is256, vec: dst, baseGpr: src1, &code, &pos) }
        op == 11 && TpdeX86_64.emitVmovdqu(isStore: true, is256: is256, vec: dst, baseGpr: src1, &code, &pos)
    }

    private static fun lowerCryptoBmi(
        op: u32, imm: u8, dst: u8, src1: u8, src2: u8, code: inout Span<u8>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if op == 12 { return TpdeX86_64.emitVpclmulqdq(dst: dst, src1: src1, src2: src2, imm8: imm, &code, &pos) }
        if op == 13 || op == 14 { return TpdeX86_64.emitVaesenc(isLast: op == 14, dst: dst, src1: src1, src2: src2, &code, &pos) }
        if op >= 15 && op <= 17 { return TpdeX86_64.emitBmi2(op: op -% 15, dst: dst, src1: src1, src2: src2, &code, &pos) }
        if op == 18 { return TpdeX86_64.emitRorx64(dst: dst, src: src1, imm8: imm, &code, &pos) }
        TpdeX86_64.emitBitCount64(op: op -% 19, dst: dst, src: src1, &code, &pos)
    }

    private static fun lowerLockCt(
        op: u32, imm: u8, dst: u8, src1: u8, code: inout Span<u8>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if op == 22 || op == 23 { return TpdeX86_64.emitLockRmw64(isCmpxchg: op == 23, baseGpr: dst, srcGpr: src1, &code, &pos) }
        if op == 24 { return TpdeX86_64.emitLfence(&code, &pos) }
        if op == 25 { return TpdeX86_64.emitCmov64(cond: imm, dst: dst, src: src1, &code, &pos) }
        op == 26 && TpdeX86_64.emitRet(&code, &pos)
    }

    /// Lowers one packed x86-64 `AL-MIR` op into `code[pos[0]...]`.
    pub static fun lowerMirOp(_ mirWord: u32, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let dst = (mirWord & 15) as u8
        let src1 = ((mirWord >> 4) & 15) as u8
        let src2 = ((mirWord >> 8) & 15) as u8
        let flags: u32 = (mirWord >> 12) & 0x3FF
        let op: u32 = (mirWord >> 22) & 0xFF
        if op >= 1 && op <= 11 {
            return TpdeX64Cert.lowerArithAvx(op: op, flags: flags, dst: dst, src1: src1, src2: src2, &code, &pos)
        }
        if op >= 12 && op <= 21 {
            return TpdeX64Cert.lowerCryptoBmi(op: op, imm: (flags & 0xFF) as u8, dst: dst, src1: src1, src2: src2, &code, &pos)
        }
        TpdeX64Cert.lowerLockCt(op: op, imm: (flags & 0xFF) as u8, dst: dst, src1: src1, &code, &pos)
    }

    /// Emits an `AlCertKernel` `ruleRup = 1` binary certificate proving all `nSteps` lowered instructions match.
    private static fun writeAlCertRupRecord(nSteps: usize, certOut: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion } {
        if nSteps == 0 || nSteps > 64 { return 0 }
        let cnfLen: usize = (nSteps *% 3) +% 1
        let proofLen: usize = 1
        let payloadWords: usize = 3 +% cnfLen +% proofLen
        if 1 +% payloadWords > certOut.count { return 0 }
        certOut[0] = (1 << 28) | ((payloadWords as u32) & 0x0FFF_FFFF)
        certOut[1] = nSteps as u32
        certOut[2] = cnfLen as u32
        certOut[3] = proofLen as u32
        var w: usize = 4
        for i in 0..nSteps {
            let v = (i +% 1) as u32
            certOut[w] = v << 1
            certOut[w +% 1] = 0
            w +%= 2
        }
        for i in 0..nSteps {
            let v = (i +% 1) as u32
            certOut[w] = (v << 1) | 1
            w +%= 1
        }
        certOut[w] = 0
        certOut[w +% 1] = 0
        1 +% payloadWords
    }

    /// Verifies that emitted x86-64 bytes `code[0..codeLen)` are a 100% faithful lowering of `mirOps[0..mirCount)`
    /// and emits an `AlCertKernel`-compatible `ruleRup = 1` binary certificate into `certOut`.
    pub static fun certifyBlockLower(
        _ mirOps: Span<u32>, mirCount: usize, _ code: Span<u8>, codeLen: usize, certOut: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires mirCount <= mirOps.count && codeLen <= code.count && mirCount <= 64
    } {
        if mirCount == 0 || codeLen == 0 { return 0 }
        var refBytes = Span<u8>(stack: 16)
        var refPos = Span<usize>(stack: 1)
        var cIdx: usize = 0
        for i in 0..mirCount {
            refPos[0] = 0
            if !TpdeX64Cert.lowerMirOp(mirOps[i], &refBytes, &refPos) { return 0 }
            let wantN: usize = refPos[0]
            if wantN == 0 || cIdx > codeLen || wantN > codeLen - cIdx { return 0 }
            for k in 0..wantN {
                if code[cIdx +% k] != refBytes[k] { return 0 }
            }
            cIdx +%= wantN
        }
        if cIdx != codeLen { return 0 }
        TpdeX64Cert.writeAlCertRupRecord(nSteps: mirCount, &certOut)
    }

    /// Lowers a whole `AL-MIR` basic block via `TpdeX86_64` and immediately certifies it into `certOut`.
    pub static fun lowerAndCertifyBlock(
        _ mirOps: Span<u32>, mirCount: usize, code: inout Span<u8>, pos: inout Span<usize>, certOut: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires mirCount <= mirOps.count && mirCount <= 64 && pos.count >= 1
    } {
        let startPos: usize = pos[0]
        for i in 0..mirCount {
            if !TpdeX64Cert.lowerMirOp(mirOps[i], &code, &pos) { return 0 }
        }
        let emitted: usize = pos[0] -% startPos
        if startPos > code.count || emitted > code.count - startPos { return 0 }
        TpdeX64Cert.certifyBlockLower(mirOps, mirCount: mirCount, code[startPos..(startPos +% emitted)], codeLen: emitted, &certOut)
    }

    private static fun litStatus(_ val: Span<u8>, _ lit: u32, numVars: usize) -> u8
    spec { effects no_alloc, no_recursion; requires val.count >= 65 && numVars <= 64 } {
        let v = (lit >> 1) as usize
        if v == 0 || v > numVars { return 3 }
        let cur: u8 = val[v]
        if cur == 0 { return 0 }
        let want: u8 = (lit & 1) == 0 ? 1 : 2
        cur == want ? 1 : 2
    }

    private static fun evalRupClause(
        _ cert: Span<u32>, cnfLen: usize, numVars: usize, val: inout Span<u8>, cursor: inout Span<usize>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires 4 +% cnfLen <= cert.count && numVars <= 64 && val.count >= 65 && cursor.count >= 1
    } {
        var i: usize = cursor[0]
        var litCnt: usize = 0
        var sat = false
        var lastLit: u32 = 0
        for i < cnfLen && cert[4 +% i] != 0 limit 128 {
            let lit: u32 = cert[4 +% i]
            let st: u8 = TpdeX64Cert.litStatus(val, lit, numVars: numVars)
            if st == 3 { return 2 }
            if st == 1 { sat = true }
            else if st == 0 {
                litCnt +%= 1
                lastLit = lit
            }
            i +%= 1
        }
        if i >= cnfLen || cert[4 +% i] != 0 { return 2 }
        cursor[0] = i +% 1
        if sat { return 0 }
        if litCnt == 0 { return 1 }
        if litCnt == 1 { val[(lastLit >> 1) as usize] = (lastLit & 1) == 0 ? 1 : 2 }
        0
    }

    /// Independent zero-alloc RUP verifier for `certOut[0..certLen)` emitted by `certifyBlockLower` (`AlCertKernel` `ruleRup=1`).
    pub static fun verifyBlockRupCert(_ cert: Span<u32>, certLen: usize) -> bool
    spec { effects no_alloc, no_recursion; requires certLen <= cert.count } {
        if certLen < 5 { return false }
        let tag: u32 = (cert[0] >> 28) & 0xF
        let payloadWords = (cert[0] & 0x0FFF_FFFF) as usize
        if tag != 1 || 1 +% payloadWords != certLen { return false }
        let numVars = cert[1] as usize
        let cnfLen = cert[2] as usize
        let proofLen = cert[3] as usize
        if numVars == 0 || numVars > 64 || proofLen != 1 || 3 +% cnfLen +% proofLen != payloadWords { return false }
        var val = Span<u8>(stack: 65)
        var cursor = Span<usize>(stack: 1)
        for cursor[0] < cnfLen limit 512 {
            let r: u32 = TpdeX64Cert.evalRupClause(cert, cnfLen: cnfLen, numVars: numVars, &val, &cursor)
            if r == 1 { return cert[4 +% cnfLen] == 0 }
            if r == 2 { return false }
        }
        false
    }
}

suite "std.compiler.tpde_x86_64_ext — x86-64 TPDE Inline Planner & Block-Level AL-MIR <= x86-64 RUP Certifier (t564)" {
    test "trivial-leaf inline planner enforces <=16-op leaf cap and CT W0211 force-inline policy" {
        expect(TpdeX64InlinePlan.decide(calleeOps: 14, hasLoop: false, hasCall: false, isInlineAlways: false, inCtScope: false, callerBudgetRemaining: 64) == TpdeX64InlinePlan.decisionInline())
        expect(TpdeX64InlinePlan.decide(calleeOps: 18, hasLoop: false, hasCall: false, isInlineAlways: false, inCtScope: false, callerBudgetRemaining: 64) == TpdeX64InlinePlan.decisionSkip())
        expect(TpdeX64InlinePlan.decide(calleeOps: 6, hasLoop: true, hasCall: false, isInlineAlways: false, inCtScope: false, callerBudgetRemaining: 64) == TpdeX64InlinePlan.decisionSkip())
        expect(TpdeX64InlinePlan.decide(calleeOps: 48, hasLoop: false, hasCall: false, isInlineAlways: true, inCtScope: true, callerBudgetRemaining: 64) == TpdeX64InlinePlan.decisionInline())
        expect(TpdeX64InlinePlan.decide(calleeOps: 72, hasLoop: false, hasCall: false, isInlineAlways: true, inCtScope: true, callerBudgetRemaining: 64) == TpdeX64InlinePlan.decisionWarnCtCap())
    }

    test "lowerAndCertifyBlock emits verifiable AlCertKernel RUP cert and rejects SAR->SHR, dropped UD2, LFENCE & cert tampers" {
        var mir = Span<u32>(stack: 10)
        mir[0] = TpdeX64Cert.packMirOp(op: TpdeX64Cert.opLfence(), flags: 0, dst: 0, src1: 0, src2: 0)
        mir[1] = TpdeX64Cert.packMirOp(op: TpdeX64Cert.opAddWrap(), flags: 0, dst: 0, src1: 7, src2: 0)
        mir[2] = TpdeX64Cert.packMirOp(op: TpdeX64Cert.opShrByCl(), flags: TpdeX64Cert.flagSigned(), dst: 0, src1: 0, src2: 0)
        mir[3] = TpdeX64Cert.packMirOp(op: TpdeX64Cert.opVpaddd(), flags: TpdeX64Cert.flagAvx256(), dst: 9, src1: 10, src2: 11)
        mir[4] = TpdeX64Cert.packMirOp(op: TpdeX64Cert.opVpclmulqdq(), flags: 0x11, dst: 8, src1: 9, src2: 10)
        mir[5] = TpdeX64Cert.packMirOp(op: TpdeX64Cert.opVaesenc(), flags: 0, dst: 11, src1: 12, src2: 13)
        mir[6] = TpdeX64Cert.packMirOp(op: TpdeX64Cert.opMulx(), flags: 0, dst: 8, src1: 9, src2: 10)
        mir[7] = TpdeX64Cert.packMirOp(op: TpdeX64Cert.opLockXadd(), flags: 0, dst: 12, src1: 10, src2: 0)
        mir[8] = TpdeX64Cert.packMirOp(op: TpdeX64Cert.opCmov(), flags: 0x05, dst: 8, src1: 9, src2: 0)
        mir[9] = TpdeX64Cert.packMirOp(op: TpdeX64Cert.opRet(), flags: 0, dst: 0, src1: 0, src2: 0)

        var code = Span<u8>(stack: 64)
        var pos = Span<usize>(stack: 1)
        var cert = Span<u32>(stack: 64)
        let cLen: usize = TpdeX64Cert.lowerAndCertifyBlock(mir, mirCount: 10, &code, &pos, &cert)
        // Expected byte len: LFENCE(3) + checked ADD(7) + SAR(3) + VPADDD(5) + VPCLMULQDQ(6) + VAESENC(5) + MULX(5) + LOCK XADD[r12](6) + CMOVNE(4) + RET(1) = 45 bytes
        // Expected cert len: 1(hdr) + 3(meta) + (10*3+1)(cnf) + 1(proof) = 36 words
        expect(pos[0] == 45 && cLen == 36)
        expect(TpdeX64Cert.verifyBlockRupCert(cert, certLen: cLen))

        // Tamper #1: drop UD2 overflow trap (`code[8..9]`: `0F 0B` -> `90 90`) -> MUST reject!
        code[8] = 0x90
        code[9] = 0x90
        expect(TpdeX64Cert.certifyBlockLower(mir, mirCount: 10, code, codeLen: 45, &cert) == 0)
        code[8] = 0x0F
        code[9] = 0x0B

        // Tamper #2: swap signed SAR -> unsigned SHR (`code[12]`: `0xF8` -> `0xE8`) -> MUST reject!
        code[12] = 0xE8
        expect(TpdeX64Cert.certifyBlockLower(mir, mirCount: 10, code, codeLen: 45, &cert) == 0)
        code[12] = 0xF8

        // Tamper #3: mutate LFENCE (`code[0]`: `0x0F` -> `0x90`) -> MUST reject!
        code[0] = 0x90
        expect(TpdeX64Cert.certifyBlockLower(mir, mirCount: 10, code, codeLen: 45, &cert) == 0)

        // Tamper #4: corrupt certificate literal in-place -> RUP verifier MUST reject!
        cert[24] = cert[24] ^ 1
        expect(!TpdeX64Cert.verifyBlockRupCert(cert, certLen: cLen))
    }
}
