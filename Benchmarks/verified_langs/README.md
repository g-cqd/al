# Extended Verified-Systems Benchmark Suite (`al` vs `Blood` vs `Rattle` vs `C`)

Benchmarks the aspects **specific to verified systems languages** with **100% bit-exact 64-bit checksum parity** across all 6 kernels:

1. **`BSEARCH_CLAMP`** (2M queries): Binary search + post-loop clamp (`lo < hi`, `mid = lo + ((hi - lo) >> 1)`, `idx = lo < n ? lo : n - 1`) — exercises `al`'s `DiffGraph` prover (`0` loop/clamp traps) vs Blood's BIR prover vs Rattle's `requires` contracts.
2. **`BARRETT_DIV9`** (20M ops): Narrow bounded `u32 [0..80] / 9` — exercises `al`'s PCO W8 narrow Barrett division (`mul + lsr`, `0 udiv`) vs Blood vs C.
3. **`WIN4`** (16 MiB): 4-byte sliding-window checksum — exercises high-water bounds coalescing (`al` W3 vs Blood BIR).
4. **`LINCAP`** (10M ops): Zero-overhead `linear` capability token transitions (`al` `linear struct` vs Blood `linear struct` + `move` vs Rattle linear-by-default struct).
5. **`REPLAY`** (100k proofs): Zero-alloc Farkas difference-graph witness replay (`std.formal.diff_graph` vs Blood vs C).
6. **`Q4DOT`** (100× 65,536 quantized weights): Open-world ML `Q4_0` dot product + live Python 3 `ctypes` C-ABI `.dylib`/`.so` FFI bridge (`al --shared` vs Blood `--emit cdylib` vs C `-shared`).
7. **Prover & Binary Trap Census** (`al profile --prove`/`--static` vs `blood profile --prove`).
8. **Developer-Loop & 101-File / 500-Function Workspace Scaling** (cold verify, 1-line edit dev build, cold/warm-seal/1-file-edit release builds, binary size, and toolchain footprint).

## Running

```bash
# Run al + C (plus Blood and/or Rattle automatically when installed):
python3 Benchmarks/verified_langs/run_verified_bench.py --al-bin build/al

# With Blood installed at a custom location:
BLOOD_HOME=/path/to/blood BLOOD_BIN=/path/to/blood/bin/blood \
  python3 Benchmarks/verified_langs/run_verified_bench.py --al-bin build/al
```

## Notes on Rattle (`anthropics/rattle`)
- Complete Rattle source ports are included in `Benchmarks/verified_langs/rattle/` (`BUILD.bazel` + `src/main.rt`) and `Benchmarks/cross_lang/bench.rt`.
- Per `anthropics/rattle` (`rattle/README.md` & `rattle/docs/GUIDE.md`), Rattle currently targets **x86-64 Linux with AVX2 only** (no macOS/ARM64 target, no prebuilt binary releases, 4–6h Bazel + AnTT source bootstrap), excludes `mmap`, and does not emit verified verdicts for foreign-called FFI shared libraries (`proved = False`). On macOS ARM64 hosts, `run_verified_bench.py` reports Rattle as skipped honestly and never fabricates numbers.
