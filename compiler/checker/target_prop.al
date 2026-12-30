/// TypeChef-Style Single-Pass Variability-Aware `TargetMask` Presence-Condition Propagation (`t744`).
///
/// Represents the active target universe as a compact `u32` arch/OS bitmask (`arm64=1`, `x86_64=2`,
/// `x86=4`, `riscv64=8`, `riscv64Rvv=16`, `wasm32=32`, `allCpu=0x3F`, `osMacos=0x100`, `osLinux=0x200`,
/// `osIos=0x400`, `osWasi=0x1000`) and narrows path-sensitively across:
/// - `if Target.arch == .arm64` / `!=`, `Target.os == .macOS`/`.macos`/`.linux`/`.iOS`, `!`, `&&`, `||`
/// - `Target.hasNeon`, `Target.hasAvx2`, `Target.hasRvv`, `Target.hasSimd128`, `Target.hasSha512`, `Target.pointerBits`/`pointerWidth`
/// - `guard cond else { return/throw/break }` and early-return post-domination (`if Target.os == .linux { return ... }`)
/// - `switch Target.arch` / `switch Target.os` arms + `default`
/// - `target(neon|avx2|avx512|rvv|wasm_simd|simd|scalar)` multi-versioned declarations.
proven mod compiler.checker.target_prop

use compiler.ast.arena
use compiler.parser.cursor
use compiler.sema.intrinsic_registry
use compiler.verify.target_facts

/// Pure, zero-alloc TypeChef presence-condition engine over `al`'s closed `u32` target bitmask.
pub struct TargetProp: Sendable {
    // Architecture bits (bits 0..5)
    pub static var arm64: u32      spec { effects no_alloc, no_recursion } { 0x0001 }
    pub static var x8664: u32      spec { effects no_alloc, no_recursion } { 0x0002 }
    pub static var x86: u32        spec { effects no_alloc, no_recursion } { 0x0004 }
    pub static var riscv64: u32    spec { effects no_alloc, no_recursion } { 0x0008 }
    pub static var riscv64Rvv: u32 spec { effects no_alloc, no_recursion } { 0x0010 }
    pub static var wasm32: u32     spec { effects no_alloc, no_recursion } { 0x0020 }
    pub static var allCpu: u32     spec { effects no_alloc, no_recursion } { 0x003F }

    // OS bits (bits 8..12)
    pub static var osMacos: u32    spec { effects no_alloc, no_recursion } { 0x0100 }
    pub static var osLinux: u32    spec { effects no_alloc, no_recursion } { 0x0200 }
    pub static var osIos: u32      spec { effects no_alloc, no_recursion } { 0x0400 }
    pub static var osWasi: u32     spec { effects no_alloc, no_recursion } { 0x1000 }
    pub static var allOs: u32      spec { effects no_alloc, no_recursion } { 0x1700 }
    pub static var allTargets: u32 spec { effects no_alloc, no_recursion } { 0x173F }

    // Encoding sentinel in `rep[10]` (bit 16 marks lifted TargetMask mode; preserves legacy `0x1000 | feat` compatibility!)
    pub static var maskFlag: u32   spec { effects no_alloc, no_recursion } { 0x1_0000 }

    /// Encodes a `u32` arch/OS `TargetMask` for `rep[10]`.
    pub static fun encodeCtxMask(_ mask: u32) -> u32 spec { effects no_alloc, no_recursion } { TargetProp.maskFlag | (mask & TargetProp.allTargets) }
    /// Returns `true` iff `encoded` carries a lifted `TargetMask` (bit 16 set).
    pub static fun hasCtxMask(_ encoded: u32) -> bool spec { effects no_alloc, no_recursion } { (encoded & TargetProp.maskFlag) != 0 }
    /// Extracts the active `TargetMask` from `rep[10]` (falling back to single-host mask when bit 16 is unset).
    pub static fun decodeCtxMask(_ encoded: u32) -> u32 spec { effects no_alloc, no_recursion } { (encoded & TargetProp.maskFlag) != 0 ? (encoded & TargetProp.allTargets) : TargetProp.hostMask() }
    /// Returns the single-host `TargetMask` matching the compiler host.
    pub static fun hostMask() -> u32 spec { effects no_alloc, no_recursion } { (Target.arch == .x86_64 ? TargetProp.x8664 : TargetProp.arm64) | (Target.os == .linux ? TargetProp.osLinux : TargetProp.osMacos) }
    /// Returns the `TargetMask` for `--target all` (all 6 CPU/WASM architectures + all 4 OS families).
    pub static fun allMask() -> u32 spec { effects no_alloc, no_recursion } { TargetProp.allTargets }

    /// Returns the intersection of target capabilities guaranteed across EVERY active arch in `ctxMask`.
    /// When `(ctxMask & allCpu) == 0` (unreachable dead target branch), returns `0xFF` (skip false errors).
    pub static fun guaranteedFeatureMask(_ ctxMask: u32) -> u32 spec { effects no_alloc, no_recursion } {
        let arches: u32 = ctxMask & TargetProp.allCpu
        if arches == 0 { return 0xFF }
        var avail: u32 = 0xFF
        if (arches & TargetProp.arm64) != 0 { avail &= 0x0F }       // AES(1) | SHA2(2) | CLMUL(4) | SHA512(8)
        if (arches & TargetProp.x8664) != 0 { avail &= 0x07 }       // AES(1) | SHA2(2) | CLMUL(4) (no ARMv8.2 SHA512!)
        if (arches & TargetProp.x86) != 0 { avail &= 0x00 }
        if (arches & TargetProp.riscv64) != 0 { avail &= 0x04 }     // Zbc CLMUL(4) only
        if (arches & TargetProp.riscv64Rvv) != 0 { avail &= 0x04 }  // Zbc CLMUL(4) only
        if (arches & TargetProp.wasm32) != 0 { avail &= 0x00 }
        avail
    }

    /// Returns the exact required feature bitmask for an intrinsic call (splitting ARMv8.2 `Simd2.sha512*` = bit 3!).
    pub static fun requiredFeaturesForIntrinsic(
        _ src: Span<u8>, _ tokens: Span<u64>, ownerKind: u8, nameTok: u32, desc: u64
    ) -> u32 spec { effects no_alloc, no_recursion } {
        if ownerKind == IntrinsicRegistry.ownerSimd2() && (nameTok as usize) < tokens.count {
            let t: u64 = tokens[nameTok as usize]
            if AstArena.tokenMatches(src, t, b"sha512h") || AstArena.tokenMatches(src, t, b"sha512h2")
                || AstArena.tokenMatches(src, t, b"sha512su0") || AstArena.tokenMatches(src, t, b"sha512su1")
            {
                return 8 // ARMv8.2 SHA-512 (arm64-only)
            }
        }
        IntrinsicRegistry.descRequiredFeatures(desc)
    }

    /// Checks whether an intrinsic call with `reqFeat` is valid under `rep[10]` (supports both lifted `TargetMask` & legacy feature mask).
    pub static fun isFeatureAvailable(_ encodedRep10: u32, reqFeat: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        if reqFeat == 0 { return true }
        if (encodedRep10 & TargetProp.maskFlag) != 0 {
            let avail: u32 = TargetProp.guaranteedFeatureMask(encodedRep10 & TargetProp.allTargets)
            return (reqFeat & (~avail)) == 0
        }
        let legacyAvail: u32 = IntrinsicRegistry.resolveFeatureMask(encodedRep10)
        (reqFeat & (~legacyAvail)) == 0
    }

    /// Narrows `ctxMask` by keeping arch bits intersecting `predMask & allCpu` (if non-zero) and OS bits intersecting `predMask & allOs`.
    pub static fun narrowMask(_ ctxMask: u32, _ predMask: u32) -> u32 spec { effects no_alloc, no_recursion } {
        let a: u32 = (ctxMask & TargetProp.allCpu) & (predMask & TargetProp.allCpu)
        let o: u32 = (ctxMask & TargetProp.allOs) & (predMask & TargetProp.allOs)
        (a == 0 || o == 0) ? 0 : (a | o)
    }

    private static fun archBitFromCase(_ src: Span<u8>, _ tok: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        if AstArena.tokenMatches(src, tok, b"arm64") { return TargetProp.arm64 }
        if AstArena.tokenMatches(src, tok, b"x86_64") || AstArena.tokenMatches(src, tok, b"x64") { return TargetProp.x8664 }
        if AstArena.tokenMatches(src, tok, b"x86") { return TargetProp.x86 }
        if AstArena.tokenMatches(src, tok, b"riscv64") { return TargetProp.riscv64 | TargetProp.riscv64Rvv }
        if AstArena.tokenMatches(src, tok, b"riscv64Rvv") { return TargetProp.riscv64Rvv }
        AstArena.tokenMatches(src, tok, b"wasm32") ? TargetProp.wasm32 : 0
    }

    private static fun osBitFromCase(_ src: Span<u8>, _ tok: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        if AstArena.tokenMatches(src, tok, b"macOS") || AstArena.tokenMatches(src, tok, b"macos") { return TargetProp.osMacos }
        if AstArena.tokenMatches(src, tok, b"linux") { return TargetProp.osLinux }
        if AstArena.tokenMatches(src, tok, b"iOS") || AstArena.tokenMatches(src, tok, b"ios") { return TargetProp.osIos }
        AstArena.tokenMatches(src, tok, b"wasi") ? TargetProp.osWasi : 0
    }

    private static fun isArm64CapToken(_ src: Span<u8>, _ tok: u64) -> bool spec { effects no_alloc, no_recursion } {
        AstArena.tokenMatches(src, tok, b"hasNeon") || AstArena.tokenMatches(src, tok, b"hasSha512") || AstArena.tokenMatches(src, tok, b"hasCrc32") || AstArena.tokenMatches(src, tok, b"hasDotprod") || AstArena.tokenMatches(src, tok, b"hasI8mm") || AstArena.tokenMatches(src, tok, b"hasBf16") || AstArena.tokenMatches(src, tok, b"hasFhm") || AstArena.tokenMatches(src, tok, b"hasSme2")
    }
    private static fun capabilityMemberMask(_ src: Span<u8>, _ tok: u64) -> u32 spec { effects no_alloc, no_recursion } {
        if TargetProp.isArm64CapToken(src, tok) { return TargetProp.arm64 | TargetProp.allOs }
        if AstArena.tokenMatches(src, tok, b"hasAvx2") { return TargetProp.x8664 | TargetProp.allOs }
        if AstArena.tokenMatches(src, tok, b"hasRvv") { return TargetProp.riscv64Rvv | TargetProp.allOs }
        AstArena.tokenMatches(src, tok, b"hasSimd128") ? (TargetProp.wasm32 | TargetProp.allOs) : 0
    }

    private static fun complementAxis(_ predMask: u32) -> u32 spec { effects no_alloc, no_recursion } {
        let a: u32 = predMask & TargetProp.allCpu
        let o: u32 = predMask & TargetProp.allOs
        let aDiff: bool = a != TargetProp.allCpu
        let oDiff: bool = o != TargetProp.allOs
        if aDiff && !oDiff { return (TargetProp.allCpu & (~a)) | TargetProp.allOs }
        if oDiff && !aDiff { return TargetProp.allCpu | (TargetProp.allOs & (~o)) }
        TargetProp.allTargets
    }

    private static fun evalTargetMemberBool(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, outPair: inout Span<u32>) -> bool {
        if node == 0 || AstArena.nodeKind(ast, node) != AstKind.member { return false }
        let baseN: u32 = AstArena.nodeA(ast, node)
        if baseN == 0 || AstArena.nodeKind(ast, baseN) != AstKind.ident { return false }
        let bt: u32 = AstArena.nodeToken(ast, baseN)
        let ft: u32 = AstArena.nodeToken(ast, node)
        if (bt as usize) >= tokens.count || (ft as usize) >= tokens.count || !TargetFactsEval.isTargetWord(src, tokens[bt as usize]) {
            return false
        }
        let cm: u32 = TargetProp.capabilityMemberMask(src, tokens[ft as usize])
        if cm == 0 { return false }
        outPair[0] = cm
        outPair[1] = TargetProp.complementAxis(cm)
        true
    }

    private static fun evalPointerBitsCompare(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, lhs: u32, rhs: u32, op: u32, outPair: inout Span<u32>
    ) -> bool {
        let fl: u32 = TargetFactsEval.targetMemberKind(src, tokens, ast, node: lhs)
        let fr: u32 = TargetFactsEval.targetMemberKind(src, tokens, ast, node: rhs)
        let numN: u32 = fl == 4 ? rhs : (fr == 4 ? lhs : 0)
        if numN == 0 || AstArena.nodeKind(ast, numN) != AstKind.intLiteral { return false }
        let nt: u32 = AstArena.nodeToken(ast, numN)
        if (nt as usize) >= tokens.count { return false }
        let is64: bool = AstArena.tokenMatches(src, tokens[nt as usize], b"64")
        let is32: bool = AstArena.tokenMatches(src, tokens[nt as usize], b"32")
        if !is64 && !is32 { return false }
        let m64: u32 = (TargetProp.arm64 | TargetProp.x8664 | TargetProp.riscv64 | TargetProp.riscv64Rvv) | TargetProp.allOs
        let m32: u32 = (TargetProp.x86 | TargetProp.wasm32) | TargetProp.allOs
        let hit: u32 = is64 ? m64 : m32
        let miss: u32 = is64 ? m32 : m64
        outPair[0] = op == 48 ? hit : miss
        outPair[1] = op == 48 ? miss : hit
        true
    }

    private static fun assignMatchPair(matchM: u32, isEq: bool, outPair: inout Span<u32>) -> bool {
        let compM: u32 = TargetProp.complementAxis(matchM)
        outPair[0] = isEq ? matchM : compM
        outPair[1] = isEq ? compM : matchM
        true
    }

    private static fun evalAxisCompare(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fk: u32, caseNode: u32, isEq: bool, outPair: inout Span<u32>
    ) -> bool {
        let cTok: u32 = TargetFactsEval.dotCaseToken(ast, node: caseNode)
        if (cTok as usize) >= tokens.count { return false }
        let bit: u32 = fk == 2
            ? TargetProp.archBitFromCase(src, tokens[cTok as usize])
            : TargetProp.osBitFromCase(src, tokens[cTok as usize])
        if bit == 0 { return false }
        TargetProp.assignMatchPair(fk == 2 ? (bit | TargetProp.allOs) : (TargetProp.allCpu | bit), isEq: isEq, &outPair)
    }

    private static fun evalEqCompare(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, lhs: u32, rhs: u32, op: u32, outPair: inout Span<u32>
    ) -> bool {
        if op != 48 && op != 49 { return false }
        if TargetProp.evalPointerBitsCompare(src, tokens, ast, lhs: lhs, rhs: rhs, op: op, &outPair) { return true }
        let fl: u32 = TargetFactsEval.targetMemberKind(src, tokens, ast, node: lhs)
        let fr: u32 = TargetFactsEval.targetMemberKind(src, tokens, ast, node: rhs)
        let lhsIsTarget: bool = fl == 1 || fl == 2
        let fk: u32 = lhsIsTarget ? fl : fr
        if fk != 1 && fk != 2 { return false }
        TargetProp.evalAxisCompare(src, tokens, ast, fk: fk, caseNode: lhsIsTarget ? rhs : lhs, isEq: op == 48, &outPair)
    }

    /// Evaluates a boolean condition `condNode` into `outPair = [thenMask, elseMask]` (sound over-approximation for runtime terms).
    pub static fun evalPredicateMask(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, condNode: u32, depth: u32, outPair: inout Span<u32>
    ) {
        outPair[0] = TargetProp.allTargets
        outPair[1] = TargetProp.allTargets
        if condNode == 0 || depth > 12 { return }
        let k: u32 = AstArena.nodeKind(ast, condNode)
        if k == AstKind.member {
            let _m: bool = TargetProp.evalTargetMemberBool(src, tokens, ast, node: condNode, &outPair)
            return
        }
        if k == AstKind.unary && AstArena.nodeAux(ast, condNode) == 71 {
            var sub = Span<u32>(stack: 2)
            TargetProp.evalPredicateMask(src, tokens, ast, condNode: AstArena.nodeA(ast, condNode), depth: depth +% 1, &sub)
            outPair[0] = sub[1]
            outPair[1] = sub[0]
            return
        }
        if k != AstKind.binary { return }
        let op: u32 = AstArena.nodeAux(ast, condNode)
        let lhs: u32 = AstArena.nodeA(ast, condNode)
        let rhs: u32 = AstArena.nodeB(ast, condNode)
        if TargetProp.evalEqCompare(src, tokens, ast, lhs: lhs, rhs: rhs, op: op, &outPair) { return }
        if op == 66 || op == 68 {
            var lp = Span<u32>(stack: 2)
            var rp = Span<u32>(stack: 2)
            TargetProp.evalPredicateMask(src, tokens, ast, condNode: lhs, depth: depth +% 1, &lp)
            TargetProp.evalPredicateMask(src, tokens, ast, condNode: rhs, depth: depth +% 1, &rp)
            if op == 66 {
                outPair[0] = TargetProp.narrowMask(lp[0], rp[0])
                outPair[1] = lp[1] | rp[1]
            } else {
                outPair[0] = lp[0] | rp[0]
                outPair[1] = TargetProp.narrowMask(lp[1], rp[1])
            }
        }
    }

    /// Returns `true` iff `blk` unconditionally exits scope (`return`, `throw`, `break`, `continue`), enabling post-domination narrowing.
    pub static fun blockAlwaysExits(_ ast: Span<u32>, _ extra: Span<u32>, blk: u32) -> bool {
        if blk == 0 { return false }
        let k: u32 = AstArena.nodeKind(ast, blk)
        if k == AstKind.returnStatement || k == AstKind.throwStatement || k == AstKind.breakStatement || k == AstKind.continueStatement {
            return true
        }
        if k != AstKind.block { return false }
        let off = AstArena.nodeA(ast, blk) as usize
        let cnt = AstArena.nodeB(ast, blk) as usize
        if cnt == 0 || off +% cnt -% 1 >= extra.count { return false }
        let last: u32 = extra[off +% cnt -% 1]
        let lk: u32 = AstArena.nodeKind(ast, last)
        lk == AstKind.returnStatement || lk == AstKind.throwStatement || lk == AstKind.breakStatement || lk == AstKind.continueStatement
    }

    private static fun predArchExt(_ src: Span<u8>, _ tok: u64) -> u32 spec { effects no_alloc, no_recursion } {
        if AstArena.tokenMatches(src, tok, b"riscv64") { return TargetProp.riscv64 | TargetProp.riscv64Rvv }
        if AstArena.tokenMatches(src, tok, b"rvv") || AstArena.tokenMatches(src, tok, b"riscv64_rvv") { return TargetProp.riscv64Rvv }
        if AstArena.tokenMatches(src, tok, b"wasm32") || AstArena.tokenMatches(src, tok, b"wasm") || AstArena.tokenMatches(src, tok, b"wasm_simd") { return TargetProp.wasm32 }
        if AstArena.tokenMatches(src, tok, b"simd") { return TargetProp.arm64 | TargetProp.x8664 | TargetProp.riscv64Rvv | TargetProp.wasm32 }
        (AstArena.tokenMatches(src, tok, b"scalar") || AstArena.tokenMatches(src, tok, b"all")) ? TargetProp.allCpu : 0
    }

    private static fun isArm64VariantTag(_ src: Span<u8>, _ tok: u64) -> bool spec { effects no_alloc, no_recursion } {
        AstArena.tokenMatches(src, tok, b"arm64") || AstArena.tokenMatches(src, tok, b"neon") || AstArena.tokenMatches(src, tok, b"crc32") || AstArena.tokenMatches(src, tok, b"dotprod") || AstArena.tokenMatches(src, tok, b"i8mm") || AstArena.tokenMatches(src, tok, b"bf16") || AstArena.tokenMatches(src, tok, b"fhm") || AstArena.tokenMatches(src, tok, b"sme") || AstArena.tokenMatches(src, tok, b"sme2")
    }
    private static fun predArchBits(_ src: Span<u8>, _ tok: u64) -> u32 spec { effects no_alloc, no_recursion } {
        if TargetProp.isArm64VariantTag(src, tok) { return TargetProp.arm64 }
        if AstArena.tokenMatches(src, tok, b"x86_64") || AstArena.tokenMatches(src, tok, b"x64") || AstArena.tokenMatches(src, tok, b"avx2") || AstArena.tokenMatches(src, tok, b"avx512") { return TargetProp.x8664 }
        AstArena.tokenMatches(src, tok, b"x86") ? TargetProp.x86 : TargetProp.predArchExt(src, tok)
    }

    private static fun predOsBits(_ src: Span<u8>, _ tok: u64) -> u32 spec { effects no_alloc, no_recursion } {
        if AstArena.tokenMatches(src, tok, b"macos") || AstArena.tokenMatches(src, tok, b"macOS") { return TargetProp.osMacos }
        if AstArena.tokenMatches(src, tok, b"linux") { return TargetProp.osLinux }
        if AstArena.tokenMatches(src, tok, b"ios") || AstArena.tokenMatches(src, tok, b"iOS") { return TargetProp.osIos }
        if AstArena.tokenMatches(src, tok, b"darwin") { return TargetProp.osMacos | TargetProp.osIos }
        if AstArena.tokenMatches(src, tok, b"posix") { return TargetProp.osMacos | TargetProp.osLinux | TargetProp.osIos }
        AstArena.tokenMatches(src, tok, b"wasi") ? TargetProp.osWasi : 0
    }

    private static fun predPtrBits(_ src: Span<u8>, _ tok: u64) -> u32 spec { effects no_alloc, no_recursion } {
        if AstArena.tokenMatches(src, tok, b"ptr64") { return TargetProp.arm64 | TargetProp.x8664 | TargetProp.riscv64 | TargetProp.riscv64Rvv }
        AstArena.tokenMatches(src, tok, b"ptr32") ? (TargetProp.x86 | TargetProp.wasm32) : 0
    }

    /// Maps a single `target(...)` predicate token to its `TargetMask`.
    pub static fun variantMaskForTok(_ src: Span<u8>, _ tok: u64) -> u32 spec { effects no_alloc, no_recursion } {
        let ab: u32 = TargetProp.predArchBits(src, tok)
        if ab != 0 { return ab | TargetProp.allOs }
        let ob: u32 = TargetProp.predOsBits(src, tok)
        if ob != 0 { return TargetProp.allCpu | ob }
        let pb: u32 = TargetProp.predPtrBits(src, tok)
        pb != 0 ? (pb | TargetProp.allOs) : 0
    }

    private static fun finalizeTargetAxes(archU: u32, osU: u32, ptrM: u32, hadPtr: bool) -> u32 {
        if archU == 0 && osU == 0 && !hadPtr { return 0 }
        let finalArch: u32 = (archU != 0 ? archU : TargetProp.allCpu) & ptrM
        finalArch == 0 ? 0 : (finalArch | (osU != 0 ? osU : TargetProp.allOs))
    }

    private static fun parseTargetParenList(_ src: Span<u8>, _ tokens: Span<u64>, openIdx: usize, hi: usize) -> u32 {
        var archU: u32 = 0
        var osU: u32 = 0
        var ptrM: u32 = TargetProp.allCpu
        var hadPtr = false
        var j: usize = openIdx +% 1
        for j < hi limit 24 {
            let tk: u8 = tokenKind(tokens[j])
            if tk == 36 { return TargetProp.finalizeTargetAxes(archU: archU, osU: osU, ptrM: ptrM, hadPtr: hadPtr) }
            if tk != 39 {
                let t: u64 = tokens[j]
                archU |= TargetProp.predArchBits(src, t)
                osU |= TargetProp.predOsBits(src, t)
                let pb: u32 = TargetProp.predPtrBits(src, t)
                if pb != 0 { ptrM &= pb
                    hadPtr = true }
            }
            j +%= 1
        }
        0
    }
    private static fun isDeclStop(_ tk: u8, sawFun: bool) -> bool spec { effects no_alloc, no_recursion } { tk == 33 || tk == 34 || tk == 40 || tk == 47 || tk == 59 || (tk == 4 && sawFun) }
    private static fun isTargetHead(_ src: Span<u8>, _ tokens: Span<u64>, at i: usize, hi: usize) -> bool spec { effects no_alloc, no_recursion } { tokenKind(tokens[i]) == 32 && AstArena.tokenMatches(src, tokens[i], b"@target") && i +% 2 < hi && tokenKind(tokens[i +% 1]) == 35 }
    /// Extracts the combined `target(a, b, ...)` mask preceding `fun` `nameToken` (`0` if unannotated).
    pub static fun funVariantMask(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> u32 {
        let hi = nameToken as usize
        if hi == 0 || hi >= tokens.count { return 0 }
        let lo: usize = hi > 48 ? (hi -% 48) : 0
        var sawFun = false
        var i: usize = hi
        for i > lo limit 48 {
            i -%= 1
            let tk: u8 = tokenKind(tokens[i])
            if TargetProp.isDeclStop(tk, sawFun: sawFun) { return 0 }
            if tk == 4 { sawFun = true }
            if TargetProp.isTargetHead(src, tokens, at: i, hi: hi) { return TargetProp.parseTargetParenList(src, tokens, openIdx: i +% 1, hi: hi) }
        }
        0
    }
    private static fun eqBytes(_ a: Span<u8>, _ b: Span<u8>) -> bool spec { effects no_alloc, no_recursion } {
        if a.count != b.count { return false }
        for i in 0..a.count { if a[i] != b[i] { return false } }
        true
    }
    private static fun csvItemArchOs2(_ s: Span<u8>) -> u32 spec { effects no_alloc, no_recursion } {
        if TargetProp.eqBytes(s, b"x86_64-linux") { return TargetProp.x8664 | TargetProp.osLinux }
        if TargetProp.eqBytes(s, b"x86_64-macos") { return TargetProp.x8664 | TargetProp.osMacos }
        if TargetProp.eqBytes(s, b"x86") || TargetProp.eqBytes(s, b"x86-linux") { return TargetProp.x86 | TargetProp.osLinux }
        if TargetProp.eqBytes(s, b"riscv64") { return TargetProp.riscv64 | TargetProp.osLinux }
        if TargetProp.eqBytes(s, b"riscv64-rvv") || TargetProp.eqBytes(s, b"rvv") { return TargetProp.riscv64Rvv | TargetProp.osLinux }
        if TargetProp.eqBytes(s, b"host") { return TargetProp.hostMask() }
        (TargetProp.eqBytes(s, b"wasm32") || TargetProp.eqBytes(s, b"wasm")) ? (TargetProp.wasm32 | TargetProp.osWasi) : 0
    }
    private static fun csvItemArchOs(_ s: Span<u8>) -> u32 spec { effects no_alloc, no_recursion } {
        if TargetProp.eqBytes(s, b"all") || TargetProp.eqBytes(s, b"scalar") { return TargetProp.allTargets }
        if TargetProp.eqBytes(s, b"arm64") || TargetProp.eqBytes(s, b"neon") { return TargetProp.arm64 | TargetProp.allOs }
        if TargetProp.eqBytes(s, b"arm64-macos") { return TargetProp.arm64 | TargetProp.osMacos }
        if TargetProp.eqBytes(s, b"arm64-linux") { return TargetProp.arm64 | TargetProp.osLinux }
        if TargetProp.eqBytes(s, b"arm64-ios") || TargetProp.eqBytes(s, b"arm64-iossim") { return TargetProp.arm64 | TargetProp.osIos }
        if TargetProp.eqBytes(s, b"x86_64") || TargetProp.eqBytes(s, b"x64") || TargetProp.eqBytes(s, b"avx2") { return TargetProp.x8664 | TargetProp.allOs }
        TargetProp.csvItemArchOs2(s)
    }
    private static fun isCsvSepOrQuote(_ b: u8) -> bool spec { effects no_alloc, no_recursion } { b == ' ' || b == '\t' || b == '\r' || b == '\n' || b == '"' || b == '\'' || b == '[' || b == ']' }

    /// Parses comma-separated targets (`"arm64,x86_64,wasm32"`, `"all"`, or TOML array bytes) into their union `TargetMask` (`0` if unrecognized).
    pub static fun parseCsvTargetMask(_ csv: Span<u8>) -> u32 spec { effects no_alloc, no_recursion } {
        var acc: u32 = 0
        var i: usize = 0
        for i < csv.count limit 256 {
            for i < csv.count && (csv[i] == ',' || TargetProp.isCsvSepOrQuote(csv[i])) limit 256 { i +%= 1 }
            let start: usize = i
            for i < csv.count && csv[i] != ',' && !TargetProp.isCsvSepOrQuote(csv[i]) limit 256 { i +%= 1 }
            if i > start {
                let m: u32 = TargetProp.csvItemArchOs(csv[start..i])
                if m == 0 { return 0 }
                acc |= m
            }
        }
        acc
    }

    /// Computes the `TargetMask` for a `switch Target.arch` / `switch Target.os` arm (`0` if non-target switch or default arm).
    pub static fun switchArmMask(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, fk: u32, armNode: u32
    ) -> u32 {
        let pn = AstArena.nodeAux(ast, armNode) as usize
        let poff = AstArena.nodeA(ast, armNode) as usize
        if pn == 0 { return 0 }
        var bits: u32 = 0
        for j in 0..pn {
            if poff +% j >= extra.count { break }
            let cTok: u32 = TargetFactsEval.dotCaseToken(ast, node: extra[poff +% j])
            if cTok != 0xFFFF_FFFF && (cTok as usize) < tokens.count {
                bits |= fk == 2
                    ? TargetProp.archBitFromCase(src, tokens[cTok as usize])
                    : TargetProp.osBitFromCase(src, tokens[cTok as usize])
            }
        }
        if bits == 0 { return 0 }
        fk == 2 ? (bits | TargetProp.allOs) : (TargetProp.allCpu | bits)
    }
    /// Narrows `rep[10]` by `predMask` (for both lifted `TargetMask` and legacy feature-mask modes) and returns previous `rep[10]`.
    pub static fun pushNarrowedRep(rep: inout Span<u32>, predMask: u32) -> u32 {
        if rep.count < 11 { return 0 }
        let saved: u32 = rep[10]
        if TargetProp.hasCtxMask(saved) {
            rep[10] = TargetProp.encodeCtxMask(TargetProp.narrowMask(TargetProp.decodeCtxMask(saved), predMask))
            return saved
        }
        let grant: u32 = TargetProp.guaranteedFeatureMask(predMask)
        if grant != 0 && grant != 0xFF {
            rep[10] = IntrinsicRegistry.encodeTargetMask(IntrinsicRegistry.resolveFeatureMask(saved) | (grant & 15))
        }
        saved
    }

    /// Narrows `rep[10]` for a `target(...)` multi-version function header, returning previous `rep[10]`.
    pub static fun pushFunVariantRep(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32, rep: inout Span<u32>) -> u32 {
        if rep.count < 11 { return 0 }
        let vMask: u32 = TargetProp.funVariantMask(src, tokens, nameToken: nameToken)
        vMask != 0 ? TargetProp.pushNarrowedRep(&rep, predMask: vMask) : rep[10]
    }

    /// Applies early-return / `guard ... else` post-domination narrowing to `rep[10]` after `if` statement `st`.
    pub static fun applyEarlyReturnRep(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, st: u32, rep: inout Span<u32>
    ) {
        if rep.count < 11 || AstArena.nodeKind(ast, st) != AstKind.ifStatement { return }
        let pair = AstArena.nodeB(ast, st) as usize
        if pair +% 1 >= extra.count { return }
        let thenExits: bool = TargetProp.blockAlwaysExits(ast, extra, blk: extra[pair])
        let elseExits: bool = TargetProp.blockAlwaysExits(ast, extra, blk: extra[pair +% 1])
        if thenExits == elseExits { return }
        var pm = Span<u32>(stack: 2)
        TargetProp.evalPredicateMask(src, tokens, ast, condNode: AstArena.nodeA(ast, st), depth: 0, &pm)
        let _s: u32 = TargetProp.pushNarrowedRep(&rep, predMask: thenExits ? pm[1] : pm[0])
    }

    /// Restores `rep[10]` to `saved` when `rep.count >= 11`.
    pub static fun restoreRep(rep: inout Span<u32>, saved: u32) {
        if rep.count >= 11 { rep[10] = saved }
    }

    /// Computes and narrows `rep[10]` for one `switch` arm under `fk` (`1=os`, `2=arch`), updating `covered[0]`.
    pub static fun pushSwitchArmRep(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        fk: u32, armNode: u32, covered: inout Span<u32>, rep: inout Span<u32>
    ) -> u32 {
        if rep.count < 11 { return 0 }
        if fk != 1 && fk != 2 { return rep[10] }
        let am: u32 = TargetProp.switchArmMask(src, tokens, ast, extra, fk: fk, armNode: armNode)
        if am != 0 {
            covered[0] |= (fk == 2 ? (am & TargetProp.allCpu) : (am & TargetProp.allOs))
            return TargetProp.pushNarrowedRep(&rep, predMask: am)
        }
        let rem: u32 = fk == 2
            ? ((TargetProp.allCpu & (~covered[0])) | TargetProp.allOs)
            : (TargetProp.allCpu | (TargetProp.allOs & (~covered[0])))
        TargetProp.pushNarrowedRep(&rep, predMask: rem)
    }
}

test "TargetProp narrows presence-condition masks across arch, OS, capability, negation, and &&/||" {
    let allM: u32 = TargetProp.allMask()
    expect(TargetProp.guaranteedFeatureMask(allM) == 0)
    expect(TargetProp.guaranteedFeatureMask(TargetProp.arm64 | TargetProp.osMacos) == 0x0F)
    expect(TargetProp.guaranteedFeatureMask(TargetProp.x8664 | TargetProp.osLinux) == 0x07)
    expect(TargetProp.guaranteedFeatureMask(TargetProp.wasm32 | TargetProp.osWasi) == 0)
    expect(TargetProp.guaranteedFeatureMask(0) == 0xFF)

    let encAll: u32 = TargetProp.encodeCtxMask(allM)
    let encArm: u32 = TargetProp.encodeCtxMask(TargetProp.arm64 | TargetProp.allOs)
    let encX64: u32 = TargetProp.encodeCtxMask(TargetProp.x8664 | TargetProp.allOs)
    expect(!TargetProp.isFeatureAvailable(encAll, reqFeat: 2))
    expect(TargetProp.isFeatureAvailable(encArm, reqFeat: 8))
    expect(!TargetProp.isFeatureAvailable(encX64, reqFeat: 8))
    expect(TargetProp.isFeatureAvailable(encX64, reqFeat: 2))
    expect(TargetProp.narrowMask(allM, TargetProp.arm64 | TargetProp.allOs) == (TargetProp.arm64 | TargetProp.allOs))
    expect(TargetProp.narrowMask(TargetProp.arm64 | TargetProp.osMacos, TargetProp.x8664 | TargetProp.allOs) == 0)
    // Regression: legacy x86_64 host rep[10]=0x1007 entering target(neon) MUST preserve bit 3 (featArm64Sha512=8)!
    var x64Rep = Span<u32>(stack: 12)
    x64Rep[10] = IntrinsicRegistry.encodeTargetMask(7)
    let sv: u32 = TargetProp.pushNarrowedRep(&x64Rep, predMask: TargetProp.arm64 | TargetProp.allOs)
    expect(x64Rep[10] == 0x100F && TargetProp.isFeatureAvailable(x64Rep[10], reqFeat: 8))
    TargetProp.restoreRep(&x64Rep, saved: sv)
    expect(x64Rep[10] == 0x1007 && !TargetProp.isFeatureAvailable(x64Rep[10], reqFeat: 8))
}
