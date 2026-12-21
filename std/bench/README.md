# `al.std.bench` & `al-bench` — Scientific Benchmarking Suite

Zero-dependency, pure-`al` scientific benchmarking library, standalone CLI (`al-bench`), and stable C ABI (`al_bench.h`) combining:
- **`ordo-one/package-benchmark` rigor:** retired hardware instructions, CPU cycles/IPC, exact heap allocations/frees/bytes (`<= 16 KiB` small vs large), physical & peak memory footprint, user/sys CPU time, page faults, context switches.
- **`oha` load testing:** HTTP/1.1 loopback load driver with fixed-QPS pacing, 512-bucket log-linear `HdrHistogram` tail percentiles (`p50..p99.9`), `--latency-correction` coordinated-omission backfilling, and ASCII HDR bar charts (`--chart`).
- **Apple Silicon hardware energy & non-parametric statistics:** Darwin `proc_pid_rusage(RUSAGE_INFO_V6)` `ri_energy_nj` with auto-batching (`>= 20 ms/round`, `zE = 0` quantization guard), P-core vs E-core cluster pinning (`--compare-clusters`), deterministic `SplitMix64` paired bootstrap **95%/99% CIs + explicit `± MoE`**, Tukey outlier classification, and CI baseline regression gating (`al-bench compare`).

---

## 1. Quick Start (`al bench-suite` / Standalone `al-bench`)

Build once with the pure-`al` compiler (produces an `~90 KB` `-O3` native binary in `< 0.5 s`):

```bash
./build/al build --auto -O3 -o build/al-bench std/bench/cli.al
# Or invoke directly via the compiler CLI:
./build/al bench-suite self --rounds 11 --min-ms 20
```

### Subcommands
```bash
# 1. Live microbenchmark showcase (time ± MoE95, 95% CI, instr, IPC, live allocs, RSS, CPU%, energy, zE, A/B)
./build/al-bench self --rounds 11 --min-ms 20 --md --save-baseline baseline.json

# 2. Apple Silicon P-core vs E-core side-by-side comparison
./build/al-bench self --compare-clusters --rounds 11 --min-ms 20 --md

# 3. External subprocess benchmarking (any binary/language: Swift, Rust, C, Go, Python)
./build/al-bench cmd --warmup 2 --rounds 15 -- 'cmd_baseline' 'cmd_candidate'

# 4. oha-style HTTP/1.1 load benchmark with coordinated omission & ASCII HDR bar chart
./build/al-bench http --port 8080 -n 500 -q 1000 --latency-correction --chart

# 5. CI regression gate (exits 0 on GATE PASS, 1 on GATE FAIL)
./build/al-bench compare baseline.json current.json \
  --max-time-pct 5 --max-instr-pct 2 --max-alloc-pct 0 --max-energy-pct 10
```

---

## 2. Optional Zero-`jemalloc` Alloc Interposer for External Binaries

Measure exact `malloc`/`calloc`/`realloc`/`free` counts and bytes on **any** external macOS binary (Swift, Rust, C, Zig) without relinking against `jemalloc`:

```bash
clang -O3 -shared -fPIC std/bench/al_bench_interpose.c -o build/libalbench_interpose.dylib
AL_BENCH_ALLOC_OUT=/tmp/alloc.json \
  DYLD_INSERT_LIBRARIES=build/libalbench_interpose.dylib \
  ./your_binary --args
cat /tmp/alloc.json
# {"allocs":53,"frees":14,"bytes":7340,"small":53}
```

---

## 3. Embedding in External C / Swift / Rust Projects (`al_bench.h`)

Include `std/bench/al_bench.h` and link `std/bench/capi.al` (`./build/al build-obj --auto -O3 -o build/al_bench_capi.o std/bench/capi.al`) to access:
- `al_bench_now_ns()`, `al_bench_blackhole_u64()`, `al_bench_pin_cluster(mode)`
- `al_bench_capture_counters(out_words, 10)`
- `al_bench_summarize_f64(samples, len, count, resamples, seed, out_metrics, 12)`
- `al_bench_compare_paired_f64(base, len, cand, len, count, resamples, seed, out_metrics, 6)`

---

## 4. Module Map (`std/bench/`)

| Module | Role |
|---|---|
| `clock.al` | `CLOCK_UPTIME_RAW`/`CLOCK_MONOTONIC`, Darwin Mach timebase, resolution probe, `blackHole`, `CpuCluster` pinning |
| `counters.al` | `proc_pid_rusage(RUSAGE_INFO_V6)` + `getrusage`: retired instructions, cycles/IPC, CPU, RSS, peak footprint, `ri_energy_nj` |
| `alloc_tracker.al` | Live `@__al_bench_alloc_stat` compiler hooks (`<= 16 KiB` small vs large), leak deltas, `JemallocProbe` |
| `stats.al` / `stats_compare.al` | R-7 quantiles, MAD/IQR, Tukey outliers, `SplitMix64` bootstrap 95%/99% CIs (`± MoE`), paired A/B ratio CIs |
| `hdr_histogram.al` | `proven` 512-bucket log-linear HDR histogram + coordinated-omission `recordCorrected` |
| `runner.al` | Auto-batching runner (`minRoundNs = 20 ms`, `zE = 0`) + parity-alternating A/B execution |
| `cmd_runner.al` | `posix_spawn` + `wait4(2)` external subprocess benchmarker with paired A/B CIs |
| `http_load.al` | `oha`-style HTTP/1.1 loopback load generator with QPS pacing & HDR tail percentiles |
| `report.al` / `charts.al` | Summary lines, JSON export, Markdown tables, 8-level sparklines, ASCII HDR horizontal bar charts |
| `baseline.al` | JSON baseline file persistence & multi-metric CI regression gate (`GATE PASS` / `GATE FAIL`) |
| `capi.al` / `al_bench.h` | Stable C ABI for external languages |
| `cli.al` | Standalone `al-bench` executable (`self`, `cmd`, `http`, `compare`) |
