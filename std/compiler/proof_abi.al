/// `al.std.compiler.proof_abi` — Formally verified Study 31 Universal Binary Acceleration
/// decision passes (`proven`, `no_alloc`, `no_recursion`), directly implementing
/// `docs/research/31-universal-binary-acceleration-bsota-5pass.md` for `compiler/`:
/// - `coalesceHighWaterBounds`: intra-block high-water `cmp len, #MAX` bounds coalescing.
/// - `planStructAbi`: compact exact-size register struct ABI (`<= 32 B` `fastcc` vs C ABI vs `sret`).
/// - `planThrowsAbi`: zero-global thread-safe register `throws(E)` ABI (`{ i64, i64 }` / `{ i64, i64, i64 }`).
/// - `planColdPreserveMost`: `preserve_most` cold outlining gate (`arm64`/`x64` only, never `wasm32`/`native fun`).
///
/// ```al
/// let offs: Span<u64> = [0, 14, 15, 16, 22]
/// let plan: HighWaterBoundsPlan = ProofAbi.coalesceHighWaterBounds(offs, count: 5, lenLo: 23, hasMutatingCall: false, isSecretOrCt: false)
/// plan.canCoalesce && plan.checksEliminated == 5
/// ```
proven mod al.std.compiler.proof_abi

/// Target architecture codes for Study 31 ABI & calling-convention planning.
pub struct AbiTargetArch: Sendable {
    /// ARM64 / AArch64 (`0`, supports `preserve_most` & `fastcc`).
    pub static let arm64: u8 = 0
    /// x86-64 / AMD64 (`1`, supports `preserve_most` & `fastcc`).
    pub static let x64: u8 = 1
    /// WebAssembly 32-bit (`2`, no `preserve_most` calling convention).
    pub static let wasm32: u8 = 2
}

/// Exact struct passing/returning ABI strategy emitted by `ProofAbi.planStructAbi`.
pub struct StructAbiKind: Sendable {
    /// Exact-size register tuple (`<= 32 B`, `<= 4` fields) under internal `fastcc` (`0`).
    pub static let registerFastcc: u8 = 0
    /// Exact-size 2-register tuple (`<= 16 B`, `<= 2` fields) under standard C ABI (`1`).
    pub static let registerCAbi: u8 = 1
    /// Exact-size indirect `sret` pointer (no `512 B` `%al_obj` over-allocation) (`2`).
    pub static let indirectSret: u8 = 2
    /// Platform standard C ABI required for `native fun` / `extern "C"` (`3`).
    pub static let cAbiStandard: u8 = 3
}

/// Zero-global thread-safe `throws(E)` lowering strategy emitted by `ProofAbi.planThrowsAbi`.
pub struct ThrowsAbiKind: Sendable {
    /// 2-register `{ i64 val, i64 errTag }` in `x0, x1` (`0`, zero globals, `memory(none)`-compatible).
    pub static let registerPair: u8 = 0
    /// 3-register `{ i64 v0, i64 v1, i64 errTag }` in `x0..x2` (`1`, zero globals).
    pub static let registerTriple: u8 = 1
    /// Exact-size `sret` payload + register error tag (`2`, zero globals, 100% thread-safe).
    pub static let sretWithErrorTag: u8 = 2
    /// C-ABI out-parameter error slot for `extern "C"` / `native fun` boundaries (`3`).
    pub static let cAbiOutParam: u8 = 3
}

/// Intra-block high-water bounds coalescing plan emitted by `ProofAbi.coalesceHighWaterBounds`.
pub struct HighWaterBoundsPlan: Sendable {
    /// `true` iff sequential constant-offset accesses can collapse into `0` or `1` hoisted check.
    pub let canCoalesce: bool
    /// Maximum constant offset accessed across the basic block (`cmp len, #maxOffset`).
    pub let maxOffset: u64
    /// `true` iff 1 hoisted `len > maxOffset` check is still required (`false` when `lenLo > maxOffset`).
    pub let needsSingleCheck: bool
    /// Number of redundant `brk #0x1` bounds checks eliminated in this basic block.
    pub let checksEliminated: usize
}

#assert(reflect.sizeOf(HighWaterBoundsPlan) == 32)
#assert(reflect.alignOf(HighWaterBoundsPlan) == 8)
#assert(reflect.hasField(HighWaterBoundsPlan, "maxOffset"))
#assert(reflect.hasField(HighWaterBoundsPlan, "checksEliminated"))
#assert(reflect.isValueType(HighWaterBoundsPlan))

/// Verified Study 31 Universal Binary Acceleration ABI & Bounds-Coalescing Planner (`proven`).
pub struct ProofAbi: Sendable {
    /// Study 31: Certifies intra-block high-water bounds coalescing for `offsets[0..count)` on a
    /// single non-mutated `Span` inside one basic block.
    /// Fails closed (`canCoalesce: false`, `0` eliminated) when `hasMutatingCall`, `isSecretOrCt`,
    /// `count == 0`, or `maxOffset == u64.max`.
    /// When `lenLo > maxOffset`, eliminates ALL `count` checks (`needsSingleCheck: false`);
    /// otherwise hoists 1 check `len > maxOffset` and eliminates `count - 1` checks.
    pub static fun coalesceHighWaterBounds(
        _ offsets: Span<u64>,
        count: usize,
        lenLo: u64,
        hasMutatingCall: bool,
        isSecretOrCt: bool
    ) -> HighWaterBoundsPlan
    spec {
        effects no_alloc, no_recursion
        requires count <= offsets.count && count <= 1_024
        ensures (isSecretOrCt || hasMutatingCall || count == 0) ==> !result.canCoalesce
        ensures result.checksEliminated <= count
    } {
        if isSecretOrCt || hasMutatingCall || count == 0 {
            return HighWaterBoundsPlan(canCoalesce: false, maxOffset: 0, needsSingleCheck: true, checksEliminated: 0)
        }
        var maxOff: u64 = offsets[0]
        for i in 1..count {
            if offsets[i] > maxOff {
                maxOff = offsets[i]
            }
        }
        if maxOff == 0xFFFF_FFFF_FFFF_FFFF {
            return HighWaterBoundsPlan(canCoalesce: false, maxOffset: maxOff, needsSingleCheck: true, checksEliminated: 0)
        }
        if lenLo > maxOff {
            return HighWaterBoundsPlan(canCoalesce: true, maxOffset: maxOff, needsSingleCheck: false, checksEliminated: count)
        }
        if count <= 1 {
            return HighWaterBoundsPlan(canCoalesce: false, maxOffset: maxOff, needsSingleCheck: true, checksEliminated: 0)
        }
        HighWaterBoundsPlan(canCoalesce: true, maxOffset: maxOff, needsSingleCheck: true, checksEliminated: count -% 1)
    }

    /// Study 31: Selects the exact struct passing/returning ABI (replacing `512 B` `%al_obj`).
    /// Never uses `fastcc` across `isNativeFfi == true` boundaries.
    pub static fun planStructAbi(
        byteSize: u32,
        fieldCount: u32,
        isInternal: bool,
        isNativeFfi: bool
    ) -> u8
    spec {
        effects no_alloc, no_recursion
        ensures isNativeFfi ==> result == 3
    } {
        if isNativeFfi {
            return StructAbiKind.cAbiStandard
        }
        if byteSize == 0 {
            return StructAbiKind.registerFastcc
        }
        if isInternal && byteSize <= 32 && fieldCount <= 4 {
            return StructAbiKind.registerFastcc
        }
        if byteSize <= 16 && fieldCount <= 2 {
            return StructAbiKind.registerCAbi
        }
        StructAbiKind.indirectSret
    }

    /// Study 31: Selects zero-global thread-safe register `throws(E)` lowering (`1.23x` speedup,
    /// fixes multithreaded `@__al_err_flag` race, unlocks `memory(none)` purity).
    pub static fun planThrowsAbi(payloadBytes: u32, errorBytes: u32, isNativeFfi: bool) -> u8
    spec {
        effects no_alloc, no_recursion
        ensures isNativeFfi ==> result == 3
    } {
        if isNativeFfi {
            return ThrowsAbiKind.cAbiOutParam
        }
        if payloadBytes <= 8 && errorBytes <= 8 {
            return ThrowsAbiKind.registerPair
        }
        if payloadBytes <= 16 && errorBytes <= 8 {
            return ThrowsAbiKind.registerTriple
        }
        ThrowsAbiKind.sretWithErrorTag
    }

    /// Study 31: Certifies LLVM `preserve_most` calling convention eligibility for cold error /
    /// `Array.grow` / trap outlining (`1.18x`, `-50%` hot-loop spills on ARM64).
    /// Strictly allowed ONLY on `arm64`/`x64`, never on `wasm32`, never on `native fun`, and
    /// never on `secret` / `constant_time` paths (`CT-6`).
    pub static fun planColdPreserveMost(
        isColdPath: bool,
        isNativeFfi: bool,
        targetArch: u8,
        isSecretOrCt: bool
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures (!isColdPath || isNativeFfi || isSecretOrCt || targetArch == 2) ==> !result
    } {
        if !isColdPath || isNativeFfi || isSecretOrCt {
            return false
        }
        targetArch == AbiTargetArch.arm64 || targetArch == AbiTargetArch.x64
    }
}

suite "al.std.compiler.proof_abi — Study 31 High-Water Bounds, Compact ABI, Reg Throws & preserve_most" {
    test "coalesces sequential constant-offset Span checks and fails closed on mutation or secret" {
        let offs: Span<u64> = [0, 14, 15, 16, 22]
        // Unknown lenLo=0: hoists 1 check `len > 22`, eliminates 4 of 5 `brk #0x1` branches
        let p1: HighWaterBoundsPlan = ProofAbi.coalesceHighWaterBounds(offs, count: 5, lenLo: 0, hasMutatingCall: false, isSecretOrCt: false)
        expect(p1.canCoalesce && p1.maxOffset == 22 && p1.needsSingleCheck && p1.checksEliminated == 4)

        // Proven lenLo=23 > 22: eliminates ALL 5 checks (`needsSingleCheck == false`)
        let p2: HighWaterBoundsPlan = ProofAbi.coalesceHighWaterBounds(offs, count: 5, lenLo: 23, hasMutatingCall: false, isSecretOrCt: false)
        expect(p2.canCoalesce && !p2.needsSingleCheck && p2.checksEliminated == 5)

        // Intervening mutating call or secret CT-6 context MUST fail closed (`canCoalesce == false`)
        let pMut: HighWaterBoundsPlan = ProofAbi.coalesceHighWaterBounds(offs, count: 5, lenLo: 23, hasMutatingCall: true, isSecretOrCt: false)
        let pSec: HighWaterBoundsPlan = ProofAbi.coalesceHighWaterBounds(offs, count: 5, lenLo: 23, hasMutatingCall: false, isSecretOrCt: true)
        expect(!pMut.canCoalesce && pMut.checksEliminated == 0)
        expect(!pSec.canCoalesce && pSec.checksEliminated == 0)
    }

    test "plans exact register struct ABI, zero-global register throws(E) & target-safe preserve_most" {
        // 16B 2-field internal struct -> fastcc registers; 16B public -> C ABI 2-reg; 64B -> exact sret; FFI -> cAbiStandard
        expect(ProofAbi.planStructAbi(byteSize: 16, fieldCount: 2, isInternal: true, isNativeFfi: false) == StructAbiKind.registerFastcc)
        expect(ProofAbi.planStructAbi(byteSize: 32, fieldCount: 4, isInternal: true, isNativeFfi: false) == StructAbiKind.registerFastcc)
        expect(ProofAbi.planStructAbi(byteSize: 16, fieldCount: 2, isInternal: false, isNativeFfi: false) == StructAbiKind.registerCAbi)
        expect(ProofAbi.planStructAbi(byteSize: 64, fieldCount: 8, isInternal: true, isNativeFfi: false) == StructAbiKind.indirectSret)
        expect(ProofAbi.planStructAbi(byteSize: 16, fieldCount: 2, isInternal: true, isNativeFfi: true) == StructAbiKind.cAbiStandard)

        // Register throws(E) eliminates global @__al_err_flag
        expect(ProofAbi.planThrowsAbi(payloadBytes: 8, errorBytes: 4, isNativeFfi: false) == ThrowsAbiKind.registerPair)
        expect(ProofAbi.planThrowsAbi(payloadBytes: 16, errorBytes: 8, isNativeFfi: false) == ThrowsAbiKind.registerTriple)
        expect(ProofAbi.planThrowsAbi(payloadBytes: 64, errorBytes: 8, isNativeFfi: false) == ThrowsAbiKind.sretWithErrorTag)
        expect(ProofAbi.planThrowsAbi(payloadBytes: 8, errorBytes: 4, isNativeFfi: true) == ThrowsAbiKind.cAbiOutParam)

        // preserve_most cold outlining: ARM64 & x64 OK; WASM32, native FFI, hot path, and secret CT-6 FORBIDDEN
        expect(ProofAbi.planColdPreserveMost(isColdPath: true, isNativeFfi: false, targetArch: AbiTargetArch.arm64, isSecretOrCt: false))
        expect(ProofAbi.planColdPreserveMost(isColdPath: true, isNativeFfi: false, targetArch: AbiTargetArch.x64, isSecretOrCt: false))
        expect(!ProofAbi.planColdPreserveMost(isColdPath: true, isNativeFfi: false, targetArch: AbiTargetArch.wasm32, isSecretOrCt: false))
        expect(!ProofAbi.planColdPreserveMost(isColdPath: true, isNativeFfi: true, targetArch: AbiTargetArch.arm64, isSecretOrCt: false))
        expect(!ProofAbi.planColdPreserveMost(isColdPath: true, isNativeFfi: false, targetArch: AbiTargetArch.arm64, isSecretOrCt: true))
        expect(!ProofAbi.planColdPreserveMost(isColdPath: false, isNativeFfi: false, targetArch: AbiTargetArch.arm64, isSecretOrCt: false))
    }
}
