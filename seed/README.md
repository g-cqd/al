# Pure-`al` Reproducible Bootstrap Seed (`seed/`)

This directory provides the reproducible bootstrap chain for the self-hosted `al` compiler with no dependency on a prior `al` or Swift binary.

## Artifacts

- **`al_seed.c.gz`**: Timestamp-free gzip-compressed (`gzip -9 -n`) ANSI C11 snapshot emitted by `al emit-c --auto compiler/driver/al_pure_cli.al`. Compiles cleanly under `-std=c11 -Wall -Wextra -Werror` with Apple Clang, Homebrew LLVM Clang, and GNU GCC.
- **`al_seed.sha256`**: SHA-256 digest of the uncompressed `al_seed.c` file.
- **`bootstrap.sh`**: Verifies `al_seed.sha256`, compiles Stage 0 with any POSIX C11 compiler, builds Stage 1 and Stage 2 of `compiler/driver/al_pure_cli.al`, and asserts `SHA-256(stage1.o) == SHA-256(stage2.o)`.
- **`verify_ddc.sh`**: Runs 3-compiler Wheeler Diverse Double-Compiling (DDC) across Apple Clang, Homebrew LLVM Clang, and GNU GCC, confirming that every independent bootstrap chain converges to the same bit-identical Stage-2 object file.

## Usage

```sh
# Bootstrap the native pure-al compiler binary -> build/al
bash seed/bootstrap.sh build/al

# Run 3-compiler Wheeler Diverse Double-Compiling verification
bash seed/verify_ddc.sh
```
