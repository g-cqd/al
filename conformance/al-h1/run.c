// stdin: one hex-encoded raw request per line; stdout: al dump per line
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <time.h>
extern uint64_t al_h1_bench(const uint8_t*, uint64_t, uint64_t, uint64_t);
extern uint64_t al_h1_parse(const uint8_t*, uint64_t, uint64_t, uint8_t*, uint64_t);
static int hv(int c){ return c<='9'?c-'0':(c|32)-'a'+10; }
static void bench(const char *hexline, long iters) {
    size_t len = strlen(hexline); uint8_t *buf = malloc(len / 2 + 8); size_t n = 0;
    for (size_t i = 0; i + 1 < len && hexline[i] != '\n'; i += 2) buf[n++] = hv(hexline[i]) * 16 + hv(hexline[i+1]);
    for (int r = 0; r < 9; r++) {
        struct timespec a, b; clock_gettime(CLOCK_MONOTONIC, &a);
        volatile uint64_t sink = al_h1_bench(buf, n, n, iters);
        clock_gettime(CLOCK_MONOTONIC, &b); (void)sink;
        printf("%lld\n", (long long)((b.tv_sec - a.tv_sec) * 1000000000LL + (b.tv_nsec - a.tv_nsec)));
    }
}
int main(int argc, char **argv) {
    if (argc == 3 && !strcmp(argv[1], "-b")) { char *line = NULL; size_t cap = 0; getline(&line, &cap, stdin); bench(line, atol(argv[2])); return 0; }
    char *line = NULL; size_t cap = 0; ssize_t len; uint8_t *out = malloc(1 << 20);
    while ((len = getline(&line, &cap, stdin)) > 0) {
        size_t n = 0; uint8_t *buf = malloc(len / 2 + 8);
        for (ssize_t i = 0; i + 1 < len && line[i] != '\n'; i += 2) buf[n++] = hv(line[i]) * 16 + hv(line[i+1]);
        uint64_t ol = al_h1_parse(buf, n, n, out, 1 << 20);
        fwrite(out, 1, ol, stdout); free(buf);
    }
    return 0;
}
