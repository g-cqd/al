// usage: enc  (stdin: lines "namehex:valuehex;namehex:valuehex;..." ; stdout: one hex block per line)
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
extern uint64_t al_hpack_encode(const uint8_t*, uint64_t, uint64_t, uint8_t*, uint64_t);
static int hv(int c){ return c<='9'?c-'0':(c|32)-'a'+10; }
int main(void) {
    char *line = NULL; size_t cap = 0; ssize_t len; uint8_t *out = malloc(1 << 20);
    while ((len = getline(&line, &cap, stdin)) > 0) {
        uint8_t *buf = malloc(len + 16); size_t n = 0; char *p = line;
        while (*p && *p != '\n') {
            char *c = strchr(p, ':'); char *e = c; while (*e && *e != ';' && *e != '\n') e++;
            size_t nl = (c - p) / 2, vl = (e - c - 1) / 2;
            buf[n++] = nl & 255; buf[n++] = nl >> 8; for (size_t i = 0; i < nl; i++) buf[n++] = hv(p[2*i]) * 16 + hv(p[2*i+1]);
            buf[n++] = vl & 255; buf[n++] = vl >> 8; for (size_t i = 0; i < vl; i++) buf[n++] = hv(c[1+2*i]) * 16 + hv(c[2+2*i]);
            p = e; if (*p == ';') p++;
        }
        uint64_t ol = al_hpack_encode(buf, n, n, out, 1 << 20);
        if (ol == 0 && n) puts("ENCFAIL"); else { for (uint64_t i = 0; i < ol; i++) printf("%02x", out[i]); putchar('\n'); }
        free(buf);
    }
    return 0;
}
