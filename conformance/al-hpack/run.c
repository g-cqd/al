// usage: runner TABLE_SIZE  (stdin: lines of space-separated hex blocks = one connection per line) -> per-line decode dump, "=" terminated
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <time.h>
extern uint64_t al_hpack_bench(const uint8_t*, uint64_t, uint64_t, uint64_t);
extern uint64_t al_hpack_decode(const uint8_t*, uint64_t, uint64_t, uint32_t, uint8_t*, uint64_t);
static int hv(int c){ return c<='9'?c-'0':(c|32)-'a'+10; }
int main(int argc, char **argv) {
    if (argc == 3 && !strcmp(argv[1], "-b")) {
        char *line = NULL; size_t cap = 0; getline(&line, &cap, stdin); size_t len = strlen(line), n = 0; uint8_t *buf = malloc(len / 2 + 8);
        for (size_t i = 0; i + 1 < len && line[i] != '\n'; i += 2) buf[n++] = hv(line[i]) * 16 + hv(line[i+1]);
        long iters = atol(argv[2]);
        for (int r = 0; r < 9; r++) { struct timespec a, b; clock_gettime(CLOCK_MONOTONIC, &a); volatile uint64_t s = al_hpack_bench(buf, n, n, iters); (void)s;
            clock_gettime(CLOCK_MONOTONIC, &b); printf("%lld\n", (long long)((b.tv_sec - a.tv_sec) * 1000000000LL + (b.tv_nsec - a.tv_nsec))); }
        return 0;
    }
    uint32_t table = argc > 1 ? (uint32_t)atoi(argv[1]) : 4096;
    char *line = NULL; size_t cap = 0; ssize_t len;
    uint8_t *out = malloc(8 << 20);
    while ((len = getline(&line, &cap, stdin)) > 0) {
        uint8_t *buf = malloc(len + 16); size_t n = 0; char *p = line;
        while (*p && *p != '\n') {
            char *q = p; while (*q && *q != ' ' && *q != '\n') q++;
            size_t hl = q - p; size_t bl = hl / 2; buf[n++] = bl & 255; buf[n++] = (bl >> 8) & 255; buf[n++] = (bl >> 16) & 255; buf[n++] = 0;
            for (size_t i = 0; i < bl; i++) buf[n++] = hv(p[2*i]) * 16 + hv(p[2*i+1]);
            p = q; while (*p == ' ') p++;
        }
        uint64_t ol = al_hpack_decode(buf, n, n, table, out, 8 << 20);
        fwrite(out, 1, ol, stdout); fputs("=\n", stdout); free(buf);
    }
    return 0;
}
