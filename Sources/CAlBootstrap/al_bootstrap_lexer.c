/* GENERATED FROM PURE al SOURCES BY CEmitter.emitBundle — DO NOT EDIT BY HAND */
#include "al_bootstrap_lexer.h"
#if defined(__GNUC__) || defined(__clang__)
#define AL_INTERNAL static inline __attribute__((unused))
#else
#define AL_INTERNAL static inline
#endif

AL_INTERNAL uint64_t pack_token(uint8_t kind, uint8_t flags, size_t offset, size_t length);
AL_INTERNAL bool is_ident_start(uint8_t b);
AL_INTERNAL bool is_digit(uint8_t b);
AL_INTERNAL bool is_hex_digit(uint8_t b);
AL_INTERNAL bool is_ident_continue(uint8_t b);
AL_INTERNAL bool is_upper(uint8_t b);
AL_INTERNAL uint8_t classify_keyword_swar(al_span_u8 src, size_t start, size_t length);
AL_INTERNAL uint8_t two_char_op(uint8_t b0, uint8_t b1);
AL_INTERNAL uint8_t single_delim_kind(uint8_t b);
AL_INTERNAL uint8_t one_char_op(uint8_t b);
AL_INTERNAL size_t count_hashes(al_span_u8 src, size_t start);
AL_INTERNAL size_t skip_block_comment(al_span_u8 src, size_t start, al_span_u8 nl);
AL_INTERNAL bool matches_interp(al_span_u8 src, size_t pos, size_t hashes);
AL_INTERNAL size_t skip_interp_parens(al_span_u8 src, size_t start);
AL_INTERNAL bool matches_close_delim(al_span_u8 src, size_t pos, size_t q_count, size_t hashes);
AL_INTERNAL bool is_triple_quote(al_span_u8 src, size_t q);
AL_INTERNAL size_t scan_string_end(al_span_u8 src, size_t start, size_t prefix_len, size_t hashes, al_span_u8 meta);
AL_INTERNAL size_t scan_char_end(al_span_u8 src, size_t start, al_span_u8 meta);
AL_INTERNAL size_t scan_hex_digits(al_span_u8 src, size_t start);
AL_INTERNAL size_t scan_bin_digits(al_span_u8 src, size_t start);
AL_INTERNAL size_t scan_dec_digits(al_span_u8 src, size_t start);
AL_INTERNAL size_t scan_number_end(al_span_u8 src, size_t start, al_span_u8 kind_out);
AL_INTERNAL size_t multi_char_op_len(uint8_t b0, uint8_t b1, uint8_t b2, uint8_t b3, al_span_u8 kind_out);
AL_INTERNAL size_t scan_op_end(al_span_u8 src, size_t start, al_span_u8 kind_out);
AL_INTERNAL size_t scan_hash_or_raw(al_span_u8 src, size_t start, al_span_u8 meta);
AL_INTERNAL size_t scan_backtick_ident(al_span_u8 src, size_t start, al_span_u8 meta);
AL_INTERNAL size_t scan_keypath_or_tag(al_span_u8 src, size_t start, al_span_u8 meta);
AL_INTERNAL size_t scan_single_token(al_span_u8 src, size_t start, al_span_u8 meta);
AL_INTERNAL size_t scan_ident_or_byte_str(al_span_u8 src, size_t start, al_span_u8 meta);
AL_INTERNAL size_t scan_dot_gt_or_op(al_span_u8 src, size_t start, al_span_u8 meta);
AL_INTERNAL size_t skip_line_comment(al_span_u8 src, size_t start);
AL_INTERNAL size_t skip_trivia(al_span_u8 src, size_t start, al_span_u8 nl);
AL_INTERNAL size_t AlLexer__tokenize(al_span_u8 src, al_span_u64 out, al_span_u8 scratch);
AL_INTERNAL uint8_t tok_kind(uint64_t tok);
AL_INTERNAL uint8_t tok_flags(uint64_t tok);
AL_INTERNAL size_t tok_len(uint64_t tok);
AL_INTERNAL size_t tok_off(uint64_t tok);
AL_INTERNAL bool tok_newline(uint64_t tok);
AL_INTERNAL bool tok_adjacent(uint64_t tok);
AL_INTERNAL uint64_t cur_tok(al_span_u64 tokens, al_span_u64 meta);
AL_INTERNAL uint64_t peek_tok(al_span_u64 tokens, al_span_u64 meta, size_t offset);
AL_INTERNAL uint64_t advance_tok(al_span_u64 tokens, al_span_u64 meta);
AL_INTERNAL void fail_here(al_span_u64 meta);
AL_INTERNAL bool expect_kind(al_span_u64 tokens, al_span_u64 meta, uint8_t expected);
AL_INTERNAL void skip_semis(al_span_u64 tokens, al_span_u64 meta);
AL_INTERNAL uint64_t pack_node(uint8_t kind, uint8_t aux, size_t tok_idx, size_t payload);
AL_INTERNAL void emit_node(al_span_u64 nodes, al_span_u64 meta, uint8_t kind, uint8_t aux, size_t tok_idx, size_t payload);
AL_INTERNAL bool is_word(al_span_u8 src, uint64_t tok, uint64_t expected, size_t expected_len);
AL_INTERNAL bool is_word_invariant(al_span_u8 src, uint64_t tok);
AL_INTERNAL size_t SelfHostMachO__header_size(void);
AL_INTERNAL size_t SelfHostMachO__write_le32(al_span_u8 out, size_t pos, uint32_t v);
AL_INTERNAL size_t SelfHostMachO__write_le64(al_span_u8 out, size_t pos, uint64_t v);
AL_INTERNAL size_t SelfHostMachO__write_name16(al_span_u8 out, size_t pos, uint8_t b0, uint8_t b1, uint8_t b2, uint8_t b3, uint8_t b4, uint8_t b5);
AL_INTERNAL size_t SelfHostMachO__count_dir_entries(al_span_u64 fn_dir);
AL_INTERNAL size_t SelfHostMachO__measure_strtab(al_span_u64 tokens, al_span_u64 fn_dir, size_t nsyms);
AL_INTERNAL size_t SelfHostMachO__emit_headers(al_span_u8 out, size_t text_len, size_t reloff, size_t nreloc, size_t symoff, size_t nsyms, size_t stroff, size_t strsize);
AL_INTERNAL void SelfHostMachO__write_symtab_and_strtab(al_span_u8 src, al_span_u64 tokens, al_span_u64 fn_dir, size_t nsyms, size_t symoff, size_t stroff, size_t strsize, al_span_u8 out);
AL_INTERNAL size_t SelfHostMachO__emit_object(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t text_len, al_span_u64 fn_dir, al_span_u8 out);
AL_INTERNAL size_t SelfHostMachO__emit_object_with_branch26_reloc(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t text_len, al_span_u64 fn_dir, uint32_t reloc_addr, al_span_u8 ext_sym, al_span_u8 out);
AL_INTERNAL size_t al_emit_macho_object_reloc(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t text_len, al_span_u64 fn_dir, uint32_t reloc_addr, al_span_u8 ext_sym, al_span_u8 out);
AL_INTERNAL size_t SelfHostElf64__ehdr_size(void);
AL_INTERNAL size_t SelfHostElf64__shdr_size(void);
AL_INTERNAL size_t SelfHostElf64__sym_size(void);
AL_INTERNAL size_t SelfHostElf64__align8(size_t n);
AL_INTERNAL size_t SelfHostElf64__write_le16(al_span_u8 out, size_t pos, uint16_t v);
AL_INTERNAL size_t SelfHostElf64__write_le32(al_span_u8 out, size_t pos, uint32_t v);
AL_INTERNAL size_t SelfHostElf64__write_le64(al_span_u8 out, size_t pos, uint64_t v);
AL_INTERNAL size_t SelfHostElf64__count_syms(al_span_u64 fn_dir);
AL_INTERNAL size_t SelfHostElf64__measure_strtab(al_span_u64 tokens, al_span_u64 fn_dir, size_t nsyms);
AL_INTERNAL void SelfHostElf64__write_ehdr(al_span_u8 out, uint16_t machine, size_t shoff);
AL_INTERNAL size_t SelfHostElf64__write_shdr(al_span_u8 out, size_t pos, uint32_t name_off, uint32_t sh_type, uint64_t flags, size_t offset);
AL_INTERNAL size_t SelfHostElf64__write_shdr_tail(al_span_u8 out, size_t pos, size_t size, uint32_t link, uint32_t info, uint64_t entsize);
AL_INTERNAL void SelfHostElf64__write_shstrtab(al_span_u8 out, size_t pos);
AL_INTERNAL void SelfHostElf64__write_syms_and_strings(al_span_u8 src, al_span_u64 tokens, al_span_u64 fn_dir, size_t nsyms, size_t symoff, size_t stroff, al_span_u8 out);
AL_INTERNAL size_t SelfHostElf64__emit_object(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t text_len, al_span_u64 fn_dir, uint16_t machine, al_span_u8 out);

AL_INTERNAL uint64_t pack_token(uint8_t kind, uint8_t flags, size_t offset, size_t length) {
    const uint64_t clamped = (((length > 1048575)) ? (1048575) : (((uint64_t)(length))));
    const uint64_t k = (((uint64_t)(kind)) << 56);
    const uint64_t f = (((uint64_t)((flags & 15))) << 52);
    const uint64_t l = (clamped << 32);
    const uint64_t o = (((uint64_t)(offset)) & 4294967295ULL);
    return (((k | f) | l) | o);
}

AL_INTERNAL bool is_ident_start(uint8_t b) {
    return ((((b >= 65) && (b <= 90)) || ((b >= 97) && (b <= 122))) || (b == 95));
}

AL_INTERNAL bool is_digit(uint8_t b) {
    return ((b >= 48) && (b <= 57));
}

AL_INTERNAL bool is_hex_digit(uint8_t b) {
    return ((is_digit(b) || ((b >= 65) && (b <= 70))) || ((b >= 97) && (b <= 102)));
}

AL_INTERNAL bool is_ident_continue(uint8_t b) {
    return (is_ident_start(b) || is_digit(b));
}

AL_INTERNAL bool is_upper(uint8_t b) {
    return ((b >= 65) && (b <= 90));
}

AL_INTERNAL uint8_t classify_keyword_swar(al_span_u8 src, size_t start, size_t length) {
    if ((length < 2) || (length > 7)) {
        return 25;
    }
    uint64_t packed = 0;
    for (size_t k = 0; k < length; ++k) {
        packed = (packed | (((uint64_t)(src.ptr[(start + k)])) << (((uint64_t)(k)) * 8)));
    }
    switch (packed) {
        case 6582125:
            return 1;
        case 6648693:
            return 2;
        case 6452592:
            return 3;
        case 7239014:
            return 4;
        case 1701869940:
            return 5;
        case 127970521019507ULL:
            return 6;
        case 1836412517:
            return 7;
        case 1702060387:
            return 8;
        case 114776364119923ULL:
            return 9;
        case 32770348699510116ULL:
            return 10;
        case 7628140:
            return 11;
        case 7496054:
            return 12;
        case 7632237:
            return 13;
        case 26217:
            return 14;
        case 1702063205:
            return 15;
        case 7499622:
            return 16;
        case 121437875889522ULL:
            return 17;
        case 491327481188ULL:
            return 18;
        case 1752459639:
            return 19;
        case 28265:
            return 20;
        case 29537:
            return 21;
        case 29545:
            return 22;
        case 1702195828:
            return 23;
        case 435728179558ULL:
            return 24;
        default:
            return 25;
    }
}

AL_INTERNAL uint8_t two_char_op(uint8_t b0, uint8_t b1) {
    const uint16_t pair = ((((uint16_t)(b0)) << 8) | ((uint16_t)(b1)));
    switch (pair) {
        case 15677:
            return 48;
        case 8509:
            return 49;
        case 15421:
            return 50;
        case 11582:
            return 72;
        case 15678:
            return 73;
        case 9766:
            return 66;
        case 31868:
            return 68;
        case 16191:
            return 78;
        case 11045:
            return 57;
        case 11557:
            return 58;
        case 10789:
            return 59;
        case 11132:
            return 60;
        case 11644:
            return 61;
        case 10876:
            return 62;
        case 11050:
            return 63;
        case 24106:
            return 64;
        case 11069:
            return 79;
        case 11581:
            return 80;
        case 10813:
            return 81;
        case 31805:
            return 82;
        case 9789:
            return 83;
        case 24125:
            return 84;
        default:
            return 0;
    }
}

AL_INTERNAL uint8_t single_delim_kind(uint8_t b) {
    switch (b) {
        case 123:
            return 33;
        case 125:
            return 34;
        case 40:
            return 35;
        case 41:
            return 36;
        case 91:
            return 37;
        case 93:
            return 38;
        case 44:
            return 39;
        case 59:
            return 40;
        case 58:
            return 41;
        default:
            return 0;
    }
}

AL_INTERNAL uint8_t one_char_op(uint8_t b) {
    switch (b) {
        case 60:
            return 45;
        case 61:
            return 47;
        case 43:
            return 52;
        case 45:
            return 53;
        case 42:
            return 54;
        case 47:
            return 55;
        case 37:
            return 56;
        case 38:
            return 65;
        case 124:
            return 67;
        case 94:
            return 69;
        case 126:
            return 70;
        case 33:
            return 71;
        case 63:
            return 44;
        default:
            return 86;
    }
}

AL_INTERNAL size_t count_hashes(al_span_u8 src, size_t start) {
    const size_t n = src.len;
    size_t i = start;
    while ((i < n) && (src.ptr[i] == 35)) {
        i += 1;
    }
    return (i - start);
}

AL_INTERNAL size_t skip_block_comment(al_span_u8 src, size_t start, al_span_u8 nl) {
    const size_t n = src.len;
    size_t i = (start + 2);
    size_t depth = 1;
    while ((i < n) && (depth > 0)) {
        if (src.ptr[i] == 10) {
            nl.ptr[0] = 1;
        }
        if ((((i + 1) < n) && (src.ptr[i] == 47)) && (src.ptr[(i + 1)] == 42)) {
            depth += 1;
            i += 2;
        } else {
            if ((((i + 1) < n) && (src.ptr[i] == 42)) && (src.ptr[(i + 1)] == 47)) {
                depth -= 1;
                i += 2;
            } else {
                i += 1;
            }
        }
    }
    return i;
}

AL_INTERNAL bool matches_interp(al_span_u8 src, size_t pos, size_t hashes) {
    const size_t needed = (2 + hashes);
    if (((pos + needed) > src.len) || (src.ptr[((pos + 1) + hashes)] != 40)) {
        return false;
    }
    if (hashes == 0) {
        return true;
    }
    for (size_t h = 1; h <= hashes; ++h) {
        if (src.ptr[(pos + h)] != 35) {
            return false;
        }
    }
    return true;
}

AL_INTERNAL size_t skip_interp_parens(al_span_u8 src, size_t start) {
    const size_t n = src.len;
    size_t i = start;
    size_t depth = 1;
    while ((i < n) && (depth > 0)) {
        if (src.ptr[i] == 40) {
            depth += 1;
        } else {
            if (src.ptr[i] == 41) {
                depth -= 1;
            }
        }
        i += 1;
    }
    return i;
}

AL_INTERNAL bool matches_close_delim(al_span_u8 src, size_t pos, size_t q_count, size_t hashes) {
    if (((pos + q_count) + hashes) > src.len) {
        return false;
    }
    for (size_t q = 0; q < q_count; ++q) {
        if (src.ptr[(pos + q)] != 34) {
            return false;
        }
    }
    for (size_t h = 0; h < hashes; ++h) {
        if (src.ptr[((pos + q_count) + h)] != 35) {
            return false;
        }
    }
    return true;
}

AL_INTERNAL bool is_triple_quote(al_span_u8 src, size_t q) {
    return (((((q + 2) < src.len) && (src.ptr[q] == 34)) && (src.ptr[(q + 1)] == 34)) && (src.ptr[(q + 2)] == 34));
}

AL_INTERNAL size_t scan_string_end(al_span_u8 src, size_t start, size_t prefix_len, size_t hashes, al_span_u8 meta) {
    const size_t n = src.len;
    const size_t q = ((start + prefix_len) + hashes);
    const bool is_triple = is_triple_quote(src, q);
    const size_t q_count = ((is_triple) ? (3) : (1));
    size_t i = (q + q_count);
    while (i < n) {
        const uint8_t ch = src.ptr[i];
        if (ch == 92) {
            if (matches_interp(src, i, hashes)) {
                meta.ptr[1] = (meta.ptr[1] | 8);
                i = skip_interp_parens(src, ((i + 2) + hashes));
                continue;
            }
            if ((hashes == 0) && ((i + 1) < n)) {
                meta.ptr[1] = (meta.ptr[1] | 8);
                i += 2;
                continue;
            }
        }
        if ((ch == 34) && matches_close_delim(src, i, q_count, hashes)) {
            return ((i + q_count) + hashes);
        }
        if ((!(is_triple)) && (ch == 10)) {
            return i;
        }
        i += 1;
    }
    return i;
}

AL_INTERNAL size_t scan_char_end(al_span_u8 src, size_t start, al_span_u8 meta) {
    const size_t n = src.len;
    size_t i = (start + 1);
    while (i < n) {
        if ((src.ptr[i] == 92) && ((i + 1) < n)) {
            meta.ptr[1] = (meta.ptr[1] | 8);
            i += 2;
        } else {
            if (src.ptr[i] == 39) {
                return (i + 1);
            } else {
                if (src.ptr[i] == 10) {
                    return i;
                } else {
                    i += 1;
                }
            }
        }
    }
    return i;
}

AL_INTERNAL size_t scan_hex_digits(al_span_u8 src, size_t start) {
    const size_t n = src.len;
    size_t i = start;
    while ((i < n) && (is_hex_digit(src.ptr[i]) || (src.ptr[i] == 95))) {
        i += 1;
    }
    return i;
}

AL_INTERNAL size_t scan_bin_digits(al_span_u8 src, size_t start) {
    const size_t n = src.len;
    size_t i = start;
    while ((i < n) && (((src.ptr[i] == 48) || (src.ptr[i] == 49)) || (src.ptr[i] == 95))) {
        i += 1;
    }
    return i;
}

AL_INTERNAL size_t scan_dec_digits(al_span_u8 src, size_t start) {
    const size_t n = src.len;
    size_t i = start;
    while ((i < n) && (is_digit(src.ptr[i]) || (src.ptr[i] == 95))) {
        i += 1;
    }
    return i;
}

AL_INTERNAL size_t scan_number_end(al_span_u8 src, size_t start, al_span_u8 kind_out) {
    const size_t n = src.len;
    const uint8_t b = src.ptr[start];
    const uint8_t next = ((((start + 1) < n)) ? (src.ptr[(start + 1)]) : (0));
    kind_out.ptr[0] = 26;
    if ((b == 48) && ((next == 120) || (next == 88))) {
        return scan_hex_digits(src, (start + 2));
    }
    if ((b == 48) && ((next == 98) || (next == 66))) {
        return scan_bin_digits(src, (start + 2));
    }
    const size_t i = scan_dec_digits(src, (start + 1));
    if ((((i + 1) < n) && (src.ptr[i] == 46)) && is_digit(src.ptr[(i + 1)])) {
        kind_out.ptr[0] = 27;
        return scan_dec_digits(src, (i + 2));
    }
    return i;
}

AL_INTERNAL size_t multi_char_op_len(uint8_t b0, uint8_t b1, uint8_t b2, uint8_t b3, al_span_u8 kind_out) {
    const uint32_t pack4 = ((((((uint32_t)(b0)) << 24) | (((uint32_t)(b1)) << 16)) | (((uint32_t)(b2)) << 8)) | ((uint32_t)(b3)));
    if (pack4 == 1010646334) {
        kind_out.ptr[0] = 75;
        return 4;
    }
    const uint32_t pack3 = (pack4 >> 8);
    switch (pack3) {
        case 4013374:
            kind_out.ptr[0] = 74;
            return 3;
        case 3948606:
        case 3943230:
            kind_out.ptr[0] = 85;
            return 3;
        default:
            return 0;
    }
}

AL_INTERNAL size_t scan_op_end(al_span_u8 src, size_t start, al_span_u8 kind_out) {
    const size_t n = src.len;
    const uint8_t b0 = src.ptr[start];
    const uint8_t b1 = ((((start + 1) < n)) ? (src.ptr[(start + 1)]) : (0));
    const uint8_t b2 = ((((start + 2) < n)) ? (src.ptr[(start + 2)]) : (0));
    const uint8_t b3 = ((((start + 3) < n)) ? (src.ptr[(start + 3)]) : (0));
    const size_t multi = multi_char_op_len(b0, b1, b2, b3, kind_out);
    if (multi != 0) {
        return (start + multi);
    }
    const uint8_t two = two_char_op(b0, b1);
    if (two != 0) {
        kind_out.ptr[0] = two;
        return (start + 2);
    }
    kind_out.ptr[0] = one_char_op(b0);
    return (start + 1);
}

AL_INTERNAL size_t scan_hash_or_raw(al_span_u8 src, size_t start, al_span_u8 meta) {
    const size_t hashes = count_hashes(src, start);
    if (((start + hashes) < src.len) && (src.ptr[(start + hashes)] == 34)) {
        meta.ptr[0] = 29;
        meta.ptr[1] = 4;
        return scan_string_end(src, start, 0, hashes, meta);
    }
    meta.ptr[0] = 43;
    return (start + 1);
}

AL_INTERNAL size_t scan_backtick_ident(al_span_u8 src, size_t start, al_span_u8 meta) {
    const size_t n = src.len;
    size_t i = (start + 1);
    while (((i < n) && (src.ptr[i] != 96)) && (src.ptr[i] != 10)) {
        i += 1;
    }
    if ((i >= n) || (src.ptr[i] != 96)) {
        meta.ptr[0] = 86;
        return i;
    }
    if (i == (start + 1)) {
        meta.ptr[0] = 86;
        return (i + 1);
    }
    meta.ptr[0] = 25;
    return (i + 1);
}

AL_INTERNAL size_t scan_keypath_or_tag(al_span_u8 src, size_t start, al_span_u8 meta) {
    const size_t n = src.len;
    if ((start + 1) >= n) {
        return 0;
    }
    const uint8_t b = src.ptr[start];
    const uint8_t next = src.ptr[(start + 1)];
    if ((b == 92) && ((next == 46) || is_upper(next))) {
        size_t i = (start + 1);
        while ((i < n) && (is_ident_continue(src.ptr[i]) || (src.ptr[i] == 46))) {
            i += 1;
        }
        meta.ptr[0] = 31;
        return i;
    }
    if ((b == 64) && is_ident_start(next)) {
        size_t i = (start + 1);
        while ((i < n) && is_ident_continue(src.ptr[i])) {
            i += 1;
        }
        meta.ptr[0] = 32;
        return i;
    }
    return 0;
}

AL_INTERNAL size_t scan_single_token(al_span_u8 src, size_t start, al_span_u8 meta) {
    const uint8_t b = src.ptr[start];
    meta.ptr[1] = 0;
    const uint8_t delim = single_delim_kind(b);
    if (delim != 0) {
        meta.ptr[0] = delim;
        return (start + 1);
    }
    if (b == 35) {
        return scan_hash_or_raw(src, start, meta);
    }
    if (b == 34) {
        meta.ptr[0] = 29;
        return scan_string_end(src, start, 0, 0, meta);
    }
    if (b == 39) {
        meta.ptr[0] = 28;
        return scan_char_end(src, start, meta);
    }
    if (b == 96) {
        return scan_backtick_ident(src, start, meta);
    }
    const size_t kp_end = scan_keypath_or_tag(src, start, meta);
    if (kp_end != 0) {
        return kp_end;
    }
    if (is_ident_start(b)) {
        return scan_ident_or_byte_str(src, start, meta);
    }
    if (is_digit(b)) {
        return scan_number_end(src, start, meta);
    }
    return scan_dot_gt_or_op(src, start, meta);
}

AL_INTERNAL size_t scan_ident_or_byte_str(al_span_u8 src, size_t start, al_span_u8 meta) {
    const size_t n = src.len;
    if (((src.ptr[start] == 98) && ((start + 1) < n)) && ((src.ptr[(start + 1)] == 34) || (src.ptr[(start + 1)] == 35))) {
        const size_t hashes = count_hashes(src, (start + 1));
        if ((((start + 1) + hashes) < n) && (src.ptr[((start + 1) + hashes)] == 34)) {
            meta.ptr[0] = 30;
            meta.ptr[1] = (((hashes > 0)) ? (4) : (0));
            return scan_string_end(src, start, 1, hashes, meta);
        }
    }
    size_t i = (start + 1);
    while ((i < n) && is_ident_continue(src.ptr[i])) {
        i += 1;
    }
    meta.ptr[0] = classify_keyword_swar(src, start, (i - start));
    return i;
}

AL_INTERNAL size_t scan_dot_gt_or_op(al_span_u8 src, size_t start, al_span_u8 meta) {
    const size_t n = src.len;
    const uint8_t b = src.ptr[start];
    if (b == 46) {
        if (((start + 1) < n) && (src.ptr[(start + 1)] == 46)) {
            const bool is_eq = (((start + 2) < n) && (src.ptr[(start + 2)] == 61));
            meta.ptr[0] = ((is_eq) ? (77) : (76));
            return ((is_eq) ? ((start + 3)) : ((start + 2)));
        }
        meta.ptr[0] = 42;
        return (start + 1);
    }
    if (b == 62) {
        const bool is_ge = (((start + 1) < n) && (src.ptr[(start + 1)] == 61));
        meta.ptr[0] = ((is_ge) ? (51) : (46));
        return ((is_ge) ? ((start + 2)) : ((start + 1)));
    }
    return scan_op_end(src, start, meta);
}

AL_INTERNAL size_t skip_line_comment(al_span_u8 src, size_t start) {
    const size_t n = src.len;
    size_t i = (start + 2);
    while ((i < n) && (src.ptr[i] != 10)) {
        i += 1;
    }
    return i;
}

AL_INTERNAL size_t skip_trivia(al_span_u8 src, size_t start, al_span_u8 nl) {
    const size_t n = src.len;
    size_t i = start;
    while (i < n) {
        const uint8_t b = src.ptr[i];
        if (((b == 32) || (b == 9)) || (b == 13)) {
            i += 1;
            continue;
        }
        if (b == 10) {
            nl.ptr[0] = 1;
            i += 1;
            continue;
        }
        if ((b == 47) && ((i + 1) < n)) {
            if (src.ptr[(i + 1)] == 47) {
                i = skip_line_comment(src, i);
                continue;
            }
            if (src.ptr[(i + 1)] == 42) {
                i = skip_block_comment(src, i, nl);
                continue;
            }
        }
        break;
    }
    return i;
}

AL_INTERNAL size_t AlLexer__tokenize(al_span_u8 src, al_span_u64 out, al_span_u8 scratch) {
    return al_lex_tokenize(src, out, scratch);
}

size_t al_lex_tokenize(al_span_u8 src, al_span_u64 out, al_span_u8 scratch) {
    const size_t n = src.len;
    const size_t cap = out.len;
    size_t i = 0;
    size_t count = 0;
    bool first_token = true;
    while (i < n) {
        scratch.ptr[0] = 0;
        const size_t next_i = skip_trivia(src, i, scratch);
        const bool saw_gap = (first_token || (next_i > i));
        const bool saw_nl = (scratch.ptr[0] != 0);
        i = next_i;
        if (i >= n) {
            if (count < cap) {
                out.ptr[count] = pack_token(0, ((saw_nl) ? (1) : (0)), n, 0);
                count += 1;
            }
            return count;
        }
        const size_t start = i;
        i = scan_single_token(src, start, scratch);
        const uint8_t flags = ((((saw_nl) ? (1) : (0)) | ((saw_gap) ? (0) : (2))) | scratch.ptr[1]);
        if (count < cap) {
            out.ptr[count] = pack_token(scratch.ptr[0], flags, start, (i - start));
            count += 1;
        }
        first_token = false;
    }
    if (count < cap) {
        out.ptr[count] = pack_token(0, 0, n, 0);
        count += 1;
    }
    return count;
}

AL_INTERNAL uint8_t tok_kind(uint64_t tok) {
    return ((uint8_t)(((tok >> 56) & 255)));
}

AL_INTERNAL uint8_t tok_flags(uint64_t tok) {
    return ((uint8_t)(((tok >> 52) & 15)));
}

AL_INTERNAL size_t tok_len(uint64_t tok) {
    return ((size_t)(((tok >> 32) & 1048575)));
}

AL_INTERNAL size_t tok_off(uint64_t tok) {
    return ((size_t)((tok & 4294967295ULL)));
}

AL_INTERNAL bool tok_newline(uint64_t tok) {
    return ((tok_flags(tok) & 1) != 0);
}

AL_INTERNAL bool tok_adjacent(uint64_t tok) {
    return ((tok_flags(tok) & 2) != 0);
}

AL_INTERNAL uint64_t cur_tok(al_span_u64 tokens, al_span_u64 meta) {
    const size_t idx = ((size_t)(meta.ptr[4]));
    if (idx < tokens.len) {
        return tokens.ptr[idx];
    } else {
        return 0;
    }
}

AL_INTERNAL uint64_t peek_tok(al_span_u64 tokens, al_span_u64 meta, size_t offset) {
    const size_t idx = (((size_t)(meta.ptr[4])) + offset);
    if (idx < tokens.len) {
        return tokens.ptr[idx];
    } else {
        return 0;
    }
}

AL_INTERNAL uint64_t advance_tok(al_span_u64 tokens, al_span_u64 meta) {
    const size_t idx = ((size_t)(meta.ptr[4]));
    const uint64_t tok = (((idx < tokens.len)) ? (tokens.ptr[idx]) : (0));
    if ((idx + 1) < tokens.len) {
        meta.ptr[4] = ((uint64_t)((idx + 1)));
    }
    return tok;
}

AL_INTERNAL void fail_here(al_span_u64 meta) {
    if (meta.ptr[3] == 0) {
        meta.ptr[3] = (meta.ptr[4] + 1);
    }
}

AL_INTERNAL bool expect_kind(al_span_u64 tokens, al_span_u64 meta, uint8_t expected) {
    if (tok_kind(cur_tok(tokens, meta)) == expected) {
        const uint64_t _ok = advance_tok(tokens, meta);
        (void)_ok;
        return true;
    }
    fail_here(meta);
    return false;
}

AL_INTERNAL void skip_semis(al_span_u64 tokens, al_span_u64 meta) {
    while (tok_kind(cur_tok(tokens, meta)) == 40) {
        const uint64_t _s = advance_tok(tokens, meta);
        (void)_s;
    }
}

AL_INTERNAL uint64_t pack_node(uint8_t kind, uint8_t aux, size_t tok_idx, size_t payload) {
    const uint64_t k = (((uint64_t)(kind)) << 56);
    const uint64_t a = (((uint64_t)(aux)) << 48);
    const uint64_t t = ((((uint64_t)(tok_idx)) & 16777215) << 24);
    const uint64_t p = (((uint64_t)(payload)) & 16777215);
    return (((k | a) | t) | p);
}

AL_INTERNAL void emit_node(al_span_u64 nodes, al_span_u64 meta, uint8_t kind, uint8_t aux, size_t tok_idx, size_t payload) {
    const size_t n = ((size_t)(meta.ptr[5]));
    if (n < nodes.len) {
        nodes.ptr[n] = pack_node(kind, aux, tok_idx, payload);
        meta.ptr[5] = ((uint64_t)((n + 1)));
    }
}

AL_INTERNAL bool is_word(al_span_u8 src, uint64_t tok, uint64_t expected, size_t expected_len) {
    if ((tok_kind(tok) != 25) || (tok_len(tok) != expected_len)) {
        return false;
    }
    const size_t off = tok_off(tok);
    if ((off + expected_len) > src.len) {
        return false;
    }
    uint64_t packed = 0;
    for (size_t k = 0; k < expected_len; ++k) {
        packed = (packed | (((uint64_t)(src.ptr[(off + k)])) << (((uint64_t)(k)) * 8)));
    }
    return (packed == expected);
}

AL_INTERNAL bool is_word_invariant(al_span_u8 src, uint64_t tok) {
    if ((tok_kind(tok) != 25) || (tok_len(tok) != 9)) {
        return false;
    }
    const size_t off = tok_off(tok);
    if ((off + 9) > src.len) {
        return false;
    }
    uint64_t p8 = 0;
    for (size_t k = 0; k < 8; ++k) {
        p8 = (p8 | (((uint64_t)(src.ptr[(off + k)])) << (((uint64_t)(k)) * 8)));
    }
    return ((p8 == 7953754356895346281ULL) && (src.ptr[(off + 8)] == 116));
}

AL_INTERNAL size_t SelfHostMachO__header_size(void) {
    return 208;
}

AL_INTERNAL size_t SelfHostMachO__write_le32(al_span_u8 out, size_t pos, uint32_t v) {
    if ((pos + 4) <= out.len) {
        out.ptr[pos] = ((uint8_t)((v & 255)));
        out.ptr[(pos + 1)] = ((uint8_t)(((v >> 8) & 255)));
        out.ptr[(pos + 2)] = ((uint8_t)(((v >> 16) & 255)));
        out.ptr[(pos + 3)] = ((uint8_t)(((v >> 24) & 255)));
    }
    return (pos + 4);
}

AL_INTERNAL size_t SelfHostMachO__write_le64(al_span_u8 out, size_t pos, uint64_t v) {
    const size_t mid = SelfHostMachO__write_le32(out, pos, ((uint32_t)((v & 4294967295ULL))));
    return SelfHostMachO__write_le32(out, mid, ((uint32_t)(((v >> 32) & 4294967295ULL))));
}

AL_INTERNAL size_t SelfHostMachO__write_name16(al_span_u8 out, size_t pos, uint8_t b0, uint8_t b1, uint8_t b2, uint8_t b3, uint8_t b4, uint8_t b5) {
    for (size_t i = 0; i < 16; ++i) {
        if ((pos + i) < out.len) {
            out.ptr[(pos + i)] = 0;
        }
    }
    if ((pos + 6) <= out.len) {
        out.ptr[pos] = b0;
        out.ptr[(pos + 1)] = b1;
        out.ptr[(pos + 2)] = b2;
        out.ptr[(pos + 3)] = b3;
        out.ptr[(pos + 4)] = b4;
        out.ptr[(pos + 5)] = b5;
    }
    return (pos + 16);
}

AL_INTERNAL size_t SelfHostMachO__count_dir_entries(al_span_u64 fn_dir) {
    size_t n = 0;
    for (size_t i = 0; i < fn_dir.len; ++i) {
        if (fn_dir.ptr[i] == 0) {
            return n;
        }
        n += 1;
    }
    return n;
}

AL_INTERNAL size_t SelfHostMachO__measure_strtab(al_span_u64 tokens, al_span_u64 fn_dir, size_t nsyms) {
    size_t sz = 1;
    for (size_t i = 0; i < nsyms; ++i) {
        const size_t tidx = ((size_t)(((fn_dir.ptr[i] >> 32) & 4294967295ULL)));
        const size_t nlen = (((tidx < tokens.len)) ? (tok_len(tokens.ptr[tidx])) : (0));
        sz += ((1 + nlen) + 1);
    }
    return ((sz + 3) & (~(3)));
}

AL_INTERNAL size_t SelfHostMachO__emit_headers(al_span_u8 out, size_t text_len, size_t reloff, size_t nreloc, size_t symoff, size_t nsyms, size_t stroff, size_t strsize) {
    size_t p = 0;
    p = SelfHostMachO__write_le32(out, p, 4277009103ULL);
    p = SelfHostMachO__write_le32(out, p, 16777228);
    p = SelfHostMachO__write_le32(out, p, 0);
    p = SelfHostMachO__write_le32(out, p, 1);
    p = SelfHostMachO__write_le32(out, p, 2);
    p = SelfHostMachO__write_le32(out, p, 176);
    p = SelfHostMachO__write_le32(out, p, 8192);
    p = SelfHostMachO__write_le32(out, p, 0);
    p = SelfHostMachO__write_le32(out, p, 25);
    p = SelfHostMachO__write_le32(out, p, 152);
    p = SelfHostMachO__write_name16(out, p, 0, 0, 0, 0, 0, 0);
    p = SelfHostMachO__write_le64(out, p, 0);
    p = SelfHostMachO__write_le64(out, p, ((uint64_t)(text_len)));
    p = SelfHostMachO__write_le64(out, p, 208);
    p = SelfHostMachO__write_le64(out, p, ((uint64_t)(text_len)));
    p = SelfHostMachO__write_le32(out, p, 7);
    p = SelfHostMachO__write_le32(out, p, 5);
    p = SelfHostMachO__write_le32(out, p, 1);
    p = SelfHostMachO__write_le32(out, p, 0);
    p = SelfHostMachO__write_name16(out, p, 95, 95, 116, 101, 120, 116);
    p = SelfHostMachO__write_name16(out, p, 95, 95, 84, 69, 88, 84);
    p = SelfHostMachO__write_le64(out, p, 0);
    p = SelfHostMachO__write_le64(out, p, ((uint64_t)(text_len)));
    p = SelfHostMachO__write_le32(out, p, 208);
    p = SelfHostMachO__write_le32(out, p, 2);
    p = SelfHostMachO__write_le32(out, p, ((uint32_t)(reloff)));
    p = SelfHostMachO__write_le32(out, p, ((uint32_t)(nreloc)));
    p = SelfHostMachO__write_le32(out, p, 2147484672ULL);
    p = SelfHostMachO__write_le32(out, p, 0);
    p = SelfHostMachO__write_le32(out, p, 0);
    p = SelfHostMachO__write_le32(out, p, 0);
    p = SelfHostMachO__write_le32(out, p, 2);
    p = SelfHostMachO__write_le32(out, p, 24);
    p = SelfHostMachO__write_le32(out, p, ((uint32_t)(symoff)));
    p = SelfHostMachO__write_le32(out, p, ((uint32_t)(nsyms)));
    p = SelfHostMachO__write_le32(out, p, ((uint32_t)(stroff)));
    return SelfHostMachO__write_le32(out, p, ((uint32_t)(strsize)));
}

AL_INTERNAL void SelfHostMachO__write_symtab_and_strtab(al_span_u8 src, al_span_u64 tokens, al_span_u64 fn_dir, size_t nsyms, size_t symoff, size_t stroff, size_t strsize, al_span_u8 out) {
    for (size_t i = 0; i < strsize; ++i) {
        if ((stroff + i) < out.len) {
            out.ptr[(stroff + i)] = 0;
        }
    }
    size_t str_cur = 1;
    for (size_t i = 0; i < nsyms; ++i) {
        const uint64_t entry = fn_dir.ptr[i];
        const size_t tidx = ((size_t)(((entry >> 32) & 4294967295ULL)));
        const uint64_t fn_off = ((entry >> 16) & 65535);
        const size_t nlist_pos = (symoff + (i * 16));
        const size_t _a = SelfHostMachO__write_le32(out, nlist_pos, ((uint32_t)(str_cur)));
        (void)_a;
        const size_t _b = SelfHostMachO__write_le32(out, (nlist_pos + 4), 271);
        (void)_b;
        const size_t _c = SelfHostMachO__write_le64(out, (nlist_pos + 8), fn_off);
        (void)_c;
        if ((stroff + str_cur) < out.len) {
            out.ptr[(stroff + str_cur)] = 95;
        }
        str_cur += 1;
        if (tidx < tokens.len) {
            const size_t noff = tok_off(tokens.ptr[tidx]);
            const size_t nlen = tok_len(tokens.ptr[tidx]);
            for (size_t k = 0; k < nlen; ++k) {
                if (((noff + k) < src.len) && (((stroff + str_cur) + k) < out.len)) {
                    out.ptr[((stroff + str_cur) + k)] = src.ptr[(noff + k)];
                }
            }
            str_cur += nlen;
        }
        if ((stroff + str_cur) < out.len) {
            out.ptr[(stroff + str_cur)] = 0;
        }
        str_cur += 1;
    }
}

AL_INTERNAL size_t SelfHostMachO__emit_object(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t text_len, al_span_u64 fn_dir, al_span_u8 out) {
    const size_t nsyms = SelfHostMachO__count_dir_entries(fn_dir);
    const size_t aligned_text = ((text_len + 3) & (~(3)));
    const size_t symoff = (SelfHostMachO__header_size() + aligned_text);
    const size_t stroff = (symoff + (nsyms * 16));
    const size_t strsize = SelfHostMachO__measure_strtab(tokens, fn_dir, nsyms);
    const size_t total = (stroff + strsize);
    if (total > out.len) {
        return 0;
    }
    const size_t p = SelfHostMachO__emit_headers(out, text_len, 0, 0, symoff, nsyms, stroff, strsize);
    for (size_t i = 0; i < aligned_text; ++i) {
        out.ptr[(p + i)] = ((((i < text_len) && (i < code.len))) ? (code.ptr[i]) : (0));
    }
    SelfHostMachO__write_symtab_and_strtab(src, tokens, fn_dir, nsyms, symoff, stroff, strsize, out);
    return total;
}

AL_INTERNAL size_t SelfHostMachO__emit_object_with_branch26_reloc(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t text_len, al_span_u64 fn_dir, uint32_t reloc_addr, al_span_u8 ext_sym, al_span_u8 out) {
    const size_t local_syms = SelfHostMachO__count_dir_entries(fn_dir);
    const size_t nsyms = (local_syms + 1);
    const size_t aligned_text = ((text_len + 3) & (~(3)));
    const size_t reloff = (SelfHostMachO__header_size() + aligned_text);
    const size_t symoff = (reloff + 8);
    const size_t stroff = (symoff + (nsyms * 16));
    const size_t base_str = SelfHostMachO__measure_strtab(tokens, fn_dir, local_syms);
    const size_t strsize = ((((base_str + ext_sym.len) + 2) + 3) & (~(3)));
    const size_t total = (stroff + strsize);
    if (total > out.len) {
        return 0;
    }
    const size_t p = SelfHostMachO__emit_headers(out, text_len, reloff, 1, symoff, nsyms, stroff, strsize);
    for (size_t i = 0; i < aligned_text; ++i) {
        out.ptr[(p + i)] = ((((i < text_len) && (i < code.len))) ? (code.ptr[i]) : (0));
    }
    const size_t _r1 = SelfHostMachO__write_le32(out, reloff, reloc_addr);
    (void)_r1;
    const uint32_t r_info = (((uint32_t)(local_syms)) | 754974720);
    const size_t _r2 = SelfHostMachO__write_le32(out, (reloff + 4), r_info);
    (void)_r2;
    SelfHostMachO__write_symtab_and_strtab(src, tokens, fn_dir, local_syms, symoff, stroff, strsize, out);
    const size_t ext_str_off = base_str;
    const size_t ext_nlist = (symoff + (local_syms * 16));
    const size_t _e1 = SelfHostMachO__write_le32(out, ext_nlist, ((uint32_t)(ext_str_off)));
    (void)_e1;
    const size_t _e2 = SelfHostMachO__write_le32(out, (ext_nlist + 4), 1);
    (void)_e2;
    const size_t _e3 = SelfHostMachO__write_le64(out, (ext_nlist + 8), 0);
    (void)_e3;
    for (size_t k = 0; k < ext_sym.len; ++k) {
        if (((stroff + ext_str_off) + k) < out.len) {
            out.ptr[((stroff + ext_str_off) + k)] = ext_sym.ptr[k];
        }
    }
    return total;
}

size_t al_emit_macho_object(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t text_len, al_span_u64 fn_dir, al_span_u8 out) {
    return SelfHostMachO__emit_object(src, tokens, code, text_len, fn_dir, out);
}

AL_INTERNAL size_t al_emit_macho_object_reloc(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t text_len, al_span_u64 fn_dir, uint32_t reloc_addr, al_span_u8 ext_sym, al_span_u8 out) {
    return SelfHostMachO__emit_object_with_branch26_reloc(src, tokens, code, text_len, fn_dir, reloc_addr, ext_sym, out);
}

AL_INTERNAL size_t SelfHostElf64__ehdr_size(void) {
    return 64;
}

AL_INTERNAL size_t SelfHostElf64__shdr_size(void) {
    return 64;
}

AL_INTERNAL size_t SelfHostElf64__sym_size(void) {
    return 24;
}

AL_INTERNAL size_t SelfHostElf64__align8(size_t n) {
    return ((n + 7) & (~(7)));
}

AL_INTERNAL size_t SelfHostElf64__write_le16(al_span_u8 out, size_t pos, uint16_t v) {
    if ((pos + 2) <= out.len) {
        out.ptr[pos] = ((uint8_t)((v & 255)));
        out.ptr[(pos + 1)] = ((uint8_t)(((v >> 8) & 255)));
    }
    return (pos + 2);
}

AL_INTERNAL size_t SelfHostElf64__write_le32(al_span_u8 out, size_t pos, uint32_t v) {
    if ((pos + 4) <= out.len) {
        out.ptr[pos] = ((uint8_t)((v & 255)));
        out.ptr[(pos + 1)] = ((uint8_t)(((v >> 8) & 255)));
        out.ptr[(pos + 2)] = ((uint8_t)(((v >> 16) & 255)));
        out.ptr[(pos + 3)] = ((uint8_t)(((v >> 24) & 255)));
    }
    return (pos + 4);
}

AL_INTERNAL size_t SelfHostElf64__write_le64(al_span_u8 out, size_t pos, uint64_t v) {
    const size_t mid = SelfHostElf64__write_le32(out, pos, ((uint32_t)((v & 4294967295ULL))));
    return SelfHostElf64__write_le32(out, mid, ((uint32_t)(((v >> 32) & 4294967295ULL))));
}

AL_INTERNAL size_t SelfHostElf64__count_syms(al_span_u64 fn_dir) {
    size_t n = 0;
    for (size_t i = 0; i < fn_dir.len; ++i) {
        if (fn_dir.ptr[i] == 0) {
            return n;
        }
        n += 1;
    }
    return n;
}

AL_INTERNAL size_t SelfHostElf64__measure_strtab(al_span_u64 tokens, al_span_u64 fn_dir, size_t nsyms) {
    size_t sz = 1;
    for (size_t i = 0; i < nsyms; ++i) {
        const size_t tidx = ((size_t)(((fn_dir.ptr[i] >> 32) & 4294967295ULL)));
        const size_t nlen = (((tidx < tokens.len)) ? (tok_len(tokens.ptr[tidx])) : (0));
        sz += (nlen + 1);
    }
    return SelfHostElf64__align8(sz);
}

AL_INTERNAL void SelfHostElf64__write_ehdr(al_span_u8 out, uint16_t machine, size_t shoff) {
    for (size_t i = 0; i < 64; ++i) {
        if (i < out.len) {
            out.ptr[i] = 0;
        }
    }
    if (out.len < 64) {
        return;
    }
    out.ptr[0] = 127;
    out.ptr[1] = 69;
    out.ptr[2] = 76;
    out.ptr[3] = 70;
    out.ptr[4] = 2;
    out.ptr[5] = 1;
    out.ptr[6] = 1;
    size_t p = 16;
    p = SelfHostElf64__write_le16(out, p, 1);
    p = SelfHostElf64__write_le16(out, p, machine);
    p = SelfHostElf64__write_le32(out, p, 1);
    p = SelfHostElf64__write_le64(out, p, 0);
    p = SelfHostElf64__write_le64(out, p, 0);
    p = SelfHostElf64__write_le64(out, p, ((uint64_t)(shoff)));
    p = SelfHostElf64__write_le32(out, p, 0);
    p = SelfHostElf64__write_le16(out, p, 64);
    p = SelfHostElf64__write_le16(out, p, 0);
    p = SelfHostElf64__write_le16(out, p, 0);
    p = SelfHostElf64__write_le16(out, p, 64);
    p = SelfHostElf64__write_le16(out, p, 5);
    const size_t _end = SelfHostElf64__write_le16(out, p, 4);
    (void)_end;
}

AL_INTERNAL size_t SelfHostElf64__write_shdr(al_span_u8 out, size_t pos, uint32_t name_off, uint32_t sh_type, uint64_t flags, size_t offset) {
    size_t p = pos;
    p = SelfHostElf64__write_le32(out, p, name_off);
    p = SelfHostElf64__write_le32(out, p, sh_type);
    p = SelfHostElf64__write_le64(out, p, flags);
    p = SelfHostElf64__write_le64(out, p, 0);
    return SelfHostElf64__write_le64(out, p, ((uint64_t)(offset)));
}

AL_INTERNAL size_t SelfHostElf64__write_shdr_tail(al_span_u8 out, size_t pos, size_t size, uint32_t link, uint32_t info, uint64_t entsize) {
    size_t p = pos;
    p = SelfHostElf64__write_le64(out, p, ((uint64_t)(size)));
    p = SelfHostElf64__write_le32(out, p, link);
    p = SelfHostElf64__write_le32(out, p, info);
    p = SelfHostElf64__write_le64(out, p, 8);
    return SelfHostElf64__write_le64(out, p, entsize);
}

AL_INTERNAL void SelfHostElf64__write_shstrtab(al_span_u8 out, size_t pos) {
    for (size_t i = 0; i < 40; ++i) {
        if ((pos + i) < out.len) {
            out.ptr[(pos + i)] = 0;
        }
    }
    if ((pos + 33) > out.len) {
        return;
    }
    out.ptr[(pos + 1)] = 46;
    out.ptr[(pos + 2)] = 116;
    out.ptr[(pos + 3)] = 101;
    out.ptr[(pos + 4)] = 120;
    out.ptr[(pos + 5)] = 116;
    out.ptr[(pos + 7)] = 46;
    out.ptr[(pos + 8)] = 115;
    out.ptr[(pos + 9)] = 121;
    out.ptr[(pos + 10)] = 109;
    out.ptr[(pos + 11)] = 116;
    out.ptr[(pos + 12)] = 97;
    out.ptr[(pos + 13)] = 98;
    out.ptr[(pos + 15)] = 46;
    out.ptr[(pos + 16)] = 115;
    out.ptr[(pos + 17)] = 116;
    out.ptr[(pos + 18)] = 114;
    out.ptr[(pos + 19)] = 116;
    out.ptr[(pos + 20)] = 97;
    out.ptr[(pos + 21)] = 98;
    out.ptr[(pos + 23)] = 46;
    out.ptr[(pos + 24)] = 115;
    out.ptr[(pos + 25)] = 104;
    out.ptr[(pos + 26)] = 115;
    out.ptr[(pos + 27)] = 116;
    out.ptr[(pos + 28)] = 114;
    out.ptr[(pos + 29)] = 116;
    out.ptr[(pos + 30)] = 97;
    out.ptr[(pos + 31)] = 98;
}

AL_INTERNAL void SelfHostElf64__write_syms_and_strings(al_span_u8 src, al_span_u64 tokens, al_span_u64 fn_dir, size_t nsyms, size_t symoff, size_t stroff, al_span_u8 out) {
    for (size_t i = 0; i < 24; ++i) {
        if ((symoff + i) < out.len) {
            out.ptr[(symoff + i)] = 0;
        }
    }
    if (stroff < out.len) {
        out.ptr[stroff] = 0;
    }
    size_t str_cur = 1;
    for (size_t i = 0; i < nsyms; ++i) {
        const uint64_t entry = fn_dir.ptr[i];
        const uint64_t code_off = ((entry >> 16) & 65535);
        const size_t tidx = ((size_t)(((entry >> 32) & 4294967295ULL)));
        const size_t sp = (symoff + ((i + 1) * 24));
        const size_t _s1 = SelfHostElf64__write_le32(out, sp, ((uint32_t)(str_cur)));
        (void)_s1;
        if ((sp + 4) < out.len) {
            out.ptr[(sp + 4)] = 18;
        }
        if ((sp + 5) < out.len) {
            out.ptr[(sp + 5)] = 0;
        }
        const size_t _s2 = SelfHostElf64__write_le16(out, (sp + 6), 1);
        (void)_s2;
        const size_t _s3 = SelfHostElf64__write_le64(out, (sp + 8), code_off);
        (void)_s3;
        const size_t _s4 = SelfHostElf64__write_le64(out, (sp + 16), 0);
        (void)_s4;
        if (tidx < tokens.len) {
            const size_t noff = tok_off(tokens.ptr[tidx]);
            const size_t nlen = tok_len(tokens.ptr[tidx]);
            for (size_t k = 0; k < nlen; ++k) {
                if (((noff + k) < src.len) && (((stroff + str_cur) + k) < out.len)) {
                    out.ptr[((stroff + str_cur) + k)] = src.ptr[(noff + k)];
                }
            }
            str_cur += nlen;
        }
        if ((stroff + str_cur) < out.len) {
            out.ptr[(stroff + str_cur)] = 0;
        }
        str_cur += 1;
    }
}

AL_INTERNAL size_t SelfHostElf64__emit_object(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t text_len, al_span_u64 fn_dir, uint16_t machine, al_span_u8 out) {
    if (text_len > 1000000000) {
        return 0;
    }
    const size_t nsyms = SelfHostElf64__count_syms(fn_dir);
    const size_t text_off = 64;
    const size_t aligned_text = SelfHostElf64__align8(text_len);
    const size_t symoff = (text_off + aligned_text);
    const size_t sym_bytes = ((nsyms + 1) * 24);
    const size_t stroff = (symoff + sym_bytes);
    const size_t str_bytes = SelfHostElf64__measure_strtab(tokens, fn_dir, nsyms);
    const size_t shstroff = (stroff + str_bytes);
    const size_t shoff = (shstroff + 40);
    const size_t total = (shoff + (5 * 64));
    if (total > out.len) {
        return 0;
    }
    SelfHostElf64__write_ehdr(out, machine, shoff);
    for (size_t i = 0; i < aligned_text; ++i) {
        out.ptr[(text_off + i)] = ((((i < text_len) && (i < code.len))) ? (code.ptr[i]) : (0));
    }
    SelfHostElf64__write_syms_and_strings(src, tokens, fn_dir, nsyms, symoff, stroff, out);
    SelfHostElf64__write_shstrtab(out, shstroff);
    for (size_t i = 0; i < 64; ++i) {
        out.ptr[(shoff + i)] = 0;
    }
    const size_t s1 = SelfHostElf64__write_shdr(out, (shoff + 64), 1, 1, 6, text_off);
    const size_t _t1 = SelfHostElf64__write_shdr_tail(out, s1, text_len, 0, 0, 0);
    (void)_t1;
    const size_t s2 = SelfHostElf64__write_shdr(out, (shoff + 128), 7, 2, 0, symoff);
    const size_t _t2 = SelfHostElf64__write_shdr_tail(out, s2, sym_bytes, 3, 1, 24);
    (void)_t2;
    const size_t s3 = SelfHostElf64__write_shdr(out, (shoff + 192), 15, 3, 0, stroff);
    const size_t _t3 = SelfHostElf64__write_shdr_tail(out, s3, str_bytes, 0, 0, 0);
    (void)_t3;
    const size_t s4 = SelfHostElf64__write_shdr(out, (shoff + 256), 23, 3, 0, shstroff);
    const size_t _t4 = SelfHostElf64__write_shdr_tail(out, s4, 33, 0, 0, 0);
    (void)_t4;
    return total;
}

size_t al_emit_elf64_object(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t text_len, al_span_u64 fn_dir, uint16_t machine, al_span_u8 out) {
    return SelfHostElf64__emit_object(src, tokens, code, text_len, fn_dir, machine, out);
}

