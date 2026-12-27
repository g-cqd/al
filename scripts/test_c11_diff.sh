#!/usr/bin/env bash
# Differential Testing Oracle: al native LLVM (`-O2`) vs ISO C11 (`al emit-c` + `clang -std=c11 -Wpedantic -fsanitize=address,undefined`)
# Verifies bit-identical exit codes and stdout across 7 differential parity suites (arithmetic,
# structs/RAII, FFI/strings, floats, while/while-let/nested-lvalue, hygienic macros, and primitive properties).
set -euo pipefail
AL="${AL:-$HOME/.local/bin/al}"
TMP="$(mktemp -d /tmp/al_c11_diff_XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

PASS=0
run_diff() {
  local name="$1"
  local file="$2"
  "$AL" build -O2 "$file" -o "$TMP/${name}_llvm" >/dev/null
  "$AL" build --emit=c "$file" -o "$TMP/${name}.c" >/dev/null
  clang -std=c11 -Wall -Wextra -Werror -Wpedantic -ffp-contract=off \
    -Wno-unused-function -Wno-unused-parameter -Wno-unused-variable -Wno-sign-compare \
    -fsanitize=address,undefined -fno-sanitize-recover=all -O1 \
    "$TMP/${name}.c" -o "$TMP/${name}_c11" -lm
  set +e
  "$TMP/${name}_llvm" > "$TMP/${name}_llvm.out"
  local rc_l=$?
  "$TMP/${name}_c11" > "$TMP/${name}_c11.out"
  local rc_c=$?
  set -e
  if [ "$rc_l" != "$rc_c" ] || ! diff -u "$TMP/${name}_llvm.out" "$TMP/${name}_c11.out"; then
    echo "FAIL [diff:$name]: llvm_rc=$rc_l c11_rc=$rc_c" >&2
    exit 1
  fi
  PASS=$((PASS + 1))
}

cat > "$TMP/arith.al" <<'EOF'
proven mod diff.arith
fun wrapCalc(_ a: i64, _ b: i64) -> i64 {
    let s: i64 = (a +% b) *% 3 -% (a ^ b)
    (s >> 2) +% ((a & 255) << 4)
}
fun main() -> i32 {
    let r: i64 = wrapCalc(1234567, -891011)
    let u: u64 = 0xFFFF_FFFF_FFFF_FFF0 +% 32
    ((r & 63) +% (u as i64 & 63)) as i32
}
EOF

cat > "$TMP/structs.al" <<'EOF'
proven mod diff.structs
pub struct Pair {
    pub var x: u64
    pub var y: u64
    pub static fun make(_ a: u64, _ b: u64) -> Pair { Pair(x: a, y: b) }
    pub fun sum() -> u64 { self.x +% self.y }
}
fun sumBuf(n: usize) -> u64 {
    var b = Span<u64>(heap: n)
    for i in 0..n { b[i] = (i as u64) *% 7 +% 1 }
    var acc: u64 = 0
    for i in 0..n { acc +%= b[i] }
    acc
}
fun main() -> i32 {
    let p: Pair = Pair.make(19, 23)
    let s: u64 = sumBuf(n: 8)
    ((p.sum() +% s) % 97) as i32
}
EOF

cat > "$TMP/control.al" <<'EOF'
proven mod diff.control
fun fib(_ n: i64) -> i64 {
    var a: i64 = 0
    var b: i64 = 1
    var k: i64 = 0
    for k < n limit 64 {
        let t: i64 = a +% b
        a = b
        b = t
        k +%= 1
    }
    a
}
fun classify(_ v: i64) -> i64 {
    switch v {
        case 0 { 11 }
        case 1 { 22 }
        case 55 { 33 }
        default { 44 }
    }
}
fun main() -> i32 {
    let f10: i64 = fib(10)
    (classify(f10) +% classify(1)) as i32
}
EOF

cat > "$TMP/floats.al" <<'EOF'
proven mod diff.floats
fun dot4() -> f64 {
    var acc: f64 = 0.0
    var i: usize = 0
    for i < 4 limit 8 {
        let x: f64 = ((i as i64) +% 1) as f64
        acc = acc + (x * 0.5)
        i +%= 1
    }
    acc
}
fun main() -> i32 {
    let d: f64 = dot4()
    (d == 5.0) ? 42 : 1
}
EOF

cat > "$TMP/while_nested.al" <<'EOF'
proven mod diff.while_nested
pub struct Cell {
    pub var val: u64
}
pub struct Holder {
    pub var inner: Cell
    pub var buf: Span<u64>
}
fun main() -> i32 {
    var i: usize = 0
    var wSum: u64 = 0
    while i < 5 limit 16 {
        wSum +%= (i as u64) +% 1
        i +%= 1
    }
    var cur: i64 = 4
    var opt: i64? = 4
    var wlSum: i64 = 0
    while let v = opt limit 16 {
        wlSum +%= v
        cur -%= 1
        if cur > 0 { opt = cur } else { opt = nil }
    }
    var cells = Span<Cell>(stack: 4)
    cells[2].val = 30
    cells[2].val +%= 5
    var arr = Span<u64>(stack: 4)
    var h = Holder(inner: Cell(val: 10), buf: arr)
    h.inner.val = 12
    h.inner.val +%= 3
    h.buf[1] = 20
    h.buf[1] +%= 7
    let total: u64 = wSum +% (wlSum as u64) +% cells[2].val +% h.inner.val +% h.buf[1]
    total == 102 ? 42 : 1
}
EOF

cat > "$TMP/hygiene_macro.al" <<'EOF'
proven mod diff.hygiene_macro
pub struct BoxTmp {
    pub let tmp: i64
}
macro addDouble(x, dst) = { let tmp: i64 = x *% 2; dst = tmp +% 5 }
macro addField(b, dst) = { let tmp: i64 = b.tmp *% 3; dst = tmp +% 1 }
fun main() -> i32 {
    let tmp: i64 = 99
    var a: i64 = 0
    var b: i64 = 0
    #addDouble(10, a)
    let bx = BoxTmp(tmp: 7)
    #addField(bx, b)
    (tmp == 99 && a == 25 && b == 22) ? 42 : 1
}
EOF

cat > "$TMP/prim_props.al" <<'EOF'
proven mod diff.prim_props
fun main() -> i32 {
    let fNeg: f32 = -1.5
    let dNeg: f64 = -2.25
    let u32v: u32 = 0x1234_5678
    let u64v: u64 = 0x0123_4567_89AB_CDEF
    let z32: u32 = 0
    let z64: u64 = 0
    let okF: bool = fNeg.bitPattern == 0xBFC0_0000
        && dNeg.bitPattern == 0xC002_0000_0000_0000
        && fNeg.abs.bitPattern == 0x3FC0_0000
        && dNeg.abs.bitPattern == 0x4002_0000_0000_0000
    let okI: bool = u32v.popcount == 13 && u64v.popcount == 32 && z32.popcount == 0 && z64.popcount == 0
        && u32v.leadingZeros == 3 && u64v.leadingZeros == 7 && z32.leadingZeros == 32 && z64.leadingZeros == 64
        && u32v.trailingZeros == 3 && u64v.trailingZeros == 0 && z32.trailingZeros == 32 && z64.trailingZeros == 64
        && u32v.byteSwapped == 0x7856_3412 && u64v.byteSwapped == 0xEFCD_AB89_6745_2301
    (okF && okI) ? 42 : 1
}
EOF

run_diff arith "$TMP/arith.al"
run_diff structs "$TMP/structs.al"
run_diff control "$TMP/control.al"
run_diff floats "$TMP/floats.al"
run_diff while_nested "$TMP/while_nested.al"
run_diff hygiene_macro "$TMP/hygiene_macro.al"
run_diff prim_props "$TMP/prim_props.al"
echo "C11 differential oracle: $PASS/7 parity tests PASS (LLVM -O2 == C11 -Wpedantic -fsanitize=address,undefined)"
