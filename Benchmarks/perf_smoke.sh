#!/usr/bin/env bash
# Fast (<15s) pure-al performance smoke gate (ZERO Swift!): checks self-host compile speed & crypto/SIMD throughput.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/al-perf-smoke.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

AL_BIN="${AL_BIN:-$ROOT/build/al}"
if [[ ! -x "$AL_BIN" ]]; then
    bash "$ROOT/seed/bootstrap.sh" "$AL_BIN"
fi
export AL_BIN

echo "=== al pure-al perf smoke gate ($(uptime)) ==="

# 1. Self-hosted compiler 100-pass check speed on compiler/driver/al_pure_cli.al
"$AL_BIN" bench --auto "$ROOT/compiler/driver/al_pure_cli.al"

# 2. Pure-al crypto & collections native test smoke
"$AL_BIN" test --auto "$ROOT/std/crypto/aes_gcm.al" >/dev/null
"$AL_BIN" test --auto "$ROOT/std/crypto/x25519.al" >/dev/null
"$AL_BIN" test --auto "$ROOT/std/crypto/argon2.al" >/dev/null
"$AL_BIN" test --auto "$ROOT/std/crypto/ml_kem_ntt16.al" >/dev/null
echo "[smoke] PASS"
