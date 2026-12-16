#!/usr/bin/env bash
# Builds or tests the working tree in the same Linux image CI uses, with Apple's `container` CLI (no Docker needed).
#
#   scripts/linux.sh build               swift build --product al
#   scripts/linux.sh test [filter]       swift build --build-tests && swift test [--filter <filter>]
#
# The tree is mounted read-only and copied inside the container, so nothing is written to it. First run starts the container
# service and pulls the image (a few minutes). Native arm64 on Apple Silicon: it finds source-level Linux errors (missing
# imports, Darwin-only APIs, access control), not x86-64 codegen differences.
# Env: SWIFT_IMAGE (default swift:6.4.1-noble, the CI image), CPUS (8), MEMORY (16G).
set -euo pipefail

mode="${1:-build}"
filter="${2:-}"
image="${SWIFT_IMAGE:-swift:6.4.1-noble}"
root="$(cd "$(dirname "$0")/.." && pwd -P)"

command -v container > /dev/null || { echo "linux.sh: Apple's 'container' CLI is required (brew install container)" >&2; exit 2; }
container system status > /dev/null 2>&1 || container system start --enable-kernel-install

case "$mode" in
  build) inner='swift build --product al' ;;
  test) inner="swift build --build-tests && swift test --skip-build ${filter:+--filter '$filter'}" ;;
  *) echo "usage: scripts/linux.sh build | test [filter]" >&2; exit 2 ;;
esac

container run --rm --cpus "${CPUS:-8}" --memory "${MEMORY:-16G}" -v "$root":/src:ro "$image" bash -c "
  set -e
  mkdir -p /work && cp -R /src/. /work/ && cd /work && rm -rf .build
  $inner
" 2>&1 | sed 's/\x1b\[[0-9;]*m//g'
exit "${PIPESTATUS[0]}"
