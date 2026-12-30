/// Single `SemaLayout` ABI Authority (`compiler/sema/layout.al`, `proven mod`, `no_alloc`, `no_recursion`, C11-seed-safe).
///
/// Replaces ad-hoc 512 B `%al_obj` assumptions with one exact layout & ABI classification authority:
/// 1. Primitive size & natural alignment over `SemaTy` IDs (`1`/`2`/`4`/`8`/`16` B).
/// 2. Exact struct layout (`offsets[]`, rounded `totalSize`, `maxAlign`, `hasPadding`, C11 `_al_zst` empty-struct rule).
/// 3. Split **Internal FastCC** (`<= 32 B` in `1..4` regs) vs **AAPCS64** (`arm64` HFA `v0..v3`, `<= 16 B` `x0..x1`,
///    `> 16 B` `x8 sret`) vs **SysV AMD64** (`x86_64` eightbyte `INTEGER`/`SSE`/`MIXED` for `<= 16 B`, else `MEMORY`).
proven mod compiler.sema.layout

use compiler.ast.arena
use compiler.sema.symbols
use compiler.sema.symbols_ty

/// Canonical ABI passing/return classification codes & single layout authority (`SemaLayout`).
pub struct SemaLayout {
    pub static fun abiVoid() -> u32 spec { effects no_alloc, no_recursion } { 0 }
    pub static fun abiDirectInt() -> u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static fun abiDirectFloat() -> u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static fun abiHfaF32() -> u32 spec { effects no_alloc, no_recursion } { 3 }
    pub static fun abiHfaF64() -> u32 spec { effects no_alloc, no_recursion } { 4 }
    pub static fun abiDirectMixed() -> u32 spec { effects no_alloc, no_recursion } { 5 }
    pub static fun abiIndirectSret() -> u32 spec { effects no_alloc, no_recursion } { 6 }

    /// Returns `true` iff `ty` is a `Str` or typed raw pointer `*T` (`8 B`, `align 8`, nullable `0` niche).
    pub static fun isPtrTy(_ ty: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        ty == 9 || (ty >= 30 && ty <= 39)
    }

    /// Returns `true` iff `ty` is a `Span<T>` fat pointer (`16 B`, `align 8`).
    pub static fun isSpanOrStrTy(_ ty: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        (ty >= 10 && ty <= 12) || (ty >= 21 && ty <= 24) || ty == 28 || ty == 29 || (ty >= 43 && ty <= 45)
    }

    /// Returns `true` iff `ty` is a 128-bit integer or 128-bit SIMD vector (`16 B`, `align 16`).
    pub static fun isWide16Ty(_ ty: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        ty == 17 || ty == 18 || (ty >= 25 && ty <= 27) || ty == 42
    }

    private static fun isScalar8Ty(_ ty: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        ty == 5 || ty == 7 || ty == 8 || ty == 20 || SemaLayout.isPtrTy(ty)
    }

    private static fun isScalar4Ty(_ ty: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        ty == 4 || ty == 6 || ty == 19
    }

    /// Maps `UnsafeRawBuffer` element code (`0..9`) to its canonical `SemaTy` ID (`0` if invalid).
    pub static fun semaTyForRawBufCode(_ ec: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        switch ec {
            case 0 { SemaTy.typeU8 }
            case 1 { SemaTy.typeU32 }
            case 2 { SemaTy.typeU64 }
            case 3 { SemaTy.typeU16 }
            case 4 { SemaTy.typeF32 }
            case 5 { SemaTy.typeF64 }
            case 6 { SemaTy.typeI32 }
            case 7 { SemaTy.typeI64 }
            case 8 { SemaTy.typeI8 }
            case 9 { SemaTy.typeI16 }
            default { SemaTy.typeVoid }
        }
    }

    /// Returns exact byte size of primitive/built-in `SemaTy` ID `ty` (`0` for `void` or unknown user type).
    pub static fun primitiveSize(_ ty: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        if ty == 1 || ty == 2 || ty == 40 { return 1 }
        if ty == 3 || ty == 41 { return 2 }
        if SemaLayout.isScalar4Ty(ty) { return 4 }
        if SemaLayout.isScalar8Ty(ty) { return 8 }
        if SemaLayout.isSpanOrStrTy(ty) || SemaLayout.isWide16Ty(ty) { return 16 }
        0
    }

    /// Returns exact natural byte alignment of primitive/built-in `SemaTy` ID `ty` (`>= 1`).
    pub static fun primitiveAlign(_ ty: u32) -> u32
    spec { effects no_alloc, no_recursion; ensures result >= 1 } {
        if ty == 3 || ty == 41 { return 2 }
        if SemaLayout.isScalar4Ty(ty) { return 4 }
        if SemaLayout.isScalar8Ty(ty) || SemaLayout.isSpanOrStrTy(ty) { return 8 }
        if SemaLayout.isWide16Ty(ty) { return 16 }
        1
    }

    /// Rounds `offset` up to a multiple of power-of-two `align` (`0xFFFF_FFFF` on overflow or invalid align).
    pub static fun alignUp(offset: u32, align: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        if align == 0 || (align & (align -% 1)) != 0 { return 0xFFFF_FFFF }
        let mask: u32 = align -% 1
        if offset > 0xFFFF_FF00 -% mask { return 0xFFFF_FFFF }
        (offset +% mask) & ~mask
    }

    private static fun writeSummary(
        outSummary: inout Span<u32>, size: u32, align: u32, hasPad: u32, overflow: u32
    )
    spec { effects no_alloc, no_recursion; requires outSummary.count >= 4 } {
        outSummary[0] = size
        outSummary[1] = align
        outSummary[2] = hasPad
        outSummary[3] = overflow
    }

    private static fun failSummary(outSummary: inout Span<u32>) -> bool
    spec { effects no_alloc, no_recursion; requires outSummary.count >= 4 } {
        SemaLayout.writeSummary(&outSummary, size: 0, align: 1, hasPad: 0, overflow: 1)
        false
    }

    private static fun hasValidLayoutBufs(
        _ fieldSizes: Span<u32>, _ fieldAligns: Span<u32>, fieldCount: usize, _ outOffsets: Span<u32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        fieldCount <= fieldSizes.count && fieldCount <= fieldAligns.count && fieldCount <= outOffsets.count
    }

    private static fun stepFieldLayout(
        fSz: u32, fAl: u32, state: inout Span<u32>, outOffsets: inout Span<u32>, idx: usize
    ) -> bool
    spec { effects no_alloc, no_recursion; requires state.count >= 3 } {
        let curOff: u32 = state[0]
        let aligned: u32 = SemaLayout.alignUp(offset: curOff, align: fAl)
        if aligned == 0xFFFF_FFFF || fSz > 0xFFFF_FF00 -% aligned { return false }
        if aligned != curOff { state[2] = 1 }
        outOffsets[idx] = aligned
        state[0] = aligned +% fSz
        if fAl > state[1] { state[1] = fAl }
        true
    }

    /// Exact struct layout calculator:
    /// - Writes aligned field byte offsets into `outOffsets[0..fieldCount)`.
    /// - Writes `[totalSize, maxAlign, hasPadding, overflow]` into `outSummary[0..4)`.
    /// - Enforces C11 empty-struct `_al_zst` rule (`size=1, align=1` when `cAbiZst == true`, else `size=0, align=1`).
    pub static fun computeStructLayout(
        _ fieldSizes: Span<u32>, _ fieldAligns: Span<u32>, fieldCount: usize, cAbiZst: bool,
        outOffsets: inout Span<u32>, outSummary: inout Span<u32>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires outSummary.count >= 4 } {
        if fieldCount == 0 {
            SemaLayout.writeSummary(&outSummary, size: cAbiZst ? 1 : 0, align: 1, hasPad: 0, overflow: 0)
            return true
        }
        if !SemaLayout.hasValidLayoutBufs(fieldSizes, fieldAligns, fieldCount: fieldCount, outOffsets) {
            return SemaLayout.failSummary(&outSummary)
        }
        var state = Span<u32>(stack: 3)
        state[0] = 0
        state[1] = 1
        state[2] = 0
        for i in 0..fieldCount {
            if !SemaLayout.stepFieldLayout(fSz: fieldSizes[i], fAl: fieldAligns[i], &state, &outOffsets, idx: i) {
                return SemaLayout.failSummary(&outSummary)
            }
        }
        let total: u32 = SemaLayout.alignUp(offset: state[0], align: state[1])
        if total == 0xFFFF_FFFF { return SemaLayout.failSummary(&outSummary) }
        SemaLayout.writeSummary(&outSummary, size: total, align: state[1], hasPad: total != state[0] ? 1 : state[2], overflow: 0)
        true
    }

    /// Convenience layout calculator directly from primitive/built-in `SemaTy` field IDs (`<= 256` fields).
    pub static fun computeTypedStructLayout(
        _ fieldTys: Span<u32>, fieldCount: usize, cAbiZst: bool,
        outOffsets: inout Span<u32>, outSummary: inout Span<u32>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires outSummary.count >= 4 } {
        if fieldCount > 256 || fieldCount > fieldTys.count {
            SemaLayout.writeSummary(&outSummary, size: 0, align: 1, hasPad: 0, overflow: 1)
            return false
        }
        var fSizes = Span<u32>(stack: 256)
        var fAligns = Span<u32>(stack: 256)
        for i in 0..fieldCount {
            fSizes[i] = SemaLayout.primitiveSize(fieldTys[i])
            fAligns[i] = SemaLayout.primitiveAlign(fieldTys[i])
        }
        SemaLayout.computeStructLayout(fSizes, fAligns, fieldCount: fieldCount, cAbiZst: cAbiZst, &outOffsets, &outSummary)
    }

    /// Returns packed byte-order code from struct `aux` (`1` = `@packed(be)`, `2` = `@packed(le)`, `0` = none).
    pub static fun packedEndian(_ structAux: u32) -> u32
    spec { effects no_alloc, no_recursion; ensures result <= 2 } {
        (structAux & 0x0080) != 0 ? 1 : ((structAux & 0x0100) != 0 ? 2 : 0)
    }

    /// Returns exact bit width for a struct field (`@bits(N)` when `fieldAux & 0x80 != 0`, else `primitiveSize(semaTy) * 8`).
    pub static fun fieldBitWidth(fieldAux: u32, semaTy: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        (fieldAux & 0x0080) != 0 ? ((fieldAux >> 8) & 0x7F) : (SemaLayout.primitiveSize(semaTy) *% 8)
    }

    /// Computes bit-packed wire layout from `bitWidths[0..fieldCount)`:
    /// - Writes cumulative bit offsets into `outBitOffsets[0..fieldCount)`.
    /// - Writes `[wireBytes = ceil(totalBits/8), align = 1, totalBits, overflow]` into `outSummary[0..4)`.
    pub static fun computePackedBitLayout(
        _ bitWidths: Span<u32>, fieldCount: usize, outBitOffsets: inout Span<u32>, outSummary: inout Span<u32>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires outSummary.count >= 4 } {
        if fieldCount == 0 {
            SemaLayout.writeSummary(&outSummary, size: 0, align: 1, hasPad: 0, overflow: 0)
            return true
        }
        if fieldCount > bitWidths.count || fieldCount > outBitOffsets.count {
            return SemaLayout.failSummary(&outSummary)
        }
        var totalBits: u32 = 0
        for i in 0..fieldCount {
            let bw: u32 = bitWidths[i]
            if bw == 0 || bw > 64 || totalBits > 0xFFFF_FF00 -% bw { return SemaLayout.failSummary(&outSummary) }
            outBitOffsets[i] = totalBits
            totalBits +%= bw
        }
        SemaLayout.writeSummary(&outSummary, size: (totalBits +% 7) / 8, align: 1, hasPad: totalBits, overflow: 0)
        true
    }

    /// Computes exact bit-packed wire layout (`ceil(sum(bits)/8)`, `align = 1`) for `@packed(be|le)` or `packed struct`.
    pub static fun computePackedStructLayoutFromAst(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        stateNode: u32, outBitOffsets: inout Span<u32>, outSummary: inout Span<u32>
    ) -> bool {
        let mOff = AstArena.nodeA(ast, stateNode) as usize
        let mCnt = AstArena.nodeB(ast, stateNode) as usize
        var fBits = Span<u32>(stack: 256)
        var fc: usize = 0
        for j in 0..mCnt {
            if mOff +% j >= extra.count { break }
            let m: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, m) != AstKind.fieldDeclaration { continue }
            if fc >= 256 { return SemaLayout.failSummary(&outSummary) }
            let ft: u32 = SemaTable.resolveType(src, tokens, ast, AstArena.nodeA(ast, m))
            let maxBits: u32 = SemaLayout.primitiveSize(ft) *% 8
            let bw: u32 = SemaLayout.fieldBitWidth(fieldAux: AstArena.nodeAux(ast, m), semaTy: ft)
            if maxBits == 0 || bw == 0 || bw > maxBits { return SemaLayout.failSummary(&outSummary) }
            fBits[fc] = bw
            fc +%= 1
        }
        SemaLayout.computePackedBitLayout(fBits, fieldCount: fc, &outBitOffsets, &outSummary)
    }

    /// Computes exact C11 in-memory ABI layout directly from an AST `structDeclaration` node when all fields are primitive/pointer/Span.
    /// Returns `false` if any field is a nested user struct or exceeds 256 fields (`outSummary` still populated).
    pub static fun computeStructLayoutFromAst(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        stateNode: u32, cAbiZst: bool, outOffsets: inout Span<u32>, outSummary: inout Span<u32>
    ) -> bool {
        if (AstArena.nodeAux(ast, stateNode) & 2) != 0 { return SemaLayout.failSummary(&outSummary) }
        let mOff = AstArena.nodeA(ast, stateNode) as usize
        let mCnt = AstArena.nodeB(ast, stateNode) as usize
        var fTys = Span<u32>(stack: 256)
        var fc: usize = 0
        for j in 0..mCnt {
            if mOff +% j >= extra.count { break }
            let m: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, m) != AstKind.fieldDeclaration { continue }
            if fc >= 256 { return SemaLayout.failSummary(&outSummary) }
            let ft: u32 = SemaTable.resolveType(src, tokens, ast, AstArena.nodeA(ast, m))
            if SemaLayout.primitiveSize(ft) == 0 { return SemaLayout.failSummary(&outSummary) }
            fTys[fc] = ft
            fc +%= 1
        }
        SemaLayout.computeTypedStructLayout(fTys, fieldCount: fc, cAbiZst: cAbiZst, &outOffsets, &outSummary)
    }

    /// Internal FastCC classifier: `0 B -> abiVoid`, `1..32 B -> abiDirectInt (1..4 GPRs)`, `> 32 B -> abiIndirectSret`.
    pub static fun classifyFastCc(totalSize: u32, outRegCount: inout Span<u32>) -> u32
    spec { effects no_alloc, no_recursion; requires outRegCount.count >= 1 } {
        if totalSize == 0 {
            outRegCount[0] = 0
            return SemaLayout.abiVoid()
        }
        if totalSize <= 32 {
            outRegCount[0] = (totalSize +% 7) / 8
            return SemaLayout.abiDirectInt()
        }
        outRegCount[0] = 0
        SemaLayout.abiIndirectSret()
    }

    private static fun detectAapcs64Hfa(_ fieldTys: Span<u32>, fieldCount: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        if fieldCount == 0 || fieldCount > 4 || fieldCount > fieldTys.count { return 0 }
        let first: u32 = fieldTys[0]
        if first != SemaTy.typeF32 && first != SemaTy.typeF64 { return 0 }
        for i in 1..fieldCount {
            if fieldTys[i] != first { return 0 }
        }
        first == SemaTy.typeF32 ? SemaLayout.abiHfaF32() : SemaLayout.abiHfaF64()
    }

    /// AAPCS64 (`arm64` C ABI / `@export("C")`) classifier:
    /// - HFA (`1..4` homogeneous `f32` or `f64` fields) -> `abiHfaF32` / `abiHfaF64` (`v0..v3`)
    /// - Non-HFA `<= 16 B` -> `abiDirectInt` (`x0..x1`)
    /// - Non-HFA `> 16 B` -> `abiIndirectSret` (`x8 sret`)
    pub static fun classifyAapcs64(
        _ fieldTys: Span<u32>, fieldCount: usize, totalSize: u32, outRegCount: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires outRegCount.count >= 1 } {
        if totalSize == 0 {
            outRegCount[0] = 0
            return SemaLayout.abiVoid()
        }
        let hfa: u32 = SemaLayout.detectAapcs64Hfa(fieldTys, fieldCount: fieldCount)
        if hfa != 0 {
            outRegCount[0] = fieldCount as u32
            return hfa
        }
        if totalSize <= 16 {
            outRegCount[0] = (totalSize +% 7) / 8
            return SemaLayout.abiDirectInt()
        }
        outRegCount[0] = 0
        SemaLayout.abiIndirectSret()
    }

    private static fun sysVFieldClass(_ ty: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        (ty == SemaTy.typeF32 || ty == SemaTy.typeF64 || ty == SemaTy.typeSimd4F32) ? 1 : 2
    }

    private static fun mergeEightbyteClass(cur: u32, add: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        if cur == 2 || add == 2 { return 2 }
        cur == 1 || add == 1 ? 1 : 0
    }

    private static fun finishSysVClass(eb0: u32, eb1: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        if eb1 == 0 { return eb0 == 1 ? SemaLayout.abiDirectFloat() : SemaLayout.abiDirectInt() }
        if eb0 == 1 && eb1 == 1 { return SemaLayout.abiDirectFloat() }
        if eb0 == 2 && eb1 == 2 { return SemaLayout.abiDirectInt() }
        SemaLayout.abiDirectMixed()
    }

    private static fun accumSysVEightbytes(
        _ fieldTys: Span<u32>, _ fieldOffsets: Span<u32>, fieldCount: usize, outEb: inout Span<u32>
    )
    spec { effects no_alloc, no_recursion; requires outEb.count >= 2 } {
        outEb[0] = 0
        outEb[1] = 0
        for i in 0..fieldCount {
            let off: u32 = fieldOffsets[i]
            let sz: u32 = SemaLayout.primitiveSize(fieldTys[i])
            if sz == 0 { continue }
            let cls: u32 = SemaLayout.sysVFieldClass(fieldTys[i])
            if off < 8 { outEb[0] = SemaLayout.mergeEightbyteClass(cur: outEb[0], add: cls) }
            if off +% sz > 8 { outEb[1] = SemaLayout.mergeEightbyteClass(cur: outEb[1], add: cls) }
        }
    }

    /// SysV AMD64 (`x86_64` C ABI / `@export("C")`) eightbyte classifier:
    /// - `> 16 B` -> `abiIndirectSret` (`MEMORY`)
    /// - `<= 16 B` -> merges per-eightbyte classes (`INTEGER` dominates `SSE`) into `abiDirectInt`/`abiDirectFloat`/`abiDirectMixed`.
    pub static fun classifySysVAmd64(
        _ fieldTys: Span<u32>, _ fieldOffsets: Span<u32>, fieldCount: usize, totalSize: u32, outRegCount: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires outRegCount.count >= 1 } {
        if totalSize == 0 {
            outRegCount[0] = 0
            return SemaLayout.abiVoid()
        }
        if totalSize > 16 || fieldCount > fieldTys.count || fieldCount > fieldOffsets.count {
            outRegCount[0] = 0
            return SemaLayout.abiIndirectSret()
        }
        var eb = Span<u32>(stack: 2)
        SemaLayout.accumSysVEightbytes(fieldTys, fieldOffsets, fieldCount: fieldCount, &eb)
        outRegCount[0] = totalSize <= 8 ? 1 : 2
        SemaLayout.finishSysVClass(eb0: eb[0], eb1: eb[1])
    }
}

suite "compiler.sema.layout — Single SemaLayout Authority & FastCC / AAPCS64 / SysV ABI" {
    test "computes exact empty _al_zst, padded { u8, u64 }, unpadded { u64, u64 }, and Span/Simd layouts" {
        var offs = Span<u32>(stack: 8)
        var sum = Span<u32>(stack: 4)
        var empty = Span<u32>(stack: 1)

        // Empty struct: internal size=0 vs C11 _al_zst size=1, align=1, hasPad=0
        expect(SemaLayout.computeTypedStructLayout(empty, fieldCount: 0, cAbiZst: false, &offs, &sum))
        expect(sum[0] == 0 && sum[1] == 1 && sum[2] == 0 && sum[3] == 0)
        expect(SemaLayout.computeTypedStructLayout(empty, fieldCount: 0, cAbiZst: true, &offs, &sum))
        expect(sum[0] == 1 && sum[1] == 1 && sum[2] == 0 && sum[3] == 0)

        // Padded { u8, u64 }: offset[0]=0, offset[1]=8, size=16, align=8, hasPadding=1
        var padTys = Span<u32>(stack: 2)
        padTys[0] = SemaTy.typeU8
        padTys[1] = SemaTy.typeU64
        expect(SemaLayout.computeTypedStructLayout(padTys, fieldCount: 2, cAbiZst: true, &offs, &sum))
        expect(offs[0] == 0 && offs[1] == 8 && sum[0] == 16 && sum[1] == 8 && sum[2] == 1 && sum[3] == 0)

        // Unpadded { u64, u64 }: size=16, align=8, hasPadding=0
        var unpadTys = Span<u32>(stack: 2)
        unpadTys[0] = SemaTy.typeU64
        unpadTys[1] = SemaTy.typeU64
        expect(SemaLayout.computeTypedStructLayout(unpadTys, fieldCount: 2, cAbiZst: true, &offs, &sum))
        expect(offs[0] == 0 && offs[1] == 8 && sum[0] == 16 && sum[1] == 8 && sum[2] == 0)

        // Span<u8> (16B, align 8), Str (8B, align 8), *u64 (8B, align 8), & Simd16 (16B, align 16)
        expect(SemaLayout.primitiveSize(SemaTy.typeSpanU8) == 16 && SemaLayout.primitiveAlign(SemaTy.typeSpanU8) == 8)
        expect(SemaLayout.primitiveSize(SemaTy.typeString) == 8 && SemaLayout.primitiveAlign(SemaTy.typeString) == 8)
        expect(SemaLayout.primitiveSize(32) == 8 && SemaLayout.primitiveAlign(32) == 8)
        expect(SemaLayout.primitiveSize(SemaTy.typeSimd16) == 16 && SemaLayout.primitiveAlign(SemaTy.typeSimd16) == 16)
        expect(SemaLayout.primitiveSize(SemaLayout.semaTyForRawBufCode(4)) == 4 && SemaLayout.primitiveSize(SemaLayout.semaTyForRawBufCode(5)) == 8)
    }

    test "classifies 3-field f64 HFA (24B), 24B int struct, and mixed { u64, f64 } across FastCC, AAPCS64, and SysV" {
        var offs = Span<u32>(stack: 8)
        var sum = Span<u32>(stack: 4)
        var regs = Span<u32>(stack: 1)

        // 1. 3-field f64 HFA (24B): AAPCS64 -> HFA v0..v2 (3 regs); SysV -> MEMORY; FastCC -> 3 GPRs!
        var vec3 = Span<u32>(stack: 3)
        vec3[0] = SemaTy.typeF64
        vec3[1] = SemaTy.typeF64
        vec3[2] = SemaTy.typeF64
        expect(SemaLayout.computeTypedStructLayout(vec3, fieldCount: 3, cAbiZst: true, &offs, &sum))
        expect(sum[0] == 24 && sum[1] == 8 && sum[2] == 0)
        expect(SemaLayout.classifyAapcs64(vec3, fieldCount: 3, totalSize: 24, &regs) == SemaLayout.abiHfaF64() && regs[0] == 3)
        expect(SemaLayout.classifySysVAmd64(vec3, offs, fieldCount: 3, totalSize: 24, &regs) == SemaLayout.abiIndirectSret() && regs[0] == 0)
        expect(SemaLayout.classifyFastCc(totalSize: 24, &regs) == SemaLayout.abiDirectInt() && regs[0] == 3)

        // 2. 24B integer struct { u64, u64, u64 }: AAPCS64 -> x8 sret; SysV -> MEMORY; FastCC -> 3 GPRs!
        var int3 = Span<u32>(stack: 3)
        int3[0] = SemaTy.typeU64
        int3[1] = SemaTy.typeU64
        int3[2] = SemaTy.typeU64
        expect(SemaLayout.classifyAapcs64(int3, fieldCount: 3, totalSize: 24, &regs) == SemaLayout.abiIndirectSret())
        expect(SemaLayout.classifySysVAmd64(int3, offs, fieldCount: 3, totalSize: 24, &regs) == SemaLayout.abiIndirectSret())
        expect(SemaLayout.classifyFastCc(totalSize: 24, &regs) == SemaLayout.abiDirectInt() && regs[0] == 3)

        // 3. 16B mixed { u64, f64 }: AAPCS64 -> DirectInt (2 regs); SysV -> DirectMixed (rax + xmm0, 2 regs)
        var mix = Span<u32>(stack: 2)
        mix[0] = SemaTy.typeU64
        mix[1] = SemaTy.typeF64
        expect(SemaLayout.computeTypedStructLayout(mix, fieldCount: 2, cAbiZst: true, &offs, &sum))
        expect(SemaLayout.classifyAapcs64(mix, fieldCount: 2, totalSize: 16, &regs) == SemaLayout.abiDirectInt() && regs[0] == 2)
        expect(SemaLayout.classifySysVAmd64(mix, offs, fieldCount: 2, totalSize: 16, &regs) == SemaLayout.abiDirectMixed() && regs[0] == 2)
    }

    test "computes bit-exact packed wire layout ceil(sum(bits)/8) align 1 for HTTP/2 9B BE & 4B LE descriptors" {
        var bOffs = Span<u32>(stack: 8)
        var sum = Span<u32>(stack: 4)
        var h2 = Span<u32>(stack: 5)
        h2[0] = 24
        h2[1] = 8
        h2[2] = 8
        h2[3] = 1
        h2[4] = 31
        expect(SemaLayout.computePackedBitLayout(h2, fieldCount: 5, &bOffs, &sum))
        expect(sum[0] == 9 && sum[1] == 1 && sum[2] == 72 && bOffs[3] == 40 && bOffs[4] == 41)

        var hw = Span<u32>(stack: 4)
        hw[0] = 3
        hw[1] = 5
        hw[2] = 12
        hw[3] = 12
        expect(SemaLayout.computePackedBitLayout(hw, fieldCount: 4, &bOffs, &sum))
        expect(sum[0] == 4 && sum[1] == 1 && sum[2] == 32 && bOffs[1] == 3 && bOffs[2] == 8 && bOffs[3] == 20)

        expect(SemaLayout.packedEndian(0x0080) == 1 && SemaLayout.packedEndian(0x0100) == 2 && SemaLayout.packedEndian(0) == 0)
        expect(SemaLayout.fieldBitWidth(fieldAux: 0x0080 | (24 << 8), semaTy: SemaTy.typeU32) == 24)
        expect(SemaLayout.fieldBitWidth(fieldAux: 0, semaTy: SemaTy.typeU16) == 16)
    }
}
