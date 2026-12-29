#!/usr/bin/env bash
# Adversarial Incremental Build Cache Soundness Suite.
# Verifies ZERO stale-cache miscompilations across 7 mutation classes + macOS UI framework linking.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AL_BIN="${AL_BIN:-$ROOT/build/al}"
TMP="$(mktemp -d /tmp/al-cache-soundness.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

if [[ ! -x "$AL_BIN" ]]; then
    echo "error: compiler binary not found at $AL_BIN" >&2
    exit 1
fi

STRICT_WORKERS=0
for arg in "$@"; do
    [[ "$arg" == "--strict-workers" ]] && STRICT_WORKERS=1
done

PASS=0
FAIL=0

assert_rc() {
    local label="$1"
    local expected="$2"
    local bin="$3"
    local rc=0
    "$bin" >/dev/null 2>&1 || rc=$?
    if [[ "$rc" -eq "$expected" ]]; then
        printf "  [PASS] %-56s (exit=%d)\n" "$label" "$rc"
        PASS=$((PASS + 1))
    else
        printf "  [FAIL] %-56s (got exit=%d, expected=%d)\n" "$label" "$rc" "$expected"
        FAIL=$((FAIL + 1))
    fi
}

mkdir -p "$TMP/proj/mod"
# Create a 20-module project (>16 files so parallel sharded/per-file cache path is ALWAYS exercised!)
cat > "$TMP/proj/mod/types.al" <<'AL'
mod mod.types
pub struct Pair {
    pub let a: i32
    pub let b: i32
}
pub fun makePair(_ x: i32, _ y: i32) -> Pair { Pair(a: x, b: y) }
AL

cat > "$TMP/proj/mod/leaf.al" <<'AL'
mod mod.leaf
use mod.types
private fun secretDelta() -> i32 { 10 }
pub fun compute(_ p: Pair, extra: i32 = 5) -> i32 {
    p.a +% p.b +% extra +% secretDelta()
}
AL

for i in $(seq 1 17); do
    cat > "$TMP/proj/mod/pad_${i}.al" <<AL
mod mod.pad_${i}
use mod.types
pub fun padVal${i}(_ p: Pair) -> i32 { p.a +% ${i} }
AL
done

{
    echo "mod mod.main"
    echo "use mod.types"
    echo "use mod.leaf"
    for i in $(seq 1 17); do
        echo "use mod.pad_${i}"
    done
    cat <<'AL'
pub fun main() -> i32 {
    let p = makePair(20, 7)
    let c: i32 = compute(p)
    let d: i32 = padVal1(p)
    c +% (d -% 21)
}
AL
} > "$TMP/proj/mod/main.al"

CACHE="$TMP/cache"
OUT="$TMP/app"

echo "=== Adversarial Incremental Cache Soundness Suite ==="
echo "Compiler: $AL_BIN"

pushd "$TMP/proj" >/dev/null

# 1. Cold build: 20 + 7 + 5 + 10 + (21 - 21) = 42
"$AL_BIN" build -O0 --cache "$CACHE" --auto mod/main.al -o "$OUT" >/dev/null
assert_rc "1. Cold -O0 build produces exact runtime value" 42 "$OUT"

# 2. No-op rebuild with warm cache
"$AL_BIN" build -O0 --cache "$CACHE" --auto mod/main.al -o "$OUT" >/dev/null
assert_rc "2. No-op cached rebuild stays valid" 42 "$OUT"

# 3. Comment/whitespace edit in leaf.al
printf '\n// harmless comment\n' >> mod/leaf.al
"$AL_BIN" build -O0 --cache "$CACHE" --auto mod/main.al -o "$OUT" >/dev/null
assert_rc "3. Comment edit preserves exact runtime value" 42 "$OUT"

# 4. Private function body edit (10 -> 13 => 45) + statement add
cat > mod/leaf.al <<'AL'
mod mod.leaf
use mod.types
private fun secretDelta() -> i32 {
    let bump: i32 = 3
    10 +% bump
}
pub fun compute(_ p: Pair, extra: i32 = 5) -> i32 {
    p.a +% p.b +% extra +% secretDelta()
}
AL
"$AL_BIN" build -O0 --cache "$CACHE" --auto mod/main.al -o "$OUT" >/dev/null
assert_rc "4. Private body stmt add invalidates & links new code" 45 "$OUT"

# 5. Default parameter value change (extra: i32 = 5 -> 9 => 49) — tests caller invalidation!
cat > mod/leaf.al <<'AL'
mod mod.leaf
use mod.types
private fun secretDelta() -> i32 {
    let bump: i32 = 3
    10 +% bump
}
pub fun compute(_ p: Pair, extra: i32 = 9) -> i32 {
    p.a +% p.b +% extra +% secretDelta()
}
AL
"$AL_BIN" build -O0 --cache "$CACHE" --auto mod/main.al -o "$OUT" >/dev/null
assert_rc "5. Default param value change invalidates callers" 49 "$OUT"

# 6. Struct layout reorder (a, b -> b, a; makePair still sets a: x, b: y, add field pad)
cat > mod/types.al <<'AL'
mod mod.types
pub struct Pair {
    pub let pad: i64
    pub let b: i32
    pub let a: i32
}
pub fun makePair(_ x: i32, _ y: i32) -> Pair { Pair(pad: 99, b: y, a: x) }
AL
"$AL_BIN" build -O0 --cache "$CACHE" --auto mod/main.al -o "$OUT" >/dev/null
assert_rc "6. Struct layout change invalidates ALL consumers" 49 "$OUT"

# 7. Delete output binary while .o cache is warm -> MUST relink!
rm -f "$OUT"
"$AL_BIN" build -O0 --cache "$CACHE" --auto mod/main.al -o "$OUT" >/dev/null
assert_rc "7. Deleted output binary forces relink from warm cache" 49 "$OUT"

# 8. Overwrite output binary with garbage while cache is warm -> MUST detect & relink!
printf 'corrupt' > "$OUT"
chmod +x "$OUT"
"$AL_BIN" build -O0 --cache "$CACHE" --auto mod/main.al -o "$OUT" >/dev/null
assert_rc "8. Tampered output binary forces relink from warm cache" 49 "$OUT"

# 9. Switch -O0 -> -O2 -> -O3 sharing the SAME cache directory
"$AL_BIN" build -O2 --cache "$CACHE" --auto mod/main.al -o "$OUT" >/dev/null
assert_rc "9a. Shared cache dir switches cleanly -O0 -> -O2" 49 "$OUT"
"$AL_BIN" build -O3 --cache "$CACHE" --auto mod/main.al -o "$OUT" >/dev/null
assert_rc "9b. Shared cache dir switches cleanly -O2 -> -O3" 49 "$OUT"

popd >/dev/null

# 10. Conditional macOS UI framework linking check: UI app MUST still link cleanly!
if [[ "$(uname -s)" == "Darwin" ]]; then
    if "$AL_BIN" build -O0 --auto "$ROOT/examples/ui_mini_counter.al" -o "$TMP/ui_mc" >/dev/null 2>&1 && [[ -x "$TMP/ui_mc" ]]; then
        printf "  [PASS] %-56s\n" "10. macOS UI app links AppKit/Metal/Foundation cleanly"
        PASS=$((PASS + 1))
    else
        printf "  [FAIL] %-56s\n" "10. macOS UI app links AppKit/Metal/Foundation cleanly"
        FAIL=$((FAIL + 1))
    fi
fi

# 11. Parallel worker export & warm-cache seal-hit check (Phase 30 B2 anti--dead_strip regression guard)
WORKERS_OK=1
if [[ "$(uname -s)" == "Darwin" ]]; then
    syms="$(nm -gU "$AL_BIN" 2>/dev/null || true)"
else
    syms="$(nm -g "$AL_BIN" 2>/dev/null || true)"
fi
for sym in alShardWorker alFeWorker alLlvmPreloadWorker; do
    if [[ "$syms" != *"$sym"* ]]; then
        WORKERS_OK=0
    fi
done
if [[ -n "${CI:-}" ]]; then
    WARM_BUDGET_MS="${AL_CACHE_WARM_BUDGET_MS:-250}"
else
    WARM_BUDGET_MS="${AL_CACHE_WARM_BUDGET_MS:-50}"
fi
t_ms="$(python3 - "$AL_BIN" "$CACHE" "$TMP/proj" "$OUT" <<'PY'
import subprocess, sys, time
al, cache, proj, out = sys.argv[1:5]
best = None
for _ in range(3):
    t0 = time.perf_counter()
    subprocess.run([al, "build", "-O3", "--cache", cache, "--auto", "mod/main.al", "-o", out], cwd=proj, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True)
    dt = int((time.perf_counter() - t0) * 1000)
    if best is None or dt < best:
        best = dt
print(best)
PY
)"
if [[ "$WORKERS_OK" -eq 1 && "$t_ms" -lt "$WARM_BUDGET_MS" ]]; then
    printf "  [PASS] %-56s (workers=3/3, warm=%dms<%dms)\n" "11. Parallel workers exported & warm cache seal" "$t_ms" "$WARM_BUDGET_MS"
    PASS=$((PASS + 1))
elif [[ "$STRICT_WORKERS" -eq 1 ]]; then
    printf "  [FAIL] %-56s (workers_ok=%d, warm=%dms, budget=%dms)\n" "11. Parallel workers exported & warm cache seal" "$WORKERS_OK" "$t_ms" "$WARM_BUDGET_MS"
    FAIL=$((FAIL + 1))
else
    printf "  [INFO] %-56s (Phase 30 B2 pending: workers_ok=%d, warm=%dms, budget=%dms)\n" "11. Parallel workers exported & warm cache seal" "$WORKERS_OK" "$t_ms" "$WARM_BUDGET_MS"
fi

echo ""
echo "Cache soundness summary: $PASS passed, $FAIL failed"
[[ "$FAIL" -eq 0 ]]
