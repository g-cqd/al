#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <libgen.h>
#include <time.h>
extern uint64_t al_json_parse(const uint8_t*, uint64_t, uint64_t, uint64_t*, uint64_t, uint32_t*, uint64_t, uint64_t);
extern uint64_t al_json_dump(const uint8_t*, uint64_t, const uint64_t*, uint64_t, uint64_t, uint8_t*, uint64_t, uint8_t*, uint64_t, uint64_t*, uint64_t);
// usage: runner [-d] files...   (-d: also print the canonical dump of valid documents as a 3rd column)
extern uint64_t al_json_query(const uint8_t*, uint64_t, uint64_t, const uint8_t*, uint64_t, uint64_t, uint64_t*, uint64_t, uint32_t*, uint64_t, uint8_t*, uint64_t, uint8_t*, uint64_t);
extern uint64_t al_utf8_bench(const uint8_t*, uint64_t, uint64_t, uint64_t);
int main(int argc, char **argv) {
    if (argc == 2 && !strcmp(argv[1], "-q")) {   // stdin: "dochex<TAB>pointerhex"
        char *line = NULL; size_t cap = 0; ssize_t len; uint8_t *out = malloc(1 << 22), *scratch = malloc(1 << 20);
        while ((len = getline(&line, &cap, stdin)) > 0) {
            char *tab = strchr(line, '\t'); *tab = 0; size_t dl = strlen(line) / 2, pl = 0; char *ph = tab + 1; size_t phl = strcspn(ph, "\n");
            uint8_t *d = malloc(dl + 2), *p = malloc(phl / 2 + 2); pl = phl / 2;
            for (size_t i = 0; i < dl; i++) d[i] = (line[2*i] <= '9' ? line[2*i]-'0' : (line[2*i]|32)-'a'+10) * 16 + (line[2*i+1] <= '9' ? line[2*i+1]-'0' : (line[2*i+1]|32)-'a'+10);
            for (size_t i = 0; i < pl; i++) p[i] = (ph[2*i] <= '9' ? ph[2*i]-'0' : (ph[2*i]|32)-'a'+10) * 16 + (ph[2*i+1] <= '9' ? ph[2*i+1]-'0' : (ph[2*i+1]|32)-'a'+10);
            uint64_t *tape = malloc((dl + 2) * 8); uint32_t *stack = malloc(1024 * 8);
            uint64_t ol = al_json_query(d, dl + 1, dl, p, pl + 1, pl, tape, dl + 2, stack, 1024, scratch, 1 << 20, out, 1 << 22);
            fwrite(out, 1, ol, stdout); putchar('\n'); free(d); free(p); free(tape); free(stack);
        }
        return 0;
    }
    if (argc == 4 && !strcmp(argv[1], "-u")) {
        int iters = atoi(argv[2]); FILE *f = fopen(argv[3], "rb"); fseek(f, 0, SEEK_END); long n = ftell(f); fseek(f, 0, SEEK_SET);
        uint8_t *b = malloc(n + 1); fread(b, 1, n, f); fclose(f);
        for (int k = 0; k < 7; k++) { struct timespec t0, t1; clock_gettime(CLOCK_MONOTONIC, &t0); volatile uint64_t s = al_utf8_bench(b, n + 1, n, iters); (void)s; clock_gettime(CLOCK_MONOTONIC, &t1);
            printf("%.0f MB/s\n", (double)n * iters / 1e6 / ((t1.tv_sec - t0.tv_sec) + (t1.tv_nsec - t0.tv_nsec) / 1e9)); }
        return 0;
    }
    uint64_t depth = 512; int dump = 0, a = 1;
    if (argc == 4 && !strcmp(argv[1], "-b")) {  // -b N file: print parse nanoseconds per iteration
        int iters = atoi(argv[2]); FILE *f = fopen(argv[3], "rb"); fseek(f, 0, SEEK_END); long n = ftell(f); fseek(f, 0, SEEK_SET);
        uint8_t *b = malloc(n + 1); fread(b, 1, n, f); fclose(f);
        for (int k = 0; k < iters; k++) {
            uint64_t *tape = malloc((n + 2) * 8); uint32_t *stack = malloc(depth * 2 * 4); struct timespec t0, t1;
            clock_gettime(CLOCK_MONOTONIC, &t0);
            uint64_t r = al_json_parse(b, n + 1, n, tape, n + 2, stack, depth * 2, depth);
            clock_gettime(CLOCK_MONOTONIC, &t1);
            if ((r >> 32) != 0) { fprintf(stderr, "parse failed\n"); return 4; }
            printf("%lld\n", (long long)(t1.tv_sec - t0.tv_sec) * 1000000000LL + (t1.tv_nsec - t0.tv_nsec));
            free(tape); free(stack);
        }
        return 0;
    }
    if (argc > 1 && !strcmp(argv[1], "-d")) { dump = 1; a = 2; }
    for (int i = a; i < argc; i++) {
        FILE *f = fopen(argv[i], "rb"); if (!f) { printf("%s\terr-open\n", argv[i]); continue; }
        fseek(f, 0, SEEK_END); long n = ftell(f); fseek(f, 0, SEEK_SET);
        uint8_t *b = malloc(n + 1); if (n && fread(b, 1, n, f) != (size_t)n) { return 3; } fclose(f);
        uint64_t *tape = malloc((n + 2) * 8); uint32_t *stack = malloc(depth * 2 * 4);
        uint64_t r = al_json_parse(b, n + 1, n, tape, n + 2, stack, depth * 2, depth);
        char *p = strdup(argv[i]);
        if ((r >> 32) != 0) { printf("%s\terr\n", basename(p)); }
        else if (!dump) { printf("%s\tok\n", basename(p)); }
        else {
            uint64_t cnt = r & 0xFFFFFFFF; size_t ocap = (size_t)n * 6 + 64;
            uint8_t *out = calloc(ocap, 1), *tmp = calloc(n + 16, 1); uint64_t *st = malloc((depth + 2) * 8);
            uint64_t len = al_json_dump(b, n + 1, tape, cnt + 1, cnt, out, ocap, tmp, n + 16, st, depth + 2);
            printf("%s\tok\t", basename(p)); fwrite(out, 1, len, stdout); printf("\n");
            free(out); free(tmp); free(st);
        }
        free(p); free(b); free(tape); free(stack);
    }
    return 0;
}
