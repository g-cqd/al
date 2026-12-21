# Pure-`al` Reproducible Bootstrap Seed (`seed/`)

This directory provides a **zero-Swift** reproducible bootstrap chain for the pure-`al` self-hosting compiler.

## Artifacts
- **`al_seed.c.gz`**: Gzip-compressed (`gzip -n -9`, timestamp-free) ANSI C11 snapshot emitted directly by `al_pure emit-c --auto` from the pure-`al` compiler sources (`-std=c11 -Wall -Wextra -Werror` clean across Apple Clang 21, Homebrew LLVM Clang 23, and GNU GCC 16).
- **`al_seed.sha256`**: Canonical SHA-256 digest of the uncompressed `al_seed.c`.
- **`bootstrap.sh`**: Builds Stage-0 from `al_seed.c.gz` with any POSIX C11 compiler, compiles pure-`al` Stage-1 → Stage-2, and asserts `SHA-256(stage1.o) == SHA-256(stage2.o)`.
- **`verify_ddc.sh`**: Runs **3-Compiler Wheeler Diverse Double-Compiling (DDC)** across Apple Clang, Homebrew LLVM Clang, and GNU GCC, proving all independent bootstrap chains converge to the exact same bit-identical Stage-2 native object file.

## Usage
```bash
# Bootstrap native pure-al compiler binary -> build/al (ZERO Swift required!)
bash seed/bootstrap.sh build/al

# Run 3-compiler Wheeler Diverse Double-Compiling verification
bash seed/verify_ddc.sh
```
