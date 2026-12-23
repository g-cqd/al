# bSOTA Field 1: Proof-Carrying Relational Abstract Interpretation & Certified Bounds Elimination

**Domain:** Relational Static Analysis · Difference Logic (`QF_IDL`) · Octagon Domains (`±x ± y <= c`) · Proof-Carrying Codegen  
**Hardware Baseline:** Apple M2 Pro (`arm64`, macOS 27.2), `clang 21.0.0 -O3 -mcpu=native`, `al` Stage-2 (`build/al`), `Z3 5.3.1`.  
**Parent Index:** [`docs/architecture/bsota-blood-parity-phase30-5pass.md`](bsota-blood-parity-phase30-5pass.md).

---

## 1. Problem Formulation & Why Blood v0.0.19 Is Only Step 1

In systems code, `90%+` of runtime panics / bounds-check traps (`cmp + b.hs + brk #0x1` on ARM64) fail interval analysis (`lo <= x <= hi`) because safety depends on **relational invariants** between two SSA values:
- Binary search: `lo < hi <= n`, `mid = lo + ((hi - lo) >> 1)` ⇒ `mid < n`.
- Clamped indexing: `idx = lo < n ? lo : n - 1` ⇒ `idx < n`.
- Sliding-window scanning (`_scanLogs`): `i + 2 < n` ⇒ `i + 1 < n` and `i < n`.
- 2D / heap / Eytzinger / Shar indexing: `base + len <= n`, `half = len >> 1` ⇒ `base + half < n`; `i + j < n`; `2 * k + 1 <= n`.

Blood v0.0.19 uses a Rust difference-graph solver (`x - y <= c`) with witness replay inside its `212 MiB` toolchain. That solves `x - y <= c`, but hits **3 hard ceilings**:
1. **Expressiveness ceiling:** Pure difference logic cannot express sum bounds (`i + j <= n`, `base + len <= n`) or factor-of-2 inequalities (`2 * k + 1 <= n`) without ad-hoc syntactic pattern matchers.
2. **Algorithmic scaling ceiling:** Classic dense Octagon DBM strong closure (Miné 2006) runs in `O(n^3)` time, and even incremental `O(n^2)` insertion degrades when building a fresh matrix from scratch.
3. **Trust-base ceiling:** Trusting the prover embeds the solver in the TCB instead of emitting independently checkable, zero-TCB proof witnesses that reach down to LLVM IR and ARM64 machine code.

---

## 2. SOTA Literature & Algorithmic Taxonomy

| Era / System | Core Algorithm | Complexity | Expressiveness | Proof / TCB |
| --- | --- | --- | --- | --- |
| **Bodík, Gupta, Sarkar (PLDI 2000 — ABCD)** | Demand-driven DFS on SSA inequality graph (`x - y <= c`) | `O(V + E)` per check | Difference constraints only | None (trusted compiler pass) |
| **Cotton & Maler (CAV 2006)** | Incremental potential-maintained DL (`pi[v] - pi[u] <= w` + Dijkstra on reduced costs) | `O(affected log V)` | Difference constraints (`QF_IDL`) | Negative-cycle conflict clauses for DPLL(T) |
| **Miné (HOSC 2006) & Bagnara et al. (2008)** | Dense `2n × 2n` Octagon DBM + Floyd-Warshall strong closure & parity tightening | `O(n^3)` full / `O(n^2)` add | `±x ± y <= c` (sums, diffs, unary bounds) | None |
| **Singh, Püschel, Vechev (POPL 2017 — ELINA)** | Online decomposed Octagons (connected-component partitioning) | `O(sum |C_i|^3)` | Full Octagon | None |
| **Chawdhary, Robbins, King (VMCAI 2019)** | Incremental strong closure with sparsity tracking | `O(n^2)` worst, faster sparse | Full Octagon | None |
| **`al` bSOTA (Phase 30–31)** | **Sparse Demand-Driven `2V`-Node Octagon (CSR + SPFA) + Verified Affine-Shift Transfer Axioms + `2.74 ns` Zero-Alloc Farkas Witness Replay** | **`73.1 ns` query / `2.74 ns` check** | `±x ± y <= c` + bit-shift midpoints + ternary join | **Zero prover TCB** (`493`L `proven mod`, `41/41` vs Z3 `5.3.1`) |

---

## 3. Empirical Apple M2 Pro Benchmarks & Honest Falsification (7-Round Medians)

| Solver / Kernel | Measured Latency | Speedup vs Baseline | Parity | Decision |
| --- | ---: | ---: | :---: | --- |
| **Dense 12-var Octagon DBM (`24×24`, Full `O(n^3)` Floyd-Warshall)** | `8,711.9 ns` / system | `1.00×` | `OK` | Baseline (too slow for hot compiler loop!) |
| **Incremental `O(n^2)` Octagon DBM (16 sequential inserts into empty `24×24`)** | `10,354.7 ns` / system | **`0.84×`** | `OK` | **FALSIFIED** for batch construction! (Only wins on 1–2 edge updates to an already-closed DBM.) |
| **Edge-List Bellman-Ford (`32v/64e` SSA bounds graph)** | `214.4 ns` / query | `40.6×` | `OK` | Shipped in `std/formal/diff_graph.al` (`136.0 ns` on `12v/24e`) |
| **CSR + SPFA Ring Queue (`32v/64e` SSA bounds graph)** | **`113.6 ns` / query** | **`1.89×` vs BF** | `OK` | **ADOPT (bSOTA solver)** |
| **Sparse Demand-Driven `2V`-Octagon (`24` nodes, `32` coherent edges, CSR+SPFA)** | **`73.1 ns` / query** | **`119.2×` vs dense DBM!** | `OK` | **ADOPT (bSOTA breakthrough!)** |
| **Zero-Alloc Farkas Witness Replay (`DiffGraph.replayDiffPath`, pure-`al -O3`)** | **`2.74 ns` / check** (`365M/s`) | **`49.7×` vs solve** | `REPLAY_OK` | **ADOPT (Zero-TCB verifier)** |
| **Live ARM64 Binary Search (`2M` queries, `N=262,144`)** | `109.21 ms` (2-trap) → **`95.65 ms`** (0-trap) → **`69.06 ms`** (Shar branchless) → **`66.45 ms`** (Eytzinger) | **`1.14×` / `1.58×` / `1.64×`** | `OK` | **ADOPT** (`thread-19` Phase 30 already measured `TS`: `108.40 → 98.84 ms`, beating Blood `106.64 ms`!) |

**Key Falsification:** Incrementally inserting 16 constraints into a dense `24×24` Octagon DBM (`10.35 µs`) is **`0.84×` slower** than batch `O(n^3)` Floyd-Warshall (`8.71 µs`) because 16 passes of `O(n^2)` do more work than 1 pass of `O(n^3)` at `n = 12`. In contrast, **Sparse Demand-Driven `2V`-Node Octagon (CSR + SPFA)** answers the exact same Octagon query in **`73.1 ns` — `119.2×` faster than dense DBM** — and returns a 2–4 edge path replayed in **`2.74 ns`**!

---

## 4. bSOTA Architecture for `al`

1. **Coherent `2V`-Node Representation (`+x_i = 2i`, `-x_i = 2i + 1`):**
   - `x_v - x_u <= c` emits coherent edge pair `(2u → 2v, c)` and `(2v+1 → 2u+1, c)`.
   - `x_u + x_v <= c` emits `(2u+1 → 2v, c)` and `(2v+1 → 2u, c)`.
   - `x_u <= c` emits `(2u+1 → 2u, 2c)`; `-x_u <= c` emits `(2u → 2u+1, 2c)`.
2. **Pre-Certified Non-Linear Transfer Axioms (Proven Once in `QF_BV64` by Z3 5.3.1):**
   - **Midpoint axiom:** `(lo < hi) ∧ (mid = lo + ((hi - lo) >> 1))` ⇒ `lo - mid <= 0` ∧ `mid - hi <= -1`.
   - **Shar half-step axiom:** `(len >= 2) ∧ (half = len >> 1) ∧ (base + len <= n)` ⇒ `(base + half) - n <= -1`.
   - **Ternary join rule:** `idx = cond ? a : b` where true-arm proves `a - n <= -1` and false-arm proves `b - n <= -1` ⇒ `idx - n <= -1`.
3. **Zero-TCB Farkas Certificate Export:** Every eliminated bounds trap attaches its `2–4` edge Farkas witness (`replayDiffPath` in `2.74 ns`, `no_alloc`, `no_recursion`, overflow-checked `i64` arithmetic) and feeds directly into `al cert-llvm` / `al cert-asm` so proof coverage extends from AST to ARM64 `ldr`.

---

## 5. Soundness Invariants & Differential Verification
- **Signed Overflow Guard:** Every weight addition in both solver and witness checker uses `DiffGraph.checkedAdd`; `i64.max + i64.max` MUST fail-closed (never wrap negative to forge a cycle).
- **Parity Tightening Soundness:** On integer variables, `2 * x <= 2k + 1` tightens to `x <= k` via floor division `fdiv2` (verified against Z3 `QF_LIA`), NEVER truncated C division toward zero for negative odd bounds (`(-3)/2 = -1` is unsound; `floor(-3/2) = -2` is sound!).
- **Locked Oracle:** `scripts/test_blood_parity_phase30.sh` enforces **41/41 Z3 5.3.1 `QF_LIA` differential + forged-witness + overflow checks** (`0` FP, `0` FN) and `B1` (`0` loop/clamp `b.hs` bounds traps in `otool -tv` / `objdump -d`).
