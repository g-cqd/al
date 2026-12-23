#include <inttypes.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>

static inline uint64_t now_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}

static inline uint64_t splitmix64(uint64_t *state) {
    *state += 0x9E3779B97F4A7C15ULL;
    uint64_t z = *state;
    z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ULL;
    z = (z ^ (z >> 27)) * 0x94D049BB133111EBULL;
    return z ^ (z >> 31);
}

typedef struct {
    uint64_t token_id;
    uint64_t acc;
} CapLedger;

static inline void cap_step(CapLedger *c, uint64_t delta) {
    c->acc = (c->acc * 6364136223846793005ULL) + delta + c->token_id;
}

static inline uint64_t cap_close(CapLedger c) {
    return c.acc ^ c.token_id;
}

__attribute__((noinline))
static uint64_t bench_bsearch_clamp(const uint64_t *ts, size_t n, const uint64_t *queries, size_t qn, uint64_t salt) {
    if (n == 0) return 0;
    uint64_t acc = salt;
    for (size_t q = 0; q < qn; q++) {
        uint64_t target = queries[q];
        size_t lo = 0, hi = n;
        while (lo < hi) {
            size_t mid = lo + ((hi - lo) >> 1);
            if (ts[mid] < target) lo = mid + 1;
            else hi = mid;
        }
        size_t idx = (lo < n) ? lo : (n - 1);
        acc = (acc * 1315423911ULL) ^ (ts[idx] - target);
    }
    return acc;
}

__attribute__((noinline))
static uint64_t bench_barrett_div9(uint32_t iters, uint64_t salt) {
    uint64_t acc = salt;
    uint32_t x = (uint32_t)salt & 63U;
    for (uint32_t i = 0; i < iters; i++) {
        uint32_t q = x / 9U;
        acc = (acc * 31ULL) + (uint64_t)q;
        x += 7U;
        if (x > 80U) x -= 81U;
    }
    return acc;
}

__attribute__((noinline))
static uint64_t bench_sliding_win4(const uint8_t *buf, size_t n, uint64_t salt) {
    if (n < 4) return salt;
    size_t lim = n - 3;
    uint64_t acc = salt;
    for (size_t i = 0; i < lim; i++) {
        uint64_t w = (uint64_t)buf[i]
            | ((uint64_t)buf[i + 1] << 8)
            | ((uint64_t)buf[i + 2] << 16)
            | ((uint64_t)buf[i + 3] << 24);
        acc = (acc * 1099511628211ULL) ^ w;
    }
    return acc;
}

__attribute__((noinline))
static uint64_t bench_linear_cap(uint32_t iters, uint64_t salt) {
    CapLedger cap = { 0xA1CA900001ULL, salt };
    for (uint32_t i = 0; i < iters; i++) {
        cap_step(&cap, (uint64_t)i);
    }
    return cap_close(cap);
}

static bool replay_diff_path(
    size_t num_nodes, size_t edge_count,
    const uint32_t *src, const uint32_t *dst, const int64_t *wt,
    const uint32_t *wit, size_t path_len,
    uint32_t from_node, uint32_t to_node, int64_t bound
) {
    uint32_t cur = from_node;
    int64_t total = 0;
    for (size_t i = 0; i < path_len; i++) {
        size_t e = wit[i];
        if (e >= edge_count) return false;
        if (src[e] != cur || (size_t)dst[e] >= num_nodes) return false;
        int64_t w = wt[e];
        int64_t nxt = (int64_t)((uint64_t)total + (uint64_t)w);
        if ((w > 0 && nxt < total) || (w < 0 && nxt > total)) return false;
        total = nxt;
        cur = dst[e];
    }
    return cur == to_node && total <= bound;
}

__attribute__((noinline))
static uint64_t bench_diff_replay(uint32_t iters, uint64_t salt) {
    const uint32_t src[4] = {0, 1, 2, 3};
    const uint32_t dst[4] = {1, 2, 3, 4};
    int64_t wt[4] = {1, 2, -1, 5};
    const uint32_t wit[4] = {0, 1, 2, 3};
    uint64_t acc = salt;
    for (uint32_t i = 0; i < iters; i++) {
        int64_t delta = (int64_t)(i & 7U) - 3;
        wt[2] = delta;
        bool ok = replay_diff_path(5, 4, src, dst, wt, wit, 4, 0, 4, 8 + delta);
        acc = (acc * 31ULL) + (ok ? ((uint64_t)i + 1ULL) : 0ULL);
    }
    return acc;
}

__attribute__((noinline))
static int64_t q4_dot_i64(const uint8_t *blocks, const int32_t *xs, size_t num_blocks, int64_t scale_bias) {
    int64_t total = 0;
    for (size_t b = 0; b < num_blocks; b++) {
        size_t bo = b * 18;
        size_t xo = b * 32;
        int64_t scale = ((int64_t)blocks[bo] | ((int64_t)blocks[bo + 1] << 8)) - 128 + scale_bias;
        int64_t blk_sum = 0;
        for (size_t j = 0; j < 16; j++) {
            uint8_t byte = blocks[bo + 2 + j];
            int64_t lo = (int64_t)(byte & 0x0F) - 8;
            int64_t hi = (int64_t)((byte >> 4) & 0x0F) - 8;
            blk_sum += lo * (int64_t)xs[xo + j] + hi * (int64_t)xs[xo + 16 + j];
        }
        total += blk_sum * scale;
    }
    return total;
}

__attribute__((noinline))
static uint64_t bench_q4_dot(const uint8_t *blocks, const int32_t *xs, size_t num_blocks, uint32_t reps, uint64_t salt) {
    uint64_t acc = salt;
    for (uint32_t r = 0; r < reps; r++) {
        int64_t bias = (int64_t)((uint64_t)r ^ (salt & 7ULL));
        int64_t d = q4_dot_i64(blocks, xs, num_blocks, bias);
        acc = (acc * 131ULL) ^ (uint64_t)d;
    }
    return acc;
}

static uint64_t median7(uint64_t s[7]) {
    for (int i = 1; i < 7; i++) {
        uint64_t key = s[i];
        int j = i;
        while (j > 0 && s[j - 1] > key) {
            s[j] = s[j - 1];
            j--;
        }
        s[j] = key;
    }
    return s[3];
}

int main(void) {
    const size_t ts_count = 262144;
    const size_t q_count = 2000000;
    const size_t win_bytes = 16777216;
    const size_t q4_blocks = 2048;

    uint64_t *ts = malloc(ts_count * sizeof(uint64_t));
    uint64_t *queries = malloc(q_count * sizeof(uint64_t));
    uint8_t *win_buf = malloc(win_bytes);
    uint8_t *blocks = malloc(q4_blocks * 18);
    int32_t *xs = malloc(q4_blocks * 32 * sizeof(int32_t));

    uint64_t st = 0x123456789ABCDEF0ULL;
    uint64_t prev = 1700000000000ULL;
    ts[0] = prev;
    for (size_t i = 1; i < ts_count; i++) {
        prev += 10ULL + (splitmix64(&st) & 127ULL);
        ts[i] = prev;
    }
    uint64_t min_t = ts[0];
    uint64_t span_t = (ts[ts_count - 1] - min_t) + 1ULL;
    for (size_t q = 0; q < q_count; q++) {
        queries[q] = min_t + (splitmix64(&st) % span_t);
    }
    for (size_t i = 0; i < win_bytes; i++) win_buf[i] = (uint8_t)((i * 37ULL + 13ULL) & 0xFFULL);
    for (size_t i = 0; i < q4_blocks * 18; i++) blocks[i] = (uint8_t)((i * 29ULL + 7ULL) & 0xFFULL);
    for (size_t i = 0; i < q4_blocks * 32; i++) xs[i] = (int32_t)(i & 31ULL) - 16;

    uint64_t s[7];
    volatile uint64_t sink = 0;

    uint64_t c1 = bench_bsearch_clamp(ts, ts_count, queries, q_count, 99ULL);
    for (int r = 0; r < 7; r++) {
        uint64_t t0 = now_ns();
        uint64_t v = bench_bsearch_clamp(ts, ts_count, queries, q_count, (uint64_t)r);
        s[r] = now_ns() - t0;
        c1 ^= v; sink ^= v;
    }
    printf("BSEARCH_NS=%" PRIu64 " BSEARCH_CHK=%" PRIu64 "\n", median7(s), c1);

    uint64_t c2 = bench_barrett_div9(20000000U, 99ULL);
    for (int r = 0; r < 7; r++) {
        uint64_t t0 = now_ns();
        uint64_t v = bench_barrett_div9(20000000U, (uint64_t)r);
        s[r] = now_ns() - t0;
        c2 ^= v; sink ^= v;
    }
    printf("BARRETT_NS=%" PRIu64 " BARRETT_CHK=%" PRIu64 "\n", median7(s), c2);

    uint64_t c3 = bench_sliding_win4(win_buf, win_bytes, 99ULL);
    for (int r = 0; r < 7; r++) {
        uint64_t t0 = now_ns();
        uint64_t v = bench_sliding_win4(win_buf, win_bytes, (uint64_t)r);
        s[r] = now_ns() - t0;
        c3 ^= v; sink ^= v;
    }
    printf("WIN4_NS=%" PRIu64 " WIN4_CHK=%" PRIu64 "\n", median7(s), c3);

    uint64_t c4 = bench_linear_cap(10000000U, 99ULL);
    for (int r = 0; r < 7; r++) {
        uint64_t t0 = now_ns();
        uint64_t v = bench_linear_cap(10000000U, (uint64_t)r);
        s[r] = now_ns() - t0;
        c4 ^= v; sink ^= v;
    }
    printf("LINCAP_NS=%" PRIu64 " LINCAP_CHK=%" PRIu64 "\n", median7(s), c4);

    uint64_t c5 = bench_diff_replay(100000U, 99ULL);
    for (int r = 0; r < 7; r++) {
        uint64_t t0 = now_ns();
        uint64_t v = bench_diff_replay(100000U, (uint64_t)r);
        s[r] = now_ns() - t0;
        c5 ^= v; sink ^= v;
    }
    printf("REPLAY_NS=%" PRIu64 " REPLAY_CHK=%" PRIu64 "\n", median7(s), c5);

    uint64_t c6 = bench_q4_dot(blocks, xs, q4_blocks, 100U, 99ULL);
    for (int r = 0; r < 7; r++) {
        uint64_t t0 = now_ns();
        uint64_t v = bench_q4_dot(blocks, xs, q4_blocks, 100U, (uint64_t)r);
        s[r] = now_ns() - t0;
        c6 ^= v; sink ^= v;
    }
    printf("Q4DOT_NS=%" PRIu64 " Q4DOT_CHK=%" PRIu64 "\n", median7(s), c6);

    (void)sink;
    free(ts); free(queries); free(win_buf); free(blocks); free(xs);
    return 0;
}
