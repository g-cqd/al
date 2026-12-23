/// `al.std.compiler.sota_pipeline` — Formally verified Section 2 & Section 3 SOTA compiler
/// pipeline planners (`proven`, `no_alloc`, `no_recursion`) ready for `compiler/driver/` &
/// `compiler/emit/` wiring (`docs/architecture/sota-compiler-audit-4pass.md`):
/// - **W10 (`encodeLlvmRange`):** Wrap-safe LLVM half-open `!range !{iN lo, iN upper}` encoder
///   matching `api[109..114]` (`LLVMSetMetadata`) with strict `CT-6` secret suppression.
/// - **W11 / W12 (`planReleasePipeline`):** ThinLTO (`thinlto-pre-link<O3>`) and PGO
///   (`pgo-instr-gen` / `pgo-instr-use`) pipeline mode validation for `al_pure_llvm_opt.al`.
/// - **W13 (`planEgraphBudget`):** Bounded acyclic e-graph saturation budget (zero compile-time blowup, CT-6 safe).
/// - **W14 (`canUseTpdeFast`):** Single-pass `TPDE` fast-dev backend eligibility gate (`--fast` / `al dev`).
///
/// ```al
/// let r: LlvmRangeMeta = SotaPipeline.encodeLlvmRange(lo: 0, hi: 80, bitWidth: 64, isSecretOrCt: false)
/// r.valid && r.lo == 0 && r.upper == 81
/// ```
proven mod al.std.compiler.sota_pipeline

/// LTO mode codes for `SotaPipeline.planReleasePipeline`.
pub struct LtoMode: Sendable {
    /// Disabled (`0`, default per-shard `-O2/-O3`).
    pub static let none: u8 = 0
    /// Multi-core bitcode shards + ThinLTO (`--lto=thin`) (`1`).
    pub static let thin: u8 = 1
    /// Single monolithic module (`--whole-program` / `--lto=full`) (`2`).
    pub static let full: u8 = 2
}

/// Profile-Guided Optimization mode codes for `SotaPipeline.planReleasePipeline`.
pub struct PgoMode: Sendable {
    /// Disabled (`0`).
    pub static let none: u8 = 0
    /// Instrumentation profile generation (`--pgo-gen`) (`1`).
    pub static let instrGen: u8 = 1
    /// Instrumentation or sample profile consumption (`--pgo-use`) (`2`).
    pub static let useProfile: u8 = 2
}

/// Release pipeline plan returned by `SotaPipeline.planReleasePipeline`.
pub struct ReleasePipelinePlan: Sendable {
    /// `true` iff `(optLevel, ltoMode, pgoMode)` is a valid combination.
    pub let valid: bool
    /// `true` iff shards should emit LLVM bitcode (`.bc`) instead of native `.o` for ThinLTO.
    pub let emitBitcodeShards: bool
    /// `true` iff LLVM PassBuilder should configure PGO instrumentation or profile ingestion.
    pub let enablePgo: bool
    /// Canonical pipeline ID (`0=O0`, `1=O1`, `2=O2`, `3=O3`, `4=thinlto-pre-link<O2>`, `5=thinlto-pre-link<O3>`).
    pub let pipelineId: u8
}

/// Verified LLVM half-open `!range !{iN lo, iN upper}` metadata bounds (`valid == false` when suppressed).
pub struct LlvmRangeMeta: Sendable {
    /// `true` iff `!range` is sound, non-full-domain, and permitted under `CT-6`.
    pub let valid: bool
    /// Inclusive lower bound (`lo`).
    pub let lo: u64
    /// Exclusive half-open upper bound `(hi + 1) mod 2^bitWidth` (wraps `uMax -> 0` legally in LLVM IR).
    pub let upper: u64
}

/// Formally verified SOTA compiler pipeline decision engine (`proven`, `no_alloc`, `no_recursion`).
pub struct SotaPipeline: Sendable {
    /// Returns unsigned max for `bitWidth` (`8`, `16`, `32`, `64`), or `0` if invalid.
    private static fun uMaxForBits(_ bitWidth: u32) -> u64
    spec { effects no_alloc, no_recursion } {
        switch bitWidth {
            case 8 { 255 }
            case 16 { 65_535 }
            case 32 { 4_294_967_295 }
            case 64 { 0xFFFF_FFFF_FFFF_FFFF }
            default { 0 }
        }
    }

    /// W10: Encodes a formally verified closed unsigned interval `[lo, hi]` at `bitWidth` into
    /// LLVM-legal half-open `!range !{iN lo, iN upper}` (`upper = (hi + 1) mod 2^W`).
    /// Rejects full-domain intervals (`lo == 0 && hi == uMax`, illegal in LLVM verifier),
    /// empty/inverted intervals (`lo > hi`), and ALL `secret` / `constant_time` values (`CT-6`).
    pub static fun encodeLlvmRange(
        lo: u64,
        hi: u64,
        bitWidth: u32,
        isSecretOrCt: bool
    ) -> LlvmRangeMeta
    spec {
        effects no_alloc, no_recursion
        ensures isSecretOrCt ==> !result.valid
        ensures (lo > hi) ==> !result.valid
    } {
        let uMax: u64 = SotaPipeline.uMaxForBits(bitWidth)
        if isSecretOrCt || uMax == 0 || lo > hi || hi > uMax {
            return LlvmRangeMeta(valid: false, lo: 0, upper: 0)
        }
        // LLVM forbids full-set !range (e.g. [0, 0) where lo == upper).
        if lo == 0 && hi == uMax {
            return LlvmRangeMeta(valid: false, lo: 0, upper: 0)
        }
        let upper: u64 = hi == uMax ? 0 : (hi +% 1)
        if upper == lo {
            return LlvmRangeMeta(valid: false, lo: 0, upper: 0)
        }
        LlvmRangeMeta(valid: true, lo: lo, upper: upper)
    }

    /// W11 + W12: Validates and plans ThinLTO (`LtoMode.thin`) and PGO (`PgoMode.*`) compilation.
    /// Rejects ThinLTO or PGO at `-O0` (requires `optLevel >= 2`) and rejects invalid enum codes.
    pub static fun planReleasePipeline(
        optLevel: u32,
        ltoMode: u8,
        pgoMode: u8,
        isWasmTarget: bool
    ) -> ReleasePipelinePlan
    spec {
        effects no_alloc, no_recursion
        ensures (optLevel > 3 || ltoMode > 2 || pgoMode > 2) ==> !result.valid
    } {
        if optLevel > 3 || ltoMode > 2 || pgoMode > 2 {
            return ReleasePipelinePlan(valid: false, emitBitcodeShards: false, enablePgo: false, pipelineId: 0)
        }
        if (ltoMode == LtoMode.thin || pgoMode != PgoMode.none) && optLevel < 2 {
            return ReleasePipelinePlan(valid: false, emitBitcodeShards: false, enablePgo: false, pipelineId: 0)
        }
        if pgoMode != PgoMode.none && isWasmTarget {
            return ReleasePipelinePlan(valid: false, emitBitcodeShards: false, enablePgo: false, pipelineId: 0)
        }
        let useThin: bool = ltoMode == LtoMode.thin && !isWasmTarget
        let pid: u8 = useThin
            ? (optLevel == 3 ? 5 : 4)
            : (optLevel as u8)
        ReleasePipelinePlan(valid: true, emitBitcodeShards: useThin, enablePgo: pgoMode != PgoMode.none, pipelineId: pid)
    }

    /// W13: Computes a bounded pre-LLVM e-graph saturation iteration cap (`0..=8`).
    /// Returns `0` for `-O0`, huge functions (`> 2048` IR insts), or `secret` / `constant_time` (`CT-6`).
    pub static fun planEgraphBudget(instCount: usize, optLevel: u32, isSecretOrCt: bool) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result <= 8
        ensures (isSecretOrCt || optLevel < 2) ==> result == 0
    } {
        if isSecretOrCt || optLevel < 2 || instCount == 0 || instCount > 2_048 {
            return 0
        }
        optLevel >= 3 ? 8 : 4
    }

    /// W14: Authorizes bypassing LLVM FastISel via `TpdeArm64`/`TpdeX86_64` + `TpdeObjWriter`
    /// during `al build --fast` / `al dev` (`optLevel == 0`, native `arm64`/`x64` only,
    /// no inline asm, no Objective-C/Metal bridge, and never on `secret` / `constant_time`).
    pub static fun canUseTpdeFast(
        optLevel: u32,
        targetArch: u8,
        hasInlineAsm: bool,
        hasObjcMetal: bool,
        isSecretOrCt: bool
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures (optLevel != 0 || hasInlineAsm || hasObjcMetal || isSecretOrCt || targetArch > 1) ==> !result
    } {
        optLevel == 0 && targetArch <= 1 && !hasInlineAsm && !hasObjcMetal && !isSecretOrCt
    }
}

suite "al.std.compiler.sota_pipeline — W10-W14 !range, ThinLTO, PGO, E-Graph & TPDE Gates" {
    test "W10 encodeLlvmRange handles wrap-safe u8/u64 bounds, rejects full-domain & enforces CT-6" {
        // [0, 80] in u64 -> half-open [0, 81)
        let r80: LlvmRangeMeta = SotaPipeline.encodeLlvmRange(lo: 0, hi: 80, bitWidth: 64, isSecretOrCt: false)
        expect(r80.valid && r80.lo == 0 && r80.upper == 81)
        // [1, 255] in u8 -> half-open [1, 0) (wraps 255+1 -> 0 legally in LLVM)
        let rWrap: LlvmRangeMeta = SotaPipeline.encodeLlvmRange(lo: 1, hi: 255, bitWidth: 8, isSecretOrCt: false)
        expect(rWrap.valid && rWrap.lo == 1 && rWrap.upper == 0)
        // Full domain [0, 255] MUST be rejected (illegal in LLVM verifier)
        expect(!SotaPipeline.encodeLlvmRange(lo: 0, hi: 255, bitWidth: 8, isSecretOrCt: false).valid)
        // Secret value MUST be rejected (CT-6 firewall)
        expect(!SotaPipeline.encodeLlvmRange(lo: 0, hi: 80, bitWidth: 64, isSecretOrCt: true).valid)
    }

    test "W11-W14 planReleasePipeline, planEgraphBudget & canUseTpdeFast enforce exact safety guards" {
        let thinO3: ReleasePipelinePlan = SotaPipeline.planReleasePipeline(optLevel: 3, ltoMode: LtoMode.thin, pgoMode: PgoMode.useProfile, isWasmTarget: false)
        expect(thinO3.valid && thinO3.emitBitcodeShards && thinO3.enablePgo && thinO3.pipelineId == 5)
        // ThinLTO at -O0 rejected
        expect(!SotaPipeline.planReleasePipeline(optLevel: 0, ltoMode: LtoMode.thin, pgoMode: PgoMode.none, isWasmTarget: false).valid)
        // PGO on wasm32 rejected
        expect(!SotaPipeline.planReleasePipeline(optLevel: 3, ltoMode: LtoMode.none, pgoMode: PgoMode.instrGen, isWasmTarget: true).valid)

        // E-graph budget bounded and CT-6 gated
        expect(SotaPipeline.planEgraphBudget(instCount: 120, optLevel: 3, isSecretOrCt: false) == 8)
        expect(SotaPipeline.planEgraphBudget(instCount: 120, optLevel: 3, isSecretOrCt: true) == 0)
        expect(SotaPipeline.planEgraphBudget(instCount: 120, optLevel: 0, isSecretOrCt: false) == 0)

        // TPDE fast dev backend: -O0 arm64/x64 OK; -O2, wasm32(2), inline asm, ObjC/Metal, secret FORBIDDEN
        expect(SotaPipeline.canUseTpdeFast(optLevel: 0, targetArch: 0, hasInlineAsm: false, hasObjcMetal: false, isSecretOrCt: false))
        expect(SotaPipeline.canUseTpdeFast(optLevel: 0, targetArch: 1, hasInlineAsm: false, hasObjcMetal: false, isSecretOrCt: false))
        expect(!SotaPipeline.canUseTpdeFast(optLevel: 2, targetArch: 0, hasInlineAsm: false, hasObjcMetal: false, isSecretOrCt: false))
        expect(!SotaPipeline.canUseTpdeFast(optLevel: 0, targetArch: 2, hasInlineAsm: false, hasObjcMetal: false, isSecretOrCt: false))
        expect(!SotaPipeline.canUseTpdeFast(optLevel: 0, targetArch: 0, hasInlineAsm: false, hasObjcMetal: false, isSecretOrCt: true))
    }
}
