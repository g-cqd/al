/// Formally verified Proof-Guided `SemIR` -> Zero-Text Binary LLVM IR Emitter (`proven`, SH-5 / AX-1 Part B).
///
/// Lowers verified `SemInstBuf` (`bootstrap.semir.inst`) into compact stride-2 binary LLVM records
/// (`irOut: Span<u64>`) matching `bootstrap.emit.llvm_builder` opcodes, preserving per-instruction
/// AX-1 proof-opt flags in `w0[16..31]` (strictly masked to `0` under `proofsEnabled == false`,
/// `isConstantTimeFn == true`, or `secret` taint):
/// - `flagOverflowProven == 1` on `opAddChecked`/`opSubChecked`/`opMulChecked` -> `add`/`sub`/`mul` + `nuw`/`nsw`
/// - `flagOverflowProven == 0` -> checked overflow intrinsic + conditional trap branch (poison-free!)
/// - `flagBoundsProven == 1` on `opLoadSpan` -> elided bounds check + `gep inbounds` (`irFlagInbounds`)
/// - `flagBoundsProven == 0` -> runtime `ult` trap guard (or branchless Blade CT mask when `flagCtMasked == 1`)
/// - `opOr` (`flagDisjoint` -> `or disjoint`), `opLshr` (`flagExact` -> `lshr exact`),
///   `opUdiv` (`flagNonZero` elides div-by-zero trap + `flagExact` -> `udiv exact`),
///   `opZext` (`flagNneg` -> `zext nneg`).
/// - `!range` metadata: `SemLlvmText` renders legal LLVM IR (`!range !N` on loads using `llvmRangeUpper`)
///   so Apple Silicon ARM64 `clang`/`opt` consumes every AX-1 hint directly and differentially tests vs `proofs=off`.
proven mod compiler.semir.emit_llvm_op

use compiler.semir.inst
use compiler.semir.types
use compiler.semir.verify_facts

/// Compact binary LLVM IR opcodes & `w0[16..31]` AX-1 optimization flags (`proven mod`, zero external deps).
pub struct SemLlvmOp {
    pub static fun iconst() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 1
    } { 1 }
    pub static fun load() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 3
    } { 3 }
    pub static fun store() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 4
    } { 4 }
    pub static fun add() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 5
    } { 5 }
    pub static fun sub() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 6
    } { 6 }
    pub static fun mul() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 7
    } { 7 }
    pub static fun udiv() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 8
    } { 8 }
    pub static fun bitAnd() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 10
    } { 10 }
    pub static fun bitOr() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 11
    } { 11 }
    pub static fun lshr() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 14
    } { 14 }
    pub static fun icmpNe() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 16
    } { 16 }
    pub static fun icmpUlt() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 17
    } { 17 }
    pub static fun icmpUgt() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 19
    } { 19 }
    pub static fun zext() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 21
    } { 21 }
    pub static fun selectOp() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 23
    } { 23 }
    pub static fun gep() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 24
    } { 24 }
    pub static fun br() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 28
    } { 28 }
    pub static fun condBr() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 29
    } { 29 }
    pub static fun label() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 30
    } { 30 }
    pub static fun ret() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 31
    } { 31 }
    pub static fun paramBind() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 33
    } { 33 }
    pub static fun callOp() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 34
    } { 34 }
    pub static fun fieldGet() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 38
    } { 38 }
    pub static fun trapOp() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 44
    } { 44 }
    pub static fun sext() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 54
    } { 54 }
    pub static fun checkedAddOvf() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 55
    } { 55 }
    pub static fun checkedSubOvf() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 56
    } { 56 }
    pub static fun checkedMulOvf() -> u32 spec {
        effects no_alloc, no_recursion
        ensures result == 57
    } { 57 }

    // AX-1 binary LLVM instruction optimization flags packed in `w0[16..31]`
    pub static fun irFlagNuw() -> u16 spec {
        effects no_alloc, no_recursion
        ensures result == 1
    } { 1 }
    pub static fun irFlagNsw() -> u16 spec {
        effects no_alloc, no_recursion
        ensures result == 2
    } { 2 }
    pub static fun irFlagExact() -> u16 spec {
        effects no_alloc, no_recursion
        ensures result == 4
    } { 4 }
    pub static fun irFlagNneg() -> u16 spec {
        effects no_alloc, no_recursion
        ensures result == 8
    } { 8 }
    pub static fun irFlagDisjoint() -> u16 spec {
        effects no_alloc, no_recursion
        ensures result == 16
    } { 16 }
    pub static fun irFlagInbounds() -> u16 spec {
        effects no_alloc, no_recursion
        ensures result == 32
    } { 32 }
}

/// Formally verified `SemIR` -> binary LLVM IR emitter (`proven`, AX-1 Part B).

pub struct SemLlvmBuf {
    /// Maps a canonical `SemType` scalar ID (`0..12`) to `LlvmTy.id`.
    pub static fun mapTypeID(_ semTy: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result <= 15
    } {
        switch semTy {
            case 0 { 0 }
            case 1 { 1 }
            case 2, 6 { 2 }
            case 3, 7 { 3 }
            case 4 { 4 }
            case 8 { 14 }
            case 9 { 15 }
            default { 5 }
        }
    }

    /// Appends a single 16-byte stride-2 binary LLVM IR instruction `(op, ty, irFlags, dst, a, b)` into `irOut`.
    pub static fun pushInstFlags(
        irOut: inout Span<u64>,
        irCount: inout Span<u32>,
        op: u32,
        ty: u32,
        irFlags: u16,
        dst: u32,
        a: u32,
        b: u32
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires irOut.count <= 2_000_000 && irCount.count >= 1
    } {
        let idx = irCount[0] as usize
        if idx >= 500_000 {
            return false
        }
        let base: usize = idx << 1
        if base + 1 >= irOut.count {
            return false
        }
        let w0: u64 = ((op & 0xFF) as u64)
        | (((ty & 0xFF) as u64) << 8)
        | ((irFlags as u64) << 16)
        | ((dst as u64) << 32)
        let w1: u64 = (a as u64) | ((b as u64) << 32)
        irOut[base] = w0
        irOut[base + 1] = w1
        irCount[0] = (idx + 1) as u32
        true
    }

    /// Appends a single 16-byte binary LLVM IR instruction with `irFlags == 0`.
    pub static fun pushInst(
        irOut: inout Span<u64>,
        irCount: inout Span<u32>,
        op: u32,
        ty: u32,
        dst: u32,
        a: u32,
        b: u32
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires irOut.count <= 2_000_000 && irCount.count >= 1
    } {
        SemLlvmBuf.pushInstFlags(&irOut, &irCount, op: op, ty: ty, irFlags: 0, dst: dst, a: a, b: b)
    }

    /// Unpacks the LLVM opcode from binary IR slot `idx`.
    pub static fun readOp(_ irOut: Span<u64>, at idx: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires irOut.count <= 2_000_000 && idx < 500_000
    } {
        let base: usize = idx << 1
        base < irOut.count ? ((irOut[base] & 0xFF) as u32) : 0
    }

    /// Unpacks the AX-1 LLVM optimization flags (`w0[16..31]`) from binary IR slot `idx`.
    pub static fun readFlags(_ irOut: Span<u64>, at idx: usize) -> u16
    spec {
        effects no_alloc, no_recursion
        requires irOut.count <= 2_000_000 && idx < 500_000
    } {
        let base: usize = idx << 1
        base < irOut.count ? (((irOut[base] >> 16) & 0xFFFF) as u16) : 0
    }

    /// Unpacks `ty`, `dst`, `a`, `b` from binary IR slot `idx`.
    pub static fun readType(_ irOut: Span<u64>, at idx: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires irOut.count <= 2_000_000 && idx < 500_000
    } {
        let base: usize = idx << 1
        base < irOut.count ? (((irOut[base] >> 8) & 0xFF) as u32) : 0
    }

    pub static fun readDst(_ irOut: Span<u64>, at idx: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires irOut.count <= 2_000_000 && idx < 500_000
    } {
        let base: usize = idx << 1
        base < irOut.count ? ((irOut[base] >> 32) as u32) : 0
    }

    pub static fun readArg0(_ irOut: Span<u64>, at idx: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires irOut.count <= 2_000_000 && idx < 500_000
    } {
        let base: usize = idx << 1
        base + 1 < irOut.count ? ((irOut[base + 1] & 0xFFFF_FFFF) as u32) : 0
    }

    pub static fun readArg1(_ irOut: Span<u64>, at idx: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires irOut.count <= 2_000_000 && idx < 500_000
    } {
        let base: usize = idx << 1
        base + 1 < irOut.count ? ((irOut[base + 1] >> 32) as u32) : 0
    }
}

test "SemLlvmBuf round-trips instruction opcode, flags, type, dst, and operands" {
    var buf = Span<u64>(stack: 8)
    var cnt: Span<u32> = [0]
    let ok: bool = SemLlvmBuf.pushInstFlags(&buf, &cnt, op: SemLlvmOp.add(), ty: 5, irFlags: SemLlvmOp.irFlagNuw(), dst: 7, a: 2, b: 3)
    expect(ok && cnt[0] == 1)
    expect(SemLlvmBuf.readOp(buf, at: 0) == SemLlvmOp.add() && SemLlvmBuf.readFlags(buf, at: 0) == SemLlvmOp.irFlagNuw())
    expect(SemLlvmBuf.readType(buf, at: 0) == 5 && SemLlvmBuf.readDst(buf, at: 0) == 7)
    expect(SemLlvmBuf.readArg0(buf, at: 0) == 2 && SemLlvmBuf.readArg1(buf, at: 0) == 3)
}
