#!/usr/bin/env bash
# Phase 38A (`n11`): Differential -O0 vs -O3 Optimizer Soundness & Anti-Miscompilation Suite.
# Guards against Rust/LLVM-class debug-vs-release silent miscompilations:
#   1. Cross-shard `captures(none)` DSE bug (returning `Str` / `*T` pointer param, mutating backing buffer)
#   2. `preserve_mostcc` calling-convention mismatch causing LLVM InstCombine to delete `UnsafeRawBuffer.trap()`
#   3. Slice skip-first / chained re-slicing / mutable `inout Span` / overlapping shift-left (`-O0` vs `-O3`)
#   4. Core PCO waves (nuw/nsw, narrow Barrett [0,80]/9, high-water bounds, 16B compact ABI, register throws(E))
#   5. Ownership & heap objects: Box<u64>, ObjectPool<u64> (ABA generation reuse), Shared<u64> (-O0 vs -O3 + --check-leaks)
#   6. Deterministic SplitMix64 256-iteration differential fuzz checksum (arith, shifts, Span slicing, switch guards)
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

# 4. Core PCO waves: nuw/nsw, narrow Barrett [0,80]/9, high-water bounds, 16B compact register struct & register throws(E)
cat > "$TMP/pco_diff.al" << 'EOF'
proven mod opt_diff_pco
use al.std.io.stdio

pub enum MathErr {
    case divZero
    case outOfRange
}

pub struct Pair16 {
    pub let a: u64
    pub let b: u64
}

pub fun pcoNuwAdd(_ a: u64, _ b: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires a <= 10_000 && b <= 10_000
} {
    a + b
}

pub fun pcoNswSub(_ a: i64, _ b: i64) -> i64
spec {
    effects no_alloc, no_recursion
    requires a >= -5000 && a <= 5000 && b >= -5000 && b <= 5000
} {
    a - b
}

pub fun pcoBarrettDiv9(_ x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 80
    ensures result <= 8
} {
    x / 9
}

pub fun pcoHighWaterSum(_ xs: Span<u64>) -> u64
spec {
    effects no_alloc, no_recursion
    requires xs.count >= 8
} {
    xs[0] +% xs[3] +% xs[5] +% xs[7]
}

pub fun pcoCompactPair(_ x: u64, _ y: u64) -> Pair16
spec { effects no_alloc, no_recursion } {
    Pair16(a: x +% 1, b: y *% 3)
}

pub fun pcoRegThrows(_ x: u64, _ d: u64) throws(MathErr) -> u64
spec { effects no_alloc, no_recursion } {
    if d == 0 {
        throw MathErr.divZero
    }
    if x > 1000 {
        throw MathErr.outOfRange
    }
    x / d
}

pub fun printHex64(_ v: u64) spec { effects io.stdio } {
    let hex: Span<u8> = b"0123456789abcdef"
    var out = Span<u8>(stack: 16)
    for i in 0..16 {
        let shift: u64 = ((15 -% i) *% 4) as u64
        out[i] = hex[((v >> shift) & 15) as usize]
    }
    IO.println(out)
}

pub fun main() -> i32
spec { effects io.stdio } {
    var acc: u64 = 14695981039346656037
    for x in 0..81 {
        let q: u64 = pcoBarrettDiv9(x as u64)
        let n: u64 = pcoNuwAdd(x as u64, q *% 9)
        let s: i64 = pcoNswSub((x as i64) *% 3, 120)
        acc = (acc ^ q ^ n ^ (s as u64)) *% 1099511628211
    }
    var arr = Span<u64>(stack: 8)
    for i in 0..8 {
        arr[i] = ((i +% 1) *% 17) as u64
    }
    let hw: u64 = pcoHighWaterSum(arr)
    let pr: Pair16 = pcoCompactPair(hw, 19)
    let ok1: u64 = do { try pcoRegThrows(144, 12) } catch { 999 }
    let err1: u64 = do { try pcoRegThrows(144, 0) } catch { 777 }
    let err2: u64 = do { try pcoRegThrows(5000, 3) } catch { 888 }
    acc = (acc ^ hw ^ pr.a ^ pr.b ^ ok1 ^ err1 ^ err2) *% 1099511628211
    printHex64(acc)
    (ok1 == 12 && err1 == 777 && err2 == 888 && hw == 323) ? 0 : 1
}
EOF
(cd "$ROOT" && "$AL_BIN" build -O0 --auto "$TMP/pco_diff.al" -o "$TMP/pco_o0" >/dev/null 2>&1)
(cd "$ROOT" && "$AL_BIN" build -O3 --auto "$TMP/pco_diff.al" -o "$TMP/pco_o3" >/dev/null 2>&1)
out0="$("$TMP/pco_o0" 2>/dev/null || echo ERR0)"
out3="$("$TMP/pco_o3" 2>/dev/null || echo ERR3)"
if [ "$out0" != "ERR0" ] && [ "$out0" = "$out3" ]; then
    ok "4. Core PCO waves (nuw/nsw, Barrett [0,80]/9, high-water, 16B ABI, throws(E)) match (-O0 == -O3 == 0x$out0)"
else
    fail "4. Core PCO waves DIVERGED (-O0=$out0 vs -O3=$out3)"
fi

# 5. Box<u64>, ObjectPool<u64> (ABA generation reuse), and Shared<u64> (clone/release) — -O0 vs -O3 + --check-leaks
cat > "$TMP/obj_diff.al" << 'EOF'
proven mod opt_diff_objects
use al.std.core.box
use al.std.core.object_pool
use al.std.core.shared
use al.std.io.stdio

pub fun runObjects() -> u64 {
    var acc: u64 = 14695981039346656037
    // Box<u64> mutate + take
    var b = Box<u64>.create(42)
    let v0: u64 = b.get()
    b.set(v0 *% 3 +% 7)
    let v1: u64 = b.take()
    acc = (acc ^ v0 ^ v1) *% 1099511628211

    // ObjectPool<u64> ABA generation reuse across 16 insert/remove cycles
    var pool = ObjectPool<u64>.create(capacity: 4)
    let h0: ObjectHandle = pool.insert(100)
    let h1: ObjectHandle = pool.insert(200)
    let h2: ObjectHandle = pool.insert(300)
    let r0: bool = pool.remove(h1)
    let h3: ObjectHandle = pool.insert(400)
    let abaSafe: u64 = !pool.isLive(h1) && pool.isLive(h3) ? 1 : 0
    let sumPool: u64 = pool.getOr(h0, fallback: 0) +% pool.getOr(h1, fallback: 5) +% pool.getOr(h2, fallback: 0) +% pool.getOr(h3, fallback: 0)
    let r1: bool = pool.remove(h0)
    let r2: bool = pool.remove(h2)
    let r3: bool = pool.remove(h3)
    pool.release()
    acc = (acc ^ sumPool ^ abaSafe ^ (r0 && r1 && r2 && r3 ? 11 : 0)) *% 1099511628211

    // Shared<u64> clone + strongCount + release
    let s1: Shared<u64> = Shared<u64>.create(9001)
    let s2: Shared<u64> = s1.clone()
    let s3: Shared<u64> = s2.clone()
    let sc3: u64 = s1.strongCount()
    let sv: u64 = s1.get() +% s2.get() +% s3.get()
    s3.release()
    let sc2: u64 = s1.strongCount()
    s2.release()
    let sc1: u64 = s1.strongCount()
    s1.release()
    acc = (acc ^ sv ^ (sc3 *% 100 +% sc2 *% 10 +% sc1)) *% 1099511628211
    acc
}

pub fun printHex64(_ v: u64) spec { effects io.stdio } {
    let hex: Span<u8> = b"0123456789abcdef"
    var out = Span<u8>(stack: 16)
    for i in 0..16 {
        let shift: u64 = ((15 -% i) *% 4) as u64
        out[i] = hex[((v >> shift) & 15) as usize]
    }
    IO.println(out)
}

test "Box, ObjectPool ABA & Shared run leak-free" {
    expect(runObjects() != 0)
}

pub fun main() -> i32
spec { effects io.stdio } {
    printHex64(runObjects())
    0
}
EOF
(cd "$ROOT" && "$AL_BIN" build -O0 --auto "$TMP/obj_diff.al" -o "$TMP/obj_o0" >/dev/null 2>&1)
(cd "$ROOT" && "$AL_BIN" build -O3 --auto "$TMP/obj_diff.al" -o "$TMP/obj_o3" >/dev/null 2>&1)
out0="$("$TMP/obj_o0" 2>/dev/null || echo ERR0)"
out3="$("$TMP/obj_o3" 2>/dev/null || echo ERR3)"
leak_out="$(cd "$ROOT" && "$AL_BIN" test --check-leaks --auto "$TMP/obj_diff.al" 2>&1 || true)"
if [ "$out0" != "ERR0" ] && [ "$out0" = "$out3" ] \
    && printf '%s' "$leak_out" | grep -q "al test: 1/1" \
    && printf '%s' "$leak_out" | grep -q "0 unfreed allocations"; then
    ok "5. Box<u64>, ObjectPool<u64> (ABA) & Shared<u64> match (-O0 == -O3 == 0x$out0, 0 unfreed allocations)"
else
    fail "5. Box/ObjectPool/Shared DIVERGED or leaked (-O0=$out0 vs -O3=$out3, leak=$leak_out)"
fi

# 6. Deterministic SplitMix64 256-iteration differential fuzz checksum (arith, shifts, Span slicing & switch guards)
cat > "$TMP/fuzz_diff.al" << 'EOF'
proven mod opt_diff_fuzz
use al.std.io.stdio

pub fun smNext(st: inout Span<u64>) -> u64
spec {
    effects no_alloc, no_recursion
    requires st.count >= 1
} {
    st[0] = st[0] +% 0x9E37_79B9_7F4A_7C15
    var z: u64 = st[0]
    z = (z ^ (z >> 30)) *% 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) *% 0x94D0_49BB_1331_11EB
    z ^ (z >> 31)
}

pub fun evalSwitchGuard(_ tag: u64, _ a: u64, _ b: u64) -> u64
spec { effects no_alloc, no_recursion } {
    switch tag & 3 {
        case 0 if a > b { (a -% b) +% (a & 0xFF) }
        case 0 { (b -% a) ^ 0x55AA }
        case 1 if (a & 1) == 0 { (a >> (b & 15)) +% b }
        case 1 { (a << (b & 15)) ^ b }
        case 2 if b <= 1000 { (a & 0xFFFF) + (b & 0xFFFF) }
        default { (a *% 31) +% (b / ((tag & 7) +% 1)) }
    }
}

pub fun fuzzChecksum() -> u64
spec { effects no_alloc, no_recursion } {
    var st: Span<u64> = [0xC0DE_2026_CAFE_BABE]
    var buf = Span<u64>(stack: 16)
    for i in 0..16 {
        buf[i] = smNext(&st)
    }
    var h: u64 = 14695981039346656037
    for iter in 0..256 {
        let a: u64 = smNext(&st)
        let b: u64 = smNext(&st)
        let lo: usize = (a as usize) & 7
        let hi: usize = lo +% 1 +% ((b as usize) & 7)
        let sub: Span<u64> = buf[lo..hi]
        var sliceAcc: u64 = 0
        for k in 0..sub.count {
            sliceAcc = (sliceAcc *% 33) ^ sub[k]
        }
        let g: u64 = evalSwitchGuard(a ^ (iter as u64), a, b)
        let sh: u64 = (a >> (b & 63)) ^ (b << (a & 63))
        let w: u64 = (sliceAcc +% g) ^ sh
        buf[(iter as usize) & 15] = w
        h = (h ^ w) *% 1099511628211
    }
    h
}

pub fun printHex64(_ v: u64) spec { effects io.stdio } {
    let hex: Span<u8> = b"0123456789abcdef"
    var out = Span<u8>(stack: 16)
    for i in 0..16 {
        let shift: u64 = ((15 -% i) *% 4) as u64
        out[i] = hex[((v >> shift) & 15) as usize]
    }
    IO.println(out)
}

pub fun main() -> i32
spec { effects io.stdio } {
    printHex64(fuzzChecksum())
    0
}
EOF
(cd "$ROOT" && "$AL_BIN" build -O0 --auto "$TMP/fuzz_diff.al" -o "$TMP/fuzz_o0" >/dev/null 2>&1)
(cd "$ROOT" && "$AL_BIN" build -O3 --auto "$TMP/fuzz_diff.al" -o "$TMP/fuzz_o3" >/dev/null 2>&1)
out0="$("$TMP/fuzz_o0" 2>/dev/null || echo ERR0)"
out3="$("$TMP/fuzz_o3" 2>/dev/null || echo ERR3)"
if [ "$out0" != "ERR0" ] && [ "$out0" = "$out3" ]; then
    ok "6. SplitMix64 256-iter differential fuzz (arith, shifts, Span slicing, switch guards) matches (-O0 == -O3 == 0x$out0)"
else
    fail "6. SplitMix64 256-iter differential fuzz DIVERGED (-O0=$out0 vs -O3=$out3)"
fi

echo ""
echo "Differential -O0 vs -O3 summary: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
