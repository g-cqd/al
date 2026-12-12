/* GENERATED FROM PURE al SOURCES BY CEmitter.emitBundle — DO NOT EDIT BY HAND */
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef struct { uint8_t *ptr; size_t len; } al_span_u8;
typedef struct { uint32_t *ptr; size_t len; } al_span_u32;
typedef struct { uint64_t *ptr; size_t len; } al_span_u64;
#ifdef __cplusplus
extern "C" {
#endif

size_t al_lex_tokenize(al_span_u8 src, al_span_u64 out, al_span_u8 scratch);
size_t al_emit_macho_object(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t text_len, al_span_u64 fn_dir, al_span_u8 out);
size_t al_emit_elf64_object(al_span_u8 src, al_span_u64 tokens, al_span_u8 code, size_t text_len, al_span_u64 fn_dir, uint16_t machine, al_span_u8 out);

#ifdef __cplusplus
}
#endif
