#!/usr/bin/env bash
# Platform-aware Executable Docs verifier for `std/`:
# - On macOS ARM64: runs `./build/al doc --verify std/` across ALL stdlib modules (incl. Metal/ObjC/ARMv8).
# - On Linux x86-64: runs `./build/al doc --verify` on every cross-platform stdlib module and
#   `./build/al verify --auto` on the explicit allowlist of macOS-only / ARM64-only / Linux-ORC-libgcc modules.
set -euo pipefail

AL="${1:-./build/al}"
OS="$(uname -s)"
ARCH="$(uname -m)"

if [ "$OS" = "Darwin" ] && [ "$ARCH" = "arm64" ]; then
    exec "$AL" doc --verify std/
fi

# Explicit host-excluded modules on Linux x86-64:
# - macOS ObjC/Metal/CGS/Darwin locks: metal_ml, render_backend, menu_dsl, sf_symbols, sync, task
# - ARMv8 SHA2/AES intrinsics: sha256, hmac, hkdf, aes_gcm
# - Linux ORC JIT missing libgcc __divti3: wide_int
is_host_excluded() {
    case "$1" in
        std/ml/metal_ml.al|std/ui/window/render_backend.al|std/ui/dsl/menu_dsl.al|\
        std/graphics/vector/sf_symbols.al|std/concurrency/sync.al|std/concurrency/task.al|\
        std/crypto/sha256.al|std/crypto/hmac.al|std/crypto/hkdf.al|std/crypto/aes_gcm.al|\
        std/math/wide_int.al)
            return 0 ;;
        *)
            return 1 ;;
    esac
}

pass=0
verified_only=0
fail=0

while IFS= read -r f; do
    if is_host_excluded "$f"; then
        if "$AL" verify --auto "$f" >/dev/null 2>&1; then
            verified_only=$((verified_only + 1))
        else
            echo "FAIL-VERIFY $f"
            fail=$((fail + 1))
        fi
    else
        if "$AL" doc --verify "$f" >/dev/null 2>&1; then
            pass=$((pass + 1))
        else
            echo "FAIL-DOCTEST $f"
            "$AL" doc --verify "$f" || true
            fail=$((fail + 1))
        fi
    fi
done < <(grep -rl '///.*```al' std/ | sort)

echo "verify_docs_std ($OS/$ARCH): $pass doctest-passed, $verified_only static-verified (host-excluded), $fail failed"
[ "$fail" -eq 0 ]
