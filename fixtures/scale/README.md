# `fixtures/scale/` — Offline Multi-Dependency & Realistic-Density Scale Fixtures (`t553`)

This directory and its companion tools (`scripts/gen_scale_graph.py`, `scripts/test_huge_deps.sh`)
provide **100% offline, deterministic, hermetic scale & multi-dependency stress tests** aligned with
BSOTA Study 6 (`docs/research/bsota_compilation_speed_huge_deps.md`, `SC-C11` & `SC-C12`):

- **`local_diamond/`**: Checked-in 4-module diamond fixture (`app.al` -> `{lib_b.al, lib_c.al}` -> `core_d.al`)
  mixing `proven mod`, generics, `Equatable` value structs, enums/switches, and `al.std.core.endian`
  with exact 3-backend parity (`-O2`, `--fast`, and `emit-c` + `clang -std=c11 -Wpedantic -Werror`).
- **`scripts/gen_scale_graph.py`**: Deterministic SplitMix64 generator producing realistic-density
  codebases (**`4–12 KB/file` average**, **`>= 20%` `proven mod`** with real `Span<u8>` bounds VCs,
  **`>= 10%` generic struct/function modules**, enums/switches, `al.std.*` imports, exact runtime
  checksum oracle) plus **offline loopback HTTP sparse-index + `.tar.gz` + local bare `git` + 5
  adversarial fault fixtures** (`zip-slip`, `symlink`, APFS case-collision `Util.al`/`util.al`,
  tampered SHA-256, and package cycle) ready for `t551`/`t552`/`t554`.
- **`scripts/test_huge_deps.sh`**: Master offline CI harness exercising:
  1. Checked-in `local_diamond/` 3-backend parity;
  2. Realistic `N = 60` diamond graph + cold/warm Merkle seal + comment/leaf/root/in-place-edit
     (`O_WRONLY|O_TRUNC`, zero `dir_mtime` change) incremental soundness;
  3. Realistic `N = 200` (`> 1.2 MiB` source) check/verify/`--fast`/`-O2`/warm-seal + RSS telemetry;
  4. Realistic `N = 800` (`> 4.8 MiB` source, `>= 160` `proven mod` files) scale stress + runtime oracle;
  5. Offline loopback HTTP sparse-index, hardened `git archive --format=tar`, and 5-attack fault-fixture verification.
  6. Optional `--mega` tier (`N = 1,500` / `5,000`) once `t551` lifts the `1,024`-file driver cap.
