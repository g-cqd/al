#!/usr/bin/env bash
# install.sh — Install the relocatable `al` toolchain (al, al-bench, share/al/std) into PREFIX.
#
# Usage:
#   bash install.sh                      # installs into ~/.local (or $PREFIX)
#   PREFIX=/opt/al bash install.sh       # installs into /opt/al
#   bash install.sh --uninstall          # removes installed files from $PREFIX
#   curl -fsSL https://raw.githubusercontent.com/g-cqd/al/main/install.sh | bash
set -euo pipefail

PREFIX="${PREFIX:-$HOME/.local}"
REPO_URL="${AL_REPO_URL:-https://github.com/g-cqd/al.git}"
REF="${AL_REF:-main}"
UNINSTALL=0

for arg in "$@"; do
    case "$arg" in
        --prefix=*) PREFIX="${arg#*=}" ;;
        --uninstall) UNINSTALL=1 ;;
        -h|--help)
            echo "Usage: bash install.sh [--prefix=/path] [--uninstall]"
            exit 0
            ;;
        *)
            echo "install.sh: unknown option: $arg" >&2
            exit 1
            ;;
    esac
done

if [[ "$UNINSTALL" -eq 1 ]]; then
    rm -f "$PREFIX/bin/al" "$PREFIX/bin/al-bench"
    rm -rf "$PREFIX/share/al"
    echo "al uninstalled from $PREFIX"
    exit 0
fi

TMP_CLONE=""
cleanup() {
    if [[ -n "$TMP_CLONE" && -d "$TMP_CLONE" ]]; then
        rm -rf "$TMP_CLONE"
    fi
}
trap cleanup EXIT

SCRIPT_DIR=""
if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fi

if [[ -n "$SCRIPT_DIR" && -f "$SCRIPT_DIR/seed/bootstrap.sh" && -d "$SCRIPT_DIR/std" ]]; then
    SRC_ROOT="$SCRIPT_DIR"
else
    TMP_CLONE="$(mktemp -d /tmp/al-install.XXXXXX)"
    echo "=== Cloning al ($REF) ==="
    git clone --depth 1 --branch "$REF" "$REPO_URL" "$TMP_CLONE/al"
    SRC_ROOT="$TMP_CLONE/al"
fi

echo "=== Bootstrapping al (Stage-0 -> Stage-2 fixed point) ==="
bash "$SRC_ROOT/seed/bootstrap.sh" "$SRC_ROOT/build/al"

echo "=== Building al-bench ==="
(cd "$SRC_ROOT" && ./build/al build -O3 --auto std/bench/cli.al -o build/al-bench)

echo "=== Installing into $PREFIX ==="
mkdir -p "$PREFIX/bin" "$PREFIX/share/al"
rm -f "$PREFIX/bin/al" "$PREFIX/bin/al-bench"
cp "$SRC_ROOT/build/al" "$PREFIX/bin/al"
cp "$SRC_ROOT/build/al-bench" "$PREFIX/bin/al-bench"
chmod 755 "$PREFIX/bin/al" "$PREFIX/bin/al-bench"
rm -rf "$PREFIX/share/al/std"
cp -R "$SRC_ROOT/std" "$PREFIX/share/al/std"

echo "=== Verifying installation (al doctor) ==="
"$PREFIX/bin/al" doctor

case ":$PATH:" in
    *":$PREFIX/bin:"*) ;;
    *)
        echo ""
        echo "Add $PREFIX/bin to your PATH:"
        echo "  export PATH=\"$PREFIX/bin:\$PATH\""
        ;;
esac
