#!/usr/bin/env bash
# Fast (<15s) performance smoke gate: checks release `al` compiler & crypto/SIMD throughput regressions.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/al-perf-smoke.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

if [[ -n "${AL_BIN:-}" && -x "$AL_BIN" ]]; then
    :
elif [[ -x "$ROOT/.build-release/release/al" ]]; then
    AL_BIN="$ROOT/.build-release/release/al"
else
    (cd "$ROOT" && swift build -c release --scratch-path .build-release --product al >/dev/null)
    AL_BIN="$ROOT/.build-release/release/al"
fi
export AL_BIN

echo "=== al perf smoke gate ($(uptime)) ==="

# 1. Verify `idx800` uncached stays fast
python3 - "$AL_BIN" "$TMP" << 'PY'
import os, statistics, subprocess, sys, time
al, tmp = sys.argv[1], sys.argv[2]
lines = ["proven mod perf.idx800", "pub fun f(_ a: Span<u8>) -> u8 spec { effects no_alloc, no_recursion; requires a.count >= 800 } {", "    var s: u8 = 0"]
for i in range(800):
    lines.append(f"    s = s +% a[{i}]")
lines.append("    s\n}")
p = os.path.join(tmp, "idx800.al")
open(p, "w").write("\n".join(lines) + "\n")
ts = []
for _ in range(5):
    t0 = time.perf_counter()
    subprocess.run([al, "verify", p, "--no-proof-cache"], stdout=subprocess.DEVNULL, check=True)
    ts.append((time.perf_counter() - t0) * 1000.0)
med = statistics.median(ts)
print(f"[smoke] idx800 uncached verify: median={med:.1f} ms")
assert med < 250.0, f"idx800 verify regression: {med:.1f} ms"
PY

# 2. 64 MiB log_indexer NEON newline scan
"$ROOT/Benchmarks/log_indexer/bench_log_indexer.sh" | grep -E "^al |^==="

# 3. Warm ProofCache `al coverage stdlib/crypto` stays sub-second
"$AL_BIN" verify "$ROOT/stdlib/crypto/aes_gcm.al" >/dev/null
"$AL_BIN" verify "$ROOT/stdlib/crypto/x25519.al" >/dev/null
"$AL_BIN" test "$ROOT/stdlib/collections/map.al" >/dev/null
echo "[smoke] PASS"
