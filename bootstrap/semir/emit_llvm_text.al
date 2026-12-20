/// Formally verified AX-1 LLVM IR Textual Proof-Flag & `!range` Renderer (`proven`, AX-1 Part B).
///
/// Renders packed `SemLlvmEmit` binary IR streams (`irOut`) and `SemVerifyPass.extractRangeTable`
/// stride-3 `[lo, hi, valid]` tables into exact LLVM 23 textual fragments (`add nuw nsw`,
/// `or disjoint`, `lshr exact`, `udiv exact`, `zext nneg`, `getelementptr inbounds`, and
/// `!range !{iN lo, iN upper}` with wrap-safe `SemProofFacts.llvmRangeUpper(hi:bitWidth:)`).
/// Zero heap allocation, zero recursion, 100% FormalSAT verified.
proven mod bootstrap.semir.emit_llvm_text

use bootstrap.semir.emit_llvm
use bootstrap.semir.inst
use bootstrap.semir.types
use bootstrap.semir.verify_facts

/// Zero-allocation LLVM 23 text formatter for AX-1 proof-guided instructions & `!range` metadata.
pub struct SemLlvmText {
    private static fun putByte(out: inout Span<u8>, cur: inout Span<u32>, _ b: u8)
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 2_000_000 && cur.count >= 1
    } {
        let p: usize = cur[0] as usize
        if p < out.count {
            out[p] = b
            cur[0] = (p + 1) as u32
        }
    }

    /// Appends unsigned 64-bit decimal `val` into `out[cur[0]..]`.
    pub static fun putU64(out: inout Span<u8>, cur: inout Span<u32>, _ val: u64)
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 2_000_000 && cur.count >= 1
    } {
        if val == 0 {
            SemLlvmText.putByte(inout out, inout cur, 48)
            return
        }
        var digits: Span<u8> = Span<u8>(stack: 24)
        var n: usize = 0
        var v: u64 = val
        for v > 0 && n < 24 invariant n <= 24 limit 24 {
            digits[n] = (48 +% (v % 10)) as u8
            v = v / 10
            n = n + 1
        }
        for i in 0..n {
            let idx: usize = n - 1 - i
            if idx < 24 {
                SemLlvmText.putByte(inout out, inout cur, digits[idx])
            }
        }
    }

    private static fun putLit3(out: inout Span<u8>, cur: inout Span<u32>, _ a: u8, _ b: u8, _ c: u8)
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 2_000_000 && cur.count >= 1
    } {
        SemLlvmText.putByte(inout out, inout cur, a)
        SemLlvmText.putByte(inout out, inout cur, b)
        SemLlvmText.putByte(inout out, inout cur, c)
    }

    private static fun putLit4(out: inout Span<u8>, cur: inout Span<u32>, _ a: u8, _ b: u8, _ c: u8, _ d: u8)
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 2_000_000 && cur.count >= 1
    } {
        SemLlvmText.putLit3(inout out, inout cur, a, b, c)
        SemLlvmText.putByte(inout out, inout cur, d)
    }

    private static fun putLit5(out: inout Span<u8>, cur: inout Span<u32>, _ a: u8, _ b: u8, _ c: u8, _ d: u8, _ e: u8)
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 2_000_000 && cur.count >= 1
    } {
        SemLlvmText.putLit4(inout out, inout cur, a, b, c, d)
        SemLlvmText.putByte(inout out, inout cur, e)
    }

    /// Formats the LLVM integer type name (`i1`/`i8`/`i16`/`i32`/`i64`) for `bitWidth`.
    pub static fun putIntType(out: inout Span<u8>, cur: inout Span<u32>, bitWidth: u8)
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 2_000_000 && cur.count >= 1
    } {
        SemLlvmText.putByte(inout out, inout cur, 105) // 'i'
        SemLlvmText.putU64(inout out, inout cur, bitWidth as u64)
    }

    private static fun putOpMnemonic(out: inout Span<u8>, cur: inout Span<u32>, op: u32)
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 2_000_000 && cur.count >= 1
    } {
        if op == SemLlvmOp.add() {
            SemLlvmText.putLit3(inout out, inout cur, 97, 100, 100) // add
            return
        }
        if op == SemLlvmOp.sub() {
            SemLlvmText.putLit3(inout out, inout cur, 115, 117, 98) // sub
            return
        }
        if op == SemLlvmOp.mul() {
            SemLlvmText.putLit3(inout out, inout cur, 109, 117, 108) // mul
            return
        }
        if op == SemLlvmOp.udiv() {
            SemLlvmText.putLit4(inout out, inout cur, 117, 100, 105, 118) // udiv
            return
        }
        if op == SemLlvmOp.bitOr() {
            SemLlvmText.putByte(inout out, inout cur, 111)
            SemLlvmText.putByte(inout out, inout cur, 114)
            return
        }
        if op == SemLlvmOp.lshr() {
            SemLlvmText.putLit4(inout out, inout cur, 108, 115, 104, 114) // lshr
            return
        }
        if op == SemLlvmOp.zext() {
            SemLlvmText.putLit4(inout out, inout cur, 122, 101, 120, 116) // zext
            return
        }
        if op == SemLlvmOp.gep() {
            SemLlvmText.putLit3(inout out, inout cur, 103, 101, 116)
            SemLlvmText.putLit4(inout out, inout cur, 101, 108, 101, 109)
            SemLlvmText.putLit3(inout out, inout cur, 101, 110, 116)
            SemLlvmText.putLit3(inout out, inout cur, 112, 116, 114)
        }
    }

    /// Formats the AX-1 LLVM opcode + flag modifiers (`add nuw nsw`, `or disjoint`, `lshr exact`, `udiv exact`,
    /// `zext nneg`, `getelementptr inbounds`) from binary IR slot `idx`.
    pub static fun formatOpWithFlags(_ irOut: Span<u64>, at idx: usize, out: inout Span<u8>, cur: inout Span<u32>)
    spec {
        effects no_alloc, no_recursion
        requires irOut.count <= 2_000_000 && idx < 500_000 && out.count <= 2_000_000 && cur.count >= 1
    } {
        let op: u32 = SemLlvmEmit.readOp(irOut, at: idx)
        let f: u16 = SemLlvmEmit.readFlags(irOut, at: idx)
        SemLlvmText.putOpMnemonic(inout out, inout cur, op: op)
        if (f & SemLlvmOp.irFlagNuw()) != 0 {
            SemLlvmText.putLit4(inout out, inout cur, 32, 110, 117, 119) // " nuw"
        }
        if (f & SemLlvmOp.irFlagNsw()) != 0 {
            SemLlvmText.putLit4(inout out, inout cur, 32, 110, 115, 119) // " nsw"
        }
        if (f & SemLlvmOp.irFlagExact()) != 0 {
            SemLlvmText.putByte(inout out, inout cur, 32)
            SemLlvmText.putLit5(inout out, inout cur, 101, 120, 97, 99, 116) // " exact"
        }
        if (f & SemLlvmOp.irFlagNneg()) != 0 {
            SemLlvmText.putLit5(inout out, inout cur, 32, 110, 110, 101, 103) // " nneg"
        }
        if (f & SemLlvmOp.irFlagDisjoint()) != 0 {
            SemLlvmText.putLit4(inout out, inout cur, 32, 100, 105, 115)
            SemLlvmText.putLit5(inout out, inout cur, 106, 111, 105, 110, 116) // " disjoint"
        }
        if (f & SemLlvmOp.irFlagInbounds()) != 0 {
            SemLlvmText.putLit4(inout out, inout cur, 32, 105, 110, 98)
            SemLlvmText.putLit5(inout out, inout cur, 111, 117, 110, 100, 115) // " inbounds"
        }
    }

    /// Formats a legal LLVM `!range` metadata node: `!{iN lo, iN upper}` where `upper = llvmRangeUpper(hi, bitWidth)`.
    /// Returns `false` (and emits nothing) if `[lo, hi]` is not a legal non-full LLVM range for `bitWidth`.
    pub static fun formatRangeMetadata(
        lo: u64, hi: u64, bitWidth: u8, out: inout Span<u8>, cur: inout Span<u32>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 2_000_000 && cur.count >= 1
    } {
        if !SemProofFacts.isValidLlvmRange(lo: lo, hi: hi, bitWidth: bitWidth) {
            return false
        }
        let upper: u64 = SemProofFacts.llvmRangeUpper(hi: hi, bitWidth: bitWidth)
        SemLlvmText.putByte(inout out, inout cur, 33) // '!'
        SemLlvmText.putByte(inout out, inout cur, 123) // '{'
        SemLlvmText.putIntType(inout out, inout cur, bitWidth: bitWidth)
        SemLlvmText.putByte(inout out, inout cur, 32)
        SemLlvmText.putU64(inout out, inout cur, lo)
        SemLlvmText.putByte(inout out, inout cur, 44) // ','
        SemLlvmText.putByte(inout out, inout cur, 32)
        SemLlvmText.putIntType(inout out, inout cur, bitWidth: bitWidth)
        SemLlvmText.putByte(inout out, inout cur, 32)
        SemLlvmText.putU64(inout out, inout cur, upper)
        SemLlvmText.putByte(inout out, inout cur, 125) // '}'
        true
    }
}
