#!/usr/bin/env bash
# Differential C11 vs LLVM parity & strict ISO C11 sanitizer gate (BSOTA-1 P0-2):
# Emits ISO C11 via `al emit-c`, compiles with:
#   clang -std=c11 -Wall -Wextra -Werror -Wpedantic -ffp-contract=off -fsanitize=address,undefined -fno-sanitize-recover=all
# and verifies bit-identical exit codes against `al build -O2` across RAII/defer, computed properties,
# scalar static let, structs, enums, loops, and floating-point arithmetic.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AL="${AL_BIN:-$ROOT/build/al}"
[ -x "$AL" ] || AL="$(command -v al || echo "$HOME/.local/bin/al")"
CC_BIN="${CC:-clang}"

TMP="$(mktemp -d "${TMPDIR:-/tmp}/al_c11_diff.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

C11_FLAGS=(
  -std=c11 -Wall -Wextra -Werror -Wpedantic -ffp-contract=off
  "-fsanitize=address,undefined" -fno-sanitize-recover=all -O1
)

run_case() {
  local name="$1"
  local src="$2"
  local al_file="$TMP/${name}.al"
  local c_file="$TMP/${name}.c"
  local c_bin="$TMP/${name}_c"
  local llvm_bin="$TMP/${name}_llvm"

  printf '%s\n' "$src" > "$al_file"
  "$AL" emit-c "$al_file" -o "$c_file"
  "$CC_BIN" "${C11_FLAGS[@]}" "$c_file" -o "$c_bin"
  "$AL" build -O2 "$al_file" -o "$llvm_bin"

  local rc_c=0 rc_l=0
  set +e
  "$c_bin"; rc_c=$?
  "$llvm_bin"; rc_l=$?
  set -e
  if [ "$rc_c" -ne 0 ] || [ "$rc_l" -ne 0 ] || [ "$rc_c" -ne "$rc_l" ]; then
    echo "FAIL [c11-diff:$name]: c_rc=$rc_c llvm_rc=$rc_l" >&2
    exit 1
  fi
  echo "  PASS c11-diff: $name (c11 -Wpedantic ASan/UBSan == llvm -O2)"
}

run_case "raii_defer_and_heap_span" '
mod diff.raii_defer

fun sumAndCleanup(_ n: usize) -> u64 {
    var acc: u64 = 0
    var buf = Span<u64>(heap: n)
    var ranDefer: u64 = 0
    defer { ranDefer +%= 1 }
    for i in 0..n {
        buf[i] = (i as u64) *% 3 +% 1
        acc +%= buf[i]
    }
    acc +% ranDefer
}

fun main() -> i32 {
    let s: u64 = sumAndCleanup(32)
    s == 1520 ? 0 : 1
}
'

run_case "computed_props_and_static_let" '
mod diff.computed_props

pub struct Vec2 {
    pub static let scale: i32 = 4
    pub let x: i32
    pub let y: i32

    pub static var zero: Vec2 { Vec2(x: 0, y: 0) }
    pub var manhattan: i32 { (self.x < 0 ? 0 -% self.x : self.x) +% (self.y < 0 ? 0 -% self.y : self.y) }
    pub var isZero: bool { self.x == 0 && self.y == 0 }
}

fun main() -> i32 {
    let a = Vec2(x: -3, y: 5)
    let z = Vec2.zero
    var scratch = Span<i32>(stack: 4)
    scratch[0] = a.manhattan +% Vec2.scale
    (scratch[0] == 12 && z.isZero && !a.isZero) ? 0 : 1
}
'

run_case "fp_no_contract_and_wrapping" '
mod diff.fp_wrap

fun computeFp(_ a: f64, _ b: f64, _ c: f64) -> f64 {
    (a * b) + c
}

fun main() -> i32 {
    let r: f64 = computeFp(1.5, 2.25, 0.625)
    let u: u64 = 0xFFFF_FFFF_FFFF_FFFF
    let w: u64 = (u +% 2) *% 7
    (r == 4.0 && w == 7) ? 0 : 1
}
'

run_case "enums_and_switch_loops" '
mod diff.enums_loops

pub enum Mode {
    case alpha
    case beta
    case gamma
}

fun weight(_ m: Mode) -> i32 {
    switch m {
        case Mode.alpha { 10 }
        case Mode.beta { 20 }
        case Mode.gamma { 30 }
    }
}

fun main() -> i32 {
    let total: i32 = weight(Mode.alpha) +% weight(Mode.beta) +% weight(Mode.gamma)
    total == 60 ? 0 : 1
}
'

echo "ALL C11 DIFF PARITY & -Wpedantic ASAN/UBSAN CASES PASSED (4/4)"
