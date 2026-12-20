---
id: J-014
date: 2026-12-20
title: S-27 Shipped — Aemi Family Parity, Cancellation-Safe Completion io_uring, SIMD JSON, WAFFLED Conformance & Linux 7.3.9 Benchmarks
kind: milestone
phase: P3
status: shipped
commits: 31e5286, 655be55, 3d9bcf0, 2956165, 7ad6487, e9092bc, 9e638da, 79b5393, 1f858be, 8bdb471
studies: S-13, S-14, S-27
summary: "Shipped 19 proven Aemi-parity std modules, Simd16 JSON Stage-1, BufferPool, io_uring PBUF_RING state machine, WAFFLED/Blind-Spots conformance, and macOS + Linux 7.3.9 2-VM head-to-head benchmarks."
---

## 1. Proven Aemi Family Parity (`31e5286`..`7ad6487`, `9e638da`, `1f858be`)
- **Core (`std/core/`)**: `calendar.al` (Howard Hinnant `CivilCalendar`), `interner.al` (FNV-1a `StringInterner` + aligned `ScratchPool`), `metrics.al` (64-bucket `LatencyHistogram`), `path.al` (`PathOps` + bounded Levenshtein `editDistance`).
- **JSON (`std/text/`)**: `json_builder.al` (zero-alloc builder + NDJSON), `json_number.al` (exact decimal decomposition/ordering), `json_patch.al` (RFC 6902/7396), `json_rpc.al` (JSON-RPC 2.0 + LSP framing), `json_schema.al` (Draft 2020-12).
- **Protobuf & Serialization (`std/serialization/`)**: `protobuf/frames.al` (gRPC + varint-delimited), `protobuf/wkt.al` (`Timestamp`/`Duration`), `protobuf/text_format.al`, plus `csv.al` (RFC 4180), `toml.al` (v1.0), `yaml.al` (indentation-aware YAML/HMMML).
- **Networking & HTTP (`std/net/`, `std/http/`)**: `io_uring.al` (64B SQE / 16B CQE codec, generation tags, modulo-$2^{32}$ wrap-around invariants, and proven `PBUF_RING` kernel↔user ownership transitions), `http/auth.al` (Bearer, Base64URL, constant-time HS256 JWT), `http/proxy.al` (hop-by-hop filter, `Accept-Encoding` negotiation, `WAFFLED` strict `Content-Type` check, `HTTP Request Synchronization` digest), and `http/server/buffer_pool.al` (zero-idle-RAM pooled buffer freelist).

## 2. 3-Pass SOTA Study & Security/Performance Upgrades (`e9092bc`, `79b5393`, `8bdb471`)
- Persisted `docs/research/03-io-uring-safe-servers-3-pass-research.md` (`S-27`) integrating PVLDB 2026 (`arXiv:2512.04859v3`), Oracle 26ai (`arXiv:2609.22781`), `uringscope` (`arXiv:2606.15137`), `SLUB Sheaf` (`arXiv:2609.37608`), `WAFFLED` (`arXiv:2503.10846`), `HTTP Request Sync` (`arXiv:2510.09952`), and `Blind Spots` (`arXiv:2301.08700`).
- Added `Simd16<u8>` Stage-1 whitespace & plain-string scanning to `std/text/json.al` (`79b5393`, `al verify` clean, 144-case 0–35 B alignment sweep 0 mismatches).
- Added `conformance/waffled_blindspots.py` (`8bdb471`) testing dual-`Content-Type` smuggling, duplicate JSON keys, trailing comments, embedded NUL, and overlong UTF-8.

## 3. Cross-Stack Releases & Live 2-VM Linux 7.3.9 Benchmarks (`benchmarks/twelve-dollar/`)
- Released & repinned `Aemi v0.1.13` (cancellation-safe `AemiIOURing` with `SINGLE_ISSUER | DEFER_TASKRUN | PBUF_RING | RESTRICTIONS`, including the Linux 7.3.9 `IOSQE_BUFFER_SELECT` fix caught live in guest), `AemiHTTP v0.1.15` (`WaiterTable` + `SyncHTTPResponder` + restricted `io_uring`), and `VMRunner v0.1.4` (hardened `LabSwitch`, clean `SIGTERM` stop, POSIX-quoted `guest exec`).
- Head-to-head 2-VM Linux `7.3.9-0-virt` benchmarks (64 keep-alive conns, 238 MB seed DB, 0% errors): `twelve-al io_uring` reached **43,839 req/s** `/feed` & **116,125 req/s** `/posts/250k` (matching/beating `#74 c-epoll-74`), while `twelve-aemihttp ioUring` reached **28.7–31.7k req/s** (`36.8–38.7 µs/req`, **1.7–1.9× faster** than `posixEpoll`) on 1w and **40,391 req/s** on 2w — with zero `-Ounchecked`, zero `-enforce-exclusivity=unchecked`, and zero unsafe B-tree hacks.
