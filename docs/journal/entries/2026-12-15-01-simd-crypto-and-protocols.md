---
id: J-002
date: 2026-12-15
title: Native-Speed Verified SIMD Crypto, Constant-Time IR Auditing & Pure-al HTTP/1–3 Stack
kind: performance
phase: P1
status: shipped
commits: 1239524, 66b5805, 6207b8c, 409da95, 4d9b540, 06d4d99, 879328b
studies: S-01, S-04, S-05
summary: Hit 1.86 GB/s ARMv8 SHA-256, 1.04 GB/s 4-block ChaCha20, and 824 MB/s PMULL AES-128-GCM in pure al while shipping ConstantTimeIRAuditor and a complete pure-al TLS 1.3, HTTP/2, QUIC v1, and HTTP/3 stack.
---

## Context & Decision
To prove `al` eliminates hand-written C SIMD and constant-time inline-assembly shims, we added native vector intrinsics (`Simd16<u8>.tbl`, `Simd4<u32>.rotl`, `Simd2<u64>.pmull`, ARMv8 AES/SHA-256) paired with a fail-closed `ConstantTimeIRAuditor` enforcing `speculative_load_hardening`, DIT/CSDB/LFENCE, zero division, and VellSSLH index masking on emitted LLVM IR.

## Evidence & Measurements
- `6207b8c`: Hardware ARMv8 SHA-256 reached **1.86 GB/s** (`211.8×` vs scalar) with portable CT fallback (**288 MB/s**).
- `409da95`: 4-block NEON ChaCha20 reached **1.04 GB/s** alongside ARMv8.2-A AES (`aese`/`aesmc`).
- `4d9b540`: 4-way PMULL GHASH + 4-block CTR AES-128-GCM reached **824 MB/s** (`42×` speedup); X25519 at **112 µs/op**.
- `06d4d99` / `879328b`: Pure-`al` RFC 9113 HTTP/2 + HPACK, X25519 + TLS 1.3 PQ Hybrid, QUIC v1 + QPACK + HTTP/3, WebSocket, and SSE.
- `4a8d369`: Atomic CAS `ChaseLevDeque` + persistent `TaskGroup` worker pool (**~200 ns/task** steady-state) and 1-alloc `Simd16` SwissTable (`26.9 ns/op`).
