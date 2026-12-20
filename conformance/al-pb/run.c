// modes:  runner -i   stdin: hex message per line  -> index dump per line ("=" terminated)
//         runner -e   stdin: "kind number value [payloadhex]" lines, blank line = end of message -> hex per message
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
extern uint64_t al_pb_index(const uint8_t*, uint64_t, uint64_t, uint64_t*, uint64_t, uint32_t*, uint64_t, uint8_t*, uint64_t);
extern uint64_t al_pb_encode_one(uint8_t*, uint64_t, uint64_t, uint32_t, uint32_t, uint64_t, const uint8_t*, uint64_t, uint64_t);
#include <time.h>
extern uint64_t al_pb_bench(const uint8_t*, uint64_t, uint64_t, uint64_t, uint64_t*, uint64_t, uint32_t*, uint64_t);
extern uint64_t al_pb_field(const uint8_t*, uint64_t, uint64_t, uint32_t, uint32_t, uint64_t*, uint64_t, uint32_t*, uint64_t, uint64_t*, uint64_t, uint8_t*, uint64_t);
static int hv(int c){ return c<='9'?c-'0':(c|32)-'a'+10; }
int main(int argc, char **argv) {
    char *line = NULL; size_t cap = 0; ssize_t len;
    if (argc == 2 && !strcmp(argv[1], "-f")) {   // stdin: "msghex number mode"
        uint8_t *out = malloc(1 << 22); uint64_t *entries = malloc(8 * 4 * 200000), *values = malloc(8 * 1000000); uint32_t *stack = malloc(4 * 128);
        while ((len = getline(&line, &cap, stdin)) > 0) {
            char *sp = strchr(line, ' '); *sp = 0; unsigned num, mode; sscanf(sp + 1, "%u %u", &num, &mode);
            size_t L = strlen(line), n = 0; uint8_t *buf = malloc(L / 2 + 8);
            for (size_t i = 0; i + 1 < L; i += 2) buf[n++] = hv(line[i]) * 16 + hv(line[i+1]);
            uint64_t ol = al_pb_field(buf, n, n, num, mode, entries, 4 * 200000, stack, 128, values, 1000000, out, 1 << 22);
            fwrite(out, 1, ol, stdout); putchar('\n'); free(buf);
        }
        return 0;
    }
    if (argc == 3 && !strcmp(argv[1], "-b")) {
        getline(&line, &cap, stdin); size_t L = strlen(line), n = 0; uint8_t *buf = malloc(L / 2 + 8);
        for (size_t i = 0; i + 1 < L && line[i] != '\n'; i += 2) buf[n++] = hv(line[i]) * 16 + hv(line[i+1]);
        uint64_t *entries = malloc(8 * 4 * 200000); uint32_t *stack = malloc(4 * 128); long iters = atol(argv[2]);
        for (int r = 0; r < 9; r++) { struct timespec a, b; clock_gettime(CLOCK_MONOTONIC, &a);
            volatile uint64_t s = al_pb_bench(buf, n, n, iters, entries, 4 * 200000, stack, 128); (void)s; clock_gettime(CLOCK_MONOTONIC, &b);
            printf("%lld\n", (long long)((b.tv_sec - a.tv_sec) * 1000000000LL + (b.tv_nsec - a.tv_nsec))); }
        return 0;
    }
    if (argc > 1 && !strcmp(argv[1], "-e")) {
        uint8_t *out = malloc(1 << 20); uint64_t pos = 0; int any = 0;
        while ((len = getline(&line, &cap, stdin)) >= 0) {
            if (len <= 1) { for (uint64_t i = 0; i < pos; i++) printf("%02x", out[i]); putchar('\n'); pos = 0; any = 0; continue; }
            unsigned kind, number; unsigned long long value = 0; char hex[200000] = {0};
            int n = sscanf(line, "%u %u %llu %199999s", &kind, &number, &value, hex);
            uint8_t pl[100000]; size_t pn = 0;
            if (n >= 4) for (size_t i = 0; hex[i] && hex[i+1]; i += 2) pl[pn++] = hv(hex[i]) * 16 + hv(hex[i+1]);
            pos = al_pb_encode_one(out, 1 << 20, pos, kind, number, value, pl, pn, pn); any = 1;
        }
        (void)any; return 0;
    }
    uint8_t *out = malloc(64 << 20); uint64_t *entries = malloc(8 * 4 * 200000); uint32_t *stack = malloc(4 * 128);
    while ((len = getline(&line, &cap, stdin)) > 0) {
        size_t n = 0; uint8_t *buf = malloc(len / 2 + 8);
        for (ssize_t i = 0; i + 1 < len && line[i] != '\n'; i += 2) buf[n++] = hv(line[i]) * 16 + hv(line[i+1]);
        uint64_t ol = al_pb_index(buf, n, n, entries, 4 * 200000, stack, 128, out, 64 << 20);
        fwrite(out, 1, ol, stdout); fputs("=\n", stdout); free(buf);
    }
    return 0;
}
