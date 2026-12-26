/// Isolated Serializer (`LlvmRender`) for Strongly-Typed `LlvmBuilder` IR Streams.
///
/// The ONLY place in the `al` LLVM backend that writes textual LLVM IR: walks a validated,
/// type-checked `ir: Span<u64>` instruction stream produced by `LlvmBuilder` and serializes it
/// cleanly to standard LLVM IR text (`.ll`) — swappable 1:1 with `libLLVM-C` / binary bitcode.
proven mod compiler.emit.llvm_render_names

use compiler.abi.wire
use compiler.driver.al_capi_synth
use compiler.emit.c11_buf
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_obj
use compiler.emit.llvm_obj_render
use compiler.emit.llvm_rt_hdr
use compiler.emit.string_decode
use compiler.parser.cursor

/// Pure serializer from validated `LlvmOp`/`LlvmTy` instructions to LLVM IR text.
pub struct LlvmRenderNames {
    pub static fun putS(_ s: Str, out: inout Span<u8>, cur: inout Span<u32>) {
        if cur.count == 0 {
            return
        }
        var pos = cur[0] as usize
        let cap: usize = out.count
        var i: usize = 0
        for i < 256 limit 256 {
            let b: u8 = (s as *u8)[i]
            if b == 0 {
                break
            }
            if pos < cap {
                out[pos] = b
                pos +%= 1
            }
            i +%= 1
        }
        cur[0] = pos as u32
    }

    pub static fun putU64(out: inout Span<u8>, cur: inout Span<u32>, _ v: u64) {
        if v < 1000 {
            C11Buf.putU32(&out, &cur, v as u32)
            return
        }
        var buf = Span<u8>(stack: 24)
        var n: usize = 0
        var x: u64 = v
        for x > 0 limit 24 {
            if n < buf.count {
                buf[n] = (48 +% (x % 10)) as u8
                n +%= 1
            }
            x = x / 10
        }
        for i in 0..n {
            C11Buf.putB(&out, &cur, buf[n -% 1 -% i])
        }
    }

    /// Emits `0x` followed by 16 uppercase hexadecimal digits (for IEEE-754 LLVM IR hex float constants).
    pub static fun putHex64(out: inout Span<u8>, cur: inout Span<u32>, _ v: u64) {
        C11Buf.putW(&out, &cur, 0x7830, len: 2)
        for i in 0..16 {
            let nib = ((v >> ((60 -% (i *% 4)) as u64)) & 0xF) as u8
            C11Buf.putB(&out, &cur, (nib < 10 ? (48 +% nib) : (55 +% nib)) as u8)
        }
    }

    pub static fun putRegister(out: inout Span<u8>, cur: inout Span<u32>, _ r: u32) {
        if r >= 0xC000 {
            C11Buf.putU32(&out, &cur, r & 0x3FFF)
            return
        }
        if r >= 0x8000 {
            C11Buf.putW(&out, &cur, 0x7025, len: 2)
            C11Buf.putU32(&out, &cur, r & 0x3FFF)
            return
        }
        C11Buf.putW(&out, &cur, 0x7625, len: 2)
        C11Buf.putU32(&out, &cur, r)
    }

    pub static fun putLabel(out: inout Span<u8>, cur: inout Span<u32>, _ l: u32) {
        if l == 0xFFFF_FFFF {
            C11Buf.putW(&out, &cur, 0x7972746E65, len: 5)
            return
        }
        C11Buf.putB(&out, &cur, 76)
        C11Buf.putU32(&out, &cur, l)
    }

    /// Serializes a nominal `LlvmTy` to its exact LLVM IR type spelling via SWAR `put_w`.
    pub static fun putType(out: inout Span<u8>, cur: inout Span<u32>, _ ty: LlvmTy) {
        if ty.id >= 30 && ty.id <= 39 {
            C11Buf.putW(&out, &cur, 0x727470, len: 3)
            return
        }
        switch ty.id {
            case 0 { C11Buf.putW(&out, &cur, 0x64696F76, len: 4) } // void
            case 1 { C11Buf.putW(&out, &cur, 0x3169, len: 2) } // i1
            case 2, 28 { C11Buf.putW(&out, &cur, 0x3869, len: 2) } // i8
            case 3, 29 { C11Buf.putW(&out, &cur, 0x363169, len: 3) } // i16
            case 4, 14 { C11Buf.putW(&out, &cur, 0x323369, len: 3) } // i32
            case 5, 15 { C11Buf.putW(&out, &cur, 0x343669, len: 3) } // i64
            case 6 { C11Buf.putW(&out, &cur, 0x727470, len: 3) } // ptr
            case 7, 8, 9, 23, 24, 25, 26, 27, 41, 42, 43 { C11Buf.putW(&out, &cur, 0x6E6170735F6C6125, len: 8) } // %al_span
            case 10 { C11Buf.putW(&out, &cur, 0x79546D766C4C25, len: 7) } // %LlvmTy
            case 11 { C11Buf.putW(&out, &cur, 0x704F6D766C4C25, len: 7) } // %LlvmOp
            case 12 { C11Buf.putW(&out, &cur, 0x6C61566D766C4C25, len: 8) } // %LlvmVal
            case 13 { C11Buf.putW(&out, &cur, 0x6A626F5F6C6125, len: 7) } // %al_obj
            case 16, 17 { C11Buf.putW(&out, &cur, 0x38323169, len: 4) } // i128
            case 18 { C11Buf.putW(&out, &cur, 0x74616F6C66, len: 5) } // float
            case 19 { C11Buf.putW(&out, &cur, 0x656C62756F64, len: 6) } // double
            case 20 { LlvmRenderNames.putS("<16 x i8>", &out, &cur) }
            case 21 { LlvmRenderNames.putS("<4 x i32>", &out, &cur) }
            case 22 { LlvmRenderNames.putS("<2 x i64>", &out, &cur) }
            case 40 { LlvmRenderNames.putS("<4 x float>", &out, &cur) }
            case 44 { LlvmRenderNames.putS("%al_throw", &out, &cur) }
            case 45 { LlvmRenderNames.putS("%al_reg1", &out, &cur) }
            case 46 { LlvmRenderNames.putS("%al_reg2", &out, &cur) }
            case 47 { LlvmRenderNames.putS("%al_reg3", &out, &cur) }
            case 48 { LlvmRenderNames.putS("%al_reg4", &out, &cur) }
            case 50 { LlvmRenderNames.putS("<2 x double>", &out, &cur) }
            case 51 { LlvmRenderNames.putS("<8 x i16>", &out, &cur) }
            case 52 { LlvmRenderNames.putS("<8 x float>", &out, &cur) }
            case 53 { LlvmRenderNames.putS("<8 x i32>", &out, &cur) }
            default { C11Buf.putW(&out, &cur, 0x343669, len: 3) }
        }
    }

    /// Emits the module header (`%al_span`, `%al_obj`, `%LlvmTy`, `%LlvmOp`, `%LlvmVal`, error globals, `llvm.memset`, `UnsafeRawBuffer`, `HeapBuf`).
    pub static fun emitModuleHeader(out: inout Span<u8>, cur: inout Span<u32>) {
        LlvmRtHeader.emit(&out, &cur)
    }

    pub static fun countStringBytes(_ src: Span<u8>, _ tokens: Span<u64>, _ ti: u32) -> usize {
        (ti as usize) < tokens.count ? StringDecode.decodedLength(src, tokens[ti as usize]) : 0
    }

    private static fun emitIrRawByte(_ b: u8, out: inout Span<u8>, cur: inout Span<u32>) {
        if b < 32 || b >= 127 || b == 34 || b == 92 {
            let hi: u8 = b >> 4
            let lo: u8 = b & 15
            C11Buf.putB(&out, &cur, 92)
            C11Buf.putB(&out, &cur, (hi < 10 ? (48 +% hi) : (55 +% hi)) as u8)
            C11Buf.putB(&out, &cur, (lo < 10 ? (48 +% lo) : (55 +% lo)) as u8)
            return
        }
        C11Buf.putB(&out, &cur, b)
    }

    /// Emits global `@.str.<id>` definitions for any `LlvmOp.str_lit()` instructions in `ir`.
    pub static fun renderStringGlobals(_ src: Span<u8>, _ tokens: Span<u64>, _ ir: Span<u64>, instructionCount: usize, out: inout Span<u8>, cur: inout Span<u32>) {
        for k in 0..instructionCount {
            let base: usize = k *% 2
            if base +% 1 >= ir.count {
                break
            }
            let w0: u64 = ir[base]
            let opc: u32 = LlvmInstPack.instructionOpcode(w0).code
            if opc != 35 && opc != 45 {
                continue
            }
            let ti: u32 = LlvmInstPack.instructionLeft(w0)
            let sid: u32 = LlvmInstPack.instructionRight(w0)
            let tok: u64 = (ti as usize) < tokens.count ? tokens[ti as usize] : 0
            let bcnt: usize = StringDecode.decodedLength(src, tok)
            var dec = Span<u8>.allocate(count: bcnt +% 1)
            let _w: usize = StringDecode.decodeInto(src, tok, writeBytes: true, &dec)
            LlvmRenderNames.putS("@.str.", &out, &cur)
            C11Buf.putU32(&out, &cur, sid)
            LlvmRenderNames.putS(" = private unnamed_addr constant [", &out, &cur)
            LlvmRenderNames.putU64(&out, &cur, (bcnt +% 1) as u64)
            LlvmRenderNames.putS(" x i8] c\"", &out, &cur)
            for j in 0..bcnt {
                LlvmRenderNames.emitIrRawByte(dec[j], &out, &cur)
            }
            dec.deallocate()
            LlvmRenderNames.putS("\\00\"\n", &out, &cur)
        }
    }

    /// Resolves any synthetic runtime token via the canonical `DriverCapiSynth` table.
    pub static fun synthBuiltinName(_ nameToken: u32) -> Str {
        DriverCapiSynth.synthHeapName(nameToken)
    }

    private static fun renderSynthSpecialMember(nameToken: u32, out: inout Span<u8>, cur: inout Span<u32>) -> bool {
        switch nameToken {
            case 0xFFFF_FFDD { LlvmRenderNames.putS("init", &out, &cur) }
            case 0xFFFF_FF97 { LlvmRenderNames.putS("fromIntegerLiteral", &out, &cur) }
            case 0xFFFF_FF98 { LlvmRenderNames.putS("fromArrayLiteral", &out, &cur) }
            case 0xFFFF_FF9B { LlvmRenderNames.putS("release", &out, &cur) }
            case 0xFFFF_FF9C { LlvmRenderNames.putS("subscript_get", &out, &cur) }
            case 0xFFFF_FF9D { LlvmRenderNames.putS("subscript_set", &out, &cur) }
            default { return false }
        }
        true
    }

    pub static fun putCallMemberName(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        if nameToken >= 0xFFFF_E000 && nameToken <= 0xFFFF_EFFF {
            LlvmRenderNames.putS("init_h", &out, &cur)
            C11Buf.putU32(&out, &cur, nameToken & 0x0FFF)
        } else if nameToken >= 0xFFFF_FF80 && nameToken <= 0xFFFF_FF8F {
            LlvmRenderNames.putS("init_", &out, &cur)
            C11Buf.putU32(&out, &cur, nameToken -% 0xFFFF_FF80)
        } else if LlvmRenderNames.renderSynthSpecialMember(nameToken: nameToken, &out, &cur) {
            return
        } else if nameToken >= 0xFFFF_FF91 && nameToken <= 0xFFFF_FF96 {
            C11Buf.putW(&out, &cur, 0x5F706F, len: 3)
            C11Buf.putB(&out, &cur, (48 +% (nameToken -% 0xFFFF_FF90)) as u8)
        } else {
            C11Buf.putToken(src, tokens, nameToken, &out, &cur)
        }
    }

    pub static fun putHashedCalleeName(ownerToken: u32, nameToken: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        if cur.count < 16 {
            return
        }
        let mAddr: u64 = (cur[12] as u64) | ((cur[13] as u64) << 32)
        let bAddr: u64 = (cur[14] as u64) | ((cur[15] as u64) << 32)
        if mAddr == 0 || bAddr == 0 {
            return
        }
        let fnMap: Span<u64> = unsafe { Span(mAddr as *u64, count: 32_768) }
        let fnBuf: Span<u8> = unsafe { Span(bAddr as *u8, count: 262_144) }
        let key: u64 = (((ownerToken & 0xFFFF) as u64) | ((nameToken as u64) << 16)) | 0x0001_0000_0000_0000
        var probe: usize = (key as usize) & 16_383
        for _ in 0..16_384 {
            let slot: usize = probe *% 2
            let k: u64 = fnMap[slot]
            if k == 0 {
                return
            }
            if k == key {
                let off = ((fnMap[slot +% 1] >> 16) & 0xFFFF_FFFF) as usize
                let len = (fnMap[slot +% 1] & 0xFFFF) as usize
                for i in 0..len {
                    if off +% i < fnBuf.count {
                        C11Buf.putB(&out, &cur, fnBuf[off +% i])
                    }
                }
                return
            }
            probe = (probe +% 1) & 16_383
        }
    }

    private static fun isColdTrapCall(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, nameToken: u32) -> bool {
        if ownerToken == 0xFFFF_FFDF && nameToken == 0xFFFF_FF95 {
            return true
        }
        (ownerToken as usize) < tokens.count && (nameToken as usize) < tokens.count
            && AstArena.tokenMatches(src, tokens[ownerToken as usize], b"UnsafeRawBuffer")
            && AstArena.tokenMatches(src, tokens[nameToken as usize], b"trap")
    }

    pub static fun renderCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ cpool: Span<u32>,
        returnType: LlvmTy, dst: u32, off: usize, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        if off +% 2 >= cpool.count {
            return
        }
        let ownerToken: u32 = cpool[off]
        let nameToken: u32 = cpool[off +% 1]
        let argc = cpool[off +% 2] as usize
        LlvmRenderNames.putS("  ", &out, &cur)
        if !LlvmTy.isEquals(returnType, LlvmTy.voidType) {
            LlvmRenderNames.putRegister(&out, &cur, dst)
            LlvmRenderNames.putS(" = ", &out, &cur)
        }
        let isColdTrap: bool = LlvmRenderNames.isColdTrapCall(src, tokens, ownerToken: ownerToken, nameToken: nameToken)
        LlvmRenderNames.putS(isColdTrap ? "call preserve_mostcc " : "call ", &out, &cur)
        LlvmRenderNames.putType(&out, &cur, returnType)
        if ownerToken == 0xFFFF_FFDE {
            C11Buf.putB(&out, &cur, 32)
            LlvmRenderNames.putRegister(&out, &cur, nameToken)
        } else {
            LlvmRenderNames.putS(" @", &out, &cur)
            if ownerToken == 0xFFFF_FFDF {
                LlvmRenderNames.putS(LlvmRenderNames.synthBuiltinName(nameToken), &out, &cur)
            } else if (ownerToken & Wire.calleeTagMask) == Wire.calleeTag {
                LlvmRenderNames.putHashedCalleeName(ownerToken: ownerToken, nameToken: nameToken, &out, &cur)
            } else {
                if ownerToken != 0xFFFF_FFFF {
                    C11Buf.putToken(src, tokens, ownerToken, &out, &cur)
                    LlvmRenderNames.putS("__", &out, &cur)
                }
                LlvmRenderNames.putCallMemberName(src, tokens, nameToken: nameToken, &out, &cur)
            }
        }
        C11Buf.putB(&out, &cur, 40)
        for i in 0..argc {
            if i > 0 {
                LlvmRenderNames.putS(", ", &out, &cur)
            }
            let slot: usize = off +% 3 +% (i *% 2)
            if slot +% 1 < cpool.count {
                LlvmRenderNames.putType(&out, &cur, LlvmTy.fromIdentifier(cpool[slot +% 1]))
                C11Buf.putB(&out, &cur, 32)
                LlvmRenderNames.putRegister(&out, &cur, cpool[slot])
            }
        }
        LlvmRenderNames.putS(")\n", &out, &cur)
    }

    private static fun renderPhi(_ ty: LlvmTy, dst: u32, lhs: u32, rhs: u32, aux: u64, out: inout Span<u8>, cur: inout Span<u32>) {
        LlvmRenderNames.putS("  ", &out, &cur)
        LlvmRenderNames.putRegister(&out, &cur, dst)
        LlvmRenderNames.putS(" = phi ", &out, &cur)
        LlvmRenderNames.putType(&out, &cur, ty)
        LlvmRenderNames.putS(" [ ", &out, &cur)
        LlvmRenderNames.putRegister(&out, &cur, lhs)
        LlvmRenderNames.putS(", %", &out, &cur)
        LlvmRenderNames.putLabel(&out, &cur, (aux & 0xFFFF_FFFF) as u32)
        LlvmRenderNames.putS(" ], [ ", &out, &cur)
        LlvmRenderNames.putRegister(&out, &cur, rhs)
        LlvmRenderNames.putS(", %", &out, &cur)
        LlvmRenderNames.putLabel(&out, &cur, ((aux >> 32) & 0xFFFF_FFFF) as u32)
        LlvmRenderNames.putS(" ]\n", &out, &cur)
    }

    private static fun renderRegThrowPack(dst: u32, lhs: u32, rhs: u32, aux: u64, out: inout Span<u8>, cur: inout Span<u32>) {
        LlvmRenderNames.putS("  %rt0_", &out, &cur)
        C11Buf.putU32(&out, &cur, dst)
        LlvmRenderNames.putS(" = insertvalue %al_throw undef, i64 ", &out, &cur)
        LlvmRenderNames.putRegister(&out, &cur, lhs)
        LlvmRenderNames.putS(", 0\n  %rt1_", &out, &cur)
        C11Buf.putU32(&out, &cur, dst)
        LlvmRenderNames.putS(" = insertvalue %al_throw %rt0_", &out, &cur)
        C11Buf.putU32(&out, &cur, dst)
        LlvmRenderNames.putS(", i64 ", &out, &cur)
        LlvmRenderNames.putRegister(&out, &cur, rhs)
        LlvmRenderNames.putS(", 1\n  ", &out, &cur)
        LlvmRenderNames.putRegister(&out, &cur, dst)
        LlvmRenderNames.putS(" = insertvalue %al_throw %rt1_", &out, &cur)
        C11Buf.putU32(&out, &cur, dst)
        LlvmRenderNames.putS((aux & 1) != 0 ? ", i1 true, 2\n" : ", i1 false, 2\n", &out, &cur)
    }

    /// Renders struct construction, field extraction, default return, and PHI nodes.
    pub static fun renderStructOps(_ op: LlvmOp, _ ty: LlvmTy, dst: u32, lhs: u32, rhs: u32, aux: u64, out: inout Span<u8>, cur: inout Span<u32>) {
        switch op.code {
            case 36 {
                if ty.id == 44 {
                    LlvmRenderNames.renderRegThrowPack(dst: dst, lhs: lhs, rhs: rhs, aux: aux, &out, &cur)
                    return
                }
                LlvmRenderNames.putS("  ", &out, &cur)
                LlvmRenderNames.putRegister(&out, &cur, dst)
                LlvmRenderNames.putS(" = insertvalue ", &out, &cur)
                LlvmRenderNames.putType(&out, &cur, ty)
                LlvmRenderNames.putS(" undef, i32 ", &out, &cur)
                LlvmRenderNames.putRegister(&out, &cur, lhs)
                LlvmRenderNames.putS(", 0\n", &out, &cur)
            }
            case 37 {
                let aggS: Str = aux == 1 ? "%al_span" : "%LlvmVal"
                let f0S: Str = aux == 1 ? "ptr " : "i32 "
                let f1S: Str = aux == 1 ? "i64 " : "%LlvmTy "
                LlvmRenderNames.putS("  %st_", &out, &cur)
                C11Buf.putU32(&out, &cur, dst)
                LlvmRenderNames.putS(" = insertvalue ", &out, &cur)
                LlvmRenderNames.putS(aggS, &out, &cur)
                LlvmRenderNames.putS(" undef, ", &out, &cur)
                LlvmRenderNames.putS(f0S, &out, &cur)
                LlvmRenderNames.putRegister(&out, &cur, lhs)
                LlvmRenderNames.putS(", 0\n  ", &out, &cur)
                LlvmRenderNames.putRegister(&out, &cur, dst)
                LlvmRenderNames.putS(" = insertvalue ", &out, &cur)
                LlvmRenderNames.putS(aggS, &out, &cur)
                LlvmRenderNames.putS(" %st_", &out, &cur)
                C11Buf.putU32(&out, &cur, dst)
                LlvmRenderNames.putS(", ", &out, &cur)
                LlvmRenderNames.putS(f1S, &out, &cur)
                LlvmRenderNames.putRegister(&out, &cur, rhs)
                LlvmRenderNames.putS(", 1\n", &out, &cur)
            }
            case 38 {
                LlvmRenderNames.putS("  ", &out, &cur)
                LlvmRenderNames.putRegister(&out, &cur, dst)
                LlvmRenderNames.putS(" = extractvalue ", &out, &cur)
                LlvmRenderNames.putType(&out, &cur, ty)
                C11Buf.putB(&out, &cur, 32)
                LlvmRenderNames.putRegister(&out, &cur, lhs)
                LlvmRenderNames.putS(", ", &out, &cur)
                C11Buf.putU32(&out, &cur, rhs)
                C11Buf.putB(&out, &cur, 10)
            }
            case 39 {
                LlvmRenderNames.putS("  ret ", &out, &cur)
                LlvmRenderNames.putType(&out, &cur, ty)
                LlvmRenderNames.putS(" zeroinitializer\n", &out, &cur)
            }
            case 40 { LlvmRenderNames.renderPhi(ty, dst: dst, lhs: lhs, rhs: rhs, aux: aux, &out, &cur) }
            default { LlvmObjRender.renderObjectOrError(op, ty, dst: dst, lhs: lhs, rhs: rhs, aux: aux, &out, &cur) }
        }
    }
}
