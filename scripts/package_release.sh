#!/usr/bin/env bash
# Packages a self-contained pure-al release archive into dist/al-<version>-<os>-<arch>.tar.gz
# (+ SHA-256 checksum) and smoke-tests extraction + `./bin/al verify --auto` in a clean temp dir.
#
# Usage:
#   bash scripts/package_release.sh [v0.37.0]
#   AL_BIN=build/al bash scripts/package_release.sh v0.37.0
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="${1:-v0.37.0}"
AL_BIN="${AL_BIN:-$ROOT/build/al}"

if [[ ! -x "$AL_BIN" ]]; then
    if [[ -x "$HOME/.local/bin/al" ]]; then
        AL_BIN="$HOME/.local/bin/al"
    else
        echo "error: compiler binary not found at $AL_BIN (run seed/bootstrap.sh build/al first)" >&2
        exit 1
    fi
fi

OS_RAW="$(uname -s | tr '[:upper:]' '[:lower:]')"
ARCH_RAW="$(uname -m)"
case "$ARCH_RAW" in
    aarch64) ARCH_RAW="arm64" ;;
    amd64)   ARCH_RAW="x86_64" ;;
esac

PKG_NAME="al-${VERSION}-${OS_RAW}-${ARCH_RAW}"
DIST_DIR="$ROOT/dist"
ARCHIVE="$DIST_DIR/${PKG_NAME}.tar.gz"
SHA_FILE="${ARCHIVE}.sha256"

TMP="$(mktemp -d /tmp/al-release-pkg.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

STAGE="$TMP/$PKG_NAME"
mkdir -p "$STAGE/bin" "$STAGE/seed" "$DIST_DIR"

echo "=== Packaging $PKG_NAME ==="
echo "Compiler : $AL_BIN"
echo "Output   : $ARCHIVE"

cp "$AL_BIN" "$STAGE/bin/al"
chmod 0755 "$STAGE/bin/al"

# Copy std/ without macOS metadata artifacts.
(cd "$ROOT" && tar -cf - --exclude='.DS_Store' std) | (cd "$STAGE" && tar -xf -)

for f in seed/al_seed.c.gz seed/al_seed.sha256 seed/bootstrap.sh seed/README.md; do
    if [[ -f "$ROOT/$f" ]]; then
        cp "$ROOT/$f" "$STAGE/$f"
    fi
done

for doc in LICENSE README.md CHANGELOG.md; do
    if [[ -f "$ROOT/$doc" ]]; then
        cp "$ROOT/$doc" "$STAGE/$doc"
    fi
done

(cd "$TMP" && COPYFILE_DISABLE=1 tar -czf "$ARCHIVE" "$PKG_NAME")

sha256_file() {
    if command -v shasum >/dev/null 2>&1; then
        shasum -a 256 "$1"
    else
        sha256sum "$1"
    fi
}

(cd "$DIST_DIR" && sha256_file "$(basename "$ARCHIVE")" > "$(basename "$SHA_FILE")")
echo "Checksum : $(cat "$SHA_FILE")"

echo "=== Smoke-testing extracted release archive in clean /tmp ==="
SMOKE="$TMP/smoke"
mkdir -p "$SMOKE"
if command -v shasum >/dev/null 2>&1; then
    (cd "$DIST_DIR" && shasum -a 256 -c "$(basename "$SHA_FILE")" >/dev/null)
else
    (cd "$DIST_DIR" && sha256sum -c "$(basename "$SHA_FILE")" >/dev/null)
fi
tar -xzf "$ARCHIVE" -C "$SMOKE"

EX_DIR="$SMOKE/$PKG_NAME"
cat > "$SMOKE/release_smoke.al" <<'AL'
proven mod release_smoke
use al.std.core.search

@budget(maxTraps: 0, maxHeapAllocs: 0)
pub fun clamp100(_ x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 10_000
    ensures result <= 100
} {
    x <= 100 ? x : 100
}

test "extracted release verifies and runs std/core/search" {
    let xs: Span<u64> = [2, 5, 9, 14, 21]
    expect(clamp100(250) == 100)
    expect(SharSearch.lowerBoundU64(xs, target: 14) == 3)
}
AL

(cd "$EX_DIR" && ./bin/al lint "$SMOKE/release_smoke.al")
(cd "$EX_DIR" && ./bin/al verify --auto "$SMOKE/release_smoke.al")
(cd "$EX_DIR" && ./bin/al test --auto "$SMOKE/release_smoke.al")

ls -lh "$ARCHIVE" "$SHA_FILE"
echo "Release smoke test PASSED: $ARCHIVE"
