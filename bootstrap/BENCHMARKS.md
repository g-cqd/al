# Self-Hosting Iterative Benchmarks: Pure-`al` (`al1`/`al2`) vs Swift (`al0`)

Every self-hosting milestone (`SH1`–`SH5`) is benchmarked apples-to-apples against the Swift compiler (`-O` release build) on the exact same real `.al` corpus (`bootstrap/**/*.al`, in-memory single-threaded unless noted).

---

## Milestone SH1 — Lexer + Flat SoA AST Builder (`bootstrap/ast/*.al`)

**Corpus:** All 28 real `bootstrap/**/*.al` files (`243,879` bytes, `52,836` tokens, `33,283` flat SoA AST nodes, **0 parse errors**).  
**Harness:** Both single-threaded, warmed up, averaged over 100–200 passes on Apple Silicon (`swiftc -O` vs `al` LLVM IR compiled with `clang -O3`).

| Stage | Swift `AlLex` + `AlParse` (`-O`) | Pure-`al` SH1 (`-O3`) | Speedup (`al` vs Swift) |
|---|---:|---:|---:|
| **Lex only** | `5.027 ms` (`46.3 MB/s`) | **`0.982 ms` (`236.8 MB/s`)** | **5.1× faster** |
| **Parse AST** | `48.100 ms` (`4.8 MB/s`) | **`1.136 ms` (`204.8 MB/s`)** | **42.3× faster** |
| **Combined Lex + Parse** | `53.127 ms` (`4.4 MB/s`) | **`2.118 ms` (`109.8 MB/s`)** | **25.1× faster** |

**Why SH1 is 42× faster at parsing:** `AlParse` allocates ARC-managed `indirect enum Expr` boxes and Swift `String` slices per node; `bootstrap/ast/arena.al` writes 16-byte stride-4 `u32` words into a single L1-resident flat `Span<u32>` with **0 heap allocations, 0 ARC ops, and 0 string copies**.

---

## Milestone SH2 — Symbol Table & Multi-File Module Resolution (`bootstrap/sema/*.al`)
*(Next — will record pure-`al` symbol/type resolution vs Swift `Checker.check` on `bootstrap/**/*.al`.)*

## Milestone SH3 — Full-Subset C11 Emitter (`bootstrap/emit/c11_ast*.al`)
*(Upcoming — will record pure-`al` Lex+Parse+Sema+EmitC11 vs Swift `CEmitter.emitBundle`.)*

## Milestone SH4 — Standalone `al1` CLI Driver (`bootstrap/driver/al1_main.al`)
*(Upcoming — end-to-end CLI wall time `al1 emit-c` vs Swift `al build --target c`.)*

## Milestone SH5 — Zero-Swift Fixed Point (`al0 -> al1 -> al2 == al3`)
*(Upcoming — full self-compile wall time + SHA-256 bit-identical fixed-point receipt.)*
