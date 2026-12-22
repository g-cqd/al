#include <algorithm>
#include <array>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <span>
#include <vector>

static constexpr size_t LOG_BYTES   = 33554432;
static constexpr size_t JSON_BYTES  = 16777216;
static constexpr size_t TS_COUNT    = 262144;
static constexpr size_t QUERY_COUNT = 2000000;

static inline uint64_t now_ns() {
    auto now = std::chrono::steady_clock::now().time_since_epoch();
    return static_cast<uint64_t>(std::chrono::duration_cast<std::chrono::nanoseconds>(now).count());
}

static inline uint64_t splitmix64(uint64_t &state) {
    state += 0x9E3779B97F4A7C15ULL;
    uint64_t z = state;
    z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ULL;
    z = (z ^ (z >> 27)) * 0x94D049BB133111EBULL;
    return z ^ (z >> 31);
}

[[gnu::noinline]] static uint64_t scan_logs(std::span<const uint8_t> buf, uint64_t salt) {
    const size_t n = buf.size();
    uint64_t lines = 0, err5xx = 0, acc = salt;
    for (size_t i = 0; i < n; ++i) {
        uint8_t b = buf[i];
        if (b == 10) {
            lines++;
            acc += static_cast<uint64_t>(i);
        } else if (b == 53 && i > 0 && i + 2 < n && buf[i - 1] == 32) {
            uint8_t d1 = buf[i + 1], d2 = buf[i + 2];
            if (d1 >= 48 && d1 <= 57 && d2 >= 48 && d2 <= 57) {
                err5xx++;
                acc ^= static_cast<uint64_t>(i);
            }
        }
    }
    return (lines << 32) ^ (err5xx << 16) ^ (acc & 0xFFFFFFFFULL);
}

[[gnu::noinline]] static uint64_t scan_json(std::span<const uint8_t> buf, uint64_t salt) {
    const size_t n = buf.size();
    bool in_str = false, esc = false;
    uint64_t structural = 0, strings = 0, pos_hash = salt;
    for (size_t i = 0; i < n; ++i) {
        uint8_t b = buf[i];
        if (in_str) {
            if (esc) {
                esc = false;
            } else if (b == 92) {
                esc = true;
            } else if (b == 34) {
                in_str = false;
                strings++;
            }
        } else if (b == 34) {
            in_str = true;
        } else if (b == 123 || b == 125 || b == 91 || b == 93 || b == 58 || b == 44) {
            structural++;
            pos_hash = (pos_hash * 31ULL) + static_cast<uint64_t>(i) + static_cast<uint64_t>(b);
        }
    }
    return (structural << 32) ^ (strings << 16) ^ (pos_hash & 0xFFFFFFFFULL);
}

[[gnu::noinline]] static uint64_t fnv1a64(std::span<const uint8_t> buf, uint64_t salt) {
    uint64_t h = 0xCBF29CE484222325ULL ^ salt;
    for (uint8_t b : buf) {
        h = (h ^ static_cast<uint64_t>(b)) * 0x00000100000001B3ULL;
    }
    return h;
}

[[gnu::noinline]] static uint64_t query_timestamps(std::span<const uint64_t> ts, std::span<const uint64_t> queries, uint64_t salt) {
    const size_t n = ts.size();
    uint64_t acc = salt;
    for (uint64_t target : queries) {
        size_t lo = 0, hi = n;
        while (lo < hi) {
            size_t mid = lo + ((hi - lo) >> 1);
            if (ts[mid] < target) {
                lo = mid + 1;
            } else {
                hi = mid;
            }
        }
        size_t idx = lo < n ? lo : n - 1;
        acc = (acc * 1315423911ULL) ^ (ts[idx] - target);
    }
    return acc;
}

template <class Fn>
static void run_bench(const char *prefix, Fn &&fn) {
    uint64_t chk = fn(99);
    std::array<uint64_t, 7> samples{};
    for (uint64_t r = 0; r < 7; ++r) {
        uint64_t t0 = now_ns();
        chk ^= fn(r);
        samples[r] = now_ns() - t0;
    }
    std::sort(samples.begin(), samples.end());
    std::printf("%s_NS=%llu %s_CHK=%llu\n", prefix,
        static_cast<unsigned long long>(samples[3]), prefix,
        static_cast<unsigned long long>(chk));
}

int main() {
    std::vector<uint8_t> log_buf(LOG_BYTES);
    const char *log_tmpl = "GET /api/v1/items/000000000000 HTTP/1.1 200 0000000000000001420\n";
    for (size_t r = 0; r < (LOG_BYTES >> 6); ++r) {
        size_t base = r << 6;
        std::memcpy(log_buf.data() + base, log_tmpl, 64);
        if ((r % 17) == 0) {
            log_buf[base + 40] = '5';
            log_buf[base + 41] = '0';
            log_buf[base + 42] = '3';
        }
        log_buf[base + 29] = static_cast<uint8_t>('0' + (r & 7));
    }

    std::vector<uint8_t> json_buf(JSON_BYTES);
    const char *json_tmpl = "{\"id\":100001,\"ok\":true,\"msg\":\"hi \\\"ok\\\"!\",\"n\":[1,2,3,4,5,6,7]},\n";
    for (size_t r = 0; r < (JSON_BYTES >> 6); ++r) {
        size_t base = r << 6;
        std::memcpy(json_buf.data() + base, json_tmpl, 64);
        json_buf[base + 11] = static_cast<uint8_t>('0' + (r & 7));
    }

    std::vector<uint64_t> ts(TS_COUNT);
    std::vector<uint64_t> queries(QUERY_COUNT);
    uint64_t st = 0x123456789ABCDEF0ULL;
    ts[0] = 1700000000000ULL;
    for (size_t i = 1; i < TS_COUNT; ++i) {
        ts[i] = ts[i - 1] + 10ULL + (splitmix64(st) & 127ULL);
    }
    uint64_t min_t = ts[0], span = (ts[TS_COUNT - 1] - min_t) + 1ULL;
    for (size_t q = 0; q < QUERY_COUNT; ++q) {
        queries[q] = min_t + (splitmix64(st) % span);
    }

    run_bench("LOG",  [&](uint64_t s) { return scan_logs(log_buf, s); });
    run_bench("JSON", [&](uint64_t s) { return scan_json(json_buf, s); });
    run_bench("HASH", [&](uint64_t s) { return fnv1a64(log_buf, s); });
    run_bench("TS",   [&](uint64_t s) { return query_timestamps(ts, queries, s); });
    return 0;
}
