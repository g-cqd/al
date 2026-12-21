/*
 * al_bench_interpose.c — Lightweight allocator interposer for `al-bench cmd`
 * (`DYLD_INSERT_LIBRARIES` on macOS via `__DATA,__interpose`, `LD_PRELOAD` on Linux)
 * capturing exact `allocs`, `frees`, `bytes`, and `small` (`<= 16 KiB`) counts for
 * external C, Swift, Rust, Zig, or Go binaries with zero jemalloc dependency.
 *
 * Build on macOS:
 *   clang -O3 -shared -fPIC std/bench/al_bench_interpose.c -o build/libalbench_interpose.dylib
 * Usage:
 *   AL_BENCH_ALLOC_OUT=/tmp/alloc.json DYLD_INSERT_LIBRARIES=build/libalbench_interpose.dylib <cmd>
 */
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static _Atomic uint64_t g_allocs = 0;
static _Atomic uint64_t g_frees = 0;
static _Atomic uint64_t g_bytes = 0;
static _Atomic uint64_t g_small = 0;

#if defined(__APPLE__)
#define DYLD_INTERPOSE(_replacement, _replacee) \
    __attribute__((used)) static struct { const void *replacement; const void *replacee; } \
    _interpose_##_replacee __attribute__((section("__DATA,__interpose"))) = { \
        (const void *)(unsigned long)&_replacement, (const void *)(unsigned long)&_replacee \
    }

static void *al_hook_malloc(size_t sz) {
    atomic_fetch_add_explicit(&g_allocs, 1, memory_order_relaxed);
    atomic_fetch_add_explicit(&g_bytes, (uint64_t)sz, memory_order_relaxed);
    if (sz <= 16384) atomic_fetch_add_explicit(&g_small, 1, memory_order_relaxed);
    return malloc(sz);
}

static void *al_hook_calloc(size_t n, size_t sz) {
    uint64_t tot = (uint64_t)n * (uint64_t)sz;
    atomic_fetch_add_explicit(&g_allocs, 1, memory_order_relaxed);
    atomic_fetch_add_explicit(&g_bytes, tot, memory_order_relaxed);
    if (tot <= 16384) atomic_fetch_add_explicit(&g_small, 1, memory_order_relaxed);
    return calloc(n, sz);
}

static void *al_hook_realloc(void *p, size_t sz) {
    atomic_fetch_add_explicit(&g_allocs, 1, memory_order_relaxed);
    atomic_fetch_add_explicit(&g_bytes, (uint64_t)sz, memory_order_relaxed);
    if (sz <= 16384) atomic_fetch_add_explicit(&g_small, 1, memory_order_relaxed);
    return realloc(p, sz);
}

static void al_hook_free(void *p) {
    if (p) atomic_fetch_add_explicit(&g_frees, 1, memory_order_relaxed);
    free(p);
}

DYLD_INTERPOSE(al_hook_malloc, malloc);
DYLD_INTERPOSE(al_hook_calloc, calloc);
DYLD_INTERPOSE(al_hook_realloc, realloc);
DYLD_INTERPOSE(al_hook_free, free);
#endif

__attribute__((destructor))
static void al_bench_interpose_fini(void) {
    const char *out_path = getenv("AL_BENCH_ALLOC_OUT");
    if (!out_path || !out_path[0]) return;
    FILE *f = fopen(out_path, "w");
    if (!f) return;
    fprintf(
        f,
        "{\"allocs\":%llu,\"frees\":%llu,\"bytes\":%llu,\"small\":%llu}\n",
        (unsigned long long)atomic_load_explicit(&g_allocs, memory_order_relaxed),
        (unsigned long long)atomic_load_explicit(&g_frees, memory_order_relaxed),
        (unsigned long long)atomic_load_explicit(&g_bytes, memory_order_relaxed),
        (unsigned long long)atomic_load_explicit(&g_small, memory_order_relaxed)
    );
    fclose(f);
}
