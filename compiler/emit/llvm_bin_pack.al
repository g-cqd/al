/// `al` Zero-Text Binary LLVM IR Record Packer & Metadata Helpers (`proven`).
///
/// Extracted from `LlvmBinEmit` (`compiler.emit.llvm_bin`) to separate low-level binary
/// stream encoding, header/flag packing, and native ABI extern declarations from function
/// and test lowering.
proven mod compiler.emit.llvm_bin_pack

use compiler.abi.wire
use compiler.ast.arena
use compiler.emit.llvm_emit_err
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_obj
use compiler.emit.llvm_proto
use compiler.lexer.token
use compiler.sema.symbols
use compiler.verify.target_facts

/// Stateless record serializer and header/flag packer for the `0xA1F0` binary IR format.
pub struct LlvmBinPack {
    /// Packs the 64-bit `0xA1F0` function record header word.
    pub static fun packHeader(flags: u32, returnIdentifier: u32, pCount: usize, testIdentifier: u32) -> u64
    spec {
        effects no_alloc, no_recursion
        ensures (result & 0xFFFF) == 0xA1F0
    } {
        0xA1F0
        | (((flags & 0xFFFF) as u64) << 16)
        | (((returnIdentifier & 0xFF) as u64) << 32)
        | (((pCount & 0xFF) as u64) << 40)
        | (((testIdentifier & 0xFFFF) as u64) << 48)
    }

    /// Writes a 5-word (<= 16 params) or 6-word (17..24 params) header, stride-2 IR stream, and packed 32-bit call-pool words into `binaryOutput`.
    pub static fun writeRecordExt(
        _ w0: u64, _ w1: u64, _ w2: u64, _ w3: u64, _ w4: u64, _ w5: u64,
        _ ir: Span<u64>, _ cpool: Span<u32>, binaryOutput: inout Span<u64>, cur: inout Span<u32>
    ) {
        if cur.count == 0 {
            return
        }
        let hdrW: usize = ((w0 >> 40) & 0xFF) > 16 ? 6 : 5
        let instructionCount = (w2 & 0xFFFF_FFFF) as usize
        let cpoolCount = ((w2 >> 32) & 0xFFFF_FFFF) as usize
        let cpWords2: usize = (cpoolCount +% 1) / 2
        var p = cur[0] as usize
        if p +% hdrW +% (instructionCount *% 2) +% cpWords2 > binaryOutput.count {
            return
        }
        binaryOutput[p] = w0
        binaryOutput[p +% 1] = w1
        binaryOutput[p +% 2] = w2
        binaryOutput[p +% 3] = w3
        binaryOutput[p +% 4] = w4
        if hdrW == 6 { binaryOutput[p +% 5] = w5 }
        p +%= hdrW
        let irWords: usize = instructionCount *% 2
        for i in 0..irWords {
            binaryOutput[p +% i] = ir[i]
        }
        p +%= irWords
        for i in 0..cpWords2 {
            let lo: u64 = (i *% 2 < cpoolCount) ? (cpool[i *% 2] as u64) : 0
            let hi: u64 = (i *% 2 +% 1 < cpoolCount) ? (cpool[i *% 2 +% 1] as u64) : 0
            binaryOutput[p +% i] = lo | (hi << 32)
        }
        cur[0] = (p +% cpWords2) as u32
    }

    /// Writes a 5-word header (<= 16 params), stride-2 IR stream, and packed 32-bit call-pool words into `binaryOutput`.
    pub static fun writeRecord(
        _ w0: u64, _ w1: u64, _ w2: u64, _ w3: u64, _ w4: u64,
        _ ir: Span<u64>, _ cpool: Span<u32>, binaryOutput: inout Span<u64>, cur: inout Span<u32>
    ) {
        LlvmBinPack.writeRecordExt(w0, w1, w2, w3, w4, 0, ir, cpool, &binaryOutput, &cur)
    }

    /// Flushes string-ID counter (`bst[26]`), rejection count (`bst[31]`), and first emit-error diagnostic (`bst[241..242]`) into `cur`.
    pub static fun flushMeta(_ bst: Span<u32>, cur: inout Span<u32>) {
        if cur.count >= 10 {
            cur[9] = bst[26]
        }
        if cur.count >= 9 && bst.count >= 32 {
            cur[8] +%= bst[31]
            LlvmEmitErr.flushToCur(bst, &cur)
        }
    }

    private static fun nativeAbiParamId(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ pnode: u32) -> u32 {
        let rawTy: LlvmTy = LlvmObjOps.parameterLLVMType(src, tokens, ast, pnode)
        LlvmTy.isSpan(rawTy) ? LlvmTy.pointerType.id : rawTy.id
    }

    /// Emits a zero-body `extern` (`flags=4`) function declaration record for a `native fun`.
    pub static fun packExternFunction(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        functionNode: u32, pOffset: usize, pCount: usize, returnType: LlvmTy,
        _ ir: Span<u64>, _ cpool: Span<u32>, binaryOutput: inout Span<u64>, cur: inout Span<u32>
    ) {
        if (AstArena.nodeAux(ast, functionNode) & 2) == 0 {
            return
        }
        var packedLo: u64 = 0
        var packedHi: u64 = 0
        var packedExt: u64 = 0
        for i in 0..pCount {
            if pOffset +% i < extra.count && i < 24 {
                let pid: u32 = LlvmBinPack.nativeAbiParamId(src, tokens, ast, extra[pOffset +% i])
                if i < 8 {
                    packedLo = packedLo | (((pid & 0xFF) as u64) << ((i *% 8) as u64))
                } else if i < 16 {
                    packedHi = packedHi | (((pid & 0xFF) as u64) << (((i -% 8) *% 8) as u64))
                } else {
                    packedExt = packedExt | (((pid & 0xFF) as u64) << (((i -% 16) *% 8) as u64))
                }
            }
        }
        let pLim: usize = pCount <= 24 ? pCount : 24
        let w0e: u64 = LlvmBinPack.packHeader(flags: 4, returnIdentifier: returnType.id, pCount: pLim, testIdentifier: 0)
        let w1e: u64 = (0xFFFF_FFFF as u64) | ((AstArena.nodeToken(ast, functionNode) as u64) << 32)
        LlvmBinPack.writeRecordExt(w0e, w1e, 0, packedLo, packedHi, packedExt, ir, cpool, &binaryOutput, &cur)
    }

    /// Computes the emitted name token (synthetic operator/init/overload/opaque-spec tag) for `functionNode`.
    pub static fun emitFunNameToken(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, ownerToken: u32, functionNode: u32, pOffset: usize, pCount: usize, specTag: u32
    ) -> u32 {
        if specTag != 0 {
            return (AstArena.nodeToken(ast, functionNode) & 0xFFFFF) | (specTag << 20)
        }
        let fAux: u32 = AstArena.nodeAux(ast, functionNode)
        let opCode: u32 = (fAux >> 5) & 7
        if opCode != 0 {
            if opCode == 7 {
                return pCount == 3 ? 0xFFFF_FF9D : 0xFFFF_FF9C
            }
            return 0xFFFF_FF90 +% opCode
        }
        if (fAux & 16) != 0 && pCount < 16 {
            let lblTok: u32 = (pCount > 0 && pOffset < extra.count) ? AstArena.nodeB(ast, extra[pOffset]) : 0xFFFF_FFFF
            return SemaTable.initSynthToken(src, tokens, pCount: pCount as u32, firstLabelTok: lblTok)
        }
        let ovTag: u32 = SemaTable.methodOverloadTagForDecl(src, tokens, ast, extra, syms, symCount: symCount, ownerToken: ownerToken, functionNode: functionNode, pOffset: pOffset, pCount: pCount)
        ovTag != 0 ? ((AstArena.nodeToken(ast, functionNode) & 0xFFFFF) | (ovTag << 20)) : AstArena.nodeToken(ast, functionNode)
    }

    private static fun isDeclBoundaryTok(_ tk: u8) -> bool {
        tk == 33 || tk == 34 || tk == 40 || tk == 6 || tk == 7 || tk == 8
    }

    private static fun isInlineAlwaysAt(_ src: Span<u8>, _ tokens: Span<u64>, i: usize, hi: usize) -> bool {
        tokenKind(tokens[i]) == 32 && AstArena.tokenMatches(src, tokens[i], b"@inline") && i +% 3 < hi
            && tokenKind(tokens[i +% 1]) == 35 && tokenKind(tokens[i +% 3]) == 36
            && (AstArena.tokenMatches(src, tokens[i +% 2], b"always") || AstArena.tokenMatches(src, tokens[i +% 2], b"__always"))
    }

    private static fun matchTargetArchExt(_ src: Span<u8>, _ at: u64) -> u32 {
        if AstArena.tokenMatches(src, at, b"wasm_simd") || AstArena.tokenMatches(src, at, b"wasm32") { return 6 }
        if AstArena.tokenMatches(src, at, b"simd") { return 7 }
        if AstArena.tokenMatches(src, at, b"riscv64") || AstArena.tokenMatches(src, at, b"rvv") { return 8 }
        AstArena.tokenMatches(src, at, b"x86") ? 9 : 5
    }

    private static fun matchTargetArch(_ src: Span<u8>, _ at: u64) -> u32 {
        if AstArena.tokenMatches(src, at, b"scalar") { return 1 }
        if AstArena.tokenMatches(src, at, b"neon") || AstArena.tokenMatches(src, at, b"arm64") { return 2 }
        if AstArena.tokenMatches(src, at, b"avx2") || AstArena.tokenMatches(src, at, b"x86_64") { return 3 }
        if AstArena.tokenMatches(src, at, b"avx512") { return 4 }
        LlvmBinPack.matchTargetArchExt(src, at)
    }

    private static fun matchArchPredLo(_ src: Span<u8>, _ tok: u64, arch: u32, archExt: u32) -> u32 {
        if AstArena.tokenMatches(src, tok, b"arm64") || AstArena.tokenMatches(src, tok, b"neon") { return arch == 1 ? 2 : 1 }
        if AstArena.tokenMatches(src, tok, b"x86_64") || AstArena.tokenMatches(src, tok, b"avx2") { return arch == 2 ? 2 : 1 }
        if AstArena.tokenMatches(src, tok, b"avx512") { return (arch == 2 && archExt >= 1 && archExt <= 3) ? 2 : 1 }
        0
    }

    private static fun matchArchPredHi(_ src: Span<u8>, _ tok: u64, arch: u32, archExt: u32) -> u32 {
        if AstArena.tokenMatches(src, tok, b"wasm32") || AstArena.tokenMatches(src, tok, b"wasm_simd") { return arch == 3 ? 2 : 1 }
        if AstArena.tokenMatches(src, tok, b"riscv64") { return arch == 4 ? 2 : 1 }
        if AstArena.tokenMatches(src, tok, b"rvv") { return (arch == 4 && archExt == 6) ? 2 : 1 }
        if AstArena.tokenMatches(src, tok, b"x86") { return arch == 5 ? 2 : 1 }
        0
    }

    private static fun matchOsPtrPred(_ src: Span<u8>, _ tok: u64, targetCode: u32) -> bool {
        let os: u32 = TargetFactsEval.activeCase(1, targetCode: targetCode)
        if AstArena.tokenMatches(src, tok, b"macos") { return os == 1 }
        if AstArena.tokenMatches(src, tok, b"darwin") { return os == 1 || os == 2 }
        if AstArena.tokenMatches(src, tok, b"linux") { return os == 3 }
        let ptrBits: u64 = TargetFactsEval.activeScalar(4, targetCode: targetCode)
        AstArena.tokenMatches(src, tok, b"ptr64") ? (ptrBits == 64) : (AstArena.tokenMatches(src, tok, b"ptr32") && ptrBits == 32)
    }

    private static fun extIsaFactCode(_ src: Span<u8>, _ tok: u64) -> u32 {
        if AstArena.tokenMatches(src, tok, b"crc32") { return 11 }
        if AstArena.tokenMatches(src, tok, b"dotprod") { return 12 }
        if AstArena.tokenMatches(src, tok, b"i8mm") { return 13 }
        if AstArena.tokenMatches(src, tok, b"bf16") { return 14 }
        if AstArena.tokenMatches(src, tok, b"fhm") { return 15 }
        AstArena.tokenMatches(src, tok, b"sme2") ? 16 : 0
    }

    private static fun matchExtIsaPred(_ src: Span<u8>, _ tok: u64, targetCode: u32) -> u32 {
        let fk: u32 = LlvmBinPack.extIsaFactCode(src, tok)
        if fk != 0 { return TargetFactsEval.activeScalar(fk, targetCode: targetCode) != 0 ? 2 : 1 }
        AstArena.tokenMatches(src, tok, b"sme") ? 1 : 0
    }

    private static fun matchSinglePred(_ src: Span<u8>, _ tok: u64, targetCode: u32) -> bool {
        if AstArena.tokenMatches(src, tok, b"scalar") || AstArena.tokenMatches(src, tok, b"posix") { return true }
        let arch: u32 = TargetFactsEval.activeCase(2, targetCode: targetCode)
        let archExt: u32 = (targetCode >> 12) & 7
        if AstArena.tokenMatches(src, tok, b"simd") { return arch <= 3 || (arch == 4 && archExt == 6) }
        let lo: u32 = LlvmBinPack.matchArchPredLo(src, tok, arch: arch, archExt: archExt)
        if lo != 0 { return lo == 2 }
        let hi: u32 = LlvmBinPack.matchArchPredHi(src, tok, arch: arch, archExt: archExt)
        if hi != 0 { return hi == 2 }
        let ext: u32 = LlvmBinPack.matchExtIsaPred(src, tok, targetCode: targetCode)
        if ext != 0 { return ext == 2 }
        LlvmBinPack.matchOsPtrPred(src, tok, targetCode: targetCode)
    }

    private static fun findTargetParenBefore(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> usize {
        let hi = nameToken as usize
        if hi == 0 || hi >= tokens.count { return 0xFFFF_FFFF }
        let lo: usize = hi > 192 ? (hi -% 192) : 0
        var i: usize = hi
        while i > lo limit 192 {
            i -%= 1
            let tk: u8 = tokenKind(tokens[i])
            if LlvmBinPack.isDeclBoundaryTok(tk) { return 0xFFFF_FFFF }
            if tk == 32 && AstArena.tokenMatches(src, tokens[i], b"@target") && i +% 2 < hi && tokenKind(tokens[i +% 1]) == 35 {
                return i +% 1
            }
        }
        0xFFFF_FFFF
    }

    private static fun targetPredsMatchAt(_ src: Span<u8>, _ tokens: Span<u64>, lpIdx: usize, targetCode: u32) -> bool {
        var j: usize = lpIdx +% 1
        var saw = false
        while j < tokens.count && tokenKind(tokens[j]) != 36 limit 128 {
            if tokenKind(tokens[j]) == 39 { j +%= 1
                continue }
            saw = true
            if !LlvmBinPack.matchSinglePred(src, tokens[j], targetCode: targetCode) { return false }
            j +%= 1
        }
        saw
    }

    /// Scans tokens immediately preceding `nameToken` for `@inline(always)` / `@inline(__always)`.
    pub static fun hasInlineAlwaysAttr(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> bool {
        let hi = nameToken as usize
        if hi == 0 || hi >= tokens.count { return false }
        let lo: usize = hi > 128 ? (hi -% 128) : 0
        var i: usize = hi
        while i > lo limit 128 {
            i -%= 1
            if LlvmBinPack.isDeclBoundaryTok(tokenKind(tokens[i])) { return false }
            if LlvmBinPack.isInlineAlwaysAt(src, tokens, i: i, hi: hi) { return true }
        }
        false
    }

    /// Evaluates whether the optional `target(<predicates>)` modifier immediately preceding `nameToken`
    /// matches `targetCode` (returns `true` when no `target(...)` modifier is present).
    pub static fun targetPredicatesMatch(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32, targetCode: u32) -> bool {
        let lp: usize = LlvmBinPack.findTargetParenBefore(src, tokens, nameToken: nameToken)
        lp == 0xFFFF_FFFF ? true : LlvmBinPack.targetPredsMatchAt(src, tokens, lpIdx: lp, targetCode: targetCode)
    }

    /// Scans tokens immediately preceding `nameToken` for `target(scalar|neon|avx2|avx512|wasm_simd|simd|arm64|x86_64|...)`.
    /// Works on single-predicate and comma-separated multi-predicate `target(...)` modifiers on free functions and struct methods.
    pub static fun targetCodeForFun(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> u32 {
        let lp: usize = LlvmBinPack.findTargetParenBefore(src, tokens, nameToken: nameToken)
        if lp == 0xFFFF_FFFF { return 0 }
        var j: usize = lp +% 1
        var firstCode: u32 = 0
        var count: u32 = 0
        while j < tokens.count && tokenKind(tokens[j]) != 36 limit 128 {
            if tokenKind(tokens[j]) != 39 {
                let c: u32 = LlvmBinPack.matchTargetArch(src, tokens[j])
                if count == 0 { firstCode = c }
                count +%= 1
            }
            j +%= 1
        }
        count > 1 ? 10 : firstCode
    }

    private static fun isaBitForPred(_ src: Span<u8>, _ tok: u64) -> u32 {
        if AstArena.tokenMatches(src, tok, b"i8mm") { return 0x0400 }
        if AstArena.tokenMatches(src, tok, b"bf16") { return 0x0800 }
        if AstArena.tokenMatches(src, tok, b"fhm") { return 0x1000 }
        if AstArena.tokenMatches(src, tok, b"crc32") { return 0x2000 }
        if AstArena.tokenMatches(src, tok, b"dotprod") { return 0x4000 }
        if AstArena.tokenMatches(src, tok, b"sme2") { return 0x8000 }
        (AstArena.tokenMatches(src, tok, b"aes") || AstArena.tokenMatches(src, tok, b"sha2") || AstArena.tokenMatches(src, tok, b"sha3")) ? 0x0100 : 0
    }

    /// Extracts `@target(...)` ISA extension flag bits (`bit 8, bits 10..15`) for LLVM `"target-features"` propagation.
    pub static fun targetIsaFlags(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> u32 {
        let lp: usize = LlvmBinPack.findTargetParenBefore(src, tokens, nameToken: nameToken)
        if lp == 0xFFFF_FFFF { return 0 }
        var mask: u32 = 0
        var j: usize = lp +% 1
        while j < tokens.count && tokenKind(tokens[j]) != 36 limit 128 {
            if tokenKind(tokens[j]) != 39 { mask |= LlvmBinPack.isaBitForPred(src, tokens[j]) }
            j +%= 1
        }
        mask
    }

    /// Packs method/divergence/visibility/alwaysinline/readonly-self/`@target` ISA flags into the binary record header flags word.
    pub static fun packFnFlags(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, functionNode: u32, ownerToken: u32, pOffset: usize, pCount: usize) -> u32 {
        let faux: u32 = AstArena.nodeAux(ast, functionNode)
        let fTok: u32 = AstArena.nodeToken(ast, functionNode)
        let isDiv: bool = (faux & Wire.funDivFlag) != 0 || LlvmProto.hasUnboundedForCond(ast, extra, blockN: AstArena.nodeB(ast, functionNode), depth: 0)
        let isRoSelf: bool = ownerToken != 0xFFFF_FFFF && pCount > 0 && pOffset < extra.count && (AstArena.nodeAux(ast, extra[pOffset]) & 3) == 2 && (AstArena.nodeAux(ast, extra[pOffset]) & Wire.paramOwnedFlag) == 0
        let isAlwaysInline: bool = LlvmBinPack.hasInlineAlwaysAttr(src, tokens, nameToken: fTok)
        let isaBits: u32 = LlvmBinPack.targetIsaFlags(src, tokens, nameToken: fTok)
        (ownerToken != 0xFFFF_FFFF ? 1 : 0) | (isDiv ? 8 : 0) | (isAlwaysInline ? 64 : 0) | ((faux & 8) != 0 ? 128 : 0) | (isRoSelf ? 512 : 0) | isaBits
    }

    /// Validates that a struct/enum declaration is neither named `Target` nor cyclic in field layout.
    pub static fun validateStructDecl(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>,
        stateNode: u32, _ bst: Span<u32>, cur: inout Span<u32>
    ) {
        let stTok: u32 = AstArena.nodeToken(ast, stateNode)
        if (stTok as usize) < tokens.count && TargetFactsEval.isTargetWord(src, tokens[stTok as usize]) && cur.count >= 9 {
            cur[8] +%= 1
        }
        if AstArena.nodeKind(ast, stateNode) == AstKind.structDeclaration {
            let ss: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: stTok))
            if ss != 0xFFFF_FFFF && SemaTable.symbolStructHasCycle(syms, ss) && cur.count >= 9 {
                cur[8] +%= 1
            }
        }
    }

    private static fun filterByteAt(_ cur: Span<u32>, _ idx: usize) -> u8 {
        let wIdx: usize = 15 +% (idx / 4)
        wIdx < cur.count ? (((cur[wIdx] >> (((idx & 3) *% 8) as u32)) & 0xFF) as u8) : 0
    }

    /// Checks whether a test declaration's optional `target(...)` modifier matches the active target AND its
    /// string literal title matches the optional packed `--filter` pattern in `cur[14..31]`.
    pub static fun testMatchesFilter(_ src: Span<u8>, _ tokens: Span<u64>, testTok: u32, _ cur: Span<u32>) -> bool {
        let tgtCode: u32 = cur.count >= 11 ? cur[10] : 0
        if !LlvmBinPack.targetPredicatesMatch(src, tokens, nameToken: testTok, targetCode: tgtCode) {
            return false
        }
        if cur.count < 16 || cur[14] == 0 || (testTok as usize) >= tokens.count {
            return true
        }
        let pLen = cur[14] as usize
        let tok: u64 = tokens[testTok as usize]
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if len < pLen || off +% len > src.count {
            return false
        }
        let lim: usize = len -% pLen +% 1
        for s in 0..lim {
            var ok = true
            for k in 0..pLen {
                if src[off +% s +% k] != LlvmBinPack.filterByteAt(cur, k) {
                    ok = false
                    break
                }
            }
            if ok {
                return true
            }
        }
        false
    }

    private static fun preferredTargetCode(_ targetCode: u32) -> u32 {
        switch targetCode & 3 {
            case 0 { (((targetCode >> 12) & 7) == 1 || Target.arch != .x86_64) ? 2 : 3 }
            case 1 { 3 }
            case 2 { 6 }
            default { 1 }
        }
    }

    private static fun scanSiblingTargetMask(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        dOffset: usize, dCount: usize, pref: u32, targetCode: u32, myHash: u64
    ) -> u32 {
        var foundMask: u32 = 0
        for i in 0..dCount {
            if dOffset +% i >= extra.count { break }
            let d: u32 = extra[dOffset +% i]
            if AstArena.nodeKind(ast, d) != AstKind.funDeclaration { continue }
            let dTok: u32 = AstArena.nodeToken(ast, d)
            let dt: u32 = LlvmBinPack.targetCodeForFun(src, tokens, nameToken: dTok)
            if dt == 0 || SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: dTok) != myHash { continue }
            if dt == pref { foundMask |= 1 }
            else if dt == 7 { foundMask |= 2 }
            else if (dt == 5 || dt >= 8) && LlvmBinPack.targetPredicatesMatch(src, tokens, nameToken: dTok, targetCode: targetCode) { foundMask |= 4 }
        }
        foundMask
    }

    private static fun hasSiblingWithName(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        dOffset: usize, dCount: usize, fnNode: u32, myHash: u64
    ) -> bool {
        for i in 0..dCount {
            if dOffset +% i >= extra.count { break }
            let d: u32 = extra[dOffset +% i]
            if d != fnNode && AstArena.nodeKind(ast, d) == AstKind.funDeclaration
                && SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, d)) == myHash
            {
                return true
            }
        }
        false
    }

    /// Selects whether a `target(<predicates>)` function or struct-method variant should be emitted for the active target.
    pub static fun shouldEmitTargetVariant(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        dOffset: usize, dCount: usize, fnNode: u32, targetCode: u32
    ) -> bool {
        let myTok: u32 = AstArena.nodeToken(ast, fnNode)
        let tCode: u32 = LlvmBinPack.targetCodeForFun(src, tokens, nameToken: myTok)
        if tCode == 0 { return true }
        let myHash: u64 = SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: myTok)
        if tCode >= 8 || tCode == 5 {
            return LlvmBinPack.targetPredicatesMatch(src, tokens, nameToken: myTok, targetCode: targetCode)
        }
        if !LlvmBinPack.hasSiblingWithName(src, tokens, ast, extra, dOffset: dOffset, dCount: dCount, fnNode: fnNode, myHash: myHash) {
            return LlvmBinPack.targetPredicatesMatch(src, tokens, nameToken: myTok, targetCode: targetCode)
        }
        let pref: u32 = LlvmBinPack.preferredTargetCode(targetCode)
        let foundMask: u32 = LlvmBinPack.scanSiblingTargetMask(src, tokens, ast, extra, dOffset: dOffset, dCount: dCount, pref: pref, targetCode: targetCode, myHash: myHash)
        if (foundMask & 4) != 0 { return false }
        if (foundMask & 1) != 0 { return tCode == pref }
        if targetCode <= 2 && (foundMask & 2) != 0 { return tCode == 7 }
        tCode == 1
    }
}

test "LlvmBinPack packs 0xA1F0 headers and writes binary IR records cleanly" {
    let hdr: u64 = LlvmBinPack.packHeader(flags: 5, returnIdentifier: 4, pCount: 2, testIdentifier: 7)
    expect((hdr & 0xFFFF) == 0xA1F0)
    expect(((hdr >> 16) & 0xFFFF) == 5)
    expect(((hdr >> 32) & 0xFF) == 4)
    expect(((hdr >> 40) & 0xFF) == 2)
    expect(((hdr >> 48) & 0xFFFF) == 7)
    var ir = Span<u64>(stack: 4)
    var cpool = Span<u32>(stack: 4)
    var out = Span<u64>(stack: 16)
    var cur = Span<u32>(stack: 2)
    LlvmBinPack.writeRecord(hdr, 11, 0, 22, 33, ir, cpool, &out, &cur)
    expect(cur[0] == 5 && out[0] == hdr && out[1] == 11 && out[3] == 22 && out[4] == 33)
    let hdr20: u64 = LlvmBinPack.packHeader(flags: 5, returnIdentifier: 4, pCount: 20, testIdentifier: 0)
    cur[0] = 0
    LlvmBinPack.writeRecordExt(hdr20, 11, 0, 22, 33, 44, ir, cpool, &out, &cur)
    expect(cur[0] == 6 && out[0] == hdr20 && out[4] == 33 && out[5] == 44)
    let tsrc: Span<u8> = "\"alpha_beta_test\""
    var ttoks = Span<u64>(stack: 2)
    ttoks[0] = ((4 as u64) << 56) | ((17 as u64) << 32) | 0
    var fcur = Span<u32>(stack: 32)
    expect(LlvmBinPack.testMatchesFilter(tsrc, ttoks, testTok: 0, fcur))
    fcur[14] = 4
    fcur[15] = 0x6174_6562
    expect(LlvmBinPack.testMatchesFilter(tsrc, ttoks, testTok: 0, fcur))
    fcur[15] = 0x7A7A_7A7A
    expect(!LlvmBinPack.testMatchesFilter(tsrc, ttoks, testTok: 0, fcur))
}
