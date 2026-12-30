/// `al` compile-time `Target` fact evaluator and validator (`proven mod`).
///
/// Target fact encoding (`targetCode` packed in `bst[63]` / `bcur[10]`):
/// - `0`: host default (`os = .macOS`, `arch = .arm64`, `environment = .device`, `pointerBits = 64`, `isDebug = false`)
/// - `1`: `x86_64` Linux (`os = .linux`, `arch = .x86_64`, `environment = .device`, `pointerBits = 64`)
/// - `2`: `wasm32` (`os = .linux`, `arch = .wasm32`, `environment = .device`, `pointerBits = 32`)
/// - `bit 8` (`256`): `isDebug = true` (when `-O0` or `--debug`)
/// - `bit 9` (`512`): `os = .iOS`
/// - `bit 10` (`1024`): `environment = .simulator`
proven mod compiler.verify.target_facts

use compiler.ast.arena
use compiler.parser.cursor
use compiler.sema.target_mask

/// Compile-time `Target.*` fact evaluator and static misuse validator.
pub struct TargetFactsEval {
    /// Returns `true` iff `tok` is the reserved identifier `Target`.
    pub static fun isTargetWord(_ src: Span<u8>, _ tok: u64) -> bool {
        AstArena.tokenIsWord(src, tok, 0x746567726154, len: 6)
    }

    private static fun featureFactKindExt(_ src: Span<u8>, _ t: u64) -> u32 {
        if AstArena.tokenMatches(src, t, b"hasCrc32") { return 11 }
        if AstArena.tokenMatches(src, t, b"hasDotprod") { return 12 }
        if AstArena.tokenMatches(src, t, b"hasI8mm") { return 13 }
        if AstArena.tokenMatches(src, t, b"hasBf16") { return 14 }
        if AstArena.tokenMatches(src, t, b"hasFhm") { return 15 }
        AstArena.tokenMatches(src, t, b"hasSme2") ? 16 : 99
    }

    private static fun featureFactKind(_ src: Span<u8>, _ t: u64) -> u32 {
        if AstArena.tokenMatches(src, t, b"hasNeon") { return 6 }
        if AstArena.tokenMatches(src, t, b"hasAvx2") { return 7 }
        if AstArena.tokenMatches(src, t, b"hasRvv") { return 8 }
        if AstArena.tokenMatches(src, t, b"hasSimd128") { return 9 }
        AstArena.tokenMatches(src, t, b"hasSha512") ? 10 : TargetFactsEval.featureFactKindExt(src, t)
    }

    /// Returns fact kind code for `Target.<fact>`:
    /// `1=os`, `2=arch`, `3=environment`, `4=pointerBits/pointerWidth`, `5=isDebug`,
    /// `6=hasNeon`, `7=hasAvx2`, `8=hasRvv`, `9=hasSimd128`, `10=hasSha512`,
    /// `11=hasCrc32`, `12=hasDotprod`, `13=hasI8mm`, `14=hasBf16`, `15=hasFhm`, `16=hasSme2`, `99=unknown`.
    pub static fun factKind(_ src: Span<u8>, _ tokens: Span<u64>, factTok: u32) -> u32 {
        if (factTok as usize) >= tokens.count { return 99 }
        let t: u64 = tokens[factTok as usize]
        if AstArena.tokenIsWord(src, t, 0x736F, len: 2) { return 1 }
        if AstArena.tokenIsWord(src, t, 0x68637261, len: 4) { return 2 }
        if AstArena.tokenIsLongWord(src, t, 0x6D6E6F7269766E65, 0x746E65, len: 11) { return 3 }
        if AstArena.tokenIsLongWord(src, t, 0x427265746E696F70, 0x737469, len: 11) || AstArena.tokenMatches(src, t, b"pointerWidth") { return 4 }
        AstArena.tokenIsWord(src, t, 0x67756265447369, len: 7) ? 5 : TargetFactsEval.featureFactKind(src, t)
    }

    /// Returns `Target.<fact>` fact kind if `node` is a `Target.<fact>` member access, else `0`.
    pub static fun targetMemberKind(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32) -> u32 {
        if node == 0 || AstArena.nodeKind(ast, node) != AstKind.member {
            return 0
        }
        let baseN: u32 = AstArena.nodeA(ast, node)
        if baseN == 0 || AstArena.nodeKind(ast, baseN) != AstKind.ident {
            return 0
        }
        let bt: u32 = AstArena.nodeToken(ast, baseN)
        if (bt as usize) >= tokens.count || !TargetFactsEval.isTargetWord(src, tokens[bt as usize]) {
            return 0
        }
        TargetFactsEval.factKind(src, tokens, factTok: AstArena.nodeToken(ast, node))
    }

    private static fun activeArchCase(base: u32, archExt: u32) -> u32 {
        if archExt == 4 { return 5 }
        if archExt == 5 || archExt == 6 { return 4 }
        if base == 0 { return (archExt == 1 || Target.arch != .x86_64) ? 1 : 2 }
        base == 1 ? 2 : 3
    }

    /// Returns the active enum case ordinal for fact kind `fk` (`1=os, 2=arch, 3=env`) on `targetCode`.
    /// `arch` ordinals: `1=.arm64`, `2=.x86_64`, `3=.wasm32`, `4=.riscv64`, `5=.x86`.
    pub static fun activeCase(_ fk: u32, targetCode: u32) -> u32 {
        let base: u32 = targetCode & 3
        let archExt: u32 = (targetCode >> 12) & 7
        if fk == 1 {
            if (targetCode & 512) != 0 { return 2 }
            return (base == 0 && archExt <= 1 && Target.os != .linux) ? 1 : 3
        }
        fk == 2 ? TargetFactsEval.activeArchCase(base: base, archExt: archExt) : ((targetCode & 1024) != 0 ? 2 : 1)
    }

    private static fun activeExtScalar(_ fk: u32, ext: u32) -> u64 {
        switch fk {
            case 11 { (ext & TargetMask.extFeatCrc32) != 0 ? 1 : 0 }
            case 12 { (ext & TargetMask.extFeatDotprod) != 0 ? 1 : 0 }
            case 13 { (ext & TargetMask.extFeatI8mm) != 0 ? 1 : 0 }
            case 14 { (ext & TargetMask.extFeatBf16) != 0 ? 1 : 0 }
            case 15 { (ext & TargetMask.extFeatFhm) != 0 ? 1 : 0 }
            case 16 { (ext & TargetMask.extFeatSme2) != 0 ? 1 : 0 }
            default { 0 }
        }
    }

    /// Returns the active scalar value for `pointerBits`/`pointerWidth` (`4`), `isDebug` (`5`),
    /// `hasNeon`..`hasSha512` (`6..10`), or `hasCrc32`..`hasSme2` (`11..16`) on `targetCode` via `TargetMask` SSoT.
    pub static fun activeScalar(_ fk: u32, targetCode: u32) -> u64 {
        if fk >= 11 { return TargetFactsEval.activeExtScalar(fk, ext: TargetMask.extFeatsForTargetId(targetCode)) }
        let mask: u32 = TargetMask.fromTargetId(targetCode)
        switch fk {
            case 4 { (mask & TargetMask.ptr32) != 0 ? 32 : 64 }
            case 5 { (targetCode & 256) != 0 ? 1 : 0 }
            case 6 { (mask & TargetMask.featNeon) != 0 ? 1 : 0 }
            case 7 { (mask & TargetMask.featAvx2) != 0 ? 1 : 0 }
            case 8 { (mask & TargetMask.featRvv) != 0 ? 1 : 0 }
            case 9 { (mask & TargetMask.featSimd128) != 0 ? 1 : 0 }
            case 10 { (mask & TargetMask.featSha512) != 0 ? 1 : 0 }
            default { 0 }
        }
    }

    private static fun caseOrdinalOs(_ src: Span<u8>, _ t: u64) -> u32 {
        if AstArena.tokenIsWord(src, t, 0x534F63616D, len: 5) {
            return 1
        }
        if AstArena.tokenIsWord(src, t, 0x534F69, len: 3) {
            return 2
        }
        AstArena.tokenIsWord(src, t, 0x78756E696C, len: 5) ? 3 : 0
    }

    private static fun caseOrdinalArch(_ src: Span<u8>, _ t: u64) -> u32 {
        if AstArena.tokenIsWord(src, t, 0x34366D7261, len: 5) { return 1 }
        if AstArena.tokenIsWord(src, t, 0x34365F363878, len: 6) { return 2 }
        if AstArena.tokenIsWord(src, t, 0x32336D736177, len: 6) { return 3 }
        if AstArena.tokenIsWord(src, t, 0x34367663736972, len: 7) { return 4 }
        AstArena.tokenIsWord(src, t, 0x363878, len: 3) ? 5 : 0
    }

    /// Maps a leading-dot case token `.name` to its ordinal (`1..3`) for fact kind `fk`, or `0` if invalid.
    pub static fun caseOrdinal(_ src: Span<u8>, _ tokens: Span<u64>, fk: u32, caseTok: u32) -> u32 {
        if (caseTok as usize) >= tokens.count {
            return 0
        }
        let t: u64 = tokens[caseTok as usize]
        if fk == 1 {
            return TargetFactsEval.caseOrdinalOs(src, t)
        }
        if fk == 2 {
            return TargetFactsEval.caseOrdinalArch(src, t)
        }
        if fk == 3 {
            if AstArena.tokenIsWord(src, t, 0x656369766564, len: 6) {
                return 1
            }
            return AstArena.tokenIsLongWord(src, t, 0x6F74616C756D6973, 0x72, len: 9) ? 2 : 0
        }
        0
    }

    /// Extracts the `.case` token from a leading-dot expression node, or `0xFFFF_FFFF` if not a leading-dot node.
    pub static fun dotCaseToken(_ ast: Span<u32>, node: u32) -> u32 {
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.member && AstArena.nodeA(ast, node) == 0 {
            return AstArena.nodeToken(ast, node)
        }
        if k == AstKind.ident && AstArena.nodeAux(ast, node) == 1 {
            return AstArena.nodeToken(ast, node)
        }
        0xFFFF_FFFF
    }

    private static fun pickEnumFact(_ fl: u32, _ fr: u32) -> u32 {
        if fl >= 1 && fl <= 3 {
            return fl
        }
        if fr >= 1 && fr <= 3 {
            return fr
        }
        (fl == 99 || fr == 99) ? 99 : 0
    }

    /// Evaluates a compile-time `Target.os/arch/environment == / != .case` comparison.
    /// Returns: `0` = not a target-enum comparison, `1` = false, `2` = true, `3` = static error (unknown fact/case/op).
    pub static fun evalEnumCompare(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, targetCode: u32) -> u32 {
        let lhs: u32 = AstArena.nodeA(ast, node)
        let rhs: u32 = AstArena.nodeB(ast, node)
        let fl: u32 = TargetFactsEval.targetMemberKind(src, tokens, ast, node: lhs)
        let fr: u32 = TargetFactsEval.targetMemberKind(src, tokens, ast, node: rhs)
        let fk: u32 = TargetFactsEval.pickEnumFact(fl, fr)
        if fk == 0 {
            return 0
        }
        let op: u32 = AstArena.nodeAux(ast, node)
        if fk == 99 || (op != 48 && op != 49) {
            return 3
        }
        let cTok: u32 = TargetFactsEval.dotCaseToken(ast, node: (fl >= 1 && fl <= 3) ? rhs : lhs)
        let ord: u32 = cTok != 0xFFFF_FFFF ? TargetFactsEval.caseOrdinal(src, tokens, fk: fk, caseTok: cTok) : 0
        if ord == 0 {
            return 3
        }
        let eq: bool = ord == TargetFactsEval.activeCase(fk, targetCode: targetCode)
        (op == 48 ? eq : !eq) ? 2 : 1
    }

    private static fun scanTargetSwitchArm(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        fk: u32, active: u32, arm: u32, isLast: bool, state: inout Span<u32>
    ) -> bool {
        let pn = AstArena.nodeAux(ast, arm) as usize
        let poff = AstArena.nodeA(ast, arm) as usize
        let blk: u32 = AstArena.nodeB(ast, arm)
        if pn == 0 {
            if !isLast {
                return false
            }
            state[1] = 1
            state[3] = blk
            return true
        }
        for j in 0..pn {
            if poff +% j >= extra.count {
                break
            }
            let cTok: u32 = TargetFactsEval.dotCaseToken(ast, node: extra[poff +% j])
            let ord: u32 = cTok != 0xFFFF_FFFF ? TargetFactsEval.caseOrdinal(src, tokens, fk: fk, caseTok: cTok) : 0
            if ord == 0 {
                return false
            }
            let bit: u32 = 1 << (ord -% 1)
            if (state[0] & bit) != 0 {
                return false
            }
            state[0] |= bit
            if ord == active && state[2] == 0 {
                state[2] = blk
            }
        }
        true
    }

    /// Validates an exhaustive `switch Target.<fact>` and returns the chosen arm's block node (`0` if invalid -> caller sets error).
    pub static fun resolveTargetSwitch(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        fk: u32, armOffset: usize, armN: usize, targetCode: u32
    ) -> u32 {
        if fk < 1 || fk > 3 {
            return 0
        }
        let wantMask: u32 = fk == 3 ? 3 : 7
        let active: u32 = TargetFactsEval.activeCase(fk, targetCode: targetCode)
        var state = Span<u32>(stack: 4)
        for i in 0..armN {
            if armOffset +% i >= extra.count {
                break
            }
            if !TargetFactsEval.scanTargetSwitchArm(src, tokens, ast, extra, fk: fk, active: active, arm: extra[armOffset +% i], isLast: i +% 1 == armN, &state) {
                return 0
            }
        }
        if state[1] == 0 && (state[0] & wantMask) != wantMask {
            return 0
        }
        state[2] != 0 ? state[2] : state[3]
    }
}

test "TargetFactsEval resolves macOS/arm64, Linux/x86_64, wasm32/x86 32-bit pointerWidth, riscv64/RVV, hasNeon..hasSha512, and isDebug" {
    let hostOs: u32 = Target.os == .linux ? 3 : 1
    let hostArch: u32 = Target.arch == .x86_64 ? 2 : 1
    let isArm64Host: bool = Target.arch != .x86_64
    expect(TargetFactsEval.activeCase(1, targetCode: 0) == hostOs && TargetFactsEval.activeCase(2, targetCode: 0) == hostArch)
    expect(TargetFactsEval.activeCase(1, targetCode: 1) == 3 && TargetFactsEval.activeCase(2, targetCode: 1) == 2)
    expect(TargetFactsEval.activeCase(2, targetCode: 2) == 3)
    expect(TargetFactsEval.activeCase(1, targetCode: 512) == 2 && TargetFactsEval.activeCase(3, targetCode: 1024) == 2)
    expect(TargetFactsEval.activeScalar(4, targetCode: 0) == 64 && TargetFactsEval.activeScalar(4, targetCode: 2) == 32)
    expect(TargetFactsEval.activeCase(2, targetCode: 4 << 12) == 5 && TargetFactsEval.activeScalar(4, targetCode: 4 << 12) == 32)
    expect(TargetFactsEval.activeCase(2, targetCode: 5 << 12) == 4 && TargetFactsEval.activeScalar(4, targetCode: 5 << 12) == 64)
    expect(TargetFactsEval.activeCase(2, targetCode: 6 << 12) == 4 && TargetFactsEval.activeCase(1, targetCode: 6 << 12) == 3)
    expect(TargetFactsEval.activeScalar(5, targetCode: 0) == 0 && TargetFactsEval.activeScalar(5, targetCode: 256) == 1)
    expect(TargetFactsEval.activeScalar(6, targetCode: 0) == (isArm64Host ? 1 : 0) && TargetFactsEval.activeScalar(7, targetCode: 0) == (isArm64Host ? 0 : 1))
    expect(TargetFactsEval.activeScalar(10, targetCode: 0) == (isArm64Host ? 1 : 0))
    expect(TargetFactsEval.activeScalar(7, targetCode: 1) == 1 && TargetFactsEval.activeScalar(10, targetCode: 1) == 0)
    expect(TargetFactsEval.activeScalar(8, targetCode: 2 | (6 << 12)) == 1 && TargetFactsEval.activeScalar(9, targetCode: 2) == 1)
}
