# Cross-Language Real-World Systems Benchmarks

Single-file, zero-dependency implementations of 4 real-world systems workloads across **7 core compiled languages (+ optional Blood)**:

- **`al`** (`bench.al`, `proven mod`, 100% safe `Span<T>` loops, `build/al build -O3 --auto`)
- **C** (`bench.c`, `clang -O3 -mcpu=native` / `-march=native`)
- **C++** (`bench.cpp`, `clang++ -std=c++20 -O3 -mcpu=native` / `-march=native`)
- **Rust** (`bench.rs`, `rustc -C opt-level=3 -C target-cpu=native`)
- **Go** (`bench.go`, `go build`)
- **Zig** (`bench.zig`, `zig build-exe -OReleaseFast -mcpu=native`)
- **Swift** (`bench.swift`, `swiftc -O -whole-module-optimization`)
- **Blood** *(optional)* (`bench.blood`, `blood build --release --opt 3`, auto-detected when `blood` is on `PATH` or `BLOOD_BIN` is set; gracefully skipped otherwise)

## Workloads

1. **HTTP Log Triage (`LOG`, 32 MiB):** Scans 524,288 HTTP access-log records (`64 B` each), counts newlines (`\n`) and `5xx` error statuses (` 5[0-9][0-9]`), and folds line offsets into a 64-bit checksum.
2. **JSON Structural Scan (`JSON`, 16 MiB):** Stateful Stage-1 API-gateway byte classifier tracking `inString` and `escaped` state across 262,144 JSON records with escaped quotes (`\"`), counting structural tokens (`{}[]:,`) and strings.
3. **Streaming FNV-1a Digest (`HASH`, 32 MiB):** Streaming 64-bit content-addressed integrity hash over the 32 MiB buffer.
4. **Time-Series Binary Search (`TS`, 2M queries):** Runs 2,000,000 `lower_bound` binary searches + branchless clamping over 262,144 sorted 64-bit timestamps.

## Methodology & Integrity Guards

- **Deterministic in-memory inputs:** Generated from the same SplitMix64 seed (`0x123456789ABCDEF0`) outside timed sections so disk I/O never skews measurements.
- **Anti-LICM / Anti-DCE:** Every timed run (`r = 0..6`) passes a distinct `salt = r` into the kernel and XOR-accumulates the result into the reported checksum; `run_cross_lang.py` rejects any run faster than `0.1 ms` and fails hard if any language's 64-bit checksum differs by even 1 bit.
- **Statistic:** 1 untimed warmup pass followed by 7 timed passes; median duration reported.

## Run Locally (Powered by `al-bench`)

```sh
# Build standalone al-bench (~215 ms)
./build/al build --auto -O3 -o build/al-bench std/bench/cli.al

# Run all locally installed compilers + paired al-bench cmd 95% CIs & Peak RSS
python3 Benchmarks/cross_lang/run_cross_lang.py --al-bin build/al --al-bench build/al-bench --al-bench-rounds 3

# Fast per-workload parity check (skips paired subprocess rounds)
python3 Benchmarks/cross_lang/run_cross_lang.py --al-bin build/al --al-bench-rounds 0

# Strict CI mode: require all 7 languages and export Markdown + JSON
python3 Benchmarks/cross_lang/run_cross_lang.py \
  --al-bin build/al --al-bench build/al-bench --al-bench-rounds 3 --require-all \
  --markdown-out bench.md --json-out bench.json
```
