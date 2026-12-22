# Conformance of `std` (Pure-`al` Gate & Aemi Differential History)

`al`'s core wire, encoding, and protocol modules are verified and tested natively by the **100% pure-`al` conformance gate (`conformance/run-all.sh`, ZERO Swift)** using `./build/al verify --auto` and `./build/al test --auto`.

Run the full pure-`al` gate:

```sh
bash conformance/run-all.sh
```

Each of the 21 core wire/protocol modules prints `[PASS]` / `[FAIL]` after passing both `al verify --auto` and `al test --auto`; the script exits non-zero on any failure.

---

## Current Pure-`al` Standard Library Coverage (`std/`)

| Domain | Ported & `proven` Modules in `std/` | Notes |
|---|---|---|
| **Core primitives** | `std/core/{bytes,endian,tape}.al`, `std/text/ascii.al` | Shared zero-allocation byte, endian, ASCII, and flat-tape primitives |
| **JSON** | `std/encoding/json/{json,writer,query,codec,json_patch,json_path,json_schema,json_simd}.al` | Strict RFC 8259 parser/writer, RFC 6901 JSON Pointer, RFC 6902 JSON Patch, JSONPath, JSON Schema, SIMD scanner, and `Codable` codec |
| **Structured text formats** | `std/encoding/{toml,yaml,kdl,csv}.al` | Pure-`al` parsers & serializers for TOML, YAML, KDL, and RFC 4180 CSV |
| **Protobuf** | `std/encoding/protobuf/{wire,index,fields,codec,proto_json,proto_schema}.al` | Wire format (varint, zig-zag, packed fields, groups, last-occurrence-wins), ProtoJSON, and Protobuf schema descriptors |
| **HTTP/1.1, HTTP/2 & HTTP/3** | `std/http/{headers,validation}.al`, `std/http/h1/{parser,chunked,serializer,head_scan}.al`, `std/http/h2/{hpack,hpack_codec,frame,connection,h2_server}.al`, `std/http/h3/{qpack,qpack_codec,frame,connection}.al`, `std/http/server/{deadline_wheel,conn_slab}.al` | RFC 9110/9112 HTTP/1.1, RFC 7541 HPACK & RFC 9113 HTTP/2, RFC 9114/9204 HTTP/3 & QPACK, and bounded server state machines |
| **TLS 1.3 & WebSocket** | `std/net/tls/` (`record`, `handshake`, `key_schedule`, `x509`), `std/http/ws/` | Pure-`al` TLS 1.3 & RFC 6455 WebSocket modules |

---

## Historical Differential Evidence (vs. Aemi Swift Reference Packages)

During the initial `std/` port, `al`'s JSON, HTTP/1 + HPACK, and Protobuf wire parsers were differentially fuzzed in both directions against the Aemi Swift reference packages (`AemiJSON`, `AemiHTTP`, `AemiProtobuf`, `AemiSerialization`). Every disagreement was fixed on the side that violated the RFC, with regression tests on both sides:

| Check | Historical Result |
|---|---|
| JSONTestSuite, `AemiJSON` vs `al` | 318/318 identical verdicts (including the 35 `i_` files) |
| JSON verdict + decoded-value fuzz (`fuzz_json.py`, seeds 1–6, 11–13) | ~830k mutated documents, 0 mismatches |
| JSON SIMD-alignment sweep (`sweep_json.py`) | 18,354 documents, tokens at every offset `0...160`, 0 mismatches |
| JSON encode (`ser_diff_json.py`) | 4 corpora (318k docs): all integer/no-duplicate-key documents byte-identical, the rest semantically equal, 0 mismatches |
| HPACK RFC 7541 Appendix C.3–C.6 | Both implementations pass every request/response series |
| HPACK fuzz decode (`diff_hpack.sh`, RFC Appendix B Huffman) | >200k connections over table sizes 0/64/256/4096, 0 mismatches |
| HPACK independent model encoder (`model_hpack.py`) | Both decoders reproduce the model's header lists exactly across 7 table sizes |
| HPACK cross-encode/decode | 20k header lists each way round-trip |
| HTTP/1 request-head corpus (`h1_corpus.py`) | 187 RFC-annotated cases: `AemiHTTP` 187, `al` 187, mutual agreement 187 |
| HTTP/1 mutation fuzz (`fuzz_h1.py`) | >=480k mutated heads, 0 mismatches (verdict, method, target, version, framing, Content-Length, consumed bytes, header list) |
| HTTP/1 chunked corpus + fuzz (`chunk_diff.py`) | 36 RFC cases + >=800k mutated bodies, 0 mismatches |
| Status-line table | `al` reason phrases == `AemiHTTP` `HTTPStatus` table |
| Protobuf wire (`pb_diff.py`, `pb_enc_diff.py`) | Independent Python encoder -> both decoders agree on all valid messages; mutated/malformed inputs match verdict and index; encoders byte-identical |
| Pure-`al` Conformance Gate (`conformance/run-all.sh`) | 21/21 PASS (`al verify --auto` + `al test --auto`, ZERO Swift) |
| Self-host & Wheeler DDC Gate (`compiler/selfhost_verify.sh`, `seed/verify_ddc.sh`) | Passes bit-identical fixed point across Apple Clang, Homebrew LLVM Clang, GNU GCC, and Stage-2 pure-`al` |

---

## Historical Bugs Found & Fixed During Differential Fuzzing

**Swift (`family/AemiHTTP`)** — regressions in `RequestLineConformanceRegressionTests`, `ChunkExtensionConformanceTests`, `FieldValueSWARRegressionTests`:

- HTTP/1.x minors above 1 skipped HTTP/1.1 rules (`Host`, `Transfer-Encoding`); major != 1 was accepted (RFC 9112 §2.3).
- Request-target accepted `#` and non-ASCII octets; four request-target forms were not enforced; only `http(s)` absolute targets were compared with `Host`.
- `Host` was validated only for HTTP/1.1 (HTTP/1.0 accepted invalid/duplicated `Host`); `%` in a reg-name was not checked as pct-encoding (RFC 9110 §7.2, RFC 3986).
- Empty list elements in `Transfer-Encoding` failed valid requests (RFC 9110 §5.6.1.2); leading empty line before the request line was not skipped (RFC 9112 §2.2).
- SWAR field-value validator rejected valid `HTAB` followed by `SP` in values >= 8 octets due to cross-octet borrow.
- Chunk extensions accepted control octets and empty names while refusing legal BWS around `;` and `=` (RFC 9112 §7.1.1).

**`al` (`std/`)** — regressions in `parser.al`, `validation.al`, `hpack.al`, `hpack_codec.al`, `chunked.al`, `serializer.al`, `json.al`:

- JSON: lone or inverted `\uD800`-class surrogate escapes accepted; leading BOM rejected; `\b`/`\f` escaped as `\u00xx`.
- HPACK: more than two table-size updates per block accepted; non-minimal prefix integers refused (RFC 7541 §4.2, §5.1).
- HTTP/1: extension methods answered 400 instead of 501; empty `Host` refused; duplicate `Host` accepted on HTTP/1.0; `Content-Length: 5, 5` refused; empty `Transfer-Encoding` elements refused; request-target forms, fragment, scheme grammar, and reg-name pct-encoding not enforced.
- Chunked: trailers rejected; BWS around `;`/`=` refused; empty extension names accepted; reason phrases for 431/500/505 fixed to match RFC 9110.
- Server: per-worker connection cap raised 256 -> 16,384; 201/204/401/403/405 status lines fixed.
- Self-hosted compiler (`compiler/`): string literal decoder fixed for `\r` and `\t` escapes (`sh28_string_escapes`).

---

## Scope Notes

- `al` applies bounded policy limits (`maximumBodyBytes` = 16 MiB while parsing the head; chunked body cap at 1,000,000 bytes for static proof bounds).
- Unlike the earlier Stage-0 era, `conformance/run-all.sh` has **zero Swift dependencies** and runs purely on `./build/al`.
- For open verifier and language gaps, see [`SOUNDNESS_RECORD.md`](SOUNDNESS_RECORD.md) and [`IMPLEMENTATION_GAPS.md`](IMPLEMENTATION_GAPS.md).
