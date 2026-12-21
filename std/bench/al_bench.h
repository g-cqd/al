/*
 * al_bench.h — C ABI header for `al`'s scientific benchmarking engine (`std/bench/capi.al`).
 *
 * Embed in C, Swift, Rust, Zig, or C++ projects to access identical hardware PMU counters
 * (`ri_instructions`, `ri_cycles`, `ri_energy_nj`, peak RSS), anti-DCE barriers, and
 * distribution-free paired bootstrap 95% confidence intervals with margins of error (`MoE`).
 */
#ifndef AL_BENCH_H
#define AL_BENCH_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    uint64_t wall_ns;
    uint64_t user_ns;
    uint64_t system_ns;
    uint64_t instructions;
    uint64_t cycles;
    uint64_t phys_footprint_bytes;
    uint64_t peak_footprint_bytes;
    uint64_t energy_nj;
    uint64_t minor_faults;
    uint64_t context_switches;
} al_bench_counters_t;

typedef struct {
    double min;
    double p25;
    double median;
    double p75;
    double p95;
    double p99;
    double max;
    double mean;
    double stddev;
    double ci95_low;
    double ci95_high;
    double moe95;
} al_bench_summary_t;

typedef struct {
    double ratio_median;
    double ci95_low;
    double ci95_high;
    double speedup;
    double moe95;
    double verdict; /* -1.0 = FASTER, 0.0 = NO_CHANGE, +1.0 = SLOWER */
} al_bench_compare_t;

uint64_t al_bench_now_ns(void);
uint64_t al_bench_blackhole_u64(uint64_t value);
int32_t  al_bench_pin_cluster(uint32_t mode); /* 0 = default, 1 = P-core, 2 = E-core */

/* `al` Span ABI: { ptr, len } */
int32_t al_bench_capture_counters(uint64_t *out_words, size_t out_len);
int32_t al_bench_summarize_f64(
    const double *samples, size_t samples_len,
    size_t count, size_t resamples, uint64_t seed,
    double *out_metrics, size_t out_len
);
int32_t al_bench_compare_paired_f64(
    const double *baseline, size_t baseline_len,
    const double *candidate, size_t candidate_len,
    size_t count, size_t resamples, uint64_t seed,
    double *out_metrics, size_t out_len
);

#ifdef __cplusplus
}
#endif

#endif /* AL_BENCH_H */
