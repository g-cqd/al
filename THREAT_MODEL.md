# Threat Model for `al`

## Scope & Assets

`al` is a compiled, formally verified systems programming language toolchain comprising:
- **Frontend & Static Analysis:** `AlLex` (backed by pure-`al` `CAlBootstrap`), `AlParse`, `AlCheck`, `AlLint` (backed by pure-`al` `CAlBootstrap`), `AlVerify` (`FormalSAT` `QF_BV` + `AemiFormal.Symbolic` IC3).
- **Codegen & Object Backends:** Lane 1 direct ARM64/x86-64/WASM + pure-`al` Mach-O/ELF64 (`AlEmitObject`), Lane 2 LLVM IR (`AlEmitLLVM`), Lane 3 freestanding C11 (`AlEmitC`), plus `al dev` `MAP_JIT` hot reload.
- **Package & Supply-Chain Boundary:** `AlPackage` (`al.toml` capability manifests, `CapabilitySATSolver`, `DependencyLockfile`, `SbomGenerator`).
- **Standard Library (`stdlib/`):** memory, collections, SIMD, POSIX/TCP I/O, Apple Silicon Metal GPU, exact financial decimal arithmetic, constrained physical units, and constant-time cryptography (`ConstantTime`, `BLAKE2b`, `Argon2`, `SHA-256`, `HMAC-SHA256`, `ChaCha20`, `ML-KEM`).

## Inputs & Trust Boundaries

| Input | Trust Level | Enforced Limits & Controls |
|---|---|---|
| Untrusted `.al` source files & third-party packages | Untrusted | Context-free bounded lexer; `AlCheck` enforces linearity (including early `return`, `throw`, and loop bodies), non-escaping closures, call-site `mut` exclusivity, `effects no_alloc`/`no_recursion`, and `sealed` quarantine of `RawBuf`/`ObjC`. |
| Package dependencies (`al.toml`) | Untrusted | Explicit capability allow-lists audited against AST effects; `CapabilitySATSolver` + `DirectedGraphAnalyzer` reject undeclared effects and import cycles; `DependencyLockfile` verifies content digests; `al pkg sbom` emits CycloneDX 1.5 SBOMs. |
| Secret cryptographic inputs (`secret T`) | Confidential | `AlCheck` rejects secret branches, secret indices, secret loop bounds, and passing `secret` values into non-`constant_time` callees; `LLVMEmitter` emits `speculative_load_hardening` + platform barriers (ARM64 `DIT`/`CSDB`, x86-64 `lfence`) + inline-asm `csel`/`cmovne` select; `ConstantTimeIRAuditor` verifies IR and compiled `.o` disassembly. |
| Formal verification conditions (`spec { ... }`) | High-Assurance | `AlVerify` proves `QF_BV` arithmetic/bounds/loop-havoc obligations and IC3 `session` reachability; `al audit --export-smt <dir> [--external-solver <z3|bitwuzla>]` exports standalone SMT-LIB2 VCs for independent verification; `ProofCache` keys include schema version + digest. |
| Unproven safe-mode code (`policy < .proven && spec == nil`) | Bounded-Safe | `LLVMEmitter` emits runtime `@llvm.trap()` checks on `Span<T>` indexing and division/modulo by zero; traps are elided only when statically verified. |

## Explicit Out-of-Scope / Residual Risks

- `native fun` C FFI symbols, `RawBuf.*`, and `ObjC.*` cross the verified trust boundary and must be audited explicitly via `al audit <dir>` (which inventories every FFI import and raw-memory site).
- Hardware microarchitectural side channels beyond software-visible constant-time execution (e.g., Apple Silicon DMP/GoFetch data-dependent prefetching, physical EM/power fault injection) depend on OS/CPU mitigations (`DIT`/DOITM) and algorithm-level countermeasures.
- `al dev` `MAP_JIT` hot reload is strictly a local development feature (`--freeze` disables dynamic dispatch for production builds).

## Holding Tests

- `CoverageAndHardeningTests`: non-escaping closures, linear exit safety on `return`/`throw`/loops, inter-procedural `secret` taint, SLH + platform CT barriers, struct/switch proofs, honest coverage reporting.
- `InstitutionalAssuranceTests`: `effects no_alloc` (transitive), `effects no_recursion` (Tarjan SCC), sound Boogie/Dafny loop havoc, `sealed` raw-memory prohibition, `@llvm.trap()` insertion/elision, call-site `mut` exclusivity, re-entrant actor serialization, `ConstantTime.select_u64` inline-asm execution, `TrustBoundaryAuditor` SMT-LIB2 export, `ConstantTimeIRAuditor`, MC/DC RTM, and CycloneDX 1.5 SBOM generation.
- `SelfHostTests`: 0-drift `CAlBootstrap` seed check (`CEmitter.emitBundle`), pure-`al` `al1 == al2` Mach-O & ELF64 fixed point, and `SsaIR` → ARM64/WASM backends.
- `StdlibTests`: lint + `FormalSAT` proof + native execution across all 38 `stdlib/` modules including NIST/RFC official crypto test vectors.
