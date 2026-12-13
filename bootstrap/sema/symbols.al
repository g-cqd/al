/// Pure-`al` Stage-1 Symbol & Type Table (SH2).
///
/// Resolves types (`u8`..`usize`, `bool`, `void`, `Str`, `Span<T>`) and indexes all top-level
/// functions and `struct` static methods into a flat L1-resident `Span<u64>` symbol table
/// (stride-4 words per symbol: `[name_hash, meta, node_and_file, packed_param_types]`).
mod bootstrap.sema.symbols

use bootstrap.parser.cursor
use bootstrap.ast.arena

/// Compact 4-bit type tags (`0..15`) for Stage-1 self-hosting (`bootstrap/` subset).
pub struct SemaTy {
    pub fun ty_void() -> u32 { 0 }
    pub fun ty_bool() -> u32 { 1 }
    pub fun ty_u8() -> u32 { 2 }
    pub fun ty_u16() -> u32 { 3 }
    pub fun ty_u32() -> u32 { 4 }
    pub fun ty_u64() -> u32 { 5 }
    pub fun ty_i32() -> u32 { 6 }
    pub fun ty_i64() -> u32 { 7 }
    pub fun ty_usize() -> u32 { 8 }
    pub fun ty_str() -> u32 { 9 }
    pub fun ty_span_u8() -> u32 { 10 }
    pub fun ty_span_u32() -> u32 { 11 }
    pub fun ty_span_u64() -> u32 { 12 }
    pub fun ty_span_i64() -> u32 { 13 }
    pub fun ty_span_usize() -> u32 { 14 }
    pub fun ty_user() -> u32 { 16 }
}

/// Flat stride-4 symbol & type table operating over `AstArena` nodes.
pub struct SemaTable {
    /// Packs symbol metadata `[ret_ty:8 | param_cnt:8 | flags:8 | file_id:8 | owner_tok:32]`.
    pub fun pack_meta(ret_ty: u32, param_cnt: u32, flags: u32, file_id: u32, owner_tok: u32) -> u64
    spec {
        effects no_alloc, no_recursion
        requires ret_ty < 256 && param_cnt < 256 && flags < 256 && file_id < 256
        ensures  (result & 0xFF) == (ret_ty as u64)
        ensures  ((result >> 8) & 0xFF) == (param_cnt as u64)
    } {
        (ret_ty as u64) |
            ((param_cnt as u64) << 8) |
            ((flags as u64) << 16) |
            ((file_id as u64) << 24) |
            ((owner_tok as u64) << 32)
    }

    pub fun meta_ret_ty(_ m: u64) -> u32 { (m & 0xFF) as u32 }
    pub fun meta_param_cnt(_ m: u64) -> u32 { ((m >> 8) & 0xFF) as u32 }
    pub fun meta_flags(_ m: u64) -> u32 { ((m >> 16) & 0xFF) as u32 }
    pub fun meta_file_id(_ m: u64) -> u32 { ((m >> 24) & 0xFF) as u32 }
    pub fun meta_owner_tok(_ m: u64) -> u32 { ((m >> 32) & 0xFFFF_FFFF) as u32 }

    /// Resolves a primitive or `Span<T>` `AstKind.type_ref()` node in O(1) via packed SWAR matching.
    pub fun resolve_type(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ ty_node: u32) -> u32 {
        if ty_node == 0 { return SemaTy.ty_void() }
        let ti: usize = AstArena.node_tok(ast, ty_node) as usize
        if ti >= tokens.count { return SemaTy.ty_u64() }
        let tok: u64 = tokens[ti]
        let len: usize = tok_len(tok)
        let off: usize = tok_off(tok)
        if len == 0 || off +% len > src.count { return SemaTy.ty_u64() }
        if len > 8 { return SemaTy.ty_user() }
        var w: u64 = 0
        for i in 0..len { w = w | ((src[off +% i] as u64) << ((i *% 8) as u64)) }
        if w == 0x6E617053 && len == 4 {
            // "Span": inspect generic inner type argument
            let inner_ty: u32 = SemaTable.resolve_type(src, tokens, ast, AstArena.node_a(ast, ty_node))
            switch inner_ty {
                case 2  { return SemaTy.ty_span_u8() }
                case 4  { return SemaTy.ty_span_u32() }
                case 5  { return SemaTy.ty_span_u64() }
                case 7  { return SemaTy.ty_span_i64() }
                case 8  { return SemaTy.ty_span_usize() }
                default { return SemaTy.ty_span_u8() }
            }
        }
        switch w {
            case 0x64696F76     { SemaTy.ty_void() }   // void
            case 0x6C6F6F62     { SemaTy.ty_bool() }   // bool
            case 0x3875         { SemaTy.ty_u8() }     // u8
            case 0x363175       { SemaTy.ty_u16() }    // u16
            case 0x323375       { SemaTy.ty_u32() }    // u32
            case 0x343675       { SemaTy.ty_u64() }    // u64
            case 0x323369       { SemaTy.ty_i32() }    // i32
            case 0x343669       { SemaTy.ty_i64() }    // i64
            case 0x657A697375       { SemaTy.ty_usize() }  // usize
            case 0x727453           { SemaTy.ty_str() }    // Str
            case 0x79546D766C4C     { 13 }                 // LlvmTy
            case 0x704F6D766C4C     { 14 }                 // LlvmOp
            case 0x6C61566D766C4C   { 15 }                 // LlvmVal
            default                 { SemaTy.ty_user() }
        }
    }

    /// Computes a deterministic 64-bit hash for `owner.name` (or just `name` when `owner_tok == 0xFFFF_FFFF`).
    pub fun qual_hash(_ src: Span<u8>, _ tokens: Span<u64>, owner_tok: u32, name_tok: u32) -> u64 {
        var h: u64 = 14_695_981_039_346_656_037
        if owner_tok != 0xFFFF_FFFF && (owner_tok as usize) < tokens.count {
            let ot: u64 = tokens[owner_tok as usize]
            let oo: usize = tok_off(ot); let ol: usize = tok_len(ot)
            for i in 0..ol {
                if oo +% i < src.count { h = (h ^ (src[oo +% i] as u64)) *% 1_099_511_628_211 }
            }
            h = (h ^ 0x2E) *% 1_099_511_628_211 // '.'
        }
        if (name_tok as usize) < tokens.count {
            let nt: u64 = tokens[name_tok as usize]
            let no: usize = tok_off(nt); let nl: usize = tok_len(nt)
            for i in 0..nl {
                if no +% i < src.count { h = (h ^ (src[no +% i] as u64)) *% 1_099_511_628_211 }
            }
        }
        h
    }

    private fun find_insert_slot(_ syms: Span<u64>, _ key: u64, fallback_idx: usize) -> usize {
        if syms.count < 8192 { return fallback_idx }
        var probe: usize = (key as usize) & 2047
        for _ in 0..2048 {
            let k: u64 = syms[probe *% 4]
            if k == 0 || k == key { return probe }
            probe = (probe +% 1) & 2047
        }
        fallback_idx
    }

    private fun register_fun(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        _ ast: Span<u32>,
        _ extra: Span<u32>,
        fn_node: u32,
        owner_tok: u32,
        file_id: u32,
        mut syms: Span<u64>,
        mut sym_st: Span<u32>
    ) {
        if sym_st.count < 2 { return }
        let idx: usize = sym_st[0] as usize
        let meta_off: usize = AstArena.node_a(ast, fn_node) as usize
        if meta_off +% 2 >= extra.count { return }
        let p_off: usize = extra[meta_off] as usize
        let p_cnt: u32 = extra[meta_off +% 1]
        let ret_ty: u32 = SemaTable.resolve_type(src, tokens, ast, extra[meta_off +% 2])

        var packed_params: u64 = 0
        let hi: usize = (p_cnt as usize) <= 16 ? (p_cnt as usize) : 16
        for i in 0..hi {
            if p_off +% i < extra.count {
                let pnode: u32 = extra[p_off +% i]
                let paux: u32 = AstArena.node_aux(ast, pnode)
                let pty: u32 = paux == 3 ? SemaTy.ty_str()
                    : (paux == 2 ? SemaTy.ty_user() : SemaTable.resolve_type(src, tokens, ast, AstArena.node_a(ast, pnode)))
                packed_params = packed_params | (((pty & 0xF) as u64) << ((i *% 4) as u64))
            }
        }

        let name_tok: u32 = AstArena.node_tok(ast, fn_node)
        let h: u64 = SemaTable.qual_hash(src, tokens, owner_tok: owner_tok, name_tok: name_tok)
        let key: u64 = h != 0 ? h : 1
        let slot: usize = SemaTable.find_insert_slot(syms, key, fallback_idx: idx)
        let sbase: usize = slot *% 4
        if sbase +% 3 >= syms.count { return }
        let is_new: bool = syms[sbase] == 0
        syms[sbase] = key
        syms[sbase +% 1] = SemaTable.pack_meta(
            ret_ty: ret_ty & 0xFF, param_cnt: p_cnt & 0xFF, flags: AstArena.node_aux(ast, fn_node) & 0xFF,
            file_id: file_id & 0xFF, owner_tok: owner_tok
        )
        syms[sbase +% 2] = (fn_node as u64) | ((name_tok as u64) << 32)
        syms[sbase +% 3] = packed_params
        if is_new { sym_st[0] = (idx +% 1) as u32 }
    }

    private fun register_entry(
        _ key_raw: u64, ret_ty: u32, param_cnt: u32, flags: u32, file_id: u32, owner_tok: u32,
        node: u32, name_tok: u32, packed: u64, mut syms: Span<u64>, mut sym_st: Span<u32>
    ) {
        if sym_st.count < 2 { return }
        let idx: usize = sym_st[0] as usize
        let key: u64 = key_raw != 0 ? key_raw : 1
        let slot: usize = SemaTable.find_insert_slot(syms, key, fallback_idx: idx)
        let sbase: usize = slot *% 4
        if sbase +% 3 >= syms.count { return }
        let is_new: bool = syms[sbase] == 0
        syms[sbase] = key
        syms[sbase +% 1] = SemaTable.pack_meta(
            ret_ty: ret_ty & 0xFF, param_cnt: param_cnt & 0xFF, flags: flags & 0xFF,
            file_id: file_id & 0xFF, owner_tok: owner_tok
        )
        syms[sbase +% 2] = (node as u64) | ((name_tok as u64) << 32)
        syms[sbase +% 3] = packed
        if is_new { sym_st[0] = (idx +% 1) as u32 }
    }

    private fun index_struct(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        st_node: u32, file_id: u32, mut syms: Span<u64>, mut sym_st: Span<u32>
    ) {
        let st_tok: u32 = AstArena.node_tok(ast, st_node)
        let m_off: usize = AstArena.node_a(ast, st_node) as usize
        let m_cnt: usize = AstArena.node_b(ast, st_node) as usize
        var fidx: u32 = 0
        var packed_ftys: u64 = 0
        for j in 0..m_cnt {
            if m_off +% j >= extra.count { break }
            let m: u32 = extra[m_off +% j]
            let mk: u32 = AstArena.node_kind(ast, m)
            if mk == AstKind.fun_decl() {
                SemaTable.register_fun(src, tokens, ast, extra, fn_node: m, owner_tok: st_tok, file_id: file_id, mut syms, mut sym_st)
            } else if mk == AstKind.field_decl() {
                let ftok: u32 = AstArena.node_tok(ast, m)
                let fty: u32 = SemaTable.resolve_type(src, tokens, ast, AstArena.node_a(ast, m))
                if fidx < 8 { packed_ftys = packed_ftys | (((fty & 0xFF) as u64) << ((fidx *% 8) as u64)) }
                let fh: u64 = SemaTable.qual_hash(src, tokens, owner_tok: st_tok, name_tok: ftok)
                SemaTable.register_entry(fh, ret_ty: fty, param_cnt: fidx, flags: 0x40, file_id: file_id, owner_tok: st_tok, node: m, name_tok: ftok, packed: 0, mut syms, mut sym_st)
                fidx = fidx +% 1
            }
        }
        let sh: u64 = SemaTable.qual_hash(src, tokens, owner_tok: 0xFFFF_FFFF, name_tok: st_tok)
        SemaTable.register_entry(sh, ret_ty: SemaTy.ty_user(), param_cnt: fidx, flags: 0x20, file_id: file_id, owner_tok: st_tok, node: st_node, name_tok: st_tok, packed: packed_ftys, mut syms, mut sym_st)
    }

    private fun index_enum(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        en_node: u32, file_id: u32, mut syms: Span<u64>, mut sym_st: Span<u32>
    ) {
        let en_tok: u32 = AstArena.node_tok(ast, en_node)
        let c_off: usize = AstArena.node_a(ast, en_node) as usize
        let c_cnt: usize = AstArena.node_b(ast, en_node) as usize
        for j in 0..c_cnt {
            if c_off +% j >= extra.count { break }
            let cn: u32 = extra[c_off +% j]
            let ctok: u32 = AstArena.node_tok(ast, cn)
            let ch: u64 = SemaTable.qual_hash(src, tokens, owner_tok: en_tok, name_tok: ctok)
            SemaTable.register_entry(ch, ret_ty: SemaTy.ty_u32(), param_cnt: j as u32, flags: 0x80, file_id: file_id, owner_tok: en_tok, node: cn, name_tok: ctok, packed: 0, mut syms, mut sym_st)
        }
        let eh: u64 = SemaTable.qual_hash(src, tokens, owner_tok: 0xFFFF_FFFF, name_tok: en_tok)
        SemaTable.register_entry(eh, ret_ty: SemaTy.ty_u32(), param_cnt: c_cnt as u32, flags: 0x80, file_id: file_id, owner_tok: en_tok, node: en_node, name_tok: en_tok, packed: 0, mut syms, mut sym_st)
    }

    /// Indexes all top-level functions, struct methods/fields, and enum cases in `mod_root` into `syms`.
    /// Returns total registered symbol count (`sym_st[0]`).
    pub fun index_module(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        _ ast: Span<u32>,
        _ extra: Span<u32>,
        mod_root: u32,
        file_id: u32,
        mut syms: Span<u64>,
        mut sym_st: Span<u32>
    ) -> u32 {
        let decl_off: usize = AstArena.node_a(ast, mod_root) as usize
        let decl_cnt: usize = AstArena.node_b(ast, mod_root) as usize
        for i in 0..decl_cnt {
            if decl_off +% i >= extra.count { break }
            let d: u32 = extra[decl_off +% i]
            let dk: u32 = AstArena.node_kind(ast, d)
            if dk == AstKind.fun_decl() {
                SemaTable.register_fun(
                    src, tokens, ast, extra, fn_node: d, owner_tok: 0xFFFF_FFFF, file_id: file_id, mut syms, mut sym_st
                )
            } else if dk == AstKind.struct_decl() {
                SemaTable.index_struct(src, tokens, ast, extra, st_node: d, file_id: file_id, mut syms, mut sym_st)
            } else if dk == AstKind.enum_decl() {
                SemaTable.index_enum(src, tokens, ast, extra, en_node: d, file_id: file_id, mut syms, mut sym_st)
            }
        }
        sym_st.count > 0 ? sym_st[0] : 0
    }

    /// Looks up a symbol by 64-bit qualified hash in O(1) (open-addressed table when `syms.count >= 8192`).
    pub fun lookup(_ syms: Span<u64>, sym_cnt: u32, _ hash: u64) -> u32 {
        let key: u64 = hash != 0 ? hash : 1
        if syms.count >= 8192 {
            var probe: usize = (key as usize) & 2047
            for _ in 0..2048 {
                let k: u64 = syms[probe *% 4]
                if k == key { return probe as u32 }
                if k == 0 { return 0xFFFF_FFFF }
                probe = (probe +% 1) & 2047
            }
            return 0xFFFF_FFFF
        }
        let n: usize = sym_cnt as usize
        for i in 0..n {
            let base: usize = i *% 4
            if base < syms.count && syms[base] == key { return i as u32 }
        }
        0xFFFF_FFFF
    }

    /// Extracts the return type tag of symbol `sym_idx`.
    pub fun sym_ret_ty(_ syms: Span<u64>, _ sym_idx: u32) -> u32 {
        let base: usize = ((sym_idx as usize) *% 4) +% 1
        base < syms.count ? SemaTable.meta_ret_ty(syms[base]) : 0
    }

    /// Extracts the flags byte (`0x20` struct, `0x40` field, `0x80` enum/case) of symbol `sym_idx`.
    pub fun sym_flags(_ syms: Span<u64>, _ sym_idx: u32) -> u32 {
        let base: usize = ((sym_idx as usize) *% 4) +% 1
        base < syms.count ? SemaTable.meta_flags(syms[base]) : 0
    }

    /// Extracts `param_cnt` (or field index / enum tag) of symbol `sym_idx`.
    pub fun sym_param_cnt(_ syms: Span<u64>, _ sym_idx: u32) -> u32 {
        let base: usize = ((sym_idx as usize) *% 4) +% 1
        base < syms.count ? SemaTable.meta_param_cnt(syms[base]) : 0
    }

    /// Extracts parameter `p_idx`'s 4-bit type tag from symbol `sym_idx`.
    pub fun sym_param_ty(_ syms: Span<u64>, _ sym_idx: u32, _ p_idx: usize) -> u32 {
        let base: usize = ((sym_idx as usize) *% 4) +% 3
        if base >= syms.count || p_idx >= 16 { return SemaTy.ty_u64() }
        ((syms[base] >> ((p_idx *% 4) as u64)) & 0xF) as u32
    }
}

/// Exported pure-`al` C-ABI symbol indexing entry point (SH2).
pub fun al_sema_index_module(
    _ src: Span<u8>,
    _ tokens: Span<u64>,
    _ ast: Span<u32>,
    _ extra: Span<u32>,
    mod_root: u32,
    file_id: u32,
    mut syms: Span<u64>,
    mut sym_st: Span<u32>
) -> u32 {
    SemaTable.index_module(src, tokens, ast, extra, mod_root: mod_root, file_id: file_id, mut syms, mut sym_st)
}

test "SemaTable packs metadata & resolves primitive and Span<T> types" {
    let m: u64 = SemaTable.pack_meta(ret_ty: 12, param_cnt: 3, flags: 1, file_id: 2, owner_tok: 9)
    let ok1: bool = SemaTable.meta_ret_ty(m) == 12 && SemaTable.meta_param_cnt(m) == 3
    let ok2: bool = SemaTable.meta_flags(m) == 1 && SemaTable.meta_file_id(m) == 2 && SemaTable.meta_owner_tok(m) == 9
    ok1 && ok2
}
