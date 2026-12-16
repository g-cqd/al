# Pre-migration performance baselines (task t34)

`record_baselines.sh` records, for one commit:

- `ir_hashes.tsv`: SHA-256 of the LLVM IR `al build --target llvm` emits for every `std/` module, the
  kernel and Taquin benches, the self-hosted lexer and `bootstrap/driver/al_pure_cli.al`. Re-running on
  the same commit reproduces all 213 hashes, so any difference after an IR-preserving migration is a
  tool bug.
- `runtime.tsv`: min / median / max over repeated runs of the kernel harness
  (`Benchmarks/bench_al_and_c.c`; each run is itself a median of 7), the Taquin harness, and
  `al_pure_2 bench` (100x zero-text bin-IR over the bootstrap sources).

`compare_baselines.py <before> <after>` reports IR differences and median regressions (exit 1 on either).

## Reproduce

```sh
swift build -c release --scratch-path .build-release --product al
AL_BIN=.build-release/release/al RUNS=5 PURE_RUNS=12 Benchmarks/baseline/record_baselines.sh /tmp/after
Benchmarks/baseline/compare_baselines.py Benchmarks/baseline/results/036bf1c6dd92c58d6fab206f9f1267c8e74ea89d /tmp/after
```

## Baseline at `036bf1c` (Apple M2 Pro, Homebrew clang 23.1.4, load 7–25)

| benchmark | unit | min | median | max | runs |
|---|---|---|---|---|---|
| kernels.al_arm64_neon_find_byte | ns/byte | 0.01359 | 0.01365 | 0.01373 | 5 |
| kernels.al_arm64_neon_ct_eq | ns/byte | 1.587 | 1.613 | 1.613 | 5 |
| kernels.al_arm64_clamp_mid | ns/op | 0.7611 | 0.7615 | 0.7632 | 5 |
| kernels.al_selfhosted_lex | ns/byte | 2.289 | 2.309 | 2.323 | 5 |
| al_pure_bench | ns/pass | 7.57e6 | 7.60e6 | 7.68e6 | 12 |
| taquin.* | — | — | — | — | not recorded: `al build Benchmarks/taquin/taquin_board.al` fails verification on this commit (`taquin_build_errors.txt`) |

IR fingerprints: 214 sources, 213 built (`taquin_board.al` fails verification).
