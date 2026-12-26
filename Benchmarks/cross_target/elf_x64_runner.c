// Minimal x86_64 ELF64 ET_REL loader for running `al build-obj --target x86_64 -O3` object code
// natively under Apple Silicon Rosetta 2 (`arch -x86_64`) without modifying any compiler/IR files.
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>
#include <errno.h>

typedef struct {
    unsigned char e_ident[16];
    uint16_t e_type, e_machine;
    uint32_t e_version;
    uint64_t e_entry, e_phoff, e_shoff;
    uint32_t e_flags;
    uint16_t e_ehsize, e_phentsize, e_phnum, e_shentsize, e_shnum, e_shstrndx;
} Elf64_Ehdr;

typedef struct {
    uint32_t sh_name, sh_type;
    uint64_t sh_flags, sh_addr, sh_offset, sh_size;
    uint32_t sh_link, sh_info;
    uint64_t sh_addralign, sh_entsize;
} Elf64_Shdr;

typedef struct {
    uint32_t st_name;
    unsigned char st_info, st_other;
    uint16_t st_shndx;
    uint64_t st_value, st_size;
} Elf64_Sym;

typedef struct {
    uint64_t r_offset, r_info;
    int64_t r_addend;
} Elf64_Rela;

#if defined(__APPLE__)
static int *al_errno_loc(void) { return __error(); }
#else
static int *al_errno_loc(void) { return &errno; }
#endif

static uint64_t now_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}

typedef uint64_t (*bench_fn_t)(int32_t);

int main(int argc, char **argv) {
    if (argc < 2) return 2;
    FILE *f = fopen(argv[1], "rb");
    if (!f) { perror("fopen"); return 2; }
    fseek(f, 0, SEEK_END);
    size_t fsz = (size_t)ftell(f);
    fseek(f, 0, SEEK_SET);
    uint8_t *file = malloc(fsz);
    if (!file || fread(file, 1, fsz, f) != fsz) return 2;
    fclose(f);

    const Elf64_Ehdr *eh = (const Elf64_Ehdr *)file;
    const Elf64_Shdr *sh = (const Elf64_Shdr *)(file + eh->e_shoff);
    size_t total = 65536;
    for (int i = 0; i < eh->e_shnum; i++) {
        if (sh[i].sh_flags & 2) total += sh[i].sh_size + 64;
    }
    uint8_t *mem = mmap(NULL, total, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANON, -1, 0);
    if (mem == MAP_FAILED) { perror("mmap"); return 2; }
    uint8_t **sec_addr = calloc(eh->e_shnum, sizeof(uint8_t *));
    size_t off = 0;
    struct { const char *name; void *fn; uint8_t *stub; } ext[] = {
        {"memset", (void*)memset, NULL},
        {"memcpy", (void*)memcpy, NULL},
        {"memmove", (void*)memmove, NULL},
        {"write", (void*)write, NULL},
        {"clock_gettime", (void*)clock_gettime, NULL},
        {"__errno_location", (void*)al_errno_loc, NULL},
    };
    int n_ext = (int)(sizeof(ext) / sizeof(ext[0]));
    for (int i = 0; i < n_ext; i++) {
        ext[i].stub = mem + off;
        mem[off + 0] = 0x48; mem[off + 1] = 0xB8;
        uint64_t addr = (uint64_t)(uintptr_t)ext[i].fn;
        memcpy(mem + off + 2, &addr, 8);
        mem[off + 10] = 0xFF; mem[off + 11] = 0xE0;
        off += 16;
    }
    for (int i = 0; i < eh->e_shnum; i++) {
        if (!(sh[i].sh_flags & 2)) continue;
        size_t al = sh[i].sh_addralign > 16 ? sh[i].sh_addralign : 16;
        off = (off + al - 1) & ~(al - 1);
        sec_addr[i] = mem + off;
        if (sh[i].sh_type != 8 && sh[i].sh_size > 0) memcpy(sec_addr[i], file + sh[i].sh_offset, sh[i].sh_size);
        off += sh[i].sh_size;
    }
    const Elf64_Sym *syms = NULL;
    const char *strtab = NULL;
    size_t nsyms = 0;
    for (int i = 0; i < eh->e_shnum; i++) {
        if (sh[i].sh_type == 2) {
            syms = (const Elf64_Sym *)(file + sh[i].sh_offset);
            nsyms = sh[i].sh_size / sizeof(Elf64_Sym);
            strtab = (const char *)(file + sh[sh[i].sh_link].sh_offset);
            break;
        }
    }
    for (int i = 0; i < eh->e_shnum; i++) {
        if (sh[i].sh_type != 4) continue;
        uint8_t *target_sec = sec_addr[sh[i].sh_info];
        if (!target_sec) continue;
        const Elf64_Rela *rels = (const Elf64_Rela *)(file + sh[i].sh_offset);
        size_t nrel = sh[i].sh_size / sizeof(Elf64_Rela);
        for (size_t r = 0; r < nrel; r++) {
            uint32_t sym_idx = (uint32_t)(rels[r].r_info >> 32);
            uint32_t rtype = (uint32_t)(rels[r].r_info & 0xFFFFFFFFU);
            const Elf64_Sym *s = &syms[sym_idx];
            uint64_t S = 0;
            if (s->st_shndx == 0) {
                const char *nm = strtab + s->st_name;
                for (int k = 0; k < n_ext; k++) if (strcmp(nm, ext[k].name) == 0) { S = (uint64_t)(uintptr_t)ext[k].stub; break; }
                if (!S) { fprintf(stderr, "unresolved extern: %s\n", nm); return 3; }
            } else if (s->st_shndx < eh->e_shnum && sec_addr[s->st_shndx]) {
                S = (uint64_t)(uintptr_t)(sec_addr[s->st_shndx] + s->st_value);
            }
            uint8_t *P_ptr = target_sec + rels[r].r_offset;
            uint64_t P = (uint64_t)(uintptr_t)P_ptr;
            int64_t A = rels[r].r_addend;
            if (rtype == 2 || rtype == 4) {
                int32_t val = (int32_t)((int64_t)S + A - (int64_t)P);
                memcpy(P_ptr, &val, 4);
            } else if (rtype == 1) {
                uint64_t val = (uint64_t)((int64_t)S + A);
                memcpy(P_ptr, &val, 8);
            } else if (rtype == 10 || rtype == 11) {
                uint32_t val = (uint32_t)((int64_t)S + A);
                memcpy(P_ptr, &val, 4);
            } else {
                fprintf(stderr, "unsupported reloc %u\n", rtype); return 4;
            }
        }
    }
    struct { const char *label; const char *sym; int32_t iters; } cases[] = {
        {"JSON_SIMD", "benchJsonSimd", 5000},
        {"CHACHA20", "benchChaCha20", 1000},
        {"SHA512", "benchSha512", 500},
        {"UTF8", "benchUtf8", 5000},
        {"DOT_F32", "benchDotF32", 50000},
        {"BSEARCH", "benchBsearch", 10},
        {"SUM_COMPUTE", "benchSumCompute", 50},
    };
    for (int c = 0; c < 7; c++) {
        bench_fn_t fn = NULL;
        for (size_t i = 0; i < nsyms; i++) {
            if (syms[i].st_shndx > 0 && syms[i].st_shndx < eh->e_shnum && sec_addr[syms[i].st_shndx] &&
                strcmp(strtab + syms[i].st_name, cases[c].sym) == 0) {
                fn = (bench_fn_t)(uintptr_t)(sec_addr[syms[i].st_shndx] + syms[i].st_value);
                break;
            }
        }
        if (!fn) { fprintf(stderr, "missing %s\n", cases[c].sym); return 5; }
        uint64_t t0 = now_ns();
        uint64_t cs = fn(cases[c].iters);
        uint64_t t1 = now_ns();
        printf("%s %llu %llu\n", cases[c].label, (unsigned long long)(t1 - t0), (unsigned long long)cs);
    }
    return 0;
}
