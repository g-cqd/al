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

echo ""
echo "Cache soundness summary: $PASS passed, $FAIL failed"
[[ "$FAIL" -eq 0 ]]
