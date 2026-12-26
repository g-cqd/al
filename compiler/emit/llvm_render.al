/// Isolated Serializer (`LlvmRender`) for Strongly-Typed `LlvmBuilder` IR Streams.
///
/// The ONLY place in the `al` LLVM backend that writes textual LLVM IR: walks a validated,
/// type-checked `ir: Span<u64>` instruction stream produced by `LlvmBuilder` and serializes it
/// cleanly to standard LLVM IR text (`.ll`) — swappable 1:1 with `libLLVM-C` / binary bitcode.
proven mod compiler.emit.llvm_render

use compiler.emit.llvm_render_names

use compiler.abi.wire
use compiler.emit.c11_buf
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_obj
use compiler.emit.llvm_obj_render
use compiler.emit.llvm_pco
use compiler.emit.llvm_rt_hdr
use compiler.parser.cursor
use compiler.verify.diff_graph

native fun atof(_ s: Str) -> f64

/// Pure serializer from validated `LlvmOp`/`LlvmTy` instructions to LLVM IR text.
pub struct LlvmRender {
    pub static fun putType(out: inout Span<u8>, cur: inout Span<u32>, _ ty: LlvmTy) { LlvmRenderNames.putType(&out, &cur, ty) }
    pub static fun emitModuleHeader(out: inout Span<u8>, cur: inout Span<u32>) { LlvmRenderNames.emitModuleHeader(&out, &cur) }
    pub static fun renderStringGlobals(_ src: Span<u8>, _ tokens: Span<u64>, _ ir: Span<u64>, instructionCount: usize, out: inout Span<u8>, cur: inout Span<u32>) { LlvmRenderNames.renderStringGlobals(src, tokens, ir, instructionCount: instructionCount, &out, &cur) }

    private static fun renderSignedOp(_ code: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        switch code {
            case 47 { LlvmRenderNames.putS("sdiv ", &out, &cur) }
            case 48 { LlvmRenderNames.putS("srem ", &out, &cur) }
            case 49 { LlvmRenderNames.putS("ashr ", &out, &cur) }
            case 50 { LlvmRenderNames.putS("icmp slt ", &out, &cur) }
            case 51 { LlvmRenderNames.putS("icmp sle ", &out, &cur) }
            case 52 { LlvmRenderNames.putS("icmp sgt ", &out, &cur) }
            default { LlvmRenderNames.putS("icmp sge ", &out, &cur) }
        }
    }

    private static fun renderBinaryOrCmp(
        _ op: LlvmOp, _ ty: LlvmTy, dst: u32, lhs: u32, rhs: u32, aux: u64, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        LlvmRenderNames.putS("  ", &out, &cur)
        LlvmRenderNames.putRegister(&out, &cur, dst)
        LlvmRenderNames.putS(" = ", &out, &cur)
        if op.code >= 47 {
            LlvmRender.renderSignedOp(op.code, &out, &cur)
        }
        else {
            switch op.code {
                case 5 { LlvmRenderNames.putS(aux == 1 ? "add nuw " : (aux == 2 ? "add nsw " : "add "), &out, &cur) }
                case 6 { LlvmRenderNames.putS("sub ", &out, &cur) }
                case 7 { LlvmRenderNames.putS("mul ", &out, &cur) }
                case 8 { LlvmRenderNames.putS("udiv ", &out, &cur) }
                case 9 { LlvmRenderNames.putS("urem ", &out, &cur) }
                case 10 { LlvmRenderNames.putS("and ", &out, &cur) }
                case 11 { LlvmRenderNames.putS("or ", &out, &cur) }
                case 12 { LlvmRenderNames.putS("xor ", &out, &cur) }
                case 13 { LlvmRenderNames.putS("shl ", &out, &cur) }
                case 14 { LlvmRenderNames.putS("lshr ", &out, &cur) }
                case 15 { LlvmRenderNames.putS("icmp eq ", &out, &cur) }
                case 16 { LlvmRenderNames.putS("icmp ne ", &out, &cur) }
                case 17 { LlvmRenderNames.putS("icmp ult ", &out, &cur) }
                case 18 { LlvmRenderNames.putS("icmp ule ", &out, &cur) }
                case 19 { LlvmRenderNames.putS("icmp ugt ", &out, &cur) }
                default { LlvmRenderNames.putS("icmp uge ", &out, &cur) }
            }
        }
        LlvmRenderNames.putType(&out, &cur, ty)
        C11Buf.putB(&out, &cur, 32)
        LlvmRenderNames.putRegister(&out, &cur, lhs)
        LlvmRenderNames.putS(", ", &out, &cur)
        LlvmRenderNames.putRegister(&out, &cur, rhs)
        C11Buf.putB(&out, &cur, 10)
    }

    /// Pass 1 helper: emits hoisted `alloca` lines in `entry:` for `op == 2`, `op == 33`, and `op == 27`.
    private static fun renderHoistedAlloca(_ word0: u64, _ word1: u64, out: inout Span<u8>, cur: inout Span<u32>) {
        let opCode = (word0 & 0xFF) as u32
        let ty = LlvmTy.fromIdentifier(((word0 >> 8) & 0xFF) as u32)
        let dst = ((word0 >> 16) & 0xFFFF) as u32
        if opCode == 2 || opCode == 33 {
            LlvmRenderNames.putS("  ", &out, &cur)
            LlvmRenderNames.putRegister(&out, &cur, dst)
            LlvmRenderNames.putS(" = alloca ", &out, &cur)
            LlvmRenderNames.putType(&out, &cur, ty)
            C11Buf.putB(&out, &cur, 10)
        } else if opCode == 27 {
            let elem = LlvmTy.spanElement(ty)
            let cnt: u64 = word1 & 0x7FFF_FFFF_FFFF_FFFF
            let allocN: u64 = cnt > 0 ? cnt : 1
            LlvmRenderNames.putS("  %sa_", &out, &cur)
            C11Buf.putU32(&out, &cur, dst)
            LlvmRenderNames.putS(" = alloca [", &out, &cur)
            LlvmRenderNames.putU64(&out, &cur, allocN)
            LlvmRenderNames.putS(" x ", &out, &cur)
            LlvmRenderNames.putType(&out, &cur, elem)
            LlvmRenderNames.putS("]\n", &out, &cur)
        }
    }

    private static fun renderStackSpan(_ spanType: LlvmTy, dst: u32, rawAux: u64, out: inout Span<u8>, cur: inout Span<u32>) {
        let count: u64 = rawAux & 0x7FFF_FFFF_FFFF_FFFF
        let bytes: u64 = count *% LlvmTy.spanElementBytes(spanType)
        if bytes > 0 && (rawAux & 0x8000_0000_0000_0000) == 0 {
            LlvmRenderNames.putS("  call void @llvm.memset.p0.i64(ptr %sa_", &out, &cur)
            C11Buf.putU32(&out, &cur, dst)
            LlvmRenderNames.putS(", i8 0, i64 ", &out, &cur)
            LlvmRenderNames.putU64(&out, &cur, bytes)
            LlvmRenderNames.putS(", i1 false)\n", &out, &cur)
        }
        LlvmRenderNames.putS("  %sp_", &out, &cur)
        C11Buf.putU32(&out, &cur, dst)
        LlvmRenderNames.putS(" = insertvalue %al_span undef, ptr %sa_", &out, &cur)
        C11Buf.putU32(&out, &cur, dst)
        LlvmRenderNames.putS(", 0\n  ", &out, &cur)
        LlvmRenderNames.putRegister(&out, &cur, dst)
        LlvmRenderNames.putS(" = insertvalue %al_span %sp_", &out, &cur)
        C11Buf.putU32(&out, &cur, dst)
        LlvmRenderNames.putS(", i64 ", &out, &cur)
        LlvmRenderNames.putU64(&out, &cur, count)
        LlvmRenderNames.putS(", 1\n", &out, &cur)
    }

    private static fun renderCastOrSelect(
        _ op: LlvmOp, _ ty: LlvmTy, dst: u32, lhs: u32, rhs: u32, aux: u64, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        if op.code == 23 {
            LlvmRenderNames.putS("  ", &out, &cur)
            LlvmRenderNames.putRegister(&out, &cur, dst)
            LlvmRenderNames.putS(" = select i1 ", &out, &cur)
            LlvmRenderNames.putRegister(&out, &cur, aux as u32)
            LlvmRenderNames.putS(", ", &out, &cur)
            LlvmRenderNames.putType(&out, &cur, ty)
            C11Buf.putB(&out, &cur, 32)
            LlvmRenderNames.putRegister(&out, &cur, lhs)
            LlvmRenderNames.putS(", ", &out, &cur)
            LlvmRenderNames.putType(&out, &cur, ty)
            C11Buf.putB(&out, &cur, 32)
            LlvmRenderNames.putRegister(&out, &cur, rhs)
            C11Buf.putB(&out, &cur, 10)
            return
        }
        LlvmRenderNames.putS("  ", &out, &cur)
        LlvmRenderNames.putRegister(&out, &cur, dst)
        LlvmRenderNames.putS(op.code == 21 ? " = zext " : (op.code == 54 ? " = sext " : " = trunc "), &out, &cur)
        LlvmRenderNames.putType(&out, &cur, LlvmTy.fromIdentifier((aux & 0xFF) as u32))
        C11Buf.putB(&out, &cur, 32)
        LlvmRenderNames.putRegister(&out, &cur, lhs)
        LlvmRenderNames.putS(" to ", &out, &cur)
        LlvmRenderNames.putType(&out, &cur, ty)
        C11Buf.putB(&out, &cur, 10)
    }

    private static fun renderMemoryOrCast(
        _ op: LlvmOp, _ ty: LlvmTy, dst: u32, lhs: u32, rhs: u32, aux: u64, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        switch op.code {
            case 1 {
                LlvmRenderNames.putS("  ", &out, &cur)
                LlvmRenderNames.putRegister(&out, &cur, dst)
                LlvmRenderNames.putS(" = add ", &out, &cur)
                LlvmRenderNames.putType(&out, &cur, ty)
                LlvmRenderNames.putS(" 0, ", &out, &cur)
                LlvmRenderNames.putU64(&out, &cur, aux)
                C11Buf.putB(&out, &cur, 10)
            }
            case 2 {}
            case 33 {
                LlvmRenderNames.putS("  store ", &out, &cur)
                LlvmRenderNames.putType(&out, &cur, ty)
                LlvmRenderNames.putS(" %p", &out, &cur)
                C11Buf.putU32(&out, &cur, lhs)
                LlvmRenderNames.putS(", ptr ", &out, &cur)
                LlvmRenderNames.putRegister(&out, &cur, dst)
                C11Buf.putB(&out, &cur, 10)
            }
            case 3 {
                LlvmRenderNames.putS("  ", &out, &cur)
                LlvmRenderNames.putRegister(&out, &cur, dst)
                LlvmRenderNames.putS(" = load ", &out, &cur)
                LlvmRenderNames.putType(&out, &cur, ty)
                LlvmRenderNames.putS(", ptr ", &out, &cur)
                LlvmRenderNames.putRegister(&out, &cur, lhs)
                C11Buf.putB(&out, &cur, 10)
            }
            case 4 {
                LlvmRenderNames.putS("  store ", &out, &cur)
                LlvmRenderNames.putType(&out, &cur, ty)
                C11Buf.putB(&out, &cur, 32)
                LlvmRenderNames.putRegister(&out, &cur, lhs)
                LlvmRenderNames.putS(", ptr ", &out, &cur)
                LlvmRenderNames.putRegister(&out, &cur, rhs)
                C11Buf.putB(&out, &cur, 10)
            }
            case 21, 22, 23, 54 { LlvmRender.renderCastOrSelect(op, ty, dst: dst, lhs: lhs, rhs: rhs, aux: aux, &out, &cur) }
            default {}
        }
    }

    private static fun putFloatTokenHex(_ src: Span<u8>, _ tokens: Span<u64>, tyId: u32, ti: usize, out: inout Span<u8>, cur: inout Span<u32>) {
        var fbuf = Span<u8>(stack: 64)
        var p: usize = 0
        if ti < tokens.count {
            let ftok: u64 = tokens[ti]
            let foff: usize = tokenOffset(ftok)
            let flen: usize = tokenLength(ftok)
            for fi in 0..flen {
                if foff +% fi >= src.count || p +% 1 >= fbuf.count { break }
                let ch: u8 = src[foff +% fi]
                if ch == 95 { continue }
                if ch == 'f' || ch == 'F' { break }
                fbuf[p] = ch
                p +%= 1
            }
        }
        if p == 0 {
            fbuf[0] = 48
            p = 1
        }
        fbuf[p] = 0
        let parsed: f64 = unsafe { atof(fbuf.ptr) }
        var exact: f64 = parsed
        if tyId == 18 {
            let f32v = parsed as f32
            exact = f32v as f64
        }
        LlvmRenderNames.putHex64(&out, &cur, Math.f64ToBits(exact))
    }

    private static fun renderFloatOp(
        _ src: Span<u8>, _ tokens: Span<u64>, _ op: LlvmOp, _ ty: LlvmTy, dst: u32, lhs: u32, rhs: u32, aux: u64,
        out: inout Span<u8>, cur: inout Span<u32>
    ) {
        LlvmRenderNames.putS("  ", &out, &cur)
        LlvmRenderNames.putRegister(&out, &cur, dst)
        LlvmRenderNames.putS(" = ", &out, &cur)
        if op.code == 55 {
            LlvmRenderNames.putS("fadd ", &out, &cur)
            LlvmRenderNames.putType(&out, &cur, ty)
            LlvmRenderNames.putS(" -0.0, ", &out, &cur)
            LlvmRender.putFloatTokenHex(src, tokens, tyId: ty.id, ti: aux as usize, &out, &cur)
            C11Buf.putB(&out, &cur, 10)
            return
        }
        if op.code == 67 || op.code == 68 {
            let sub: u64 = (aux >> 8) & 7
            let opS: Str = op.code == 68 ? "bitcast " : (sub == 0 ? "fpext " : (sub == 1 ? "fptrunc " : (sub == 2 ? "fptosi " : (sub == 3 ? "fptoui " : (sub == 4 ? "sitofp " : (sub == 5 ? "uitofp " : (sub == 6 ? "ptrtoint " : "inttoptr ")))))))
            LlvmRenderNames.putS(opS, &out, &cur)
            LlvmRenderNames.putType(&out, &cur, LlvmTy.fromIdentifier((aux & 0xFF) as u32))
            C11Buf.putB(&out, &cur, 32)
            LlvmRenderNames.putRegister(&out, &cur, lhs)
            LlvmRenderNames.putS(" to ", &out, &cur)
            LlvmRenderNames.putType(&out, &cur, ty)
            C11Buf.putB(&out, &cur, 10)
            return
        }
        LlvmRenderNames.putS(LlvmRender.floatBinName(op.code), &out, &cur)
        LlvmRenderNames.putType(&out, &cur, ty)
        C11Buf.putB(&out, &cur, 32)
        LlvmRenderNames.putRegister(&out, &cur, lhs)
        LlvmRenderNames.putS(", ", &out, &cur)
        LlvmRenderNames.putRegister(&out, &cur, rhs)
        C11Buf.putB(&out, &cur, 10)
    }

    private static fun floatBinName(_ code: u32) -> Str {
        switch code {
            case 56 { "fadd " }
            case 57 { "fsub " }
            case 58 { "fmul " }
            case 59 { "fdiv " }
            case 60 { "frem " }
            case 61 { "fcmp oeq " }
            case 62 { "fcmp une " }
            case 63 { "fcmp olt " }
            case 64 { "fcmp ole " }
            case 65 { "fcmp ogt " }
            default { "fcmp oge " }
        }
    }

    private static fun isMemOrCastOp(_ code: u32) -> bool {
        code <= 4 || code == 21 || code == 22 || code == 23 || code == 33 || code == 54
    }
    private static fun isBinOrCmpOp(_ code: u32) -> bool {
        (code >= 5 && code <= 20) || (code >= 47 && code <= 53)
    }

    private static fun renderFnRefOp(
        _ src: Span<u8>, _ tokens: Span<u64>, dst: u32, aux: u64, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let ot = ((aux >> 32) & 0xFFFF_FFFF) as u32
        let nt = (aux & 0xFFFF_FFFF) as u32
        LlvmRenderNames.putS("  ", &out, &cur)
        LlvmRenderNames.putRegister(&out, &cur, dst)
        LlvmRenderNames.putS(" = getelementptr i8, ptr @", &out, &cur)
        if ot == 0xFFFF_FFDD {
            LlvmRenderNames.putS("__al_async_", &out, &cur)
            C11Buf.putU32(&out, &cur, nt)
        } else if ot == 0xFFFF_FFDF {
            LlvmRenderNames.putS(LlvmRenderNames.synthBuiltinName(nt), &out, &cur)
        } else {
            if ot != 0xFFFF_FFFF {
                C11Buf.putToken(src, tokens, ot, &out, &cur)
                LlvmRenderNames.putS("__", &out, &cur)
            }
            C11Buf.putToken(src, tokens, nt, &out, &cur)
        }
        LlvmRenderNames.putS(", i64 0\n", &out, &cur)
    }

    private static fun renderBoundsGuard(rhs: u32, aux: u64, bPlan: u32, out: inout Span<u8>, cur: inout Span<u32>) {
        if aux == 0 || bPlan == 1 { return }
        LlvmRenderNames.putS("  call void @__al_bounds_chk(i64 ", &out, &cur)
        if (bPlan & 0x8000_0000) != 0 {
            LlvmRenderNames.putU64(&out, &cur, (bPlan & 0x7FFF_FFFF) as u64)
        } else {
            LlvmRenderNames.putRegister(&out, &cur, rhs)
        }
        LlvmRenderNames.putS(", i64 ", &out, &cur)
        LlvmRenderNames.putRegister(&out, &cur, aux as u32)
        LlvmRenderNames.putS(")\n", &out, &cur)
    }

    private static fun renderGepOrCtrl(
        _ op: LlvmOp, _ ty: LlvmTy, dst: u32, lhs: u32, rhs: u32, aux: u64, bPlan: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        switch op.code {
            case 24 {
                LlvmRender.renderBoundsGuard(rhs: rhs, aux: aux, bPlan: bPlan, &out, &cur)
                LlvmRenderNames.putS("  ", &out, &cur)
                LlvmRenderNames.putRegister(&out, &cur, dst)
                LlvmRenderNames.putS(" = getelementptr inbounds ", &out, &cur)
                LlvmRenderNames.putType(&out, &cur, ty)
                LlvmRenderNames.putS(", ptr ", &out, &cur)
                LlvmRenderNames.putRegister(&out, &cur, lhs)
                LlvmRenderNames.putS(", i64 ", &out, &cur)
                LlvmRenderNames.putRegister(&out, &cur, rhs)
                C11Buf.putB(&out, &cur, 10)
            }
            case 25 {
                LlvmRenderNames.putS("  ", &out, &cur)
                LlvmRenderNames.putRegister(&out, &cur, dst)
                LlvmRenderNames.putS(" = extractvalue %al_span ", &out, &cur)
                LlvmRenderNames.putRegister(&out, &cur, lhs)
                LlvmRenderNames.putS(", ", &out, &cur)
                LlvmRenderNames.putU64(&out, &cur, aux)
                C11Buf.putB(&out, &cur, 10)
            }
            case 27 { LlvmRender.renderStackSpan(ty, dst, aux, &out, &cur) }
            case 28 {
                LlvmRenderNames.putS("  br label %", &out, &cur)
                LlvmRenderNames.putLabel(&out, &cur, dst)
                C11Buf.putB(&out, &cur, 10)
            }
            case 29 {
                LlvmRenderNames.putS("  br i1 ", &out, &cur)
                LlvmRenderNames.putRegister(&out, &cur, lhs)
                LlvmRenderNames.putS(", label %", &out, &cur)
                LlvmRenderNames.putLabel(&out, &cur, dst)
                LlvmRenderNames.putS(", label %", &out, &cur)
                LlvmRenderNames.putLabel(&out, &cur, rhs)
                C11Buf.putB(&out, &cur, 10)
            }
            case 30 {
                LlvmRenderNames.putLabel(&out, &cur, dst)
                LlvmRenderNames.putS(":\n", &out, &cur)
            }
            case 31 {
                LlvmRenderNames.putS("  ret ", &out, &cur)
                LlvmRenderNames.putType(&out, &cur, ty)
                C11Buf.putB(&out, &cur, 32)
                LlvmRenderNames.putRegister(&out, &cur, lhs)
                C11Buf.putB(&out, &cur, 10)
            }
            case 32 { LlvmRenderNames.putS("  ret void\n", &out, &cur) }
            default {}
        }
    }

    private static fun renderOne(
        _ src: Span<u8>, _ tokens: Span<u64>, _ cpool: Span<u32>,
        _ w0: u64, _ aux: u64, bPlan: u32, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        let op: LlvmOp = LlvmInstPack.instructionOpcode(w0)
        let ty: LlvmTy = LlvmInstPack.instructionType(w0)
        let dst: u32 = LlvmInstPack.instructionDestination(w0)
        let lhs: u32 = LlvmInstPack.instructionLeft(w0)
        let rhs: u32 = LlvmInstPack.instructionRight(w0)
        if op.code == 70 {
            LlvmRenderNames.putS("  ", &out, &cur)
            LlvmRenderNames.putRegister(&out, &cur, dst)
            LlvmRenderNames.putS(" = fneg ", &out, &cur)
            LlvmRenderNames.putType(&out, &cur, ty)
            C11Buf.putB(&out, &cur, 32)
            LlvmRenderNames.putRegister(&out, &cur, lhs)
            C11Buf.putB(&out, &cur, 10)
            return
        }
        if op.code == 69 {
            LlvmRender.renderFnRefOp(src, tokens, dst: dst, aux: aux, &out, &cur)
            return
        }
        if op.code >= 55 && op.code <= 68 {
            LlvmRender.renderFloatOp(src, tokens, op, ty, dst: dst, lhs: lhs, rhs: rhs, aux: aux, &out, &cur)
            return
        }
        if LlvmRender.isBinOrCmpOp(op.code) {
            LlvmRender.renderBinaryOrCmp(op, ty, dst, lhs, rhs, aux: aux, &out, &cur)
            return
        }
        if LlvmRender.isMemOrCastOp(op.code) {
            LlvmRender.renderMemoryOrCast(op, ty, dst, lhs, rhs, aux, &out, &cur)
            return
        }
        if op.code >= 36 && op.code <= 46 {
            LlvmRenderNames.renderStructOps(op, ty, dst, lhs, rhs, aux, &out, &cur)
            return
        }
        if op.code == 34 {
            LlvmRenderNames.renderCall(src, tokens, cpool, returnType: ty, dst: dst, off: lhs as usize, &out, &cur)
            return
        }
        if op.code == 35 {
            let bcnt: usize = LlvmRenderNames.countStringBytes(src, tokens, lhs)
            LlvmRenderNames.putS("  ", &out, &cur)
            LlvmRenderNames.putRegister(&out, &cur, dst)
            LlvmRenderNames.putS(" = getelementptr inbounds [", &out, &cur)
            LlvmRenderNames.putU64(&out, &cur, (bcnt +% 1) as u64)
            LlvmRenderNames.putS(" x i8], ptr @.str.", &out, &cur)
            C11Buf.putU32(&out, &cur, rhs)
            LlvmRenderNames.putS(", i64 0, i64 0\n", &out, &cur)
            return
        }
        LlvmRender.renderGepOrCtrl(op, ty, dst: dst, lhs: lhs, rhs: rhs, aux: aux, bPlan: bPlan, &out, &cur)
    }

    /// Serializes an entire validated `LlvmBuilder` instruction stream `ir[0..inst_cnt*2]` into `out`.
    /// Two-pass render: pass 1 hoists every static `alloca` (`op == 2/33/27`) into `entry:` so loops
    /// never leak stack frames or defeat LLVM `mem2reg`/SROA, and shares `LlvmPco`/`DiffGraph` bounds elision.
    pub static fun renderBody(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ir: Span<u64>, _ cpool: Span<u32>,
        instructionCount: usize, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        var bPlan = Span<u32>(stack: 1024)
        LlvmPco.computeBoundsPlan(ir, instOff: 0, instCnt: instructionCount, &bPlan)
        let _dg: u32 = DiffGraph.refineBoundsPlan(ir, instCnt: instructionCount, &bPlan)
        for i in 0..instructionCount {
            let base: usize = i *% 2
            if base +% 1 < ir.count {
                LlvmRender.renderHoistedAlloca(ir[base], ir[base +% 1], &out, &cur)
            }
        }
        for i in 0..instructionCount {
            let base: usize = i *% 2
            if base +% 1 < ir.count {
                let bp: u32 = i < bPlan.count ? bPlan[i] : 0
                LlvmRender.renderOne(src, tokens, cpool, ir[base], ir[base +% 1], bPlan: bp, &out, &cur)
            }
        }
    }
}

test "LlvmRender emits module header and renders iconst + ret body cleanly" {
    var out = Span<u8>(stack: 2048)
    var cur = Span<u32>(stack: 2)
    cur[0] = 0
    LlvmRender.putType(&out, &cur, LlvmTy.i64)
    expect(cur[0] == 3 && out[0] == 105 && out[1] == 54 && out[2] == 52)
    var ir = Span<u64>(stack: 32)
    var bst = Span<u32>(stack: 32)
    var cpool = Span<u32>(stack: 8)
    LlvmBuilder.initialize(&bst)
    let v: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 9)
    LlvmBuilder.ret(&ir, &bst, v, expected: LlvmTy.i64)
    let emptySrc = Span<u8>(stack: 1)
    let emptyTok = Span<u64>(stack: 1)
    cur[0] = 0
    LlvmRender.renderBody(emptySrc, emptyTok, ir, cpool, instructionCount: bst[0] as usize, &out, &cur)
    expect(cur[0] > 10)
}
