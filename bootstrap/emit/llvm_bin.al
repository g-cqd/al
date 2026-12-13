/// Zero-Text Binary Strongly-Typed LLVM IR Module Packer (`LlvmBinEmit`, SH16).
///
/// Shares 100% of `LlvmAstLower` + `LlvmExprLower` + `LlvmBuilder` typed lowering, then writes
/// compact binary function records (`ir: Span<u64>` + `cpool: Span<u32>`) straight into `bin_out`
/// for direct `LLVMBuild*` C-API materialization in `libLLVM.dylib` — ZERO `.ll` text formatting,
/// ZERO `put_s`, ZERO `put_u32`, ZERO `LLVMParseIRInContext2` parsing!
mod bootstrap.emit.llvm_bin

use bootstrap.ast.arena
use bootstrap.sema.symbols
use bootstrap.emit.llvm_ir_ty
use bootstrap.emit.llvm_builder
use bootstrap.emit.llvm_obj
use bootstrap.emit.llvm_lower_expr
use bootstrap.emit.llvm_ast

/// Pure-`al` zero-text binary typed-IR module emitter.
pub struct LlvmBinEmit {
    private fun write_record(
        _ w0: u64, _ w1: u64, _ w2: u64, _ w3: u64,
        _ ir: Span<u64>, _ cpool: Span<u32>, mut bin_out: Span<u64>, mut cur: Span<u32>
    ) {
        if cur.count == 0 { return }
        let inst_cnt: usize = (w2 & 0xFFFF_FFFF) as usize
        let cpool_cnt: usize = ((w2 >> 32) & 0xFFFF_FFFF) as usize
        let cp_words: usize = (cpool_cnt +% 1) / 2
        let need: usize = 4 +% (inst_cnt *% 2) +% cp_words
        var p: usize = cur[0] as usize
        if p +% need > bin_out.count { return }

        bin_out[p] = w0; bin_out[p +% 1] = w1; bin_out[p +% 2] = w2; bin_out[p +% 3] = w3
        p = p +% 4

        let ir_words: usize = inst_cnt *% 2
        for i in 0..ir_words { bin_out[p +% i] = ir[i] }
        p = p +% ir_words

        for i in 0..cp_words {
            let lo: u64 = (i *% 2 < cpool_cnt) ? (cpool[i *% 2] as u64) : 0
            let hi: u64 = (i *% 2 +% 1 < cpool_cnt) ? (cpool[i *% 2 +% 1] as u64) : 0
            bin_out[p +% i] = lo | (hi << 32)
        }
        cur[0] = (p +% cp_words) as u32
    }

    private fun pack_hdr(flags: u32, ret_id: u32, p_cnt: usize, test_id: u32) -> u64 {
        0xA1F0 |
            (((flags & 0xFFFF) as u64) << 16) |
            (((ret_id & 0xFF) as u64) << 32) |
            (((p_cnt & 0xFF) as u64) << 40) |
            (((test_id & 0xFFFF) as u64) << 48)
    }

    private fun pack_extern_fn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        fn_node: u32, p_off: usize, p_cnt: usize, ret_ty: LlvmTy,
        _ ir: Span<u64>, _ cpool: Span<u32>, mut bin_out: Span<u64>, mut cur: Span<u32>
    ) {
        if (AstArena.node_aux(ast, fn_node) & 2) == 0 { return }
        var packed_params: u64 = 0
        for i in 0..p_cnt {
            if p_off +% i < extra.count && i < 16 {
                let pty: LlvmTy = LlvmObjOps.param_llvm_ty(src, tokens, ast, extra[p_off +% i])
                packed_params = packed_params | (((pty.id & 0xF) as u64) << ((i *% 4) as u64))
            }
        }
        let w0e: u64 = LlvmBinEmit.pack_hdr(flags: 4, ret_id: ret_ty.id, p_cnt: p_cnt, test_id: 0)
        let w1e: u64 = (0xFFFF_FFFF as u64) | ((AstArena.node_tok(ast, fn_node) as u64) << 32)
        LlvmBinEmit.write_record(w0e, w1e, 0, packed_params, ir, cpool, mut bin_out, mut cur)
    }

    private fun pack_one_fn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, fn_node: u32,
        mut ir: Span<u64>, mut bst: Span<u32>, mut lvars: Span<u64>, mut cpool: Span<u32>,
        mut bin_out: Span<u64>, mut cur: Span<u32>
    ) {
        let body: u32 = AstArena.node_b(ast, fn_node); let meta_off: usize = AstArena.node_a(ast, fn_node) as usize
        if meta_off +% 2 >= extra.count { return }
        let p_off: usize = extra[meta_off] as usize; let p_cnt: usize = extra[meta_off +% 1] as usize
        let ret_ty: LlvmTy = LlvmTy.from_sema(SemaTable.resolve_type(src, tokens, ast, extra[meta_off +% 2]))
        if body == 0 {
            LlvmBinEmit.pack_extern_fn(src, tokens, ast, extra, fn_node: fn_node, p_off: p_off, p_cnt: p_cnt, ret_ty: ret_ty, ir, cpool, mut bin_out, mut cur)
            return
        }
        let owner_tok: u32 = bst.count >= 29 ? bst[28] : 0xFFFF_FFFF
        LlvmBuilder.init(mut bst); bst[24] = ret_ty.id; bst[26] = cur.count >= 10 ? cur[9] : 0
        var packed_params: u64 = 0
        for i in 0..p_cnt {
            if p_off +% i < extra.count {
                let pn: u32 = extra[p_off +% i]; let pty: LlvmTy = LlvmObjOps.param_llvm_ty(src, tokens, ast, pn)
                if i < 16 { packed_params = packed_params | (((pty.id & 0xF) as u64) << ((i *% 4) as u64)) }
                let p_otok: u32 = LlvmObjOps.param_owner_tok(ast, pn, pty: pty, owner_tok: owner_tok)
                LlvmObjOps.lvar_bind_ssa_owner(src, tokens, AstArena.node_tok(ast, pn), LlvmBuilder.param_ssa(param_idx: i as u32, pty), owner_tok: p_otok, mut lvars, mut bst)
            }
        }
        LlvmAstLower.lower_block(src, tokens, ast, extra, syms, mut lvars, body, tail_ret: !LlvmTy.is_eq(ret_ty, LlvmTy.void_ty()), mut ir, mut bst, mut cpool)
        if bst[3] == 0 { LlvmBuilder.ret_default(mut ir, mut bst, expected: ret_ty) }
        if cur.count >= 10 { cur[9] = bst[26] }

        let w0: u64 = LlvmBinEmit.pack_hdr(flags: owner_tok != 0xFFFF_FFFF ? 1 : 0, ret_id: ret_ty.id, p_cnt: p_cnt, test_id: 0)
        let w1: u64 = (owner_tok as u64) | ((AstArena.node_tok(ast, fn_node) as u64) << 32)
        let w2: u64 = (bst[0] as u64) | ((bst[6] as u64) << 32)
        LlvmBinEmit.write_record(w0, w1, w2, packed_params, ir, cpool, mut bin_out, mut cur)
    }

    private fun pack_test_fn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, test_node: u32,
        mut ir: Span<u64>, mut bst: Span<u32>, mut lvars: Span<u64>, mut cpool: Span<u32>,
        mut bin_out: Span<u64>, mut cur: Span<u32>
    ) {
        if cur.count < 4 { return }
        let tid: u32 = cur[3]; cur[3] = tid +% 1
        LlvmBuilder.init(mut bst); bst[24] = LlvmTy.i1().id
        bst[26] = cur.count >= 10 ? cur[9] : 0
        LlvmAstLower.lower_block(src, tokens, ast, extra, syms, mut lvars, AstArena.node_b(ast, test_node), tail_ret: true, mut ir, mut bst, mut cpool)
        if bst[3] == 0 { LlvmBuilder.ret(mut ir, mut bst, LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i1(), 0), expected: LlvmTy.i1()) }
        if cur.count >= 10 { cur[9] = bst[26] }
        let w0: u64 = LlvmBinEmit.pack_hdr(flags: 2, ret_id: LlvmTy.i1().id, p_cnt: 0, test_id: tid)
        let w1: u64 = 0xFFFF_FFFF_FFFF_FFFF
        let w2: u64 = (bst[0] as u64) | ((bst[6] as u64) << 32)
        LlvmBinEmit.write_record(w0, w1, w2, 0, ir, cpool, mut bin_out, mut cur)
    }

    private fun pack_struct_fns(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, st_node: u32,
        mut ir: Span<u64>, mut bst: Span<u32>, mut lvars: Span<u64>, mut cpool: Span<u32>,
        mut bin_out: Span<u64>, mut cur: Span<u32>
    ) {
        if bst.count >= 29 { bst[28] = AstArena.node_tok(ast, st_node) }
        let m_off: usize = AstArena.node_a(ast, st_node) as usize; let m_cnt: usize = AstArena.node_b(ast, st_node) as usize
        for j in 0..m_cnt {
            if m_off +% j < extra.count && AstArena.node_kind(ast, extra[m_off +% j]) == AstKind.fun_decl() {
                LlvmBinEmit.pack_one_fn(src, tokens, ast, extra, syms, fn_node: extra[m_off +% j], mut ir, mut bst, mut lvars, mut cpool, mut bin_out, mut cur)
            }
        }
    }

    /// Lowers & packs an entire parsed module into zero-text binary `bin_out: Span<u64>`.
    pub fun emit_module_bin(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, sym_cnt: u32, mod_root: u32, mut bin_out: Span<u64>, mut cur: Span<u32>
    ) -> usize {
        var ir: Span<u64> = StackBuf.alloc_u64(4096)
        var bst: Span<u32> = StackBuf.alloc_u32(32)
        var lvars: Span<u64> = StackBuf.alloc_u64(256)
        var cpool: Span<u32> = StackBuf.alloc_u32(1024)
        bst[25] = sym_cnt
        let d_off: usize = AstArena.node_a(ast, mod_root) as usize; let d_cnt: usize = AstArena.node_b(ast, mod_root) as usize
        for i in 0..d_cnt {
            if d_off +% i >= extra.count { break }
            let d: u32 = extra[d_off +% i]; let dk: u32 = AstArena.node_kind(ast, d)
            if dk == AstKind.fun_decl() {
                bst[28] = 0xFFFF_FFFF
                LlvmBinEmit.pack_one_fn(src, tokens, ast, extra, syms, fn_node: d, mut ir, mut bst, mut lvars, mut cpool, mut bin_out, mut cur)
            } else if dk == AstKind.struct_decl() {
                LlvmBinEmit.pack_struct_fns(src, tokens, ast, extra, syms, st_node: d, mut ir, mut bst, mut lvars, mut cpool, mut bin_out, mut cur)
            } else if dk == AstKind.test_decl() && cur.count >= 8 && cur[7] != 0 {
                LlvmBinEmit.pack_test_fn(src, tokens, ast, extra, syms, test_node: d, mut ir, mut bst, mut lvars, mut cpool, mut bin_out, mut cur)
            }
        }
        cur.count > 0 ? (cur[0] as usize) : 0
    }
}
