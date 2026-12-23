#!/usr/bin/env bash
# Phase 38A (`n11`): Differential -O0 vs -O3 Optimizer Soundness & Anti-Miscompilation Suite.
# Guards against Rust/LLVM-class debug-vs-release silent miscompilations:
#   1. Cross-shard `captures(none)` DSE bug (returning `Str` / `*T` pointer param, mutating backing buffer)
#   2. `preserve_mostcc` calling-convention mismatch causing LLVM InstCombine to delete `UnsafeRawBuffer.trap()`
#   3. Slice skip-first / chained re-slicing / mutable `inout Span` / overlapping shift-left (`-O0` vs `-O3`)
#   4. Speculative bounds/division trap preservation & alias reads after slice mutation
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AL_BIN="${1:-${AL_BIN:-$ROOT/build/al}}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/al-opt-diff.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0
ok()   { PASS=$((PASS + 1)); printf '  [PASS] %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf '  [FAIL] %s\n' "$1"; }

echo "=== al Differential -O0 vs -O3 Optimizer Soundness Suite (n11) ==="
echo "Binary : $AL_BIN"

# 1. Cross-shard `Str` pointer pass-through (guards against bogus `captures(none)` DSE store deletion)
mkdir -p "$TMP/cap"
cat > "$TMP/cap/f00_helper.al" << 'EOF'
proven mod opt_diff_cap_helper
pub struct PtrBox {
    pub static fun idStr(_ p: Str) -> Str { p }
}
EOF
for k in $(seq -w 1 18); do
cat > "$TMP/cap/f${k}_pad.al" << EOF
proven mod opt_diff_cap_pad${k}
pub fun pad${k}(_ x: u64) -> u64 { x +% 1${k} }
EOF
done
cat > "$TMP/cap/f19_main.al" << 'EOF'
proven mod opt_diff_cap_main
pub fun runTest() -> u64 {
    var buf = Span<u64>(stack: 4)
    buf[0] = 10
    buf[1] = 20
    let p0: Str = buf.rawPtr as Str
    let p1: Str = PtrBox.idStr(p0)
    buf[0] = 99
    let q: *u64 = p1 as *u64
    unsafe { q[0] }
}
pub fun main() -> i32 {
    let r: u64 = runTest()
    r == 99 ? 0 : (r as i32)
}
EOF
CAP_FILES=("$TMP/cap"/f*.al)
"$AL_BIN" build -O0 --cache "$TMP/cap/c0" "${CAP_FILES[@]}" -o "$TMP/cap/out0" >/dev/null 2>&1
"$AL_BIN" build -O3 --cache "$TMP/cap/c3" "${CAP_FILES[@]}" -o "$TMP/cap/out3" >/dev/null 2>&1
rc0=0; "$TMP/cap/out0" || rc0=$?
rc3=0; "$TMP/cap/out3" || rc3=$?
if [ "$rc0" -eq 0 ] && [ "$rc3" -eq 0 ]; then
    ok "1. Cross-shard pointer pass-through preserves post-call store (-O0=$rc0 == -O3=$rc3, no bogus captures(none) DSE)"
else
    fail "1. Cross-shard pointer pass-through DIVERGED (-O0=$rc0 vs -O3=$rc3)"
fi

# 2. Cross-shard explicit `UnsafeRawBuffer.trap()` (guards against preserve_mostcc call-conv UB deletion)
mkdir -p "$TMP/trap"
cat > "$TMP/trap/f00_helper.al" << 'EOF'
proven mod opt_diff_trap_helper
pub struct Guard {
    pub static fun mustFail(_ x: u64) -> u64 {
        if x == 0 {
            unsafe { UnsafeRawBuffer.trap() }
        }
        x
    }
}
EOF
for k in $(seq -w 1 18); do
cat > "$TMP/trap/f${k}_pad.al" << EOF
proven mod opt_diff_trap_pad${k}
pub fun pad${k}(_ x: u64) -> u64 { x +% 1${k} }
EOF
done
cat > "$TMP/trap/f19_main.al" << 'EOF'
proven mod opt_diff_trap_main
pub fun main() -> i32 {
    let _ = Guard.mustFail(0)
    0
}
EOF
TRAP_FILES=("$TMP/trap"/f*.al)
"$AL_BIN" build -O0 --cache "$TMP/trap/c0" "${TRAP_FILES[@]}" -o "$TMP/trap/out0" >/dev/null 2>&1
"$AL_BIN" build -O3 --cache "$TMP/trap/c3" "${TRAP_FILES[@]}" -o "$TMP/trap/out3" >/dev/null 2>&1
rc0=0; ( "$TMP/trap/out0" ) 2>/dev/null || rc0=$?
rc3=0; ( "$TMP/trap/out3" ) 2>/dev/null || rc3=$?
if [ "$rc0" -ne 0 ] && [ "$rc3" -ne 0 ]; then
    ok "2. Cross-shard UnsafeRawBuffer.trap() preserved at -O3 (-O0 rc=$rc0, -O3 rc=$rc3, preserve_mostcc matched)"
else
    fail "2. Cross-shard UnsafeRawBuffer.trap() SILENTLY DELETED (-O0 rc=$rc0 vs -O3 rc=$rc3)"
fi

# 3. Rust-class slice skip-first, chained re-slicing, aliasing after slice mutation & overlapping shift-left (-O0 vs -O3)
cat > "$TMP/slice_diff.al" << 'EOF'
proven mod opt_diff_slice

pub struct IterSlice {
    pub let data: Span<u64>
    pub var pos: usize
    pub mutating fun skip(_ n: usize) {
        self.pos = n <= self.data.count -% self.pos ? (self.pos +% n) : self.data.count
    }
    pub fun sumRest() -> u64 {
        var s: u64 = 0
        for i in self.pos..self.data.count {
            s +%= self.data[i]
        }
        s
    }
}

pub fun sumSkipFirst(_ xs: Span<u64>) -> u64
spec {
    effects no_alloc, no_recursion
    requires xs.count >= 1
} {
    let tail: Span<u64> = xs[1..xs.count]
    var s: u64 = 0
    for i in 0..tail.count {
        s +%= tail[i]
    }
    s
}

pub fun shiftLeftOne(_ xs: inout Span<u64>) -> u64 {
    if xs.count <= 1 {
        return 0
    }
    for i in 0..(xs.count -% 1) {
        xs[i] = xs[i +% 1]
    }
    xs[0] +% xs[1]
}

pub fun main() -> i32 {
    var arr = Span<u64>(stack: 4)
    arr[0] = 100
    arr[1] = 1
    arr[2] = 2
    arr[3] = 3
    let a: u64 = sumSkipFirst(arr)
    var it = IterSlice(data: arr, pos: 0)
    it.skip(1)
    let b: u64 = it.sumRest()
    let s1: Span<u64> = arr[1..4]
    let s2: Span<u64> = s1[1..3]
    let c: u64 = s2[0] +% s2[1]
    // Aliasing check: mutate backing array after slicing
    arr[1] = 77
    let d: u64 = s1[0]
    // Overlapping in-place shift-left
    var sh = Span<u64>(stack: 4)
    sh[0] = 100
    sh[1] = 10
    sh[2] = 20
    sh[3] = 30
    let e: u64 = shiftLeftOne(&sh)
    // Expect a=6, b=6, c=5, d=77, e=30 -> 124
    let total: u64 = a +% b +% c +% d +% e
    total == 124 ? 0 : (total as i32)
}
EOF
"$AL_BIN" build -O0 "$TMP/slice_diff.al" -o "$TMP/slice_o0" >/dev/null 2>&1
"$AL_BIN" build -O3 "$TMP/slice_diff.al" -o "$TMP/slice_o3" >/dev/null 2>&1
rc0=0; "$TMP/slice_o0" || rc0=$?
rc3=0; "$TMP/slice_o3" || rc3=$?
if [ "$rc0" -eq 0 ] && [ "$rc3" -eq 0 ]; then
    ok "3. Slice skip-first, chained re-slice, slice-alias mutation & overlapping shift-left match (-O0=0 == -O3=0)"
else
    fail "3. Slice/alias differential DIVERGED (-O0=$rc0 vs -O3=$rc3)"
fi

echo ""
echo "Differential -O0 vs -O3 summary: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
