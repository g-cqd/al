/// Post-RA ARM64 `___chkstk_darwin`-aware Stack-Frame, Code-Size, DIT & Trap `@budget(...)` Decoder
/// (`proven`, `no_alloc`, `no_recursion`, C11-seed-safe).
///
/// Decodes all 3 ARM64 function prologue stack-allocation patterns directly from Mach-O/ELF `.text` 32-bit words:
/// 1. Immediate `SUB SP, SP, #imm12[, LSL #12]` (`(w & 0xFF80_03FF) == 0xD100_03FF`)
/// 2. Pre-indexed `STP/STR ..., [SP, #-imm]!` (`STP` GPR/FP/SIMD & `STR` GPR/FP pre-indexed with `Rn == SP`)
/// 3. macOS large-frame `MOVZ X9, #lo16` + optional `MOVK X9, #hi16, LSL #16` + `BL ___chkstk_darwin` + `SUB SP, SP, X9`
///    (used by Darwin ARM64 for frames `>= 4,096 B`, e.g., `134 KiB` ML-DSA frames!)
///
/// Also counts per-function instruction count (`insnCount`), `MSR DIT` instructions (`ditInsns` / `ditPairs`),
/// trap instructions (`BRK #imm`, `trapCount`), and computes **transitive call-graph max stack depth** over
/// non-recursive (`EFF_REC == 0`) CSR call DAGs (returning fail-closed `0xFFFF_FFFF_FFFF_FFFF` on cycles).
proven mod compiler.verify.budget_decode

/// Per-function decoded ARM64 hardware budget metrics (`no_alloc`, `no_recursion`, C11-seed-safe).
pub struct Arm64FnBudget {
    /// Total 32-bit ARM64 instructions in the function slice.
    pub let insnCount: u32
    /// Local stack-frame allocation in bytes decoded across all 3 ARM64 prologue patterns.
    pub let localStackBytes: u64
    /// Count of `MSR DIT, #1` enable instructions (and `MSR DIT, Xn` restores / 2).
    pub let ditPairs: u32
    /// Count of `BRK #imm` trap instructions inside the function slice.
    pub let trapCount: u32
}

/// Post-RA ARM64 `@budget(maxInsns:, maxStackBytes:, maxDitPairs:, maxTraps:)` binary decoder (`proven`, C11-seed-safe).
pub struct Arm64BudgetDecode {
    /// Maximum functions supported by `transitiveStackBytes` (`8_192`).
    pub static fun maxFunctions() -> usize spec { effects no_alloc, no_recursion; ensures result == 8_192 } { 8_192 }
    /// Fail-closed sentinel returned by `transitiveStackBytes` on cycle or capacity overflow.
    pub static fun cycleSentinel() -> u64 spec { effects no_alloc, no_recursion } { 0xFFFF_FFFF_FFFF_FFFF }

    /// Pattern 1: Decodes `SUB SP, SP, #imm12[, LSL #12]` (`0xD100_03FF` / `0xD140_03FF`); returns bytes or `0`.
    pub static fun decodeSubSpImm(_ w: u32) -> u64
    spec { effects no_alloc, no_recursion } {
        if (w & 0xFF80_03FF) != 0xD100_03FF {
            return 0
        }
        let imm12 = ((w >> 10) & 0xFFF) as u64
        let shifted: bool = ((w >> 22) & 1) != 0
        shifted ? (imm12 << 12) : imm12
    }

    /// Pattern 2a: Decodes pre-indexed `STP ..., [SP, #-imm7]!` (GPR `32/64` & FP/SIMD `S/D/Q`); returns negative offset magnitude or `0`.
    pub static fun decodeStpPreSp(_ w: u32) -> u64
    spec { effects no_alloc, no_recursion } {
        // STP (pre-index): op[29:22] = 0b101_00110 (GPR) or 0b101_10110 (FP/SIMD), L=0, Rn=31 (SP).
        if (w & 0x3BC0_03E0) != 0x2980_03E0 {
            return 0
        }
        let imm7: u32 = (w >> 15) & 0x7F
        if (imm7 & 0x40) == 0 {
            return 0
        }
        let mag = (128 -% imm7) as u64
        let opc: u32 = (w >> 30) & 3
        let isSimd: bool = ((w >> 26) & 1) != 0
        let scale: u64 = isSimd ? (4 << (opc as u64)) : (opc == 2 ? 8 : 4)
        mag *% scale
    }

    /// Pattern 2b: Decodes pre-indexed `STR ..., [SP, #-imm9]!` (GPR 64-bit `0xF800_0C00` / 32-bit `0xB800_0C00` / FP `0xFC00_0C00`); returns magnitude or `0`.
    pub static fun decodeStrPreSp(_ w: u32) -> u64
    spec { effects no_alloc, no_recursion } {
        if (w & 0x3B20_0FE0) != 0x3800_0FE0 {
            return 0
        }
        let imm9: u32 = (w >> 12) & 0x1FF
        if (imm9 & 0x100) == 0 {
            return 0
        }
        (512 -% imm9) as u64
    }

    /// Pattern 3 helper: Decodes `MOVZ X9, #imm16[, LSL #(hw*16)]` (`Rd == 9`, `sf == 1`, `opc == 10`).
    private static fun isMovzX9(_ w: u32) -> bool spec { effects no_alloc, no_recursion } {
        (w & 0xFF80_001F) == 0xD280_0009
    }

    /// Pattern 3 helper: Decodes `MOVK X9, #imm16, LSL #(hw*16)` (`Rd == 9`, `sf == 1`, `opc == 11`).
    private static fun isMovkX9(_ w: u32) -> bool spec { effects no_alloc, no_recursion } {
        (w & 0xFF80_001F) == 0xF280_0009
    }

    /// Pattern 3 helper: Returns `true` for `SUB SP, SP, X9[, UXTX #0]` (`0xCB29_63FF`).
    pub static fun isSubSpX9(_ w: u32) -> bool spec { effects no_alloc, no_recursion } {
        w == 0xCB29_63FF
    }

    /// Returns `true` iff `w` is an ARM64 `BL` (branch with link) instruction (`0x9400_0000`).
    private static fun isBranchLink(_ w: u32) -> bool spec { effects no_alloc, no_recursion } {
        (w & 0xFC00_0000) == 0x9400_0000
    }

    /// Returns `true` iff `w` is `MSR DIT, #1` (`0xD503_415F`).
    pub static fun isMsrDitEnable(_ w: u32) -> bool spec { effects no_alloc, no_recursion } {
        w == 0xD503_415F
    }

    /// Returns `true` iff `w` is `MSR DIT, Xn` (`0xD51B_42A0..0xD51B_42BF`).
    pub static fun isMsrDitRestore(_ w: u32) -> bool spec { effects no_alloc, no_recursion } {
        (w & 0xFFFF_FFE0) == 0xD51B_42A0
    }

    /// Returns `true` iff `w` is `BRK #imm16` (`(w & 0xFFE0_001F) == 0xD420_0000`).
    pub static fun isBrkTrap(_ w: u32) -> bool spec { effects no_alloc, no_recursion } {
        (w & 0xFFE0_001F) == 0xD420_0000
    }

    /// Updates tracked `x9` immediate state across `MOVZ X9` / `MOVK X9` / `BL ___chkstk_darwin` / `SUB SP, SP, X9`.
    /// Returns bytes allocated when `SUB SP, SP, X9` fires, or `0` otherwise.
    private static fun stepChkstkTracker(_ w: u32, x9Val: inout Span<u64>, x9Valid: inout Span<u8>) -> u64
    spec { effects no_alloc, no_recursion; requires x9Val.count >= 1 && x9Valid.count >= 1 } {
        if Arm64BudgetDecode.isMovzX9(w) {
            let imm = ((w >> 5) & 0xFFFF) as u64
            let hw = ((w >> 21) & 3) as u64
            x9Val[0] = imm << (hw *% 16)
            x9Valid[0] = 1
            return 0
        }
        if Arm64BudgetDecode.isMovkX9(w) && x9Valid[0] != 0 {
            let imm = ((w >> 5) & 0xFFFF) as u64
            let hw = ((w >> 21) & 3) as u64
            let shift: u64 = hw *% 16
            let clearMask: u64 = ~((0xFFFF as u64) << shift)
            x9Val[0] = (x9Val[0] & clearMask) | (imm << shift)
            return 0
        }
        if Arm64BudgetDecode.isSubSpX9(w) && x9Valid[0] != 0 {
            let bytes: u64 = x9Val[0]
            x9Valid[0] = 0
            return bytes
        }
        if !Arm64BudgetDecode.isBranchLink(w) && (w & 0x1F) == 9 {
            x9Valid[0] = 0
        }
        0
    }

    /// Scans one ARM64 function slice `insns[start..end)` (32-bit little-endian instruction words),
    /// decoding prologue stack bytes (first 32 insns, all 3 patterns), `insnCount`, `ditPairs`, and `trapCount`.
    pub static fun decodeFunction(_ insns: Span<u32>, start: usize, end limit: usize) -> Arm64FnBudget
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= insns.count && limit <= 1_000_000
    } {
        let count: usize = limit -% start
        var stackBytes: u64 = 0
        var ditEnables: u32 = 0
        var traps: u32 = 0
        var x9Val = Span<u64>(stack: 1)
        x9Val[0] = 0
        var x9Valid = Span<u8>(stack: 1)
        x9Valid[0] = 0
        let prologueCap: usize = count < 32 ? count : 32

        for i in 0..count {
            let w: u32 = insns[start +% i]
            if i < prologueCap {
                stackBytes +%= Arm64BudgetDecode.decodeSubSpImm(w)
                stackBytes +%= Arm64BudgetDecode.decodeStpPreSp(w)
                stackBytes +%= Arm64BudgetDecode.decodeStrPreSp(w)
                stackBytes +%= Arm64BudgetDecode.stepChkstkTracker(w, &x9Val, &x9Valid)
            }
            if Arm64BudgetDecode.isMsrDitEnable(w) { ditEnables +%= 1 }
            if Arm64BudgetDecode.isBrkTrap(w) { traps +%= 1 }
        }
        Arm64FnBudget(insnCount: count as u32, localStackBytes: stackBytes, ditPairs: ditEnables, trapCount: traps)
    }

    /// Checks a decoded function against `@budget(maxInsns:, maxStackBytes:, maxDitPairs:, maxTraps:)`.
    /// Returns a 4-bit violation mask (`0` = pass; `1`=insns, `2`=stack, `4`=ditPairs, `8`=traps).
    pub static fun checkBudget(
        _ b: Arm64FnBudget,
        totalStackBytes: u64,
        maxInsns: u32,
        maxStackBytes: u64,
        maxDitPairs: u32,
        maxTraps: u32
    ) -> u32
    spec { effects no_alloc, no_recursion; ensures result <= 15 } {
        var mask: u32 = 0
        if maxInsns > 0 && b.insnCount > maxInsns { mask = mask | 1 }
        if maxStackBytes > 0 && totalStackBytes > maxStackBytes { mask = mask | 2 }
        if maxDitPairs > 0 && b.ditPairs > maxDitPairs { mask = mask | 4 }
        if b.trapCount > maxTraps { mask = mask | 8 }
        mask
    }

    /// Computes one bottom-up relaxation step `outTotal[u] = max(outTotal[u], localFrames[u] + outTotal[v])`.
    private static fun relaxStackStep(
        fnCount: usize, _ rowPtr: Span<u32>, _ colIdx: Span<u32>, _ localFrames: Span<u64>, outTotal: inout Span<u64>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires fnCount <= 8_192 && fnCount <= localFrames.count && fnCount <= outTotal.count
    } {
        var changed = false
        for u in 0..fnCount {
            if u + 1 >= rowPtr.count { continue }
            let start = rowPtr[u] as usize
            let end = rowPtr[u + 1] as usize
            if start > end || end > colIdx.count { continue }
            for e in start..end {
                let v = colIdx[e] as usize
                if v < fnCount {
                    let cand: u64 = localFrames[u] +% outTotal[v]
                    if cand > outTotal[u] {
                        outTotal[u] = cand
                        changed = true
                    }
                }
            }
        }
        changed
    }

    /// Computes **transitive call-graph max stack depth** `outTotal[u] = localFrames[u] + max_{v in callees(u)} outTotal[v]`
    /// over a non-recursive CSR call DAG (`fnCount <= 8_192`).
    /// Returns the maximum transitive stack depth across all functions, or `cycleSentinel()` (`0xFFFF_FFFF_FFFF_FFFF`)
    /// fail-closed if the call graph contains a cycle or exceeds `maxFunctions()`.
    pub static fun transitiveStackBytes(
        fnCount: usize,
        _ rowPtr: Span<u32>,
        _ colIdx: Span<u32>,
        _ localFrames: Span<u64>,
        outTotal: inout Span<u64>
    ) -> u64
    spec {
        effects no_alloc, no_recursion
    } {
        if fnCount > Arm64BudgetDecode.maxFunctions() || fnCount > localFrames.count || fnCount > outTotal.count {
            return Arm64BudgetDecode.cycleSentinel()
        }
        if fnCount == 0 {
            return 0
        }
        for u in 0..fnCount {
            outTotal[u] = localFrames[u]
        }
        // Bellman-Ford-style longest-path relaxation on DAG terminates in <= fnCount - 1 passes;
        // if pass `fnCount` still strictly increases any entry, a positive-weight cycle exists -> fail closed!
        var converged = false
        for _pass in 0..fnCount {
            if !Arm64BudgetDecode.relaxStackStep(fnCount: fnCount, rowPtr, colIdx, localFrames, &outTotal) {
                converged = true
                break
            }
        }
        if !converged {
            return Arm64BudgetDecode.cycleSentinel()
        }
        var maxDepth: u64 = 0
        for u in 0..fnCount {
            if outTotal[u] > maxDepth {
                maxDepth = outTotal[u]
            }
        }
        maxDepth
    }
}

test "Arm64BudgetDecode decodes all 3 ARM64 prologue patterns (incl. 134 KiB ___chkstk_darwin), DIT, BRK & transitive DAG stack" {
    // 1. Pattern 1 (SUB SP, #imm12 + LSL #12) + Pattern 2 (STP x29,x30 + STP d8,d9 + STR x30) + MSR DIT + BRK
    var p12 = Span<u32>(stack: 8)
    p12[0] = 0xA9BF_7BFD // stp x29, x30, [sp, #-16]!  (+16)
    p12[1] = 0x6DBE_27E8 // stp d8, d9, [sp, #-32]!    (+32)
    p12[2] = 0xF81F_0FFE // str x30, [sp, #-16]!       (+16)
    p12[3] = 0xD101_03FF // sub sp, sp, #64            (+64)
    p12[4] = 0xD140_23FF // sub sp, sp, #8, lsl #12    (+32768)
    p12[5] = 0xD503_415F // msr DIT, #1                (ditPairs += 1)
    p12[6] = 0xD51B_42A8 // msr DIT, x8
    p12[7] = 0xD420_0020 // brk #1                     (trapCount += 1)
    let b12: Arm64FnBudget = Arm64BudgetDecode.decodeFunction(p12, start: 0, end: 8)
    expect(b12.insnCount == 8 && b12.localStackBytes == 32_896 && b12.ditPairs == 1 && b12.trapCount == 1)

    // 2. Pattern 3: 134 KiB macOS Darwin ___chkstk_darwin prologue (0x21800 = 137,216 B + 16 B stp = 137,232 B!)
    var p134 = Span<u32>(stack: 6)
    p134[0] = 0xA9BF_7BFD // stp x29, x30, [sp, #-16]!  (+16)
    p134[1] = 0xD283_0009 // movz x9, #0x1800           (6144)
    p134[2] = 0xF2A0_0049 // movk x9, #0x2, lsl #16     (0x21800 = 137216)
    p134[3] = 0x9400_0000 // bl ___chkstk_darwin
    p134[4] = 0xCB29_63FF // sub sp, sp, x9             (+137216)
    p134[5] = 0xD503_415F // msr DIT, #1
    let b134: Arm64FnBudget = Arm64BudgetDecode.decodeFunction(p134, start: 0, end: 6)
    expect(b134.localStackBytes == 137_232 && b134.ditPairs == 1 && b134.trapCount == 0)
    // Negative budget test: 137 KiB frame MUST violate @budget(maxStackBytes: 32768) (mask bit 2)!
    let vio: u32 = Arm64BudgetDecode.checkBudget(b134, totalStackBytes: b134.localStackBytes, maxInsns: 600, maxStackBytes: 32_768, maxDitPairs: 1, maxTraps: 0)
    expect(vio == 2)

    // 3. Transitive DAG stack depth: fn 0 (1 KiB) -> fn 1 (4 KiB) & fn 2 (2 KiB -> fn 3 (64 KiB)) => max = 67 KiB!
    var rp = Span<u32>(stack: 5)
    rp[0] = 0
    rp[1] = 2
    rp[2] = 2
    rp[3] = 3
    rp[4] = 3
    var ci = Span<u32>(stack: 3)
    ci[0] = 1
    ci[1] = 2
    ci[2] = 3
    var frames = Span<u64>(stack: 4)
    frames[0] = 1_024
    frames[1] = 4_096
    frames[2] = 2_048
    frames[3] = 65_536
    var total = Span<u64>(stack: 4)
    let maxD: u64 = Arm64BudgetDecode.transitiveStackBytes(fnCount: 4, rp, ci, frames, &total)
    expect(maxD == 68_608 && total[0] == 68_608 && total[1] == 4_096 && total[2] == 67_584 && total[3] == 65_536)

    // 4. Cycle in call graph MUST fail closed with cycleSentinel()!
    var crp = Span<u32>(stack: 3)
    crp[0] = 0
    crp[1] = 1
    crp[2] = 2
    var cci = Span<u32>(stack: 2)
    cci[0] = 1
    cci[1] = 0
    expect(Arm64BudgetDecode.transitiveStackBytes(fnCount: 2, crp, cci, frames, &total) == Arm64BudgetDecode.cycleSentinel())
}
