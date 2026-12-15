# Threat Model for `al`

## Scope & Assets

`al` is a compiled, formally verified systems programming language toolchain comprising:
- **Frontend & Static Analysis:** `AlLex` (backed by pure-`al` `CAlBootstrap`), `AlParse`, `AlCheck`, `AlLint` (backed by pure-`al` `CAlBootstrap`), `AlVerify` (`FormalSAT` `QF_BV`/`QF_ABV` + `AemiFormal.Symbolic` IC3 + `RUPChecker`).
- **Codegen & Object Backends:** Lane 1 direct ARM64/x86-64/WASM + pure-`al` Mach-O/ELF64 (`AlEmitObject`), Lane 2 LLVM IR (`AlEmitLLVM` with optional whole-program LTO via `llvm-link`/`opt`/`llc`), Lane 3 freestanding C11 (`AlEmitC`), Apple Silicon Metal GPU (`AlEmitMetal`), Swift 6 bindings (`AlBindgenSwift`), plus `al dev` `MAP_JIT` hot reload.
- **Package, Supply-Chain & Disk-Cache Boundary:** `AlPackage` (`al.toml` capability manifests, `CapabilitySATSolver`, `DependencyLockfile` bijection check, `BuildCache` `ALBC1` SHA-256 authenticated `.bin`/`.almod` cache, `SbomGenerator`), `ProofCache` (versioned SHA-256 integrity envelope with `flock` merge-on-save and LRU eviction), and `TrustBoundaryAuditor` (allow-listed external SMT solver verification).
- **Standard Library (`stdlib/` — 103 modules):**
  - Core, memory, collections (`Dictionary<K, V>` OS-CSPRNG keyed SipHash-1-3 SwissTable, `Array`, `String` 24-byte SSO, `Ring`, `Arena`, `IteratorProtocol`/`Sequence`), SIMD, concurrency/actors/supervision.
  - Networking & protocols: POSIX/TCP/UDP/kqueue reactor, HTTP/0.9, HTTP/1.1, RFC 9113 HTTP/2 + RFC 7541 HPACK, RFC 8446 TLS 1.3 record layer + PQ hybrid `X25519MLKEM768`, RFC 9000/9001 QUIC v1 + RFC 9204 QPACK + HTTP/3, RFC 6455 WebSocket, WHATWG SSE.
  - Cryptography (`constant_time` + stack/heap `ConstantTime.wipe`): `X25519`, `AES-128-GCM` (ARMv8.2-A `aese`/`aesmc` + SP 800-38D), `ChaCha20-Poly1305`, `ML-KEM-768`, `SHA-256`/`HMAC-SHA256`, `SHA-1`, `Keccak`/`SHA-3`, `BLAKE2b`, `Argon2`, `SipHash-1-3`, `CSPRNG`.
  - Filesystem/atomic staging (`O_EXCL | O_NOFOLLOW | O_CLOEXEC`), Apple Silicon Metal GPU, exact financial `Decimal64`, constrained physical units, and deterministic testing/clock seams.

## Inputs & Trust Boundaries

| Input / Boundary | Trust Level | Enforced Limits & Controls |
|---|---|---|
| Untrusted `.al` source files & third-party packages | Untrusted | Context-free bounded lexer & iterative Pratt parser with depth caps; `AlCheck` enforces linearity (including early `return`, `throw`, and loop bodies), non-escaping closures, call-site `mut` exclusivity, cross-module private field visibility, `effects no_alloc`/`no_recursion`, and `sealed` prohibition of `RawBuf`/`ObjC`/`unsafe { ... }`. |
| Package manifests & lockfiles (`al.toml`, `al.lock`) | Untrusted | Strict identifier validation (`al pkg init` + artifact path containment rejecting symlink escapes); explicit capability allow-lists audited against AST effects; `CapabilitySATSolver` + `DirectedGraphAnalyzer` reject undeclared effects and import cycles; `DependencyLockfile` enforces an exact bijection between resolved package nodes and `al.lock` SHA-256 content digests; `al pkg sbom` emits CycloneDX 1.5 SBOMs. |
| On-disk caches (`~/.cache/al/proofs.json`, `.al-cache/*.{bin,almod}`) | Local-Untrusted | `ProofCache` wraps entries in a versioned SHA-256 integrity envelope (`ALPC2`), merges concurrently under `flock`, caps entries via LRU (16,384), and **never** serves cached proofs under `--certify-rup`. `BuildCache` wraps both `.bin` and `.almod` entries in `ALBC1` key-bound SHA-256 envelopes verified in constant time and prunes both extensions under LRU byte budgets. |
| Secret cryptographic inputs (`secret T`) | Confidential | `AlCheck` rejects secret branches, secret indices, secret loop bounds, and passing `secret` values into non-`constant_time` callees; `LLVMEmitter` emits `speculative_load_hardening` + platform barriers (ARM64 `DIT`/`CSDB`, x86-64 `lfence`) + inline-asm `csel`/`cmovne` select; `ConstantTimeIRAuditor` verifies IR and compiled `.o` disassembly; `ConstantTime.wipe` scrubs stack/mmap secret buffers. |
| Formal verification & external SMT audit (`spec { ... }`) | High-Assurance | `AlVerify` proves `QF_BV`/`QF_ABV` arithmetic/bounds/loop-havoc obligations and IC3 `session` reachability; `effects unsafe` functions are never stamped `proven`; `--certify-rup` forces live `SMTSolver.checkCertified` + `RUPChecker` verification; `TrustBoundaryAuditor.verifyExternalSMT` restricts solvers to an allow-list (`z3`, `bitwuzla`, `cvc5`), requires every output line to match `unsat` with exact `(check-sat)` multiplicity, and hashes provenance with SHA-256. |
| Whole-program LTO (`al pkg build --lto`) & native FFI | High-Risk Boundary | Only verified object/bitcode units from the current workspace build participate in LTO (`llvm-link` -> `opt -O3` -> `llc`); `native fun` POSIX/Darwin syscalls carry defensive runtime bounds checks even for `draft` callers; `StagedFile` uses `O_CREAT \| O_EXCL \| O_NOFOLLOW \| O_CLOEXEC`. |
| Unproven safe-mode code (`policy < .proven && spec == nil`) | Bounded-Safe | `LLVMEmitter` emits runtime `@llvm.trap()` checks on `Span<T>` indexing, division/modulo by zero, `calloc`/`mmap` allocation failures, and `mmap` size-multiply overflow; traps are elided only when statically verified. |

## Explicit Out-of-Scope / Residual Risks

- `native fun` C FFI symbols, `RawBuf.*`/`UnsafeRawBuffer.*`, `unsafe { ... }` blocks, and `ObjC.*` cross the verified trust boundary and must be audited explicitly via `al audit <dir>` (which inventories every FFI import and raw-memory site with SHA-256 provenance digests).
- On-disk caches (`proofs.json`, `.al-cache`) use unkeyed SHA-256 integrity envelopes to detect corruption, truncation, and naive tampering; a local attacker with write access to the user's cache directory who can also compute SHA-256 can still forge cache files, so high-assurance CI/release builds should pass `--certify-rup` (which bypasses disk proof caches completely) or disable caching (`--no-proof-cache`).
- Hardware microarchitectural side channels beyond software-visible constant-time execution (e.g., Apple Silicon DMP/GoFetch data-dependent prefetching, physical EM/power fault injection) depend on OS/CPU mitigations (`DIT`/DOITM) and algorithm-level countermeasures.
- `al dev` `MAP_JIT` hot reload is strictly a local development feature (`--freeze` disables dynamic dispatch for production builds).

## Holding Tests

- `SecurityAuditRemediationTests`: `ProofCache` poisoning rejection, `--certify-rup` live-solver enforcement, `flock` merge & LRU cap, `al.lock` bijection enforcement, `TrustBoundaryAuditor.verifyExternalSMT` solver allow-list & strict multi-line `unsat` validation, `al pkg init` injection rejection, `.almod` `ALBC1` envelope authentication & pruning, `ProofReceipt.toReceiptJSON` escaping.
- `CoverageAndHardeningTests` & `InstitutionalAssuranceTests`: non-escaping closures, linear exit safety, inter-procedural `secret` taint, SLH + platform CT barriers, `effects no_alloc`/`no_recursion`, Boogie/Dafny loop havoc, `sealed` quarantine, `@llvm.trap()` insertion/elision, `TrustBoundaryAuditor` SMT-LIB2 export, `ConstantTimeIRAuditor`, MC/DC RTM, and CycloneDX 1.5 SBOM generation.
- `HTTP2AndStdlibHardeningTests` & `TLS13QuicHttp3AndWebSocketTests`: RFC/NIST protocol & crypto adversarial vectors, HTTP smuggling/padding/key-phase/Close-frame checks, symlink & POSIX FFI bounds guards.
- `SelfHostTests` & `StdlibTests`: 0-drift `CAlBootstrap` seed check, pure-`al` `al1 == al2` fixed point, and lint + `FormalSAT` proof + native execution across the `stdlib/` corpus.
