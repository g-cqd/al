/// Builtin Runtime Namespace & Type-Signature Classifier (`Span`, `Simd`, `Bits`, `Math`, `CT`, `ObjC`, `reflect`).
///
/// Legacy text-LLVM runtime prelude emission was retired in Wave 44 (`t808`) when `al emit-llvm`
/// unified onto `DriverEmitLlvm` (`LLVMPrintModuleToString`).
proven mod compiler.emit.llvm_rt_hdr

use compiler.ast.arena
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_rt_neon
use compiler.parser.cursor

/// Pure runtime namespace & builtin parameter/return type resolver.
pub struct LlvmRtHeader {
    /// Resolves span element width from trailing digits (`*32` / `*64`).
    pub static fun spanTypeFromName(_ src: Span<u8>, _ tokens: Span<u64>, _ mtok: u32) -> LlvmTy {
        let mt: u64 = (mtok as usize) < tokens.count ? tokens[mtok as usize] : 0
        let ml: usize = tokenLength(mt)
        if ml >= 2 && tokenOffset(mt) +% ml -% 1 < src.count {
            let b: u8 = src[tokenOffset(mt) +% ml -% 1]
            if b == 52 { return LlvmTy.spanU64 }
            if b == 50 { return LlvmTy.spanU32 }
        }
        LlvmTy.spanU8
    }

    private static fun firstByteOf(_ src: Span<u8>, _ tokens: Span<u64>, tokIdx: u32) -> u8 {
        if (tokIdx as usize) >= tokens.count {
            return 0
        }
        let off: usize = tokenOffset(tokens[tokIdx as usize])
        off < src.count ? src[off] : 0
    }

    /// Whether token `ot` names the canonical `UnsafeRawBuffer` raw-buffer namespace.
    private static fun isRawBufferNamespace(_ src: Span<u8>, _ ot: u64, firstByte: u8) -> bool {
        firstByte == 85 && AstArena.tokenIsLongWord(src, ot, 0x6152656661736E55, 0x72656666754277, len: 15)
    }

    private static fun isHeapFreeOrMunmap(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32) -> bool {
        if (mtok as usize) >= tokens.count {
            return false
        }
        let tok: u64 = tokens[mtok as usize]
        if AstArena.tokenIsWord(src, tok, 0x65657266, len: 4) {
            return true
        }
        let off: usize = tokenOffset(tok)
        tokenLength(tok) >= 6 && off +% 1 < src.count && src[off] == 109 && src[off +% 1] == 117
    }

    private static fun classifySimdNamespace(_ src: Span<u8>, _ ot: u64) -> u32 {
        if AstArena.tokenIsWord(src, ot, 0x3631646D6953, len: 6) { return 7 }
        if AstArena.tokenIsWord(src, ot, 0x34646D6953, len: 5) { return 8 }
        if AstArena.tokenIsWord(src, ot, 0x32646D6953, len: 5) { return 9 }
        AstArena.tokenIsWord(src, ot, 0x38646D6953, len: 5) ? 12 : 0
    }

    private static fun classifyRtNamespace(_ src: Span<u8>, _ ot: u64, firstByte: u8) -> u32 {
        if LlvmRtHeader.isRawBufferNamespace(src, ot, firstByte: firstByte) {
            return 1
        }
        switch firstByte {
            case 72 { AstArena.tokenIsWord(src, ot, 0x66754270616548, len: 7) ? 2 : 0 }
            case 67 { tokenLength(ot) == 12 ? 5 : 0 }
            case 66 { AstArena.tokenIsWord(src, ot, 0x73746942, len: 4) ? 6 : 0 }
            case 77 { AstArena.tokenIsWord(src, ot, 0x6874614D, len: 4) ? 10 : 0 }
            case 79 { AstArena.tokenIsWord(src, ot, 0x436A624F, len: 4) ? 11 : 0 }
            case 83 { LlvmRtHeader.classifySimdNamespace(src, ot) }
            default { 0 }
        }
    }

    /// Identifies built-in runtime namespaces (`UnsafeRawBuffer`, `HeapBuf`, `ConstantTime`, `Bits`, `Simd16`).
    pub static fun builtinRtKind(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, mtok: u32) -> u32 {
        if ownerToken == 0xFFFF_FFFF || (ownerToken as usize) >= tokens.count {
            return 0
        }
        let ot: u64 = tokens[ownerToken as usize]
        let ns: u32 = LlvmRtHeader.classifyRtNamespace(src, ot, firstByte: LlvmRtHeader.firstByteOf(src, tokens, ownerToken))
        if ns == 1 {
            return LlvmRtHeader.firstByteOf(src, tokens, mtok) == 117 ? 4 : 1
        }
        if ns == 2 {
            return LlvmRtHeader.isHeapFreeOrMunmap(src, tokens, mtok) ? 3 : 2
        }
        ns
    }

    private static fun ctReturnId(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32) -> u32 {
        let mt: u64 = (mtok as usize) < tokens.count ? tokens[mtok as usize] : 0
        let mo: usize = tokenOffset(mt)
        let ml: usize = tokenLength(mt)
        let m0: u8 = mo < src.count ? src[mo] : 0
        switch m0 {
            case 'e', 'w' { 0 }
            case 'i' { 1 }
            case 'b' { ml == 7 ? 4 : 5 }
            default {
                if m0 == 's' && ml == 11 {
                    return 0
                }
                let last: u8 = ml > 0 && mo +% ml -% 1 < src.count ? src[mo +% ml -% 1] : 0
                last == '8' ? 2 : (last == '2' ? 4 : 5)
            }
        }
    }

    private static fun isLoadSimd16(_ src: Span<u8>, _ mt: u64) -> bool {
        AstArena.tokenIsLongWord(src, mt, 0x444D495364616F6C, 0x3631, len: 10)
    }

    private static fun isRawbufU64FirstArg(_ src: Span<u8>, _ mt: u64, m0: u8) -> bool {
        if m0 == 102 || m0 == 114 || m0 == 116 {
            return true
        }
        if m0 == 108 {
            return LlvmRtHeader.isLoadSimd16(src, mt)
        }
        AstArena.tokenIsWord(src, mt, 0x636F6C6C61, len: 5)
    }

    private static fun rawbufReturnA(_ src: Span<u8>, _ mt: u64) -> u32 {
        if AstArena.tokenIsLongWord(src, mt, 0x745363696D6F7461, 0x65726F, len: 11) {
            return 0
        }
        if AstArena.tokenIsLongWord(src, mt, 0x6F4C63696D6F7461, 0x6461, len: 10) {
            return LlvmTy.i64.id
        }
        AstArena.tokenIsWord(src, mt, 0x636F6C6C61, len: 5) ? LlvmTy.i64.id : LlvmTy.pointerType.id
    }

    private static fun rawbufReturnId(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32) -> u32 {
        let mt: u64 = (mtok as usize) < tokens.count ? tokens[mtok as usize] : 0
        let mo: usize = tokenOffset(mt)
        let m0: u8 = mo < src.count ? src[mo] : 0
        switch m0 {
            case 102 { 0 }
            case 108 { LlvmRtHeader.isLoadSimd16(src, mt) ? LlvmTy.simd16.id : LlvmTy.i64.id }
            case 116 { AstArena.tokenIsWord(src, mt, 0x746547736C74, len: 6) ? LlvmTy.i64.id : 0 }
            case 97 { LlvmRtHeader.rawbufReturnA(src, mt) }
            case 109 { LlvmRtHeader.spanTypeFromName(src, tokens, mtok).id }
            case 115 { (mo +% 2 < src.count && src[mo +% 2] == 111) ? 0 : LlvmTy.i8.id }
            default { LlvmTy.i64.id }
        }
    }

    private static fun simd16ReturnId(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32) -> u32 {
        let m0: u8 = LlvmRtHeader.firstByteOf(src, tokens, mtok)
        if m0 == 97 {
            return LlvmTy.i1.id
        }
        if m0 == 109 {
            let tok: u64 = (mtok as usize) < tokens.count ? tokens[mtok as usize] : 0
            return AstArena.tokenIsWord(src, tok, 0x656B616D, len: 4) ? LlvmTy.simd16.id : LlvmTy.i32.id
        }
        LlvmTy.simd16.id
    }

    private static fun simd16ParamType(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32, argIdx: usize) -> LlvmTy {
        let m0: u8 = LlvmRtHeader.firstByteOf(src, tokens, mtok)
        if m0 == 115 || m0 == 109 {
            return LlvmTy.i8
        }
        if m0 == 108 {
            return argIdx == 0 ? LlvmTy.spanU8 : LlvmTy.i64
        }
        LlvmTy.simd16
    }

    private static fun ctParamType(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32, argIdx: usize, fallbackId: u32) -> LlvmTy {
        let retId: u32 = LlvmRtHeader.ctReturnId(src, tokens, mtok)
        if retId == 2 || retId == 4 || retId == 5 {
            if LlvmRtHeader.firstByteOf(src, tokens, mtok) == 115 && argIdx == 0 {
                return LlvmTy.i1
            }
            return LlvmTy.fromIdentifier(retId)
        }
        LlvmTy.fromIdentifier(fallbackId)
    }

    private static fun simd4ParamType(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32, argIdx: usize, fallbackId: u32) -> LlvmTy {
        let m0: u8 = LlvmRtHeader.firstByteOf(src, tokens, mtok)
        if m0 == 109 || m0 == 115 {
            return LlvmTy.i32
        }
        if m0 == 108 {
            return argIdx == 0 ? LlvmTy.fromIdentifier(fallbackId) : LlvmTy.i64
        }
        LlvmTy.simd4
    }

    private static fun simd2ParamType(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32, argIdx: usize, fallbackId: u32) -> LlvmTy {
        let m0: u8 = LlvmRtHeader.firstByteOf(src, tokens, mtok)
        if m0 == 109 || m0 == 115 {
            return LlvmTy.i64
        }
        if m0 == 108 {
            return argIdx == 0 ? LlvmTy.fromIdentifier(fallbackId) : LlvmTy.i64
        }
        LlvmTy.simd2
    }

    private static fun rawbufParamType(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32, argIdx: usize) -> LlvmTy {
        if argIdx != 0 {
            return LlvmTy.i64
        }
        let mt: u64 = (mtok as usize) < tokens.count ? tokens[mtok as usize] : 0
        let mo: usize = tokenOffset(mt)
        let m0: u8 = mo < src.count ? src[mo] : 0
        LlvmRtHeader.isRawbufU64FirstArg(src, mt, m0: m0) ? LlvmTy.i64 : LlvmTy.pointerType
    }

    private static fun isObjCVoidMsg(_ src: Span<u8>, _ mt: u64) -> bool {
        AstArena.tokenIsLongWord(src, mt, 0x746E696F5067736D, 0x30, len: 9)
            || AstArena.tokenIsWord(src, mt, 0x307463655267736D, len: 8)
            || AstArena.tokenIsLongWord(src, mt, 0x656C65726F747561, 0x706F50657361, len: 14)
    }

    private static fun objcReturnId(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32) -> u32 {
        let mt: u64 = (mtok as usize) < tokens.count ? tokens[mtok as usize] : 0
        let mo: usize = tokenOffset(mt)
        let m0: u8 = mo < src.count ? src[mo] : 0
        if m0 == 118 || m0 == 100 || m0 == 115 {
            return 0
        }
        if AstArena.tokenIsLongWord(src, mt, 0x74616F6C4667736D, 0x30, len: 9) {
            return LlvmTy.f64.id
        }
        LlvmRtHeader.isObjCVoidMsg(src, mt) ? 0 : LlvmTy.i64.id
    }

    private static fun isObjCFloatArg(_ src: Span<u8>, _ mt: u64, m0: u8, argIdx: usize) -> bool {
        if argIdx < 2 || argIdx > 5 { return false }
        if (m0 == 118 && tokenLength(mt) >= 9) || AstArena.tokenIsWord(src, mt, 0x337463655267736D, len: 8) { return true }
        argIdx == 2 && AstArena.tokenIsLongWord(src, mt, 0x466874695767736D, 0x3174616F6C, len: 13)
    }

    private static fun isObjCPtrArg0(_ src: Span<u8>, _ mt: u64) -> bool {
        AstArena.tokenIsWord(src, mt, 0x736C63, len: 3) || AstArena.tokenIsWord(src, mt, 0x676E69727473736E, len: 8)
    }

    private static fun isObjCSetBytes(_ src: Span<u8>, _ mt: u64) -> bool {
        AstArena.tokenIsWord(src, mt, 0x7365747942746573, len: 8) || AstArena.tokenIsLongWord(src, mt, 0x7365747942746573, 0x323355, len: 11)
    }

    private static fun objcParamType1(_ src: Span<u8>, _ mt: u64, m0: u8) -> LlvmTy {
        (m0 == 109 || m0 == 118) ? LlvmTy.pointerType : (LlvmRtHeader.isObjCSetBytes(src, mt) ? LlvmTy.i32 : LlvmTy.i64)
    }

    private static fun objcParamType(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32, argIdx: usize) -> LlvmTy {
        let mt: u64 = (mtok as usize) < tokens.count ? tokens[mtok as usize] : 0
        let mo: usize = tokenOffset(mt)
        let m0: u8 = mo < src.count ? src[mo] : 0
        if argIdx == 0 { return LlvmRtHeader.isObjCPtrArg0(src, mt) ? LlvmTy.pointerType : LlvmTy.i64 }
        if argIdx == 1 { return LlvmRtHeader.objcParamType1(src, mt, m0: m0) }
        if argIdx == 2 && m0 == 115 && tokenLength(mt) == 19 { return LlvmTy.userObject }
        LlvmRtHeader.isObjCFloatArg(src, mt, m0: m0, argIdx: argIdx) ? LlvmTy.f64 : LlvmTy.i64
    }

    private static fun bitsIs64(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32) -> bool {
        let mt: u64 = (mtok as usize) < tokens.count ? tokens[mtok as usize] : 0
        let ml: usize = tokenLength(mt)
        let mo: usize = tokenOffset(mt)
        ml >= 2 && mo +% ml <= src.count && src[mo +% ml -% 2] == 54 && src[mo +% ml -% 1] == 52
    }

    private static fun isBitsCrc32c(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32) -> bool {
        let mt: u64 = (mtok as usize) < tokens.count ? tokens[mtok as usize] : 0
        let mo: usize = tokenOffset(mt)
        let ml: usize = tokenLength(mt)
        ml >= 8 && mo +% 6 <= src.count && src[mo] == 'c' && src[mo +% 1] == 'r' && src[mo +% 2] == 'c'
            && src[mo +% 3] == '3' && src[mo +% 4] == '2' && src[mo +% 5] == 'c'
    }

    private static fun bitsParamType(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32, argIdx: usize) -> LlvmTy {
        if LlvmRtHeader.isBitsCrc32c(src, tokens, mtok: mtok) {
            if argIdx == 0 { return LlvmTy.i32 }
            let mt: u64 = (mtok as usize) < tokens.count ? tokens[mtok as usize] : 0
            let ml: usize = tokenLength(mt)
            let last: u8 = ml > 0 && tokenOffset(mt) +% ml -% 1 < src.count ? src[tokenOffset(mt) +% ml -% 1] : 0
            return last == '8' ? LlvmTy.i8 : (last == '4' ? LlvmTy.i64 : LlvmTy.i32)
        }
        LlvmRtHeader.bitsIs64(src, tokens, mtok: mtok) ? LlvmTy.i64 : LlvmTy.i32
    }

    private static fun bitsReturnId(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32) -> u32 {
        if LlvmRtHeader.isBitsCrc32c(src, tokens, mtok: mtok) { return LlvmTy.i32.id }
        LlvmRtHeader.bitsIs64(src, tokens, mtok: mtok) ? LlvmTy.i64.id : LlvmTy.i32.id
    }

    /// Expected parameter type for built-in runtime calls (`UnsafeRawBuffer`, `HeapBuf`, `ConstantTime`, `Bits`, `Simd16`, `Simd4`, `Simd2`, `Math`, `ObjC`).
    pub static fun builtinParamType(_ src: Span<u8>, _ tokens: Span<u64>, rtKind: u32, mtok: u32, argIdx: usize, fallbackId: u32) -> LlvmTy {
        switch rtKind {
            case 1 { LlvmRtHeader.rawbufParamType(src, tokens, mtok: mtok, argIdx: argIdx) }
            case 2, 4 { LlvmTy.i64 }
            case 5 { LlvmRtHeader.ctParamType(src, tokens, mtok: mtok, argIdx: argIdx, fallbackId: fallbackId) }
            case 6 { LlvmRtHeader.bitsParamType(src, tokens, mtok: mtok, argIdx: argIdx) }
            case 7 { LlvmRtHeader.simd16ParamType(src, tokens, mtok: mtok, argIdx: argIdx) }
            case 8 { LlvmRtHeader.simd4ParamType(src, tokens, mtok: mtok, argIdx: argIdx, fallbackId: fallbackId) }
            case 9 { LlvmRtHeader.simd2ParamType(src, tokens, mtok: mtok, argIdx: argIdx, fallbackId: fallbackId) }
            case 10 { LlvmTy.fromIdentifier(LlvmRtNeon.mathTypeId(src, tokens, mtok: mtok, isRet: false)) }
            case 11 { LlvmRtHeader.objcParamType(src, tokens, mtok: mtok, argIdx: argIdx) }
            case 12 { LlvmTy.i16 }
            default { LlvmTy.fromIdentifier(fallbackId) }
        }
    }

    private static fun builtinReturnIdExt(_ src: Span<u8>, _ tokens: Span<u64>, rtKind: u32, mtok: u32) -> u32 {
        switch rtKind {
            case 7 { LlvmRtHeader.simd16ReturnId(src, tokens, mtok) }
            case 8 { LlvmTy.simd4.id }
            case 9 { LlvmTy.simd2.id }
            case 10 { LlvmRtNeon.mathTypeId(src, tokens, mtok: mtok, isRet: true) }
            case 11 { LlvmRtHeader.objcReturnId(src, tokens, mtok) }
            case 12 { LlvmTy.simd8U16.id }
            default { LlvmRtHeader.rawbufReturnId(src, tokens, mtok) }
        }
    }

    /// Returns the LLVM type ID for a built-in runtime call (`UnsafeRawBuffer`, `HeapBuf`, `ConstantTime`, `Bits`, `Simd16`, `Simd4`, `Simd2`, `Math`, `ObjC`).
    pub static fun builtinReturnId(_ src: Span<u8>, _ tokens: Span<u64>, rtKind: u32, mtok: u32) -> u32 {
        switch rtKind {
            case 3 { 0 }
            case 2 { LlvmRtHeader.spanTypeFromName(src, tokens, mtok).id }
            case 4 { LlvmTy.pointerType.id }
            case 5 { LlvmRtHeader.ctReturnId(src, tokens, mtok) }
            case 6 { LlvmRtHeader.bitsReturnId(src, tokens, mtok: mtok) }
            default { LlvmRtHeader.builtinReturnIdExt(src, tokens, rtKind: rtKind, mtok: mtok) }
        }
    }

    /// Returns `true` when `callee` is `reflect.declassify` or `reflect.endorse`.
    pub static fun isReflectCallee(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, callee: u32) -> bool {
        if AstArena.nodeKind(ast, callee) != AstKind.member { return false }
        let btok: u32 = AstArena.nodeToken(ast, AstArena.nodeA(ast, callee))
        (btok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[btok as usize], 0x7463656C666572, len: 7)
    }
}
