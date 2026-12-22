# Security Policy

## Scope

`al` is a self-hosted compiled systems programming language, formal verifier, constant-time binary certifier (`al cert-ct`), and standard library (including cryptography, HTTP/1–3, QUIC, TLS 1.3, and parsers). The compiler and standard library make no outbound network connections of their own.

Full threat model, trust boundaries, TCB inventory, and explicit non-claims live in [`docs/THREAT_MODEL.md`](docs/THREAT_MODEL.md), and live soundness tracking lives in [`docs/SOUNDNESS_RECORD.md`](docs/SOUNDNESS_RECORD.md).

## Supported Versions

Security and soundness fixes land on `main` and the latest tagged release. Pin a specific commit SHA or tag — and verify `seed/al_seed.sha256` + `bash seed/verify_ddc.sh` — for reproducible high-assurance builds.

## Reporting a Vulnerability or Soundness Bypass

Report security vulnerabilities, constant-time side-channel leaks, or formal-verifier soundness bypasses privately via [GitHub Security Advisories](https://github.com/g-cqd/al/security/advisories/new). Do not open public issues with exploit details or sensitive material.

Please include:
- Commit SHA or release tag and platform (`macOS arm64` / `Linux x86_64`)
- Minimal `.al` reproduction (and `./build/al verify` / `./build/al cert-ct` output if applicable)
- Expected vs. observed behavior

## Response Targets (Best-Effort, Solo Maintainer)

This project is maintained by a single developer on a best-effort basis; the targets below are realistic guidelines rather than contractual SLAs:

| Milestone | Best-effort target |
| --- | --- |
| Private acknowledgement | Within **7–14 days** |
| Initial triage & severity confirmation | Within **30 days** |
| Fix & advisory — **Critical** | Within **30 days** (sooner when actively exploited) |
| Fix & advisory — **High** | Within **60–90 days** |
| Fix — **Medium / Low** | Next scheduled release, as time permits |

## Reproducible Bootstrap & Supply-Chain Verification

`al` mitigates "Trusting Trust" compiler supply-chain attacks via 3-compiler Wheeler Diverse Double-Compiling:

```sh
# 1. Verify bootstrap seed SHA-256 digest
shasum -a 256 -c seed/al_seed.sha256

# 2. Verify bit-identical Stage-2 object across Apple Clang, Homebrew LLVM Clang, GNU GCC, and Stage-2 al
bash seed/verify_ddc.sh

# 3. Verify post-RA machine-code constant-time certification on cryptographic objects
./build/al build-obj -O3 --cert-ct --split-secrets-dmp --auto std/crypto/sha256.al -o /tmp/sha256.o
./build/al cert-ct /tmp/sha256.o
```
