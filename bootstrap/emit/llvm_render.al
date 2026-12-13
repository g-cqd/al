/// Isolated Serializer (`LlvmRender`) for Strongly-Typed `LlvmBuilder` IR Streams (SH11).
///
/// The ONLY place in the pure-`al` LLVM backend that writes textual LLVM IR: walks a validated,
/// type-checked `ir: Span<u64>` instruction stream produced by `LlvmBuilder` and serializes it
/// cleanly to standard LLVM IR text (`.ll`) — swappable 1:1 with `libLLVM-C` / binary bitcode!
mod bootstrap.emit.llvm_render

use bootstrap.parser.cursor
use bootstrap.emit.c11_buf
use bootstrap.emit.llvm_ir_ty
use bootstrap.emit.llvm_obj
use bootstrap.emit.llvm_rt_hdr

/// Pure serializer from validated `LlvmOp`/`LlvmTy` instructions to LLVM IR text.
pub struct LlvmRender {
    private fun put_s(_ s: Str, mut out: Span<u8>, mut cur: Span<u32>) {
        if cur.count == 0 { return }
        var pos: usize = cur[0] as usize
        let cap: usize = out.count
        var i: usize = 0
        for i < 256 limit 256 {
            let b: u8 = RawBuf.str_byte(s, at: i)
            if b == 0 { break }
            if pos < cap { out[pos] = b; pos = pos +% 1 }
            i = i +% 1
        }
        cur[0] = pos as u32
    }

    private fun put_u64(mut out: Span<u8>, mut cur: Span<u32>, _ v: u64) {
        if v < 1000 { C11Buf.put_u32(mut out, mut cur, v as u32); return }
        var buf: Span<u8> = StackBuf.alloc(24)
        var n: usize = 0; var x: u64 = v
        for x > 0 limit 24 {
            if n < buf.count { buf[n] = (48 +% (x % 10)) as u8; n = n +% 1 }
            x = x / 10
        }
        for i in 0..n { C11Buf.put_b(mut out, mut cur, buf[n -% 1 -% i]) }
    }

    private fun put_reg(mut out: Span<u8>, mut cur: Span<u32>, _ r: u32) {
        if r >= 0xC000 { C11Buf.put_u32(mut out, mut cur, r & 0x3FFF); return }
        if r >= 0x8000 { C11Buf.put_w(mut out, mut cur, 0x7025, len: 2); C11Buf.put_u32(mut out, mut cur, r & 0x3FFF); return }
        C11Buf.put_w(mut out, mut cur, 0x7625, len: 2); C11Buf.put_u32(mut out, mut cur, r)
    }

    private fun put_lbl(mut out: Span<u8>, mut cur: Span<u32>, _ l: u32) {
        if l == 0xFFFF_FFFF { C11Buf.put_w(mut out, mut cur, 0x7972746E65, len: 5); return }
        C11Buf.put_b(mut out, mut cur, 76); C11Buf.put_u32(mut out, mut cur, l)
    }

    /// Serializes a nominal `LlvmTy` to its exact LLVM IR type spelling via SWAR `put_w`.
    pub fun put_ty(mut out: Span<u8>, mut cur: Span<u32>, _ ty: LlvmTy) {
        switch ty.id {
            case 0 { C11Buf.put_w(mut out, mut cur, 0x64696F76, len: 4) }             // void
            case 1 { C11Buf.put_w(mut out, mut cur, 0x3169, len: 2) }                 // i1
            case 2 { C11Buf.put_w(mut out, mut cur, 0x3869, len: 2) }                 // i8
            case 3 { C11Buf.put_w(mut out, mut cur, 0x363169, len: 3) }               // i16
            case 4 { C11Buf.put_w(mut out, mut cur, 0x323369, len: 3) }               // i32
            case 5 { C11Buf.put_w(mut out, mut cur, 0x343669, len: 3) }               // i64
            case 6 { C11Buf.put_w(mut out, mut cur, 0x727470, len: 3) }               // ptr
            case 7, 8, 9 { C11Buf.put_w(mut out, mut cur, 0x6E6170735F6C6125, len: 8) } // %al_span
            case 10 { C11Buf.put_w(mut out, mut cur, 0x79546D766C4C25, len: 7) }      // %LlvmTy
            case 11 { C11Buf.put_w(mut out, mut cur, 0x704F6D766C4C25, len: 7) }      // %LlvmOp
            case 12 { C11Buf.put_w(mut out, mut cur, 0x6C61566D766C4C25, len: 8) }    // %LlvmVal
            case 13 { C11Buf.put_w(mut out, mut cur, 0x6A626F5F6C6125, len: 7) }      // %al_obj
            default { C11Buf.put_w(mut out, mut cur, 0x343669, len: 3) }
        }
    }

    /// Emits the module header (`%al_span`, `%al_obj`, `%LlvmTy`, `%LlvmOp`, `%LlvmVal`, error globals, `llvm.memset`, `RawBuf`, `HeapBuf`).
    pub fun emit_module_header(mut out: Span<u8>, mut cur: Span<u32>) {
        LlvmRtHeader.emit(mut out, mut cur)
    }

    private fun count_str_bytes(_ src: Span<u8>, _ tokens: Span<u64>, _ ti: u32) -> usize {
        let tok: u64 = (ti as usize) < tokens.count ? tokens[ti as usize] : 0
        let off: usize = tok_off(tok) +% 1
        let raw_len: usize = tok_len(tok) >= 2 ? (tok_len(tok) -% 2) : 0
        var cnt: usize = 0; var i: usize = 0
        for i < raw_len limit raw_len {
            if off +% i < src.count && src[off +% i] == 92 && i +% 1 < raw_len { i = i +% 2 } else { i = i +% 1 }
            cnt = cnt +% 1
        }
        cnt
    }

    private fun emit_escaped_byte(_ nb: u8, mut out: Span<u8>, mut cur: Span<u32>) {
        switch nb {
            case 110 { LlvmRender.put_s("\\0A", mut out, mut cur) }
            case 34  { LlvmRender.put_s("\\22", mut out, mut cur) }
            case 92  { LlvmRender.put_s("\\5C", mut out, mut cur) }
            default  { C11Buf.put_b(mut out, mut cur, nb) }
        }
    }

    /// Emits global `@.str.<id>` definitions for any `LlvmOp.str_lit()` instructions in `ir`.
    pub fun render_str_globals(_ src: Span<u8>, _ tokens: Span<u64>, _ ir: Span<u64>, inst_cnt: usize, mut out: Span<u8>, mut cur: Span<u32>) {
        for k in 0..inst_cnt {
            let base: usize = k *% 2
            if base +% 1 >= ir.count { break }
            let w0: u64 = ir[base]
            let opc: u32 = LlvmInstPack.inst_op(w0).code
            if opc != 35 && opc != 45 { continue }
            let ti: u32 = LlvmInstPack.inst_lhs(w0); let sid: u32 = LlvmInstPack.inst_rhs(w0)
            let bcnt: usize = LlvmRender.count_str_bytes(src, tokens, ti)
            let tok: u64 = (ti as usize) < tokens.count ? tokens[ti as usize] : 0
            let off: usize = tok_off(tok) +% 1; let raw_len: usize = tok_len(tok) >= 2 ? (tok_len(tok) -% 2) : 0
            LlvmRender.put_s("@.str.", mut out, mut cur); C11Buf.put_u32(mut out, mut cur, sid)
            LlvmRender.put_s(" = private unnamed_addr constant [", mut out, mut cur)
            LlvmRender.put_u64(mut out, mut cur, (bcnt +% 1) as u64); LlvmRender.put_s(" x i8] c\"", mut out, mut cur)
            var j: usize = 0
            for j < raw_len limit raw_len {
                if off +% j >= src.count { break }
                if src[off +% j] == 92 && j +% 1 < raw_len {
                    LlvmRender.emit_escaped_byte(src[off +% j +% 1], mut out, mut cur); j = j +% 2
                } else { C11Buf.put_b(mut out, mut cur, src[off +% j]); j = j +% 1 }
            }
            LlvmRender.put_s("\\00\"\n", mut out, mut cur)
        }
    }

    private fun render_bin_or_cmp(
        _ op: LlvmOp, _ ty: LlvmTy, dst: u32, lhs: u32, rhs: u32, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        LlvmRender.put_s("  ", mut out, mut cur); LlvmRender.put_reg(mut out, mut cur, dst); LlvmRender.put_s(" = ", mut out, mut cur)
        switch op.code {
            case 5  { LlvmRender.put_s("add ", mut out, mut cur) }
            case 6  { LlvmRender.put_s("sub ", mut out, mut cur) }
            case 7  { LlvmRender.put_s("mul ", mut out, mut cur) }
            case 8  { LlvmRender.put_s("udiv ", mut out, mut cur) }
            case 9  { LlvmRender.put_s("urem ", mut out, mut cur) }
            case 10 { LlvmRender.put_s("and ", mut out, mut cur) }
            case 11 { LlvmRender.put_s("or ", mut out, mut cur) }
            case 12 { LlvmRender.put_s("xor ", mut out, mut cur) }
            case 13 { LlvmRender.put_s("shl ", mut out, mut cur) }
            case 14 { LlvmRender.put_s("lshr ", mut out, mut cur) }
            case 15 { LlvmRender.put_s("icmp eq ", mut out, mut cur) }
            case 16 { LlvmRender.put_s("icmp ne ", mut out, mut cur) }
            case 17 { LlvmRender.put_s("icmp ult ", mut out, mut cur) }
            case 18 { LlvmRender.put_s("icmp ule ", mut out, mut cur) }
            case 19 { LlvmRender.put_s("icmp ugt ", mut out, mut cur) }
            default { LlvmRender.put_s("icmp uge ", mut out, mut cur) }
        }
        LlvmRender.put_ty(mut out, mut cur, ty); C11Buf.put_b(mut out, mut cur, 32)
        LlvmRender.put_reg(mut out, mut cur, lhs); LlvmRender.put_s(", ", mut out, mut cur)
        LlvmRender.put_reg(mut out, mut cur, rhs); C11Buf.put_b(mut out, mut cur, 10)
    }

    private fun render_stack_span(_ span_ty: LlvmTy, dst: u32, count: u64, mut out: Span<u8>, mut cur: Span<u32>) {
        let elem: LlvmTy = LlvmTy.span_elem(span_ty)
        let bytes: u64 = count *% LlvmTy.span_elem_bytes(span_ty)
        LlvmRender.put_s("  %sa_", mut out, mut cur); C11Buf.put_u32(mut out, mut cur, dst)
        LlvmRender.put_s(" = alloca [", mut out, mut cur); LlvmRender.put_u64(mut out, mut cur, count)
        LlvmRender.put_s(" x ", mut out, mut cur); LlvmRender.put_ty(mut out, mut cur, elem)
        LlvmRender.put_s("]\n  call void @llvm.memset.p0.i64(ptr %sa_", mut out, mut cur); C11Buf.put_u32(mut out, mut cur, dst)
        LlvmRender.put_s(", i8 0, i64 ", mut out, mut cur); LlvmRender.put_u64(mut out, mut cur, bytes)
        LlvmRender.put_s(", i1 false)\n  %sp_", mut out, mut cur); C11Buf.put_u32(mut out, mut cur, dst)
        LlvmRender.put_s(" = insertvalue %al_span undef, ptr %sa_", mut out, mut cur); C11Buf.put_u32(mut out, mut cur, dst)
        LlvmRender.put_s(", 0\n  ", mut out, mut cur); LlvmRender.put_reg(mut out, mut cur, dst)
        LlvmRender.put_s(" = insertvalue %al_span %sp_", mut out, mut cur); C11Buf.put_u32(mut out, mut cur, dst)
        LlvmRender.put_s(", i64 ", mut out, mut cur); LlvmRender.put_u64(mut out, mut cur, count)
        LlvmRender.put_s(", 1\n", mut out, mut cur)
    }

    private fun render_mem_or_cast(
        _ op: LlvmOp, _ ty: LlvmTy, dst: u32, lhs: u32, rhs: u32, aux: u64, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        switch op.code {
            case 1 {
                LlvmRender.put_s("  ", mut out, mut cur); LlvmRender.put_reg(mut out, mut cur, dst)
                LlvmRender.put_s(" = add ", mut out, mut cur); LlvmRender.put_ty(mut out, mut cur, ty)
                LlvmRender.put_s(" 0, ", mut out, mut cur); LlvmRender.put_u64(mut out, mut cur, aux); C11Buf.put_b(mut out, mut cur, 10)
            }
            case 2 {
                LlvmRender.put_s("  ", mut out, mut cur); LlvmRender.put_reg(mut out, mut cur, dst)
                LlvmRender.put_s(" = alloca ", mut out, mut cur); LlvmRender.put_ty(mut out, mut cur, ty); C11Buf.put_b(mut out, mut cur, 10)
            }
            case 33 {
                LlvmRender.put_s("  ", mut out, mut cur); LlvmRender.put_reg(mut out, mut cur, dst)
                LlvmRender.put_s(" = alloca ", mut out, mut cur); LlvmRender.put_ty(mut out, mut cur, ty)
                LlvmRender.put_s("\n  store ", mut out, mut cur); LlvmRender.put_ty(mut out, mut cur, ty)
                LlvmRender.put_s(" %p", mut out, mut cur); C11Buf.put_u32(mut out, mut cur, lhs)
                LlvmRender.put_s(", ptr ", mut out, mut cur); LlvmRender.put_reg(mut out, mut cur, dst); C11Buf.put_b(mut out, mut cur, 10)
            }
            case 3 {
                LlvmRender.put_s("  ", mut out, mut cur); LlvmRender.put_reg(mut out, mut cur, dst)
                LlvmRender.put_s(" = load ", mut out, mut cur); LlvmRender.put_ty(mut out, mut cur, ty)
                LlvmRender.put_s(", ptr ", mut out, mut cur); LlvmRender.put_reg(mut out, mut cur, lhs); C11Buf.put_b(mut out, mut cur, 10)
            }
            case 4 {
                LlvmRender.put_s("  store ", mut out, mut cur); LlvmRender.put_ty(mut out, mut cur, ty)
                C11Buf.put_b(mut out, mut cur, 32); LlvmRender.put_reg(mut out, mut cur, lhs)
                LlvmRender.put_s(", ptr ", mut out, mut cur); LlvmRender.put_reg(mut out, mut cur, rhs); C11Buf.put_b(mut out, mut cur, 10)
            }
            case 21, 22 {
                LlvmRender.put_s("  ", mut out, mut cur); LlvmRender.put_reg(mut out, mut cur, dst)
                LlvmRender.put_s(op.code == 21 ? " = zext " : " = trunc ", mut out, mut cur)
                LlvmRender.put_ty(mut out, mut cur, LlvmTy.from_id((aux & 0xFF) as u32)); C11Buf.put_b(mut out, mut cur, 32)
                LlvmRender.put_reg(mut out, mut cur, lhs); LlvmRender.put_s(" to ", mut out, mut cur)
                LlvmRender.put_ty(mut out, mut cur, ty); C11Buf.put_b(mut out, mut cur, 10)
            }
            case 23 {
                LlvmRender.put_s("  ", mut out, mut cur); LlvmRender.put_reg(mut out, mut cur, dst)
                LlvmRender.put_s(" = select i1 ", mut out, mut cur); LlvmRender.put_reg(mut out, mut cur, aux as u32)
                LlvmRender.put_s(", ", mut out, mut cur); LlvmRender.put_ty(mut out, mut cur, ty)
                C11Buf.put_b(mut out, mut cur, 32); LlvmRender.put_reg(mut out, mut cur, lhs)
                LlvmRender.put_s(", ", mut out, mut cur); LlvmRender.put_ty(mut out, mut cur, ty)
                C11Buf.put_b(mut out, mut cur, 32); LlvmRender.put_reg(mut out, mut cur, rhs); C11Buf.put_b(mut out, mut cur, 10)
            }
            default {}
        }
    }

    private fun render_call(
        _ src: Span<u8>, _ tokens: Span<u64>, _ cpool: Span<u32>,
        ret_ty: LlvmTy, dst: u32, off: usize, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        if off +% 2 >= cpool.count { return }
        let owner_tok: u32 = cpool[off]; let name_tok: u32 = cpool[off +% 1]
        let argc: usize = cpool[off +% 2] as usize
        LlvmRender.put_s("  ", mut out, mut cur)
        if !LlvmTy.is_eq(ret_ty, LlvmTy.void_ty()) {
            LlvmRender.put_reg(mut out, mut cur, dst); LlvmRender.put_s(" = ", mut out, mut cur)
        }
        LlvmRender.put_s("call ", mut out, mut cur); LlvmRender.put_ty(mut out, mut cur, ret_ty)
        LlvmRender.put_s(" @", mut out, mut cur)
        if owner_tok != 0xFFFF_FFFF {
            C11Buf.put_tok(src, tokens, owner_tok, mut out, mut cur); LlvmRender.put_s("__", mut out, mut cur)
        }
        C11Buf.put_tok(src, tokens, name_tok, mut out, mut cur); C11Buf.put_b(mut out, mut cur, 40)
        for i in 0..argc {
            if i > 0 { LlvmRender.put_s(", ", mut out, mut cur) }
            let slot: usize = off +% 3 +% (i *% 2)
            if slot +% 1 < cpool.count {
                LlvmRender.put_ty(mut out, mut cur, LlvmTy.from_id(cpool[slot +% 1]))
                C11Buf.put_b(mut out, mut cur, 32); LlvmRender.put_reg(mut out, mut cur, cpool[slot])
            }
        }
        LlvmRender.put_s(")\n", mut out, mut cur)
    }

    private fun render_struct_ops(_ op: LlvmOp, _ ty: LlvmTy, dst: u32, lhs: u32, rhs: u32, aux: u64, mut out: Span<u8>, mut cur: Span<u32>) {
        switch op.code {
            case 36 {
                LlvmRender.put_s("  ", mut out, mut cur); LlvmRender.put_reg(mut out, mut cur, dst)
                LlvmRender.put_s(" = insertvalue ", mut out, mut cur); LlvmRender.put_ty(mut out, mut cur, ty)
                LlvmRender.put_s(" undef, i32 ", mut out, mut cur); LlvmRender.put_reg(mut out, mut cur, lhs)
                LlvmRender.put_s(", 0\n", mut out, mut cur)
            }
            case 37 {
                LlvmRender.put_s("  %st_", mut out, mut cur); C11Buf.put_u32(mut out, mut cur, dst)
                LlvmRender.put_s(" = insertvalue %LlvmVal undef, i32 ", mut out, mut cur); LlvmRender.put_reg(mut out, mut cur, lhs)
                LlvmRender.put_s(", 0\n  ", mut out, mut cur); LlvmRender.put_reg(mut out, mut cur, dst)
                LlvmRender.put_s(" = insertvalue %LlvmVal %st_", mut out, mut cur); C11Buf.put_u32(mut out, mut cur, dst)
                LlvmRender.put_s(", %LlvmTy ", mut out, mut cur); LlvmRender.put_reg(mut out, mut cur, rhs)
                LlvmRender.put_s(", 1\n", mut out, mut cur)
            }
            case 38 {
                LlvmRender.put_s("  ", mut out, mut cur); LlvmRender.put_reg(mut out, mut cur, dst)
                LlvmRender.put_s(" = extractvalue ", mut out, mut cur); LlvmRender.put_ty(mut out, mut cur, ty)
                C11Buf.put_b(mut out, mut cur, 32); LlvmRender.put_reg(mut out, mut cur, lhs)
                LlvmRender.put_s(", ", mut out, mut cur); C11Buf.put_u32(mut out, mut cur, rhs); C11Buf.put_b(mut out, mut cur, 10)
            }
            case 39 {
                LlvmRender.put_s("  ret ", mut out, mut cur); LlvmRender.put_ty(mut out, mut cur, ty)
                LlvmRender.put_s(" zeroinitializer\n", mut out, mut cur)
            }
            case 40 {
                LlvmRender.put_s("  ", mut out, mut cur); LlvmRender.put_reg(mut out, mut cur, dst)
                LlvmRender.put_s(" = phi ", mut out, mut cur); LlvmRender.put_ty(mut out, mut cur, ty)
                LlvmRender.put_s(" [ ", mut out, mut cur); LlvmRender.put_reg(mut out, mut cur, lhs)
                LlvmRender.put_s(", %", mut out, mut cur); LlvmRender.put_lbl(mut out, mut cur, (aux & 0xFFFF_FFFF) as u32)
                LlvmRender.put_s(" ], [ ", mut out, mut cur); LlvmRender.put_reg(mut out, mut cur, rhs)
                LlvmRender.put_s(", %", mut out, mut cur); LlvmRender.put_lbl(mut out, mut cur, ((aux >> 32) & 0xFFFF_FFFF) as u32)
                LlvmRender.put_s(" ]\n", mut out, mut cur)
            }
            default { LlvmObjOps.render_obj_or_err(op, ty, dst: dst, lhs: lhs, rhs: rhs, aux: aux, mut out, mut cur) }
        }
    }

    private fun render_one(
        _ src: Span<u8>, _ tokens: Span<u64>, _ cpool: Span<u32>,
        _ w0: u64, _ aux: u64, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        let op: LlvmOp = LlvmInstPack.inst_op(w0); let ty: LlvmTy = LlvmInstPack.inst_ty(w0)
        let dst: u32 = LlvmInstPack.inst_dst(w0); let lhs: u32 = LlvmInstPack.inst_lhs(w0); let rhs: u32 = LlvmInstPack.inst_rhs(w0)
        if op.code >= 5 && op.code <= 20 { LlvmRender.render_bin_or_cmp(op, ty, dst, lhs, rhs, mut out, mut cur); return }
        if op.code <= 4 || op.code == 21 || op.code == 22 || op.code == 23 || op.code == 33 {
            LlvmRender.render_mem_or_cast(op, ty, dst, lhs, rhs, aux, mut out, mut cur); return
        }
        if op.code >= 36 && op.code <= 46 { LlvmRender.render_struct_ops(op, ty, dst, lhs, rhs, aux, mut out, mut cur); return }
        if op.code == 34 { LlvmRender.render_call(src, tokens, cpool, ret_ty: ty, dst: dst, off: lhs as usize, mut out, mut cur); return }
        if op.code == 35 {
            let bcnt: usize = LlvmRender.count_str_bytes(src, tokens, lhs)
            LlvmRender.put_s("  ", mut out, mut cur); LlvmRender.put_reg(mut out, mut cur, dst)
            LlvmRender.put_s(" = getelementptr inbounds [", mut out, mut cur)
            LlvmRender.put_u64(mut out, mut cur, (bcnt +% 1) as u64)
            LlvmRender.put_s(" x i8], ptr @.str.", mut out, mut cur); C11Buf.put_u32(mut out, mut cur, rhs)
            LlvmRender.put_s(", i64 0, i64 0\n", mut out, mut cur)
            return
        }
        switch op.code {
            case 24 {
                LlvmRender.put_s("  ", mut out, mut cur); LlvmRender.put_reg(mut out, mut cur, dst)
                LlvmRender.put_s(" = getelementptr inbounds ", mut out, mut cur); LlvmRender.put_ty(mut out, mut cur, ty)
                LlvmRender.put_s(", ptr ", mut out, mut cur); LlvmRender.put_reg(mut out, mut cur, lhs)
                LlvmRender.put_s(", i64 ", mut out, mut cur); LlvmRender.put_reg(mut out, mut cur, rhs); C11Buf.put_b(mut out, mut cur, 10)
            }
            case 25 {
                LlvmRender.put_s("  ", mut out, mut cur); LlvmRender.put_reg(mut out, mut cur, dst)
                LlvmRender.put_s(" = extractvalue %al_span ", mut out, mut cur); LlvmRender.put_reg(mut out, mut cur, lhs)
                LlvmRender.put_s(", ", mut out, mut cur); LlvmRender.put_u64(mut out, mut cur, aux); C11Buf.put_b(mut out, mut cur, 10)
            }
            case 27 { LlvmRender.render_stack_span(ty, dst, aux, mut out, mut cur) }
            case 28 { LlvmRender.put_s("  br label %", mut out, mut cur); LlvmRender.put_lbl(mut out, mut cur, dst); C11Buf.put_b(mut out, mut cur, 10) }
            case 29 {
                LlvmRender.put_s("  br i1 ", mut out, mut cur); LlvmRender.put_reg(mut out, mut cur, lhs)
                LlvmRender.put_s(", label %", mut out, mut cur); LlvmRender.put_lbl(mut out, mut cur, dst)
                LlvmRender.put_s(", label %", mut out, mut cur); LlvmRender.put_lbl(mut out, mut cur, rhs); C11Buf.put_b(mut out, mut cur, 10)
            }
            case 30 { LlvmRender.put_lbl(mut out, mut cur, dst); LlvmRender.put_s(":\n", mut out, mut cur) }
            case 31 {
                LlvmRender.put_s("  ret ", mut out, mut cur); LlvmRender.put_ty(mut out, mut cur, ty)
                C11Buf.put_b(mut out, mut cur, 32); LlvmRender.put_reg(mut out, mut cur, lhs); C11Buf.put_b(mut out, mut cur, 10)
            }
            case 32 { LlvmRender.put_s("  ret void\n", mut out, mut cur) }
            default {}
        }
    }

    /// Serializes an entire validated `LlvmBuilder` instruction stream `ir[0..inst_cnt*2]` into `out`.
    pub fun render_body(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ir: Span<u64>, _ cpool: Span<u32>,
        inst_cnt: usize, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        for i in 0..inst_cnt {
            let base: usize = i *% 2
            if base +% 1 < ir.count { LlvmRender.render_one(src, tokens, cpool, ir[base], ir[base +% 1], mut out, mut cur) }
        }
    }
}
