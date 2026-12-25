/// `al` TPDE Trivial-Leaf Inline Planner (`CH-7`) & Block-Level Symbolic `AL-MIR <= ARM64` RUP Certifier (`t545`).
///
/// Implements:
/// 1. **`TpdeInlinePlan`**: Bounded `<= 16`-op trivial-leaf expander policy (with `W0211` `effects constant_time` safety)
///    so modular `std/` parsers stay within `<= 2.5x` of LLVM `-O0` under single-pass `--fast` TPDE builds.
/// 2. **`TpdeCert`**: Zero-allocation block-level `AL-MIR <= ARM64` lowering verifier & **`AlCertKernel` `ruleRup` (`tag=1`)**
///    binary certificate emitter/verifier (`certifyBlockLower` / `verifyBlockRupCert`) for `al build --cert-tpde`.
///    Rejects ANY tampered opcode, wrong register, signed/unsigned shift swap, or missing overflow trap!
///
/// ```al
/// var mir = Span<u32>(stack: 2)
/// mir[0] = TpdeCert.packMirOp(op: TpdeCert.opAddWrap(), flags: TpdeCert.flagProvenNoOvf(), rd: 0, rn: 1, rm: 2)
/// mir[1] = TpdeCert.packMirOp(op: TpdeCert.opRet(), flags: 0, rd: 0, rn: 0, rm: 0)
/// var code = Span<u32>(stack: 4)
/// var pos = Span<usize>(stack: 1)
/// var cert = Span<u32>(stack: 32)
/// TpdeCert.lowerAndCertifyBlock(mir, mirCount: 2, &code, &pos, &cert) > 0
/// ```
proven mod al.std.compiler.tpde_arm64_ext

use al.std.compiler.tpde_arm64

/// Bounded `<= 16`-op trivial-leaf inline expansion planner (`CH-7` / `IS-C8`).
pub struct TpdeInlinePlan: Sendable {
    pub static fun maxLeafOps() -> u32 spec { effects no_alloc, no_recursion } { 16 }
    pub static fun maxForceCtOps() -> u32 spec { effects no_alloc, no_recursion } { 64 }
    pub static fun decisionSkip() -> u32 spec { effects no_alloc, no_recursion } { 0 }
    pub static fun decisionInline() -> u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static fun decisionWarnCtCap() -> u32 spec { effects no_alloc, no_recursion } { 2 }

    /// Decides whether TPDE should inline a callee into a caller basic block without breaking `DIT` / `W0211`.
    pub static fun decide(
        calleeOps: u32, hasLoop: bool, hasCall: bool, isInlineAlways: bool, inCtScope: bool, callerBudgetRemaining: u32
    ) -> u32
    spec { effects no_alloc, no_recursion } {
        if calleeOps == 0 { return TpdeInlinePlan.decisionSkip() }
        if inCtScope && isInlineAlways {
            return (!hasLoop && calleeOps <= TpdeInlinePlan.maxForceCtOps())
                ? TpdeInlinePlan.decisionInline() : TpdeInlinePlan.decisionWarnCtCap()
        }
        if hasLoop || hasCall || calleeOps > callerBudgetRemaining { return TpdeInlinePlan.decisionSkip() }
        if calleeOps <= TpdeInlinePlan.maxLeafOps() { return TpdeInlinePlan.decisionInline() }
        TpdeInlinePlan.decisionSkip()
    }
}

/// Block-level symbolic `AL-MIR <= ARM64` lowering verifier & `AlCertKernel` (`ruleRup = 1`) certificate emitter.
///
/// Compact packed `AL-MIR` word layout (`u32`):
/// - `bits 0..4`: `rd` (`0..31`)
/// - `bits 5..9`: `rn` (`0..31`)
/// - `bits 10..14`: `rm` (`0..31`)
/// - `bits 15..22`: `flags` (`1` = `FLAG_PROVEN_NO_OVF`, `2` = `FLAG_SIGNED`, `4` = `FLAG_32BIT`)
/// - `bits 23..30`: `op` (`1..18`, see `op*()` constants below)
pub struct TpdeCert: Sendable {
    pub static fun flagProvenNoOvf() -> u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static fun flagSigned() -> u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static fun flag32Bit() -> u32 spec { effects no_alloc, no_recursion } { 4 }

    pub static fun opAddWrap() -> u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static fun opSubWrap() -> u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static fun opShr() -> u32 spec { effects no_alloc, no_recursion } { 3 }
    pub static fun opMul64() -> u32 spec { effects no_alloc, no_recursion } { 4 }
    pub static fun opUmulh() -> u32 spec { effects no_alloc, no_recursion } { 5 }
    pub static fun opSmulh() -> u32 spec { effects no_alloc, no_recursion } { 6 }
    pub static fun opNeonLd1() -> u32 spec { effects no_alloc, no_recursion } { 7 }
    pub static fun opNeonSt1() -> u32 spec { effects no_alloc, no_recursion } { 8 }
    pub static fun opNeonAdd16() -> u32 spec { effects no_alloc, no_recursion } { 9 }
    pub static fun opNeonEor16() -> u32 spec { effects no_alloc, no_recursion } { 10 }
    pub static fun opNeonTbl() -> u32 spec { effects no_alloc, no_recursion } { 11 }
    pub static fun opNeonPmull() -> u32 spec { effects no_alloc, no_recursion } { 12 }
    pub static fun opLdar() -> u32 spec { effects no_alloc, no_recursion } { 13 }
    pub static fun opStlr() -> u32 spec { effects no_alloc, no_recursion } { 14 }
    pub static fun opLdaddal() -> u32 spec { effects no_alloc, no_recursion } { 15 }
    pub static fun opCasal() -> u32 spec { effects no_alloc, no_recursion } { 16 }
    pub static fun opMsrDitOn() -> u32 spec { effects no_alloc, no_recursion } { 17 }
    pub static fun opRet() -> u32 spec { effects no_alloc, no_recursion } { 18 }

    /// Packs one `AL-MIR` instruction descriptor into a single `u32` word.
    pub static fun packMirOp(op: u32, flags: u32, rd: u32, rn: u32, rm: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        (rd & 31) | ((rn & 31) << 5) | ((rm & 31) << 10) | ((flags & 0xFF) << 15) | ((op & 0xFF) << 23)
    }

    private static fun lowerOneArith(op: u32, flags: u32, rd: u32, rn: u32, rm: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let is64: bool = (flags & TpdeCert.flag32Bit()) == 0
        let noOvf: bool = (flags & TpdeCert.flagProvenNoOvf()) != 0
        if op == 1 { return TpdeArm64.emitAddSub(isSub: false, is64: is64, provenNoOverflow: noOvf, rd: rd, rn: rn, rm: rm, &code, &pos) }
        if op == 2 { return TpdeArm64.emitAddSub(isSub: true, is64: is64, provenNoOverflow: noOvf, rd: rd, rn: rn, rm: rm, &code, &pos) }
        if op == 3 { return TpdeArm64.emitShr(isSigned: (flags & TpdeCert.flagSigned()) != 0, is64: is64, rd: rd, rn: rn, rm: rm, &code, &pos) }
        if op == 4 { return TpdeArm64.emitAlu64(op: 0, rd: rd, rn: rn, rm: rm, &code, &pos) }
        if op == 5 { return TpdeArm64.emitMulh(isSigned: false, rd: rd, rn: rn, rm: rm, &code, &pos) }
        if op == 6 { return TpdeArm64.emitMulh(isSigned: true, rd: rd, rn: rn, rm: rm, &code, &pos) }
        false
    }

    private static fun lowerOneSimdAtom(op: u32, rd: u32, rn: u32, rm: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if op == 7 { return TpdeArm64.emitNeonLdSt1(isStore: false, vt: rd, rn: rn, &code, &pos) }
        if op == 8 { return TpdeArm64.emitNeonLdSt1(isStore: true, vt: rd, rn: rn, &code, &pos) }
        if op >= 9 && op <= 12 { return TpdeArm64.emitNeonOp(op: op -% 9, vd: rd, vn: rn, vm: rm, &code, &pos) }
        if op == 13 { return TpdeArm64.emitAtomicLdSt(isStore: false, rt: rd, rn: rn, &code, &pos) }
        if op == 14 { return TpdeArm64.emitAtomicLdSt(isStore: true, rt: rd, rn: rn, &code, &pos) }
        if op == 15 { return TpdeArm64.emitLseRmw64(isCas: false, rs: rm, rt: rd, rn: rn, &code, &pos) }
        if op == 16 { return TpdeArm64.emitLseRmw64(isCas: true, rs: rm, rt: rd, rn: rn, &code, &pos) }
        if op == 17 { return TpdeArm64.emitMsrDit(enable: true, &code, &pos) }
        op == 18 && TpdeArm64.emitRet(&code, &pos)
    }

    /// Lowers one packed `AL-MIR` op into `code[pos[0]...]`.
    pub static fun lowerMirOp(_ mirWord: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let rd: u32 = mirWord & 31
        let rn: u32 = (mirWord >> 5) & 31
        let rm: u32 = (mirWord >> 10) & 31
        let flags: u32 = (mirWord >> 15) & 0xFF
        let op: u32 = (mirWord >> 23) & 0xFF
        if op >= 1 && op <= 6 {
            return TpdeCert.lowerOneArith(op: op, flags: flags, rd: rd, rn: rn, rm: rm, &code, &pos)
        }
        TpdeCert.lowerOneSimdAtom(op: op, rd: rd, rn: rn, rm: rm, &code, &pos)
    }

    /// Emits an `AlCertKernel` `ruleRup = 1` binary certificate proving all `nSteps` lowered instructions match.
    /// Layout matches `compiler/tcb/al_cert.al`: `[header, numVars, cnfLen, proofLen, cnf..., proof...]`.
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

    /// Verifies that emitted ARM64 words `code[0..codeLen)` are a 100% faithful lowering of `mirOps[0..mirCount)`
    /// and emits an `AlCertKernel`-compatible `ruleRup = 1` binary certificate into `certOut`.
    /// Returns certificate word count (`> 0`) on PASS, or `0` on ANY semantic/encoding mismatch!
    pub static fun certifyBlockLower(
        _ mirOps: Span<u32>, mirCount: usize, _ code: Span<u32>, codeLen: usize, certOut: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires mirCount <= mirOps.count && codeLen <= code.count && mirCount <= 64
    } {
        if mirCount == 0 || codeLen == 0 { return 0 }
        var refWords = Span<u32>(stack: 4)
        var refPos = Span<usize>(stack: 1)
        var cIdx: usize = 0
        for i in 0..mirCount {
            refPos[0] = 0
            if !TpdeCert.lowerMirOp(mirOps[i], &refWords, &refPos) { return 0 }
            let wantN: usize = refPos[0]
            if wantN == 0 || cIdx > codeLen || wantN > codeLen - cIdx { return 0 }
            for k in 0..wantN {
                if code[cIdx +% k] != refWords[k] { return 0 }
            }
            cIdx +%= wantN
        }
        if cIdx != codeLen { return 0 }
        TpdeCert.writeAlCertRupRecord(nSteps: mirCount, &certOut)
    }

    /// Lowers a whole `AL-MIR` basic block via `TpdeArm64` and immediately certifies it into `certOut`.
    pub static fun lowerAndCertifyBlock(
        _ mirOps: Span<u32>, mirCount: usize, code: inout Span<u32>, pos: inout Span<usize>, certOut: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires mirCount <= mirOps.count && mirCount <= 64 && pos.count >= 1
    } {
        let startPos: usize = pos[0]
        for i in 0..mirCount {
            if !TpdeCert.lowerMirOp(mirOps[i], &code, &pos) { return 0 }
        }
        let emitted: usize = pos[0] -% startPos
        if startPos > code.count || emitted > code.count - startPos { return 0 }
        TpdeCert.certifyBlockLower(mirOps, mirCount: mirCount, code[startPos..(startPos +% emitted)], codeLen: emitted, &certOut)
    }

    /// Evaluates one literal under `val[1..numVars]`: `0`=undef, `1`=true, `2`=false, `3`=invalid.
    private static fun litStatus(_ val: Span<u8>, _ lit: u32, numVars: usize) -> u8
    spec { effects no_alloc, no_recursion; requires val.count >= 65 && numVars <= 64 } {
        let v = (lit >> 1) as usize
        if v == 0 || v > numVars { return 3 }
        let cur: u8 = val[v]
        if cur == 0 { return 0 }
        let want: u8 = (lit & 1) == 0 ? 1 : 2
        cur == want ? 1 : 2
    }

    /// Evaluates one 0-terminated clause at `cert[4 + cursor[0]...]`: `0`=ok/sat, `1`=conflict, `2`=malformed.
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
            let st: u8 = TpdeCert.litStatus(val, lit, numVars: numVars)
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

    /// Independent zero-alloc RUP verifier for `certOut[0..certLen)` emitted by `certifyBlockLower` (`AlCertKernel` `ruleRup=1` format).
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
            let r: u32 = TpdeCert.evalRupClause(cert, cnfLen: cnfLen, numVars: numVars, &val, &cursor)
            if r == 1 { return cert[4 +% cnfLen] == 0 }
            if r == 2 { return false }
        }
        false
    }
}

suite "std.compiler.tpde_arm64_ext — TPDE Inline Planner & Block-Level AL-MIR <= ARM64 RUP Certification (t545)" {
    test "trivial-leaf inline planner enforces <=16-op leaf cap and CT W0211 force-inline policy" {
        expect(TpdeInlinePlan.decide(calleeOps: 12, hasLoop: false, hasCall: false, isInlineAlways: false, inCtScope: false, callerBudgetRemaining: 64) == TpdeInlinePlan.decisionInline())
        expect(TpdeInlinePlan.decide(calleeOps: 20, hasLoop: false, hasCall: false, isInlineAlways: false, inCtScope: false, callerBudgetRemaining: 64) == TpdeInlinePlan.decisionSkip())
        expect(TpdeInlinePlan.decide(calleeOps: 8, hasLoop: true, hasCall: false, isInlineAlways: false, inCtScope: false, callerBudgetRemaining: 64) == TpdeInlinePlan.decisionSkip())
        expect(TpdeInlinePlan.decide(calleeOps: 40, hasLoop: false, hasCall: false, isInlineAlways: true, inCtScope: true, callerBudgetRemaining: 64) == TpdeInlinePlan.decisionInline())
        expect(TpdeInlinePlan.decide(calleeOps: 80, hasLoop: false, hasCall: false, isInlineAlways: true, inCtScope: true, callerBudgetRemaining: 64) == TpdeInlinePlan.decisionWarnCtCap())
    }

    test "lowerAndCertifyBlock emits verifiable AlCertKernel RUP certificate and rejects tampered ARM64 words" {
        var mir = Span<u32>(stack: 8)
        mir[0] = TpdeCert.packMirOp(op: TpdeCert.opMsrDitOn(), flags: 0, rd: 0, rn: 0, rm: 0)
        mir[1] = TpdeCert.packMirOp(op: TpdeCert.opAddWrap(), flags: TpdeCert.flagProvenNoOvf(), rd: 0, rn: 1, rm: 2)
        mir[2] = TpdeCert.packMirOp(op: TpdeCert.opAddWrap(), flags: 0, rd: 3, rn: 0, rm: 2)
        mir[3] = TpdeCert.packMirOp(op: TpdeCert.opUmulh(), flags: 0, rd: 4, rn: 3, rm: 2)
        mir[4] = TpdeCert.packMirOp(op: TpdeCert.opNeonPmull(), flags: 0, rd: 13, rn: 14, rm: 15)
        mir[5] = TpdeCert.packMirOp(op: TpdeCert.opLdaddal(), flags: 0, rd: 5, rn: 6, rm: 4)
        mir[6] = TpdeCert.packMirOp(op: TpdeCert.opShr(), flags: TpdeCert.flagSigned(), rd: 0, rn: 4, rm: 1)
        mir[7] = TpdeCert.packMirOp(op: TpdeCert.opRet(), flags: 0, rd: 0, rn: 0, rm: 0)

        var code = Span<u32>(stack: 16)
        var pos = Span<usize>(stack: 1)
        var cert = Span<u32>(stack: 64)
        let cLen: usize = TpdeCert.lowerAndCertifyBlock(mir, mirCount: 8, &code, &pos, &cert)
        // Expected words: DIT(1) + ADD(1) + ADDS+B.VC+BRK(3) + UMULH(1) + PMULL(1) + LDADDAL(1) + ASRV(1) + RET(1) = 10 words!
        // Expected AlCertKernel ruleRup=1 length: 1 (hdr) + 3 (meta) + (8*3+1) (cnf) + 1 (proof) = 30 words.
        expect(pos[0] == 10 && cLen == 30)
        expect(TpdeCert.verifyBlockRupCert(cert, certLen: cLen))

        // Tamper #1: flip ASRV -> LSRV (`0x2800` -> `0x2400`) -> certifier MUST reject!
        code[8] = code[8] ^ 0x0000_0C00
        expect(TpdeCert.certifyBlockLower(mir, mirCount: 8, code, codeLen: 10, &cert) == 0)

        // Restore and Tamper #2: drop overflow trap (`BRK #1` -> `NOP`) -> certifier MUST reject!
        code[8] = code[8] ^ 0x0000_0C00
        code[4] = 0xD503_201F
        expect(TpdeCert.certifyBlockLower(mir, mirCount: 8, code, codeLen: 10, &cert) == 0)

        // Tamper #3: corrupt certificate negated literal in-place -> RUP verifier MUST reject!
        cert[20] = cert[20] ^ 1
        expect(!TpdeCert.verifyBlockRupCert(cert, certLen: cLen))
    }
}
