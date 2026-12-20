# Conformance of `std` against the Aemi family

`al`'s `std/text/json*`, `std/serialization/protobuf/*`, `std/http/{h1,h2,validation,headers}` and the shared blocks in `std/core/*`
are checked against the Swift reference packages **in both directions**: every disagreement found by a differential test was
fixed on the side that was wrong (Swift fixes are in `family/AemiHTTP`; `al` fixes are in this tree), each with a regression test
that fails without the fix.

Run everything: `conformance/run-all.sh` (needs the Swift packages in `$FAMILY`, default `~/Developer/family`; set
`PROTOBUF_SOURCE=<protobuf checkout with build/conformance_test_runner>` to include the official protobuf suite).
Each step prints one `PASS`/`FAIL` line with its evidence; the script exits non-zero on any failure.

## Scope matrix

| Scope | Ported to `std` and differential-tested | Reference-only (Swift) evidence | Not ported (out of scope here) |
|---|---|---|---|
| **JSON** (`AemiJSON`) | Strict RFC 8259 parser to a flat tape (`std/core/tape`, `std/text/json`), string decode/encode, compact writer (`json_writer`), RFC 6901 JSON Pointer, member/element lookup and exact `Int64` reads (`json_query`; 320k differential pairs, 0 mismatches) | JSONTestSuite (318 files): `y_` 95/95 accepted, `n_` 188/188 rejected | JSON5/JSONC, JSON Patch/Path/Relative Pointer, schema validation, `Codable` layer, SIMD structural scanner |
| **HTTP/1 + HPACK** (`AemiHTTP`) | Request-head parser, chunked decoder (extensions + trailers), status lines, HPACK decoder/encoder, Host/target validation, server connection cap | RFC 7541 Appendix C.3–C.6; `HTTP1Tests` + `HTTPCoreTests` | HTTP/2 frame/connection state machine, HTTP/3/QPACK, WebSocket, TLS, client, routing/middleware |
| **Protobuf** (`AemiProtobuf`) | Wire format: varint, zig-zag, tags, fixed32/64, length-delimited, group-aware message index, typed field access (last occurrence wins, packed varint/zig-zag/fixed decoding with the reference int32/sint32 widths; 90k differential lookups, 0 mismatches) (`std/serialization/protobuf`) | Official `conformance_test_runner`: 5647 + 909 passed, 0 failures, empty failure list (Swift testee) | Schema/descriptors (`AemiProtobufSchema`, 5.9k lines), generated-message runtime, reflection, JSON mapping, text format, `Any`/well-known types, proto2 extensions; `al` is **not** a conformance-suite testee |
| **Serialization** (`AemiSerialization`) | JSON encode path only (byte-identical `encodedBytes` for integer/no-duplicate-key documents) | – | Macro/`Codable`-style adapters, TOML/YAML/CSV |
| **Aemi** (standalone) | – (only the generic `Endian`, `Bytes`, `ASCII`, `TapeSlot` blocks that the ports share) | – | Everything else |

"Conformance" in this table means: agreement with the reference on the ported surface plus the evidence listed. It is **not** a claim
that the un-ported surface exists in `al`.

## Evidence (all in `conformance/`)

| Check | Result |
|---|---|
| JSONTestSuite, AemiJSON vs `al` | 318/318 identical verdicts (including the 35 `i_` files) |
| JSON verdict + decoded-value fuzz (`fuzz_json.py`, seeds 1–6, 11–13) | ~830k mutated documents, 0 mismatches |
| JSON SIMD-alignment sweep (`sweep_json.py`) | 18,354 documents, tokens at every offset 0…160, 0 mismatches |
| JSON encode (`ser_diff_json.py`) | 4 corpora (318k docs): all integer/no-duplicate-key documents byte-identical, the rest semantically equal, 0 mismatches |
| HPACK RFC 7541 C.3–C.6 | both implementations pass every request/response series |
| HPACK fuzz decode (`diff_hpack.sh`, Huffman encoder built from RFC Appendix B) | >200k connections over table sizes 0/64/256/4096, 0 mismatches |
| HPACK independent model encoder (`model_hpack.py`) | both decoders reproduce the model's header lists exactly, 7 table sizes |
| HPACK cross-encode/decode | 20k header lists each way round-trip |
| HTTP/1 request-head corpus (`h1_corpus.py`) | 187 RFC-annotated cases: AemiHTTP 187, `al` 187, mutual agreement 187 |
| HTTP/1 mutation fuzz (`fuzz_h1.py`) | ≥480k mutated heads, 0 mismatches (verdict, method, target, version, framing, Content-Length, consumed bytes, header list) |
| HTTP/1 chunked corpus + fuzz (`chunk_diff.py`) | 36 RFC cases + ≥800k mutated bodies, 0 mismatches |
| Status-line table | `al` reason phrases == AemiHTTP `HTTPStatus` table |
| Protobuf wire (`pb_diff.py`, `pb_enc_diff.py`) | independent Python encoder → both decoders agree with the model on all valid messages; mutated + hand-made malformed inputs: identical verdict and index; encoders byte-identical |
| Official protobuf conformance suite | `AemiProtobuf`: 5647 successes + 909 successes, 0 unexpected failures |
| `al verify` | zero failed obligations in every new or touched std file |
| `al test` | stage-0 compiler and the self-hosted `al_pure` compiler |
| `bootstrap/selfhost_verify.sh` | passes (fixed point + cross-check) |

## Bugs found and fixed

**Swift (`family/AemiHTTP`)** — regressions in `RequestLineConformanceRegressionTests`, `ChunkExtensionConformanceTests`, `FieldValueSWARRegressionTests`:

- HTTP/1.x minors above 1 skipped the HTTP/1.1 rules (mandatory `Host`, `Transfer-Encoding`); a major other than 1 was accepted (RFC 9112 §2.3). `a5970e31`
- Request-target accepted `#` and non-ASCII octets; four request-target forms were not enforced (`GET evil`, `GET *`, `CONNECT /x`, `GET host:port` accepted); only http(s) absolute targets were compared with `Host`. `a5970e31`, `0345ca9e`
- `Host` was validated only for HTTP/1.1: HTTP/1.0 accepted an invalid or duplicated `Host`; `%` in a reg-name was not checked as pct-encoding (RFC 9110 §7.2, RFC 3986). `d4b61656`
- Empty list elements in `Transfer-Encoding` made a valid request fail (RFC 9110 §5.6.1.2); a leading empty line before the request line was not skipped (RFC 9112 §2.2). `a5970e31`
- **SWAR field-value validator rejected valid values**: an HTAB followed by SP in a value of ≥ 8 octets read as a control character (borrow across octets in the has-less trick). Exhaustive regression over adjacent octet pairs and every offset/length. `fc9327ab`
- Chunk extensions: control octets and empty names were accepted (smuggling-relevant) while legal whitespace around `;` and `=` was refused (RFC 9112 §7.1.1). `fa89c042`

**Linux (found by running in Linux 7.3 guests; commits in `Aemi`, `AemiHTTP`, `VMRunner`)** — each fix has a regression test or a guest-run proof:

- `CAemiCPU` hard-included `<asm/hwcap.h>` (absent on musl): the whole dependency graph failed to build; regression compares `aemi_cpu_features()` with `/proc/cpuinfo` (14/14 in a guest).
- `AemiKernel.DetachedThread` assumed an integer `pthread_t`; 40 sources imported Glibc without Musl; `SOCK_*`/`EPOLL*` are enums on glibc but integers on musl (`cInt32`/`cUInt32`, unit-tested); `cmsg_len`/`msg_controllen` widths differ.
- `AdminControlPlane.sendRequest` returned a dead descriptor on musl (no Musl branch) and always threw there.
- Cross-building from macOS compiled Darwin-only sources, because `Package.swift` evaluates on the host (`AEMI_TARGET_LINUX=1`).
- `io_uring` primitive (`AemiIOURing`): a reaping loop stalled at the completion-queue size (8 of 40 completions) until the ring requested a larger CQ and `drainCompletions` flushed kernel-held overflow; the failing scenario is a regression test and passed in a guest afterwards.
- `vmr guest switch` was accidentally renamed `guest-switch-command` by a refactor; two tests now run the real binary.

**`al` (`std`)** — regressions in `parser.al`, `validation.al`, `hpack.al`, `hpack_codec.al`, `chunked.al`, `serializer.al`, `json.al`:

- JSON: lone or inverted `\uD800`-class surrogate escapes accepted; leading BOM rejected; `\b`/`\f` escaped as `\u00xx`.
- HPACK: more than two table-size updates per block accepted; non-minimal prefix integers refused (RFC 7541 §4.2, §5.1).
- HTTP/1: extension methods answered 400 instead of 501; empty `Host` refused; duplicate `Host` accepted on HTTP/1.0; `Content-Length: 5, 5` refused; empty `Transfer-Encoding` elements refused; request-target forms, fragment, scheme grammar (RFC 3986 §3.1) and reg-name pct-encoding not enforced.
- Chunked: trailers were rejected; BWS around `;`/`=` refused; empty extension names accepted. Reason phrases for 431/500/505 differed from RFC 9110.
- Server: per-worker connection cap 256 → 16,384; 201/204/401/403/405 status lines (previously `500`).
- Self-hosted compiler (`bootstrap`): string literals decoded only `\n \" \\`, so `"\r\n"` produced the letters `r` and `n`; fixed with regression `sh28_string_escapes`.

No bug was found in `AemiJSON`, `AemiProtobuf`'s wire layer, or the HPACK decoder of `AemiHTTP`.

## Known divergences and open issues (not fixed)

- `AemiHTTP`'s `HeaderField` stores `String`s, so non-UTF-8 header octets (legal obs-text, RFC 9110 §5.5) are replaced with U+FFFD; `al` keeps the bytes. The differential harness normalizes this.
- `al` applies body-size policy (`maximumBodyBytes` = 16 MiB) while parsing the head and bounds a chunked body at 1,000,000 bytes (proof bound); AemiHTTP applies its limits when reading the body. These are policy bounds, not grammar differences, and are excluded from the fuzz comparisons.
- **`al_pure` emits invalid LLVM for a module graph that mixes `Simd16<u8>.load/store` (a new `BulkCopy` module) with the `Simd16<u8>.splat` calls in `std.text.utf8` / `std.http.h1.head_scan`** (`Simd16__splat(i64 10)` against an `i8` signature; each file passes alone; stage-0 is correct). It broke `conn_slab.al` under `selfhost_verify.sh` and was found by the gate, then avoided: `Bytes.copy` copies 32 bytes per step with plain `u64` loads and stores, which is as fast (724 ns vs 690 ns for AemiHTTP) and needs no intrinsic. The compiler bug is not fixed (the pure lowering matches intrinsics through hand-written token tables in `bootstrap/emit/llvm_lower_expr.al`); it blocks any `Simd16` load/store in code reachable from those files, including a SIMD JSON string scan.
- `al_pure` (self-hosted compiler) miscompiles `Span<u16>` and `Span<i32>` (reads/writes truncated; `Span<u8>/<u32>/<u64>` are fine; stage-0 is correct). No std file in this change depends on them.

## Performance (same inputs, same machine, release builds; medians of 9 runs; not a throughput claim for either server)

| Operation | `al` | Swift | Ratio |
|---|---|---|---|
| HTTP/1 request-head parse, 11-header browser request (1.1 KB) | ≈ 0.93 µs | ≈ 3.0 µs | al ≈ 3.2× faster |
| HPACK decode, 11-field block with fresh table | ≈ 7 µs (noisy) | ≈ 8 µs (noisy) | inconclusive: machine load avg 12–35 on 10 cores |
| Chunked decode, 8 × 1 KiB chunks + trailer | 727 ns (was 3,032 before `BulkCopy`) | 690 ns | al 1.04× (parity), 48 samples each, load 13 |
| JSON tape parse, 3 corpora (records / unicode / numbers) | 780 / 600 / 880 MB/s | 970 / 356 / 990 MB/s | al 0.80× / 1.7× / 0.89×; two string-scan changes (SWAR skip, hot-path reorder) were measured and rejected |

Tail-latency claims are only made when `vm.loadavg` is below the core count; see the HTTP server benchmark in `_sandbox/twelve-dollar`.

## Linux guests and io_uring (measured, not a claim of speed-up)

Two Linux 7.3.9 aarch64 guests (2 CPUs, 1 GiB) on a lab network (`vmr guest switch`, a user-space switch on the Mac: it bounds throughput). `httpd-example` is cross-built for `aarch64-swift-linux-musl`; a static C load generator runs in guest 2 against guest 1.

| Run (64 keep-alive connections, 10 s, 3 rounds interleaved) | requests/s | p99 |
|---|---|---|
| `posixEpoll` | 41,299 / 38,149 / 41,274 | 2.1 / 4.3 / 2.7 ms |
| `ioUring` | 40,473 / 23,470 / 21,972 | 2.7 / 21.1 / 18.6 ms |

Connection churn (32 connections, close and reopen every response, ~65–80k connections per run, 4 runs): 0 errors on both backbones, 6.4–8.2k requests/s each; after 65k cycles the `ioUring` server held 12 descriptors (11 idle), so no descriptor leaks. Host load average was 10–15 on 10 cores, so rounds 2 and 3 are noisy: **io_uring did not beat epoll here and may be slower**; the backbone stays opt-in. Zero errors over ~1.2M requests.

The `.ioUring` backbone lives on the local branch `AemiHTTP/feat/io-uring-backbone` (it needs `Aemi` tagged with `AemiIOURing` and a repin before it can be on `main`; it was merged and reverted once for that reason).

## Scope honesty

`AemiSerialization` is covered only for its JSON encode path; `Aemi` (standalone) is not ported; no `al` io_uring work exists (al has no Linux backend yet).
