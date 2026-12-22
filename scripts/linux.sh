#!/usr/bin/env bash
# Builds or tests the pure-al compiler in a Linux container with Apple's `container` CLI (zero Swift / Docker).
#
#   scripts/linux.sh build               Bootstrap Stage-0 C11 seed -> pure-al self-hosted compiler
#   scripts/linux.sh test [file.al]      Bootstrap + al lint + al_tests/run_all.sh (or single file test)
#   scripts/linux.sh gate                Full pure-al CI gate inside Linux
#
# The working tree is mounted read-only and copied inside the container, so nothing is written to the host tree.
# Env: LINUX_IMAGE (default ubuntu:24.04), CPUS (8), MEMORY (16G).
set -euo pipefail

mode="${1:-build}"
filter="${2:-}"
image="${LINUX_IMAGE:-ubuntu:24.04}"
root="$(cd "$(dirname "$0")/.." && pwd -P)"

command -v container > /dev/null || { echo "linux.sh: Apple's 'container' CLI is required (brew install container)" >&2; exit 2; }
container system status > /dev/null 2>&1 || container system start --enable-kernel-install

bootstrap_cmd='bash scripts/bootstrap_stage0.sh && find compiler std examples -name "*.al" -print0 | xargs -0 ./build/al lint'
case "$mode" in
  build)
    inner="$bootstrap_cmd"
    ;;
  test)
    if [[ -n "$filter" ]]; then
      inner="$bootstrap_cmd && ./build/al test --auto '$filter'"
    else
      inner="$bootstrap_cmd && bash al_tests/run_all.sh"
    fi
    ;;
  gate)
    inner="bash scripts/gate.sh"
    ;;
  *)
    echo "usage: scripts/linux.sh build | test [file.al] | gate" >&2
    exit 2
    ;;
esac

container run --rm --cpus "${CPUS:-8}" --memory "${MEMORY:-16G}" -v "$root":/src:ro "$image" bash -c "
  set -euo pipefail
  mkdir -p /work && cp -R /src/. /work/ && cd /work && rm -rf build
  $inner
" 2>&1 | sed 's/\x1b\[[0-9;]*m//g'
exit "${PIPESTATUS[0]}"
