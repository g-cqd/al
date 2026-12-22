/// Formally verified Apple Silicon M1/M2 DMP-Safe & Constant-Time IR Auditor over `SemIR` (`proven`, SH-5).
///
/// Enforces two hardware-level cryptographic invariants directly over verified `SemInstBuf`:
/// 1. **Constant-Time / Blade SLH:** Zero `secret`-tainted `opCondBr`, and every `secret`-tainted
///    `opLoadSpan` must carry `SemOp.flagCtMasked()` (branchless index mask + speculation barrier).
/// 2. **Apple Silicon M1/M2 DMP Pointer-Chasing Immunity:** Every `secret`-tainted `opStoreSpan` or
///    `opStoreField` of a 64-bit value (`typeU64`/`typeI64`/`typeUsize`/`typeF64`) must carry
///    `SemOp.flagDmpSafe()` (proving upper bits `< (1 << 52)`, so Apple's DMP cannot dereference
///    secret limb values as heap pointers!).
proven mod compiler.semir.emit_ct_audit

use compiler.semir.inst
use compiler.semir.types
use compiler.semir.verify_facts

/// Formally verified hardware side-channel & DMP auditor over `SemIR`.
pub struct SemCtDmpAudit {
    pub static fun diagOk() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 0
    } { 0 }
    pub static fun diagSecretBranch() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 1
    } { 1 }
    pub static fun diagUnmaskedSecretLoad() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 2
    } { 2 }
    pub static fun diagUnsafeDmpSecretStore() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 3
    } { 3 }
    /// AX-1 CT gate violation: a `secret`-tainted or `constant_time` instruction carries a proof-driven LLVM opt flag!
    pub static fun diagSecretProofOpt() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 4
    } { 4 }

    /// Returns `true` if `typeID` is a 64-bit scalar type capable of forming an Apple Silicon DMP pointer pattern.
    pub static fun isWide64Scalar(_ typeID: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (typeID == 5 || typeID == 9 || typeID == 10 || typeID == 12)
    } {
        typeID == SemType.typeU64()
            || typeID == SemType.typeI64()
            || typeID == SemType.typeUsize()
            || typeID == SemType.typeF64()
    }

    private static fun auditStoreDmp(
        _ words: Span<u64>,
        qual: u8,
        flags: u16,
        typeID: u32,
        arg0: u32,
        arg1: u32,
        isSpanStore: bool
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && qual <= 15
        ensures result <= 3
    } {
        if isSpanStore {
            let idxQ: u8 = SemInstBuf.unpackQualifiers(SemInstBuf.readWord0(words, id: arg0))
            if !SemType.canBranchOrIndex(idxQ) && (flags & SemOp.flagCtMasked()) == 0 {
                return SemCtDmpAudit.diagUnmaskedSecretLoad()
            }
        }
        let valQ: u8 = SemInstBuf.unpackQualifiers(SemInstBuf.readWord0(words, id: arg1))
        let isSecret: bool = !SemType.canBranchOrIndex(qual) || !SemType.canBranchOrIndex(valQ)
        // Flag both 64-bit scalars AND aggregate struct/enum types (typeID >= 13) unless DMP-safe proven!
        let mayContainPtr: bool = SemCtDmpAudit.isWide64Scalar(typeID) || typeID >= 13
        if isSecret && mayContainPtr && (flags & SemOp.flagDmpSafe()) == 0 {
            return SemCtDmpAudit.diagUnsafeDmpSecretStore()
        }
        SemCtDmpAudit.diagOk()
    }

    private static fun hasSecretOperand(_ words: Span<u64>, op: u8, arg0: u32, arg1: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000
    } {
        if SemProofFacts.arg0IsSsa(op) {
            let q0: u8 = SemInstBuf.unpackQualifiers(SemInstBuf.readWord0(words, id: arg0))
            if !SemType.canBranchOrIndex(q0) {
                return true
            }
        }
        if SemProofFacts.arg1IsSsa(op) {
            let q1: u8 = SemInstBuf.unpackQualifiers(SemInstBuf.readWord0(words, id: arg1))
            if !SemType.canBranchOrIndex(q1) {
                return true
            }
        }
        false
    }

    private static fun violatesProofOptCt(
        _ words: Span<u64>, op: u8, qual: u8, flags: u16, arg0: u32, arg1: u32, isConstantTimeFn: bool
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && qual <= 15
    } {
        if (flags & SemOp.flagProofOptMask()) == 0 {
            return false
        }
        isConstantTimeFn || !SemType.canBranchOrIndex(qual)
            || SemCtDmpAudit.hasSecretOperand(words, op: op, arg0: arg0, arg1: arg1)
    }

    private static fun auditMemOp(
        _ words: Span<u64>, op: u8, qual: u8, flags: u16, typeID: u32, arg0: u32, arg1: u32
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && qual <= 15
        ensures result <= 4
    } {
        if op == SemOp.opLoadSpan() {
            let idxQ: u8 = SemInstBuf.unpackQualifiers(SemInstBuf.readWord0(words, id: arg1))
            let secretAccess: bool = !SemType.canBranchOrIndex(idxQ) || !SemType.canBranchOrIndex(qual)
            return secretAccess && (flags & SemOp.flagCtMasked()) == 0
            ? SemCtDmpAudit.diagUnmaskedSecretLoad()
            : SemCtDmpAudit.diagOk()
        }
        if op == SemOp.opStoreSpan() || op == SemOp.opStoreField() {
            return SemCtDmpAudit.auditStoreDmp(
                words, qual: qual, flags: flags, typeID: typeID,
                arg0: arg0, arg1: arg1, isSpanStore: op == SemOp.opStoreSpan()
            )
        }
        SemCtDmpAudit.diagOk()
    }

    /// Audits a single `SemInst` at index `id` for constant-time, M1/M2 DMP, and AX-1 proof-opt CT gate safety.
    pub static fun auditInst(_ words: Span<u64>, at id: usize, isConstantTimeFn: bool = false) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && id < 250_000
        ensures result <= 4
    } {
        let w0: u64 = SemInstBuf.readWord0(words, id: id as u32)
        let w1: u64 = SemInstBuf.readWord1(words, id: id as u32)
        let op: u8 = SemInstBuf.unpackOp(w0)
        let qual: u8 = SemInstBuf.unpackQualifiers(w0)
        let flags: u16 = SemInstBuf.unpackFlags(w0)
        let arg0: u32 = SemInstBuf.unpackArg0(w1)
        let arg1: u32 = SemInstBuf.unpackArg1(w1)

        if SemCtDmpAudit.violatesProofOptCt(
            words, op: op, qual: qual, flags: flags, arg0: arg0, arg1: arg1, isConstantTimeFn: isConstantTimeFn
        ) {
            return SemCtDmpAudit.diagSecretProofOpt()
        }
        if op == SemOp.opCondBr() {
            let condQ: u8 = SemInstBuf.unpackQualifiers(SemInstBuf.readWord0(words, id: arg0))
            return (!SemType.canBranchOrIndex(qual) || !SemType.canBranchOrIndex(condQ))
            ? SemCtDmpAudit.diagSecretBranch()
            : SemCtDmpAudit.diagOk()
        }
        SemCtDmpAudit.auditMemOp(
            words, op: op, qual: qual, flags: flags, typeID: SemInstBuf.unpackTypeID(w0), arg0: arg0, arg1: arg1
        )
    }

    private static fun stepTaint(secBits: inout Span<u64>, _ words: Span<u64>, at i: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && secBits.count >= 16 && i < 1024
    } {
        let w0: u64 = SemInstBuf.readWord0(words, id: i as u32)
        let w1: u64 = SemInstBuf.readWord1(words, id: i as u32)
        let op: u8 = SemInstBuf.unpackOp(w0)
        let a0 = SemInstBuf.unpackArg0(w1) as usize
        let a1 = SemInstBuf.unpackArg1(w1) as usize
        let s0: bool = SemProofFacts.arg0IsSsa(op) && a0 < i && SemProofFacts.bitTest(secBits, at: a0)
        let s1: bool = SemProofFacts.arg1IsSsa(op) && a1 < i && SemProofFacts.bitTest(secBits, at: a1)
        let tainted: bool = !SemType.canBranchOrIndex(SemInstBuf.unpackQualifiers(w0)) || s0 || s1
        if tainted {
            SemProofFacts.bitSet(&secBits, at: i)
        }
        tainted
    }

    /// Scans `words[0..<instCount]` recording any CT/DMP/AX-1 violations into `diagCodes`/`diagInsts`.
    /// Returns the total violation count (`0` means proven constant-time & DMP-safe!).
    pub static fun auditFunctionWithCt(
        _ words: Span<u64>,
        instCount: usize,
        isConstantTimeFn: bool,
        diagCodes: inout Span<u32>,
        diagInsts: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && instCount <= 65_536
        requires diagCodes.count == diagInsts.count
        ensures result <= instCount
    } {
        var secBits = Span<u64>(stack: 16)
        for k in 0..16 {
            secBits[k] = 0
        }
        var errs: usize = 0
        for i in 0..instCount invariant errs <= i {
            let tainted: bool = i < 1024 ? SemCtDmpAudit.stepTaint(&secBits, words, at: i) : false
            var code: u32 = SemCtDmpAudit.auditInst(words, at: i, isConstantTimeFn: isConstantTimeFn)
            if code == 0 && tainted {
                let flags: u16 = SemInstBuf.unpackFlags(SemInstBuf.readWord0(words, id: i as u32))
                if (flags & SemOp.flagProofOptMask()) != 0 {
                    code = SemCtDmpAudit.diagSecretProofOpt()
                }
            }
            if code != 0 {
                if errs < diagCodes.count {
                    diagCodes[errs] = code
                    diagInsts[errs] = i as u32
                }
                errs = errs + 1
            }
        }
        errs
    }

    /// Backward-compatible CT/DMP function audit (non-`constant_time` function; still audits all `secret` values).
    pub static fun auditFunction(
        _ words: Span<u64>,
        instCount: usize,
        diagCodes: inout Span<u32>,
        diagInsts: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && instCount <= 65_536
        requires diagCodes.count == diagInsts.count
        ensures result <= instCount
    } {
        SemCtDmpAudit.auditFunctionWithCt(
            words, instCount: instCount, isConstantTimeFn: false, &diagCodes, &diagInsts
        )
    }
}

test "SemCtDmpAudit blocks proof-driven opt flags on secret/constant_time instructions and accepts clean ops" {
    var words = Span<u64>(stack: 8)
    var codes = Span<u32>(stack: 4)
    var insts = Span<u32>(stack: 4)
    // Inst 0: secret param; Inst 1: add with flagNuw on secret -> must reject!
    words[0] = SemInstBuf.packWord0(op: SemOp.opParam(), qualifiers: SemType.qualSecret(), flags: 0, typeID: SemType.typeU64())
    words[1] = 0
    words[2] = SemInstBuf.packWord0(op: SemOp.opAddWrap(), qualifiers: 0, flags: SemOp.flagNuw(), typeID: SemType.typeU64())
    words[3] = SemInstBuf.packWord1(arg0: 0, arg1: 0)
    expect(SemCtDmpAudit.auditFunctionWithCt(words, instCount: 2, isConstantTimeFn: true, &codes, &insts) >= 1)
    // Clean CT add with zero opt flags -> 0 errors
    words[2] = SemInstBuf.packWord0(op: SemOp.opAddWrap(), qualifiers: 0, flags: 0, typeID: SemType.typeU64())
    expect(SemCtDmpAudit.auditFunctionWithCt(words, instCount: 2, isConstantTimeFn: true, &codes, &insts) == 0)
}
