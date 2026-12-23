# bSOTA Field 3: Capability-Based Package Sandboxing & Post-Link Supply-Chain Security

**Domain:** Object-Capability Security · Algebraic Effect Systems · Supply-Chain Attestation · Mach-O/ELF Binary Auditing  
**Hardware Baseline:** Apple M2 Pro (`arm64`, macOS 27.2), `build/al` (`29` external Mach-O symbols in `nm -u`).  
**Parent Index:** [`docs/architecture/bsota-blood-parity-phase30-5pass.md`](bsota-blood-parity-phase30-5pass.md).

---

## 1. Problem Formulation & The Manifest-Only Blind Spot

Modern software supply-chain compromises (npm `event-stream`, PyPI typosquats, Rust `build.rs` / transitive `unsafe` exfiltration) exploit **ambient authority**: a leaf string-parsing dependency receives full OS network, filesystem, process-spawn, and C FFI privileges simply by being linked into the binary.

Blood v0.0.19 introduces manifest-declared `caps = [...]` and `ffi_symbols = [...]` allowlists. That stops direct source-level abuse, **but leaves 3 high-severity real-world bypasses**:
1. **Transitive capability escalation:** If the root application needs `caps = ["net", "fs"]`, granting capabilities only at the root manifest still lets a leaf JSON parser use `net` or `unsafe`.
2. **Linker & C-archive smuggling:** A static library (`.a`), linker script, inline assembly, or macro-synthesized `extern "C"` declaration can pull in `_system`, `_socket`, or `_dlopen` without appearing as a naive top-level `native fun`.
3. **Lockfile drift:** Without binding capability ceilings into `al.lock` and SBOMs, a minor-version dependency update can silently expand its requested `caps = [...]` between CI runs.

---

## 2. SOTA Literature & Systems Landscape

| System / Paper | Authority Model | Enforcement Layer | Transitive Attenuation? | Binary Post-Link Check? |
| --- | --- | --- | :---: | :---: |
| **Capsicum (Watson et al., USENIX Security 2010)** | OS capability mode (`cap_enter`) | Kernel runtime | Process-level | N/A (runtime) |
| **WASI 0.2 / WebAssembly Component Model** | Explicit capability imports per component | Wasm sandbox + linker | **Yes** | Wasm import table |
| **Deno Permissions (`--allow-net=...`)** | Runtime flag allowlist | JS runtime | No (whole-process) | No |
| **Rust `cargo-geiger` / `cargo-vet` / `cackle`** | Post-hoc heuristic `unsafe` / API scan | External CLI linter | Partial (`cackle`) | Partial |
| **Blood v0.0.19** | Manifest `caps` + `ffi_symbols` allowlist | Compiler frontend | Root / package | No |
| **`al` bSOTA (Phase 30–32)** | **3-Layer Effect-Ceiling Lattice + Per-Dependency Attenuation + Post-Link Mach-O/ELF `nm -u` Binary Symbol Proof + Lockfile Cap-Digest** | **AST + Effect Verifier + Lockfile + Post-Link Binary** | **Yes (`[dependencies.x] caps <= parent`)** | **Yes (`al audit --boundaries --binary`)** |

---

## 3. Empirical Forensic Probe on `build/al`

Inspecting `build/al` directly via `nm -u build/al` confirms how small and auditable pure-`al` native binaries are:
- **Entire self-hosted `1.5 MiB` `al` compiler binary imports only `29` external Mach-O symbols** (`__exit`, `_alarm`, `_bzero`, `_calloc`, `_clock_gettime`, `_close`, `_closedir`, `_creat`, `_dlopen`, `_dlsym`, `_fchmod`, `_fork`, `_free`, `_getpid`, `_memcpy`, …) — **zero libc++ / Rust std / libuv / OpenSSL bloat!**
- For a pure `caps = []` user package (e.g., parser or crypto kernel), the allowed external symbol set shrinks to **`<= 6` pure memory/runtime primitives** (`_memcpy`, `_memset`, `_memmove`, `_bzero`, `_exit`, plus zero heap symbols when `effects no_alloc` is active!).

---

## 4. bSOTA 3-Layer Capability Architecture for `al`

### Layer 1: Algebraic Effect-Ceiling Lattice (Compile-Time Soundness)
Unify `al.toml` `[capabilities]` directly with `al`'s formally verified `effects` system as a bounded semilattice `(C, ⊑)`:
```
            ┌───────────────────── root (all) ─────────────────────┐
            │            │           │          │         │        │
          unsafe        ffi        proc        net       fs      clock/env
            │            │
       raw_ptr/asm   ffi_symbols:[...]
            └───────────────────────┬──────────────────────────────┘
                                    ⊥  (caps = [] ⇔ pure + memory-safe + no_ffi + no_io)
```
- **Rule 1 (Package Ceiling):** Every module in package `P` must satisfy `eff(fn) ⊑ caps(P)`.
- **Rule 2 (Transitive Attenuation):** For every dependency edge `P → Q`, `al pkg check` enforces `caps(Q) ⊑ granted_caps(P, Q) ⊑ caps(P)`. A leaf parser declared with `[dependencies.json_parse] caps = []` is **mathematically unable** to call `native fun`, `unsafe`, `File`, or `Socket`, even if the host app holds `caps = ["net", "fs"]`.
- **Rule 3 (Exact FFI Symbol Allowlist):** Every `native fun` import AND every `@export("sym")` must match `ffi_symbols` (and `export_symbols`) in `al.toml` (already red-TDD locked by `fixtures/verify/caps/{deny_native,deny_export,allow_ok}/`).

### Layer 2: Capability-Diff Lockfile & CycloneDX SBOM Attestation (`al.lock`)
Extend `std/tools/pkg_lock.al` and `std/tools/pkg_sbom.al` to record `cap_hash = SHA256(sorted(caps), sorted(ffi_symbols))` per dependency entry.
- Any dependency upgrade that adds a capability (e.g., `caps = []` → `caps = ["net"]`) triggers a **hard `al pkg check` capability-escalation error** unless explicitly acknowledged in `al.toml`, eliminating silent supply-chain privilege creep.

### Layer 3: Post-Link Mach-O / ELF Binary Symbol Audit (`al audit --boundaries --binary <exe>`)
Never trust source-level checks alone — close the linker/C-archive gap by inspecting the shipped binary's Mach-O `LC_SYMTAB` / ELF `.dynsym` undefined symbol table:
- Map every external undefined symbol into a capability class (e.g., `_socket`/`_connect` → `net`, `_open`/`_unlink` → `fs`, `_fork`/`_execve`/`_popen` → `proc`, `_dlopen`/`_dlsym` → `ffi`, `_malloc`/`_calloc` → `alloc`).
- Verify `binary_caps(exe) ⊑ union(manifest_caps)` and every non-runtime external symbol ∈ `ffi_symbols`.
- Emit a signed JSON certificate (`al-trust-boundary-v2`) pairing AST `unsafe`/`@export` census with verified post-link binary imports.

---

## 5. Verification & Adversarial Test Plan
- **Existing TDD (`B3`, `fixtures/verify/caps/`):** `deny_native` (`caps = []` rejects `native fun`), `deny_export` (`ffi_symbols` mismatch rejects `@export`), `allow_ok` (explicit grant passes).
- **Phase 32 Adversarial Extensions:**
  1. Transitive escalation attack (`root` has `net`, leaf dep has `caps = []` and tries `native fun socket` → MUST REJECT).
  2. Macro-hidden `unsafe` / `native fun` inside a `caps = []` package → MUST REJECT after macro expansion.
  3. Prebuilt C `.o` archive smuggling `_system` into a `caps = []` build → caught and REJECTED by Layer 3 post-link binary audit!
