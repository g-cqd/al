# 3-Pass Adversarial SOTA Research: Safe High-Concurrency Servers, Completion-Based `io_uring`, Verified Parsers & OLTP Co-Design

**Date:** December 20, 2026  
**Scope:** `al` (`std/net`, `std/http`, `std/text`, `std/serialization`), `Aemi` (`AemiIOURing`), `AemiHTTP` (`HTTPTransport`, `HTTPServer`), `AemiJSON`/`AemiProtobuf`, `VMRunner`, and `$12 Server Challenge` OLTP-over-HTTP servers.  
**Hard Constraint:** **Zero compromise on memory safety or concurrency safety** (no `-enforce-exclusivity=unchecked`, no raw SQLite internal B-tree struct pointer hacks, no task-borrowed DMA buffers, 100% Swift 6 strict concurrency + `StrictMemorySafety` and `al` `proven` SMT/RUP verification).

---

## PASS 1 — State-of-the-Art Synthesis Across 6 Core Fields

### 1.1 Completion-Based Async I/O (`io_uring` Networking & Storage)
- **Jasny, El-Hindi, Ziegler, Leis, Binnig — *High-Performance DBMSs with `io_uring`: When and How to Use It* (`PVLDB 19(9):2317–2330, 2026`, `arXiv:2512.04859v3`)**:
  - `IORING_SETUP_SINGLE_ISSUER | IORING_SETUP_DEFER_TASKRUN` eliminates kernel `task_work` IPI preemptions (preserving L1/L2 locality) and removes internal ring synchronization.
  - Batching (size 16) reduces CPU cycles/op by **5–6×** over single-op submissions; unified storage + network rings beat split `libaio + epoll`; registered/zero-copy buffers halve memory bandwidth per byte transferred (up to **2.5×** speedup over plain `epoll` on 400 Gbit/s shuffles).
  - Applying these guidelines to PostgreSQL yielded a **+14%** end-to-end gain.
- **Pestka, Paradies, Pohl — *Asynchronous I/O — With Great Power Comes Great Responsibility* (`arXiv:2411.16254`, Nov 2024)**:
  - Classifies task partitioning (**Full**, **Callback**, **Coroutines**) and execution topologies (**Shared-Nothing**, **Static I/O Thread Pool**, **Dynamic I/O Thread Pool**).
  - Shows modern I/O is **CPU-bound**: LLC misses and small inline callback stalls dominate achievable IOPS.

### 1.2 Safe Ownership Across Kernel / DMA Boundaries
- Combines `al`'s existing foundations (`EVIDENCE_MATRIX.md`): **Hylo MVS (`S-03`)**, **Tree Borrows (`S-04`, PLDI 2025)**, **Verus (`S-02`, SOSP 2024)**, **StarMalloc (`S-14`, `std/mem/region_slab.al` linear `SlabToken`)**, and **GenMC ARMv8 weak-memory checking (`S-15`)**.
- Safe completion-based I/O transfers buffer ownership through a ring-managed **Provided Buffer Ring (`IORING_REGISTER_PBUF_RING`)** with explicit linear/affine buffer-ID leases (`KernelOwned ↔ UserOwned`).

### 1.3 High-Throughput Parsing & Serialization
- **Langdale & Lemire — *Parsing Gigabytes of JSON per Second (`simdjson`)* (`VLDB Journal 2019`, rev Jul 2024, `arXiv:1902.08318`)**: two-stage SIMD structural bitmap + tape/on-demand materialization uses **≤ 0.25×** the instructions of scalar validating parsers.
- **Sampson, Saito, Chan — *Simplicity Scales (Bebop)* (`arXiv:2604.09591`, Mar 2026)**: quantifies branch-mispredict stalls from Protobuf varint continuation bits and JSON ASCII floats (fixed-width little-endian layouts decode **9–213×** faster than Protobuf and **1,675×** faster than `simdjson` on 1536-dim vectors).
- **Minotaur / Certified BV (`S-13`)**: proves `QF_BV` equivalence between SIMD kernels and scalar reference code.

### 1.4 Embedded OLTP Storage & Write-Path Co-Design
- **Lee, Ziegler, Leis — *How to Write to SSDs* (`PVLDB 2026`, `arXiv:2603.09927`)**: out-of-place / append-only write batching cuts flash write amplification **6.2–9.8×** and lifts OLTP throughput **1.65–2.45×**.
- **Public-API SQLite SOTA (`#13`, `#72`, `#74`, `#120`)**: statically linked amalgamation (`-O3 -flto`, `SQLITE_THREADSAFE=2` multi-thread or single-worker `EXCLUSIVE`), `mmap_size`, large page cache, WAL + `synchronous=NORMAL`, event-loop batch group-commit, and off-loop `SQLITE_CHECKPOINT_PASSIVE`.

### 1.5 Verified Parsers & HTTP Discrepancy Defenses
- **Iammongkol, Huang, Eyers — *Access Control as Verified Parse Constraints* (`arXiv:2609.12488`, Sep 2026)**: forward-only, backtrack-free `EverParse`/SMT validators over bounded access-control predicates transfer one machine-checked proof across all byte inputs.
- **Topcuoglu, Onarlioglu, Sprecher, Kirda — *HTTP Request Synchronization Defeats Discrepancy Attacks* (`arXiv:2510.09952`, Oct 2025)**: propagates per-hop request-processing history via standard HTTP headers to eliminate cross-proxy discrepancy attacks.

### 1.6 Observability & Sandboxed Kernel Interfaces
- **Chowdhury — *`uringscope`: Portable, Low-Overhead Observability for `io_uring`* (`arXiv:2606.15137`, Jul 2026)**: reconstructs `io_uring` lifecycles hidden from `strace` and diagnoses submission-boundary hazards and tail-latency pathologies.
- **Jia, Xu et al. — *Programmable System Call Security with eBPF* (`arXiv:2302.10366`)**: stateful eBPF syscall filtering reduces early-execution attack surface by 55.4%.

---

## PASS 2 — Adversarial Challenge of Pass 1

### 2.1 Challenge to "`io_uring` Everywhere"
1. **Drop-in `io_uring` fails to beat `epoll`/`pread`:**
   - **Jasny et al. (`arXiv:2512.04859v3`, Fig. 1)**: naive drop-in `io_uring` yields only **1.06×–1.10×**; our own readiness-only `IOURingPoller` (`POLL_ADD` + `read`/`writev`) actually trailed `epoll`.
   - **Oracle Database 26ai (`arXiv:2609.22781`, Chowdhury et al., Sep 2026)**: synchronous OLTP read paths showed **zero improvement and higher CPU** under `io_uring`, whereas batched async writes cut CPU **29%** and boosted throughput **34%** — motivating a **hybrid I/O architecture**.
2. **Over-batching & `SQPOLL` hurt tail latency:**
   - **Jasny et al. (`arXiv:2512.04859v3`, Table 2)**: write latency rises from **11.5 µs (±0.95)** at batch 1 to **60.6 µs** at batch 32, **200.9 µs** at batch 128, and **317.5 µs (±33.9)** at batch 256.
   - `SQPOLL` adds **~30 µs** wakeup latency, burns a core per ring, and degrades compute-heavy OLTP (`§2.2`, `§3.4.2`). `io_worker` fallback (`fsync`, blocks > `max_hw_sectors_kb`, or batch > `nr_requests`) adds **+7.3 µs/op**; `O_SYNC` is **>2× slower** than write + explicit `fsync`.
3. **Active Linux 6.18+ `io_uring` kernel LPE attack surface:**
   - **Yang & Lin — *Harvest Season for SLUB* (`arXiv:2609.37608`, Sep 2026)**: two new `io_uring` vulnerabilities chained through Linux 6.18 SLUB `sheaf`/`barn` RCU cross-cache exploitation under hardened kernel configs. `.posixEpoll` MUST stay the Linux default; `.ioUring` must be explicit opt-in with `IORING_REGISTER_RESTRICTIONS`.

### 2.2 Challenge to Stackless Coroutines & Completion-I/O Cancellation Safety
- **Pestka et al. (`arXiv:2411.16254`, §4.1.3)**: stackless coroutine frames are heap-allocated and cache-hostile on sub-30 µs request paths (matching our `/usr/bin/sample` finding: `AemiHTTP` `async` + `[Int32: [Waiter]]` runs at 39.9 µs/req vs 30.6 µs in `al` and 27.4 µs in `uWebSockets-v2`).
- **Kernel-DMA UAF on Cancellation:** Passing any task-stack or transient `Array` pointer to `IORING_OP_RECV`/`SEND` is memory-unsafe if a Swift `Task` or `al` scope cancels before the CQE arrives. Buffers MUST be owned by the ring/slab and recycled **only upon matching CQE delivery**.

### 2.3 Challenge to RFC-Strict HTTP/1 Conformance Alone
- **WAFFLED (`arXiv:2503.10846`, ACSAC 2025 / rev Mar 2026)**: found **1,207 WAF bypasses** via `Content-Type` (`application/json`, `multipart/form-data`, `x-www-form-urlencoded`, `application/xml`) parsing discrepancies — not classic `CL.TE` framing.
- **Blind Spots (`arXiv:2301.08700`, LangSec 2023)**: differential testing between two parsers misses shared *ignored* bytes (duplicate JSON keys, `Content-Type` parameters, unknown fields).

### 2.4 Challenge to Scalar `al` Parsers, Static Slabs & Unaudited Specs
- `std/text/json.al` is scalar byte-by-byte (~750 MB/s) despite `al` already having `Simd16<u8>` + `Minotaur` `QF_BV` equivalence (`S-13`).
- Static 24 KiB/slot buffers in `al-app` waste 10–20× memory on idle connections vs a `proven` `BufferPool`.
- Pure-function proofs must be paired with `MutDafny` spec mutation (`S-10`) and `GenMC` ARMv8 weak-memory checking (`S-15`) at the atomic ring boundary.

---

## PASS 3 — Synthesis & Strictly-Safe Architectural Decisions

1. **Hybrid, Cancellation-Safe Completion `io_uring` (`Aemi`, `AemiHTTP`, `al`)**:
   - Use `IORING_SETUP_SINGLE_ISSUER | IORING_SETUP_DEFER_TASKRUN` (no `SQPOLL`), `IORING_REGISTER_PBUF_RING` with linear/CQE-only buffer recycling, multishot `ACCEPT`/`RECV`, direct descriptors, bounded batches (`≤ 32`), `IORING_REGISTER_RESTRICTIONS` allow-list, and built-in `uringscope`-style telemetry counters.
   - Keep `mmap`/`pread` for synchronous SQLite reads and `.posixEpoll` as the hardened Linux default.
2. **Flat Reactor Waiters + Safe `SyncHTTPResponder` (`AemiHTTP`)**:
   - Replace `[Int32: [Waiter]]` hash maps with bounds-checked `ContiguousArray<WaiterSlot>` in `KqueueEventLoop` & `EpollEventLoop`.
   - Add opt-in `SyncHTTPResponder` executing synchronously on the reactor thread with zero `async` continuation or `[UInt8]` body copy.
3. **`proven` `BufferPool` + `SO_REUSEPORT` + SIMD JSON (`al`)**:
   - Add `std/http/server/buffer_pool.al` (0 bytes per idle connection, verified by `al verify`).
   - Replace single C acceptor + socketpair in `al-app` with per-worker `SO_REUSEPORT` + capped batch group-commit (≤ 16–32).
   - Add SIMD Stage-1 scanning to `std/text/json.al`.
4. **Security & Proof Deepening**:
   - Add `WAFFLED` (`Content-Type`/duplicate-key/form) & `Blind Spots` mutation checks to `conformance/`, optional `HTTP Request Synchronization` header support in `std/http/proxy.al`, and `MutDafny`/`GenMC` verification across all new modules.
