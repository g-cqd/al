/// Pure Synthetic Token Resolution and Literal-Constructor Hashing for LLVM Lowering (`proven`).
///
/// Extracted from `LlvmExprP2` to isolate stateless token classification (`Atomic`, `Simd4<u32>`,
/// `Simd4<f32>`, SHA-256 SIMD intrinsics, struct operator opcodes, and `ExpressibleBy*Literal`
/// constructor hash derivation) from stateful LLVM IR emission.
proven mod compiler.emit.llvm_synth_tok

use compiler.ast.arena
use compiler.ast.tok_hash
use compiler.parser.cursor
use compiler.sema.symbols

/// Stateless synthetic-token and literal-constructor hash helpers.
pub struct LlvmSynthTok {
    /// Folds every byte of `bytes` into FNV-1a hash `h` (using the FNV-1a offset basis when `h == 0`).
    pub static fun hashSuffixBytes(_ h: u64, _ bytes: Span<u8>) -> u64
    spec { effects no_alloc, no_recursion } {
        TokHash.fnv64Continue(h != 0 ? h : TokHash.basis64, bytes, off: 0, len: bytes.count)
    }

    private static fun hashOwnerPrefix(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32) -> u64 {
        if ownerToken != 0xFFFF_FFFF && (ownerToken as usize) < tokens.count {
            return TokHash.fnv64Mix(TokHash.fnv64TokenAt(src, tokens, ownerToken), 0x2E)
        }
        TokHash.basis64
    }

    /// Computes the qualified hash for `Owner.fromArrayLiteral` or `Owner.fromIntegerLiteral`.
    pub static fun literalCtorHash(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, isArray: bool) -> u64 {
        let h: u64 = LlvmSynthTok.hashOwnerPrefix(src, tokens, ownerToken: ownerToken)
        if isArray {
            return LlvmSynthTok.hashSuffixBytes(h, b"fromArrayLiteral")
        }
        LlvmSynthTok.hashSuffixBytes(h, b"fromIntegerLiteral")
    }

    /// Returns the synthetic initializer token for `litKind` (`0=integerLiteral`, `1=arrayLiteral`, `2=booleanLiteral`).
    pub static fun initLiteralSynthTokByKind(litKind: u32) -> u32 {
        let label: Span<u8> = litKind == 1 ? b"arrayLiteral" : (litKind == 2 ? b"booleanLiteral" : b"integerLiteral")
        let h: u64 = LlvmSynthTok.hashSuffixBytes(TokHash.basis64 ^ 1, label)
        0xFFFF_E000 | ((((h ^ (h >> 32)) ^ (h >> 16)) & 0x0FFF) as u32)
    }

    /// Returns the synthetic initializer token for array (`true`) or integer (`false`) literal init.
    pub static fun initLiteralSynthTok(isArray: bool) -> u32 {
        LlvmSynthTok.initLiteralSynthTokByKind(litKind: isArray ? 1 : 0)
    }

    /// Computes the qualified hash for `Owner.init#1:{integer,array,boolean}Literal`.
    pub static fun initLiteralCtorHashByKind(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, litKind: u32) -> u64 {
        let h: u64 = LlvmSynthTok.hashOwnerPrefix(src, tokens, ownerToken: ownerToken)
        if litKind == 1 {
            return LlvmSynthTok.hashSuffixBytes(h, b"init#1:arrayLiteral")
        }
        if litKind == 2 {
            return LlvmSynthTok.hashSuffixBytes(h, b"init#1:booleanLiteral")
        }
        LlvmSynthTok.hashSuffixBytes(h, b"init#1:integerLiteral")
    }

    /// Computes the qualified hash for array or integer `init` literal constructors.
    pub static fun initLiteralCtorHash(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, isArray: bool) -> u64 {
        LlvmSynthTok.initLiteralCtorHashByKind(src, tokens, ownerToken: ownerToken, litKind: isArray ? 1 : 0)
    }

    /// Looks up a type's literal constructor (`init(integerLiteral:)` / `fromIntegerLiteral`) and writes its synthetic token to `outTok[0]`.
    pub static fun lookupLiteralCtor(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32,
        ownerToken: u32, isArray: bool, outTok: inout Span<u32>
    ) -> u32 {
        let sInit: u32 = SemaTable.lookup(
            syms, symbolCount: symCount,
            LlvmSynthTok.initLiteralCtorHash(src, tokens, ownerToken: ownerToken, isArray: isArray)
        )
        if sInit != 0xFFFF_FFFF {
            outTok[0] = LlvmSynthTok.initLiteralSynthTok(isArray: isArray)
            return sInit
        }
        outTok[0] = isArray ? 0xFFFF_FF98 : 0xFFFF_FF97
        SemaTable.lookup(
            syms, symbolCount: symCount,
            LlvmSynthTok.literalCtorHash(src, tokens, ownerToken: ownerToken, isArray: isArray)
        )
    }

    /// Maps binary operator token code `tokOp` to a struct operator method code (`1..6`, or `0` if unmapped).
    pub static fun structBinaryOpCode(_ tokOp: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result <= 6
    } {
        switch tokOp {
            case 48, 49 { 1 }
            case 45, 50, 46, 51 { 2 }
            case 52 { 3 }
            case 53 { 4 }
            case 54 { 5 }
            case 55 { 6 }
            default { 0 }
        }
    }

    /// Maps an `Atomic<T>` method name token to its synthetic runtime opcode (`0` if unmatched).
    pub static fun synthAtomicMethodToken(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        if (nameToken as usize) >= tokens.count {
            return 0
        }
        let tok: u64 = tokens[nameToken as usize]
        if AstArena.tokenMatches(src, tok, b"load") {
            return 0xFFFF_FF50
        }
        if AstArena.tokenMatches(src, tok, b"store") {
            return 0xFFFF_FF51
        }
        if AstArena.tokenMatches(src, tok, b"fetchAdd") {
            return 0xFFFF_FF52
        }
        if AstArena.tokenMatches(src, tok, b"fetchSubtract") {
            return 0xFFFF_FF53
        }
        AstArena.tokenMatches(src, tok, b"compareExchange") ? 0xFFFF_FF54 : 0
    }

    private static fun synthSimd4NeonToken(_ src: Span<u8>, _ tok: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        if AstArena.tokenMatches(src, tok, b"zipLo") { return 0xFFFF_FF18 }
        if AstArena.tokenMatches(src, tok, b"zipHi") { return 0xFFFF_FF19 }
        if AstArena.tokenMatches(src, tok, b"umullLo") { return 0xFFFF_FF1A }
        if AstArena.tokenMatches(src, tok, b"umullHi") { return 0xFFFF_FF1B }
        if AstArena.tokenMatches(src, tok, b"asSimd2") { return 0xFFFF_FF1C }
        if AstArena.tokenMatches(src, tok, b"asSimd16") { return 0xFFFF_FFC9 }
        if AstArena.tokenMatches(src, tok, b"and") { return 0xFFFF_FF1D }
        if AstArena.tokenMatches(src, tok, b"shl") { return 0xFFFF_FF1E }
        if AstArena.tokenMatches(src, tok, b"sqrdmlah") { return 0xFFFF_FE6F }
        AstArena.tokenMatches(src, tok, b"shr") ? 0xFFFF_FF1F : 0
    }

    /// Maps extended `Simd2<u64>` methods (`blamka`, `xar`, `eor3`, `reduce*`, `swap`, `blendHL`, `zip*`, `umlal*`, `asSimd4`, `shl`, `shr`, `and`, `or`).
    pub static fun synthSimd2ExtToken(_ src: Span<u8>, _ tok: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        if AstArena.tokenMatches(src, tok, b"blamka") { return 0xFFFF_FFA0 }
        if AstArena.tokenMatches(src, tok, b"xar") { return 0xFFFF_FFA1 }
        if AstArena.tokenMatches(src, tok, b"eor3") { return 0xFFFF_FFA2 }
        if AstArena.tokenMatches(src, tok, b"reduceXor") { return 0xFFFF_FFA3 }
        if AstArena.tokenMatches(src, tok, b"reduceAdd") { return 0xFFFF_FFA8 }
        if AstArena.tokenMatches(src, tok, b"swap") { return 0xFFFF_FFA4 }
        if AstArena.tokenMatches(src, tok, b"blendHL") { return 0xFFFF_FFA5 }
        if AstArena.tokenMatches(src, tok, b"zipLo") { return 0xFFFF_FFA6 }
        if AstArena.tokenMatches(src, tok, b"zipHi") { return 0xFFFF_FFA7 }
        LlvmSynthTok.synthSimd2NeonToken(src, tok)
    }

    private static fun synthSimd2Sha512Token(_ src: Span<u8>, _ tok: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        if AstArena.tokenMatches(src, tok, b"sha512h") { return 0xFFFF_FFBA }
        if AstArena.tokenMatches(src, tok, b"sha512h2") { return 0xFFFF_FFBB }
        if AstArena.tokenMatches(src, tok, b"sha512su0") { return 0xFFFF_FFBC }
        if AstArena.tokenMatches(src, tok, b"bcax") { return 0xFFFF_FE78 }
        if AstArena.tokenMatches(src, tok, b"rax1") { return 0xFFFF_FE79 }
        AstArena.tokenMatches(src, tok, b"sha512su1") ? 0xFFFF_FFBD : 0
    }

    /// Maps extended `Simd2<u64>` NEON kernel methods (`umlalLo`, `umlalHi`, `asSimd4`, `shl`, `shr`, `and`, `or`, `sha512*`).
    pub static fun synthSimd2NeonToken(_ src: Span<u8>, _ tok: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        if AstArena.tokenMatches(src, tok, b"umlalLo") { return 0xFFFF_FFA9 }
        if AstArena.tokenMatches(src, tok, b"umlalHi") { return 0xFFFF_FFAA }
        if AstArena.tokenMatches(src, tok, b"asSimd4") { return 0xFFFF_FFAB }
        if AstArena.tokenMatches(src, tok, b"shl") { return 0xFFFF_FFAC }
        if AstArena.tokenMatches(src, tok, b"shr") { return 0xFFFF_FFAD }
        if AstArena.tokenMatches(src, tok, b"and") { return 0xFFFF_FFAE }
        if AstArena.tokenMatches(src, tok, b"or") { return 0xFFFF_FFAF }
        LlvmSynthTok.synthSimd2Sha512Token(src, tok)
    }

    /// Maps `Simd4<u32>` SHA-256 and arithmetic method names to synthetic tokens (`0` if unmatched).
    private static fun synthSimd4ArithToken(_ src: Span<u8>, _ tok: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        if AstArena.tokenMatches(src, tok, b"min") {
            return 0xFFFF_FF11
        }
        if AstArena.tokenMatches(src, tok, b"max") {
            return 0xFFFF_FF12
        }
        if AstArena.tokenMatches(src, tok, b"reduceAdd") {
            return 0xFFFF_FF13
        }
        if AstArena.tokenMatches(src, tok, b"sub") {
            return 0xFFFF_FF14
        }
        if AstArena.tokenMatches(src, tok, b"mul") {
            return 0xFFFF_FF15
        }
        if AstArena.tokenMatches(src, tok, b"sdot") {
            return 0xFFFF_FF16
        }
        if AstArena.tokenMatches(src, tok, b"udot") {
            return 0xFFFF_FF17
        }
        if AstArena.tokenMatches(src, tok, b"smmla") {
            return 0xFFFF_FE7A
        }
        if AstArena.tokenMatches(src, tok, b"ummla") {
            return 0xFFFF_FE7B
        }
        if AstArena.tokenMatches(src, tok, b"usdot") {
            return 0xFFFF_FE7C
        }
        LlvmSynthTok.synthSimd4NeonToken(src, tok)
    }

    pub static fun synthSimd4ShaToken(_ src: Span<u8>, _ tok: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        if AstArena.tokenMatches(src, tok, b"sha256h") {
            return 0xFFFF_FFD5
        }
        if AstArena.tokenMatches(src, tok, b"sha256h2") {
            return 0xFFFF_FFD6
        }
        if AstArena.tokenMatches(src, tok, b"sha256su0") {
            return 0xFFFF_FFD7
        }
        if AstArena.tokenMatches(src, tok, b"sha256su1") {
            return 0xFFFF_FFD8
        }
        if AstArena.tokenMatches(src, tok, b"store") {
            return 0xFFFF_FFD9
        }
        if AstArena.tokenMatches(src, tok, b"lane") {
            return 0xFFFF_FF10
        }
        LlvmSynthTok.synthSimd4ArithToken(src, tok)
    }

    private static fun synthSimd4F32ArithTok(_ src: Span<u8>, _ tok: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        if AstArena.tokenMatches(src, tok, b"add") { return 0xFFFF_FF27 }
        if AstArena.tokenMatches(src, tok, b"sub") { return 0xFFFF_FF28 }
        if AstArena.tokenMatches(src, tok, b"mul") { return 0xFFFF_FF29 }
        if AstArena.tokenMatches(src, tok, b"min") { return 0xFFFF_FF2A }
        if AstArena.tokenMatches(src, tok, b"max") { return 0xFFFF_FF2B }
        if AstArena.tokenMatches(src, tok, b"div") { return 0xFFFF_FF2D }
        AstArena.tokenMatches(src, tok, b"sqrt") ? 0xFFFF_FF2E : 0
    }

    /// Maps `Simd4<f32>` method names to synthetic tokens (`0` if unmatched).
    pub static fun synthSimd4F32Token(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        if (nameToken as usize) >= tokens.count { return 0 }
        let tok: u64 = tokens[nameToken as usize]
        if AstArena.tokenMatches(src, tok, b"fma") { return 0xFFFF_FF23 }
        if AstArena.tokenMatches(src, tok, b"store") { return 0xFFFF_FF24 }
        if AstArena.tokenMatches(src, tok, b"lane") { return 0xFFFF_FF25 }
        if AstArena.tokenMatches(src, tok, b"reduceAdd") { return 0xFFFF_FF26 }
        if AstArena.tokenMatches(src, tok, b"bfdot") { return 0xFFFF_FE7D }
        if AstArena.tokenMatches(src, tok, b"bfmmla") { return 0xFFFF_FE77 }
        if AstArena.tokenMatches(src, tok, b"fmlal") { return 0xFFFF_FE7E }
        if AstArena.tokenMatches(src, tok, b"fmlal2") { return 0xFFFF_FE7F }
        LlvmSynthTok.synthSimd4F32ArithTok(src, tok)
    }

    /// Maps `Simd4<u32>` core and SHA-256 method names to synthetic tokens (`0` if unmatched).
    pub static fun synthSimd4Token(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        if (nameToken as usize) >= tokens.count {
            return 0
        }
        let tok: u64 = tokens[nameToken as usize]
        if AstArena.tokenMatches(src, tok, b"add") {
            return 0xFFFF_FFD0
        }
        if AstArena.tokenMatches(src, tok, b"xor") {
            return 0xFFFF_FFD1
        }
        if AstArena.tokenMatches(src, tok, b"bswap") {
            return 0xFFFF_FFD2
        }
        if AstArena.tokenMatches(src, tok, b"rotl") {
            return 0xFFFF_FFD3
        }
        if AstArena.tokenMatches(src, tok, b"rotateLanes") {
            return 0xFFFF_FFD4
        }
        LlvmSynthTok.synthSimd4ShaToken(src, tok)
    }
}

test "LlvmSynthTok maps operator codes, Atomic methods, and Simd4 methods deterministically" {
    expect(LlvmSynthTok.structBinaryOpCode(48) == 1 && LlvmSynthTok.structBinaryOpCode(52) == 3 && LlvmSynthTok.structBinaryOpCode(99) == 0)
    let src: Span<u8> = b"load store fetchAdd sha256h fma rotl"
    var toks = Span<u64>(stack: 6)
    toks[0] = (0 as u64) | ((4 as u64) << 32) | ((25 as u64) << 56)
    toks[1] = (5 as u64) | ((5 as u64) << 32) | ((25 as u64) << 56)
    toks[2] = (11 as u64) | ((8 as u64) << 32) | ((25 as u64) << 56)
    toks[3] = (20 as u64) | ((7 as u64) << 32) | ((25 as u64) << 56)
    toks[4] = (28 as u64) | ((3 as u64) << 32) | ((25 as u64) << 56)
    toks[5] = (32 as u64) | ((4 as u64) << 32) | ((25 as u64) << 56)
    expect(LlvmSynthTok.synthAtomicMethodToken(src, toks, nameToken: 0) == 0xFFFF_FF50)
    expect(LlvmSynthTok.synthAtomicMethodToken(src, toks, nameToken: 2) == 0xFFFF_FF52)
    expect(LlvmSynthTok.synthSimd4Token(src, toks, nameToken: 3) == 0xFFFF_FFD5)
    expect(LlvmSynthTok.synthSimd4F32Token(src, toks, nameToken: 4) == 0xFFFF_FF23)
    expect(LlvmSynthTok.synthSimd4Token(src, toks, nameToken: 5) == 0xFFFF_FFD3)
}
