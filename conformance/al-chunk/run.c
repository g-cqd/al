#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <stdint.h>
extern uint64_t al_chunk_decode(const uint8_t*, uint64_t, uint64_t, uint8_t*, uint64_t, uint8_t*, uint64_t);
#include <time.h>
extern uint64_t al_chunk_bench(const uint8_t*, uint64_t, uint64_t, uint64_t, uint8_t*, uint64_t);
static int hv(int c){ return c<='9'?c-'0':(c|32)-'a'+10; }
int main(int argc, char **argv) {
    if (argc == 3 && !strcmp(argv[1], "-b")) {
        char *line = NULL; size_t cap = 0; getline(&line, &cap, stdin); size_t L = strlen(line), n = 0; uint8_t *buf = malloc(L / 2 + 8), *dst = malloc(1 << 20);
        for (size_t i = 0; i + 1 < L && line[i] != '\n'; i += 2) buf[n++] = hv(line[i]) * 16 + hv(line[i+1]);
        long iters = atol(argv[2]);
        for (int r = 0; r < 9; r++) { struct timespec a, b; clock_gettime(CLOCK_MONOTONIC, &a); volatile uint64_t s = al_chunk_bench(buf, n, n, iters, dst, 1 << 20); (void)s;
            clock_gettime(CLOCK_MONOTONIC, &b); printf("%lld\n", (long long)((b.tv_sec - a.tv_sec) * 1000000000LL + (b.tv_nsec - a.tv_nsec))); }
        return 0;
    }
    char *line = NULL; size_t cap = 0; ssize_t len; uint8_t *out = malloc(4 << 20), *dst = malloc(1 << 20);
    while ((len = getline(&line, &cap, stdin)) > 0) {
        size_t n = 0; uint8_t *buf = malloc(len / 2 + 8);
        for (ssize_t i = 0; i + 1 < len && line[i] != '\n'; i += 2) buf[n++] = hv(line[i]) * 16 + hv(line[i+1]);
        uint64_t ol = al_chunk_decode(buf, n, n, dst, 1 << 20, out, 4 << 20);
        fwrite(out, 1, ol, stdout); free(buf);
    }
    return 0;
}
