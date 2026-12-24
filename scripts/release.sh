#!/usr/bin/env bash
# scripts/release.sh — Canonical reproducible release pipeline for `al`.
#
# Runs the same build -> verify -> package -> checksum pipeline used by `al release`,
# plus `al`'s own Stage-0 -> Stage-2 Wheeler DDC seed bootstrap and full verification gate.
#
# Usage:
#   bash scripts/release.sh                 # verify gate + package dist/al-<ver>-<os>-<arch>.tar.gz
#   bash scripts/release.sh --skip-gate     # bootstrap + build + package (fast local packaging check)
set -euo pipefail

cd "$(dirname "$0")/.."
SKIP_GATE=0
OUT_DIR="dist"

for arg in "$@"; do
    case "$arg" in
        --skip-gate) SKIP_GATE=1 ;;
        --out=*) OUT_DIR="${arg#*=}" ;;
        -h|--help)
            echo "Usage: bash scripts/release.sh [--skip-gate] [--out=dist]"
            exit 0
            ;;
        *)
            echo "release.sh: unknown option: $arg" >&2
            exit 1
            ;;
    esac
done

if [[ -z "$OUT_DIR" || "$OUT_DIR" == "/" || "$OUT_DIR" == -* ]]; then
    echo "release.sh: unsafe --out directory '$OUT_DIR'" >&2
    exit 1
fi

VERSION="$(awk '
    /^\[package\]/ { in_pkg = 1; next }
    /^\[/ { in_pkg = 0 }
    in_pkg && /^version *=/ {
        gsub(/^[^"]*"|".*$/, "")
        print
        exit
    }
' al.toml)"
if [[ -z "$VERSION" ]]; then
    echo "release.sh: failed to parse [package].version from al.toml" >&2
    exit 1
fi

OS_NAME="$(uname -s | tr '[:upper:]' '[:lower:]')"
ARCH_NAME="$(uname -m)"
STAGE_NAME="al-${VERSION}-${OS_NAME}-${ARCH_NAME}"

echo "=== [1/4] Verifying toolchain & fixed-point bootstrap ==="
if [[ "$SKIP_GATE" -eq 1 ]]; then
    bash seed/bootstrap.sh build/al
else
    bash scripts/gate.sh
fi

echo "=== [2/4] Building al-bench & running al doctor ==="
./build/al build -O3 --auto std/bench/cli.al -o build/al-bench
./build/al doctor

echo "=== [3/4] Staging relocatable release prefix ($STAGE_NAME) ==="
mkdir -p -- "$OUT_DIR"
rm -rf -- "${OUT_DIR:?}/${STAGE_NAME:?}" "${OUT_DIR:?}/${STAGE_NAME:?}.tar.gz"
mkdir -p -- "$OUT_DIR/$STAGE_NAME/bin" "$OUT_DIR/$STAGE_NAME/share/al"
cp -- build/al "$OUT_DIR/$STAGE_NAME/bin/al"
cp -- build/al-bench "$OUT_DIR/$STAGE_NAME/bin/al-bench"
chmod 755 -- "$OUT_DIR/$STAGE_NAME/bin/al" "$OUT_DIR/$STAGE_NAME/bin/al-bench"
cp -R -- std "$OUT_DIR/$STAGE_NAME/share/al/std"
cp -- LICENSE README.md CHANGELOG.md install.sh "$OUT_DIR/$STAGE_NAME/"

echo "=== [4/4] Archiving & computing SHA-256 ==="
tar -czf "$OUT_DIR/${STAGE_NAME}.tar.gz" -C "$OUT_DIR" -- "$STAGE_NAME"
rm -rf -- "${OUT_DIR:?}/${STAGE_NAME:?}"
if command -v sha256sum >/dev/null 2>&1; then
    (cd "$OUT_DIR" && sha256sum "${STAGE_NAME}.tar.gz" > "${STAGE_NAME}.sha256")
else
    (cd "$OUT_DIR" && shasum -a 256 "${STAGE_NAME}.tar.gz" > "${STAGE_NAME}.sha256")
fi
cat "$OUT_DIR/${STAGE_NAME}.sha256"
echo "Release artifact ready: $OUT_DIR/${STAGE_NAME}.tar.gz"
