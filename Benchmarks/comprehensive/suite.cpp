#include <array>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <span>
#include <vector>

static constexpr size_t LOG_BYTES    = 33554432UL;
static constexpr size_t JSON_BYTES   = 16777216UL;
static constexpr size_t TS_COUNT     = 262144UL;
static constexpr size_t QUERY_COUNT  = 2000000UL;
static constexpr size_t PROTO_COUNT  = 500000UL;
static constexpr size_t SORT_COUNT   = 500000UL;
static constexpr size_t MAT_N        = 160UL;
static constexpr size_t MAT_REPS     = 8UL;
static constexpr size_t CHACHA_BYTES = 16777216UL;

static inline uint64_t now_ns() {
    return static_cast<uint64_t>(
        std::chrono::duration_cast<std::chrono::nanoseconds>(
            std::chrono::steady_clock::now().time_since_epoch()).count());
}

static inline uint64_t splitmix64(uint64_t &state) {
    state += 0x9E3779B97F4A7C15ULL;
    uint64_t z = state;
    z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ULL;
    z = (z ^ (z >> 27)) * 0x94D049BB133111EBULL;
    return z ^ (z >> 31);
}

static inline uint32_t rotl32(uint32_t x, uint32_t n) { return (x << n) | (x >> (32U - n)); }

[[gnu::noinline]] static uint64_t scan_logs(std::span<const uint8_t> buf, uint64_t salt) {
    uint64_t lines = 0, err5xx = 0, acc = salt;
    const size_t n = buf.size();
    for (size_t i = 0; i < n; ++i) {
        uint8_t b = buf[i];
        if (b == 10) {
            lines++; acc += i;
        } else if (b == 53 && i > 0 && i + 2 < n && buf[i - 1] == 32) {
            uint8_t d1 = buf[i + 1], d2 = buf[i + 2];
            if (d1 >= 48 && d1 <= 57 && d2 >= 48 && d2 <= 57) {
                err5xx++; acc ^= i;
            }
        }
    }
    return (lines << 32) ^ (err5xx << 16) ^ (acc & 0xFFFFFFFFULL);
}

[[gnu::noinline]] static uint64_t scan_json(std::span<const uint8_t> buf, uint64_t salt) {
    bool in_str = false, esc = false;
    uint64_t structural = 0, strings = 0, pos_hash = salt;
    for (size_t i = 0; i < buf.size(); ++i) {
        uint8_t b = buf[i];
        if (in_str) {
            if (esc) esc = false;
            else if (b == 92) esc = true;
            else if (b == 34) { in_str = false; strings++; }
        } else if (b == 34) {
            in_str = true;
        } else if (b == 123 || b == 125 || b == 91 || b == 93 || b == 58 || b == 44) {
            structural++;
            pos_hash = (pos_hash * 31ULL) + i + b;
        }
    }
    return (structural << 32) ^ (strings << 16) ^ (pos_hash & 0xFFFFFFFFULL);
}

[[gnu::noinline]] static uint64_t fnv1a64(std::span<const uint8_t> buf, uint64_t salt) {
    uint64_t h = 0xCBF29CE484222325ULL ^ salt;
    for (uint8_t b : buf) h = (h ^ b) * 0x00000100000001B3ULL;
    return h;
}

[[gnu::noinline]] static uint64_t query_timestamps(std::span<const uint64_t> ts, std::span<const uint64_t> queries, uint64_t salt) {
    uint64_t acc = salt;
    const size_t n = ts.size();
    for (uint64_t target : queries) {
        size_t lo = 0, hi = n;
        while (lo < hi) {
            size_t mid = lo + ((hi - lo) >> 1);
            if (ts[mid] < target) lo = mid + 1;
            else hi = mid;
        }
        acc = (acc * 131ULL) + lo + (lo < n ? ts[lo] : 0ULL);
    }
    return acc;
}

static inline size_t put_varint(std::span<uint8_t> buf, size_t pos, uint64_t v) {
    for (int i = 0; i < 10; ++i) {
        if (v < 0x80ULL) { if (pos < buf.size()) buf[pos++] = static_cast<uint8_t>(v); break; }
        if (pos < buf.size()) buf[pos++] = static_cast<uint8_t>((v & 0x7FULL) | 0x80ULL);
        v >>= 7;
    }
    return pos;
}

static inline size_t read_varint(std::span<const uint8_t> buf, size_t pos, size_t end, uint64_t &out_val) {
    uint64_t v = 0, sh = 0;
    for (int i = 0; i < 10 && pos < end; ++i) {
        uint8_t b = buf[pos++];
        v |= static_cast<uint64_t>(b & 0x7FU) << sh;
        if ((b & 0x80U) == 0) break;
        sh += 7;
    }
    out_val = v;
    return pos;
}

[[gnu::noinline]] static uint64_t bench_proto_wire(std::span<uint8_t> wire, size_t count) {
    size_t p = 0;
    uint64_t seed = 0x517CC1B727220A95ULL;
    for (size_t i = 0; i < count; ++i) {
        uint64_t id = splitmix64(seed) & 0x0FFFFFFFULL;
        int64_t delta = static_cast<int64_t>(splitmix64(seed) & 0xFFFFFFFFULL) - 0x7FFFFFFFLL;
        uint64_t ts = splitmix64(seed);
        uint64_t zz = (static_cast<uint64_t>(delta) << 1) ^ static_cast<uint64_t>(delta >> 63);
        if (p < wire.size()) wire[p++] = 0x08;
        p = put_varint(wire, p, id);
        if (p < wire.size()) wire[p++] = 0x10;
        p = put_varint(wire, p, zz);
        if (p + 9 <= wire.size()) {
            wire[p++] = 0x19;
            for (int k = 0; k < 8; ++k) wire[p + static_cast<size_t>(k)] = static_cast<uint8_t>((ts >> (k * 8)) & 0xFFU);
            p += 8;
        }
    }
    size_t r = 0;
    uint64_t acc = p, val = 0;
    while (r < p) {
        uint8_t tag = wire[r++];
        if (tag == 0x08) { r = read_varint(wire, r, p, val); acc = (acc * 131ULL) + val; }
        else if (tag == 0x10) { r = read_varint(wire, r, p, val); acc ^= (val >> 1) ^ (0ULL - (val & 1ULL)); }
        else if (tag == 0x19 && r + 8 <= p) {
            uint64_t v64 = 0;
            for (int k = 0; k < 8; ++k) v64 |= static_cast<uint64_t>(wire[r + static_cast<size_t>(k)]) << (k * 8);
            r += 8; acc += v64;
        } else break;
    }
    return acc;
}

static void radix_pass(std::span<const uint64_t> src, std::span<uint64_t> dst, uint64_t shift, std::array<uint32_t, 256> &counts) {
    counts.fill(0);
    for (uint64_t v : src) counts[(v >> shift) & 0xFFU]++;
    uint32_t sum = 0;
    for (size_t b = 0; b < 256; ++b) { uint32_t c = counts[b]; counts[b] = sum; sum += c; }
    for (uint64_t v : src) dst[counts[(v >> shift) & 0xFFU]++] = v;
}

[[gnu::noinline]] static uint64_t bench_radix_sort(std::span<uint64_t> a, std::span<uint64_t> b) {
    std::array<uint32_t, 256> counts{};
    for (int pass = 0; pass < 4; ++pass) {
        uint64_t sh0 = static_cast<uint64_t>(pass * 16);
        radix_pass(a, b, sh0, counts);
        radix_pass(b, a, sh0 + 8, counts);
    }
    uint64_t acc = 0, ok = 1;
    for (size_t i = 0; i < a.size(); ++i) {
        if (i > 0 && a[i - 1] > a[i]) ok = 0;
        acc = (acc * 31ULL) ^ a[i];
    }
    return acc ^ ok;
}

[[gnu::noinline]] static uint64_t bench_matmul(std::span<const double> a, std::span<const double> b, std::span<double> c, size_t n, size_t reps) {
    uint64_t acc = 0;
    for (size_t rep = 0; rep < reps; ++rep) {
        std::fill(c.begin(), c.end(), 0.0);
        for (size_t i = 0; i < n; ++i) {
            size_t row = i * n;
            for (size_t k = 0; k < n; ++k) {
                double aik = a[row + k];
                size_t boff = k * n;
                for (size_t j = 0; j < n; ++j) c[row + j] += aik * b[boff + j];
            }
        }
        uint64_t sum = 0;
        for (double v : c) sum += static_cast<uint64_t>(v);
        acc = (acc * 131ULL) + sum + rep;
    }
    return acc;
}

static inline void qr(std::array<uint32_t, 16> &s, int a, int b, int c, int d) {
    s[a] += s[b]; s[d] = rotl32(s[d] ^ s[a], 16);
    s[c] += s[d]; s[b] = rotl32(s[b] ^ s[c], 12);
    s[a] += s[b]; s[d] = rotl32(s[d] ^ s[a], 8);
    s[c] += s[d]; s[b] = rotl32(s[b] ^ s[c], 7);
}

[[gnu::noinline]] static uint64_t bench_chacha20(std::span<uint8_t> buf) {
    std::array<uint32_t, 16> init_st{0x61707865U, 0x3320646EU, 0x79622D32U, 0x6B206574U,
        0, 0, 0, 0, 0, 0, 0, 0, 1U, 0x09000000U, 0x4A000000U, 0U};
    for (uint32_t i = 0; i < 8; ++i) init_st[4 + i] = 0x03020100U + i * 0x04040404U;
    size_t blocks = buf.size() / 64;
    for (size_t blk = 0; blk < blocks; ++blk) {
        auto st = init_st;
        st[12] = static_cast<uint32_t>(blk + 1);
        for (int r = 0; r < 10; ++r) {
            qr(st, 0, 4, 8, 12); qr(st, 1, 5, 9, 13); qr(st, 2, 6, 10, 14); qr(st, 3, 7, 11, 15);
            qr(st, 0, 5, 10, 15); qr(st, 1, 6, 11, 12); qr(st, 2, 7, 8, 13); qr(st, 3, 4, 9, 14);
        }
        size_t base = blk * 64;
        for (size_t w = 0; w < 16; ++w) {
            uint32_t ks = st[w] + (w == 12 ? static_cast<uint32_t>(blk + 1) : init_st[w]);
            size_t off = base + w * 4;
            uint32_t v = static_cast<uint32_t>(buf[off]) | (static_cast<uint32_t>(buf[off + 1]) << 8) |
                         (static_cast<uint32_t>(buf[off + 2]) << 16) | (static_cast<uint32_t>(buf[off + 3]) << 24);
            v ^= ks;
            buf[off] = static_cast<uint8_t>(v & 0xFFU);
            buf[off + 1] = static_cast<uint8_t>((v >> 8) & 0xFFU);
            buf[off + 2] = static_cast<uint8_t>((v >> 16) & 0xFFU);
            buf[off + 3] = static_cast<uint8_t>((v >> 24) & 0xFFU);
        }
    }
    uint64_t h = 0xCBF29CE484222325ULL;
    for (size_t i = 0; i < buf.size(); i += 64) h = (h ^ buf[i]) * 0x00000100000001B3ULL;
    return h;
}

int main() {
    std::vector<uint8_t> log_buf(LOG_BYTES), json_buf(JSON_BYTES), wire(16777216UL), cc_buf(CHACHA_BYTES);
    const char *ok = "2026-04-12T10:15:30Z GET /api/v1/orders/98412 200 1421\n";
    const char *err = "2026-04-12T10:15:31Z POST /api/v1/checkout 503 88420\n";
    size_t ok_l = std::strlen(ok), err_l = std::strlen(err), pos = 0;
    for (uint64_t row = 0; pos < LOG_BYTES; ++row) {
        const char *l = ((row & 7ULL) == 5ULL) ? err : ok;
        size_t ln = ((row & 7ULL) == 5ULL) ? err_l : ok_l;
        size_t take = std::min(LOG_BYTES - pos, ln);
        std::memcpy(log_buf.data() + pos, l, take);
        pos += take;
    }
    const char *rec = "{\"id\":48219,\"service\":\"edge-gw\",\"msg\":\"ok \\\"quoted\\\" path\",\"lat_us\":312,\"tags\":[\"prod\",\"eu\"]},";
    size_t rl = std::strlen(rec);
    for (pos = 0; pos < JSON_BYTES;) {
        size_t take = std::min(JSON_BYTES - pos, rl);
        std::memcpy(json_buf.data() + pos, rec, take);
        pos += take;
    }
    std::vector<uint64_t> ts(TS_COUNT), queries(QUERY_COUNT), sort_a(SORT_COUNT), sort_b(SORT_COUNT);
    uint64_t seed = 0x243F6A8885A308D3ULL, cur = 1700000000ULL;
    for (size_t i = 0; i < TS_COUNT; ++i) { cur += (splitmix64(seed) & 255ULL) + 1ULL; ts[i] = cur; }
    uint64_t span_ts = cur - 1700000000ULL + 64ULL;
    for (size_t i = 0; i < QUERY_COUNT; ++i) queries[i] = 1700000000ULL + (splitmix64(seed) % span_ts);
    for (size_t i = 0; i < SORT_COUNT; ++i) sort_a[i] = splitmix64(seed);
    std::vector<double> mat_a(MAT_N * MAT_N), mat_b(MAT_N * MAT_N), mat_c(MAT_N * MAT_N);
    for (size_t i = 0; i < MAT_N; ++i)
        for (size_t j = 0; j < MAT_N; ++j) {
            mat_a[i * MAT_N + j] = static_cast<double>((i * 7 + j * 13) & 7UL);
            mat_b[i * MAT_N + j] = static_cast<double>((i * 11 + j * 5 + 3) & 7UL);
        }
    for (size_t i = 0; i < CHACHA_BYTES; ++i) cc_buf[i] = static_cast<uint8_t>((i * 37 + 11) & 0xFFU);

    uint64_t total = 0;
    auto run = [&](const char *name, auto &&fn) {
        uint64_t t0 = now_ns();
        uint64_t chk = fn();
        uint64_t dt = now_ns() - t0;
        total += dt;
        std::printf("WORKLOAD=%s NS=%llu CHK=%llu\n", name, (unsigned long long)dt, (unsigned long long)chk);
    };
    run("LOG", [&] { return scan_logs(log_buf, 0); });
    run("JSON", [&] { return scan_json(json_buf, 0); });
    run("HASH", [&] { return fnv1a64(log_buf, 0); });
    run("BSEARCH", [&] { return query_timestamps(ts, queries, 0); });
    run("PROTO", [&] { return bench_proto_wire(wire, PROTO_COUNT); });
    run("SORT", [&] { return bench_radix_sort(sort_a, sort_b); });
    run("MATMUL", [&] { return bench_matmul(mat_a, mat_b, mat_c, MAT_N, MAT_REPS); });
    run("CHACHA", [&] { return bench_chacha20(cc_buf); });
    std::printf("TOTAL_NS=%llu\n", (unsigned long long)total);
    return 0;
}
