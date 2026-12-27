#!/usr/bin/env bash
# First-class ASan, UBSan & TSan verification gate (native LLVM 23 + ISO C11 -Wpedantic).
#
# Verifies:
#   1. Native LLVM `al test --auto --sanitize=all` (Pass 1: ASan+UBSan, Pass 2: TSan) on stdlib suites.
#   2. Live adversarial ASan detection (intentional heap-use-after-free MUST abort with AddressSanitizer).
#   3. CLI mutual-exclusion guard (`E0012` on `al build --sanitize=all`).
#   4. Strict ISO C11 (`-std=c11 -Wpedantic -Wall -Wextra -Werror`) under BOTH `-fsanitize=address,undefined`
#      AND `-fsanitize=thread` covering RAII, `defer`, `errdefer`, `do/catch`, loop `break`/`continue`,
#      aliased Span returns, conditional `.deallocate()`, and heap-span reassignment.
set -euo pipefail

cd "$(dirname "$0")/.."
AL="${AL_BIN:-$PWD/build/al}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/al-san.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

export AL_STD_DIR="$PWD/std"

echo "[sanitizers] 1/4: native LLVM --sanitize=all (ASan+UBSan + TSan) on stdlib suites"
for mod in \
  std/crypto/replay.al \
  std/net/lpm.al \
  std/http/h1/response_parser.al \
  std/time/iso8601.al; do
  "$AL" test --auto --sanitize=all "$mod" >/dev/null
  echo "  ok: --sanitize=all $mod"
done

echo "[sanitizers] 2/4: live adversarial ASan heap-use-after-free detection"
cat > "$TMP/uaf.al" <<'EOF'
mod test.san_uaf
fun main() -> i32 {
    let p: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: 32) }
    unsafe { UnsafeRawBuffer.store<u8>(p, at: 0, 42) }
    unsafe { UnsafeRawBuffer.free(p) }
    let v: u8 = unsafe { UnsafeRawBuffer.load<u8>(p, at: 0) }
    v as i32
}
EOF
"$AL" build --sanitize=asan "$TMP/uaf.al" -o "$TMP/uaf_bin" >/dev/null
if "$TMP/uaf_bin" >/dev/null 2>"$TMP/uaf.err"; then
  echo "FAIL: --sanitize=asan binary did NOT trap on heap-use-after-free!" >&2
  exit 1
fi
if ! grep -q "AddressSanitizer: heap-use-after-free" "$TMP/uaf.err"; then
  echo "FAIL: --sanitize=asan did not emit AddressSanitizer heap-use-after-free report!" >&2
  cat "$TMP/uaf.err" >&2
  exit 1
fi
echo "  ok: AddressSanitizer caught live heap-use-after-free"

echo "[sanitizers] 3/4: E0012 (--sanitize=all) & E0013 (--cert-ct + --sanitize) mutual-exclusion guards"
if "$AL" build --sanitize=all "$TMP/uaf.al" -o "$TMP/bad_bin" >"$TMP/e0012.out" 2>&1; then
  echo "FAIL: al build --sanitize=all should fail with E0012!" >&2
  exit 1
fi
grep -q "E0012" "$TMP/e0012.out"
echo "  ok: E0012 rejected al build --sanitize=all"
if "$AL" build --emit=obj --cert-ct --sanitize=asan "$TMP/uaf.al" -o "$TMP/bad_ct.o" >"$TMP/e0013.out" 2>&1; then
  echo "FAIL: al build-obj --cert-ct --sanitize=asan should fail with E0013!" >&2
  exit 1
fi
grep -q "E0013" "$TMP/e0013.out"
echo "  ok: E0013 rejected al build-obj --cert-ct --sanitize=asan"

echo "[sanitizers] 4/4: ISO C11 -std=c11 -Wpedantic -Wall -Wextra -Werror under ASan+UBSan and TSan"
cat > "$TMP/c11_raii.al" <<'EOF'
mod test.c11_raii_gate
enum Boom: u8 { case fail }
fun mayFail(bad: bool) throws(Boom) -> i32 {
    var tmp = Span<u8>(heap: 24)
    tmp[0] = 9
    var flag: i32 = 0
    defer(onError) { flag = 1 }
    if bad { throw Boom.fail }
    (tmp[0] as i32) + flag
}
fun makeAliased() -> Span<u8> {
    var b = Span<u8>(heap: 32)
    b[0] = 77
    let r: Span<u8> = b
    return r
}
fun testControl(flag: bool) -> i32 {
    var acc: i32 = 0
    var a = Span<u8>(heap: 16)
    a[0] = 5
    defer { acc += 10 }
    if flag { a.deallocate() }
    for i in 0..4 {
        var lp = Span<u8>(heap: 24)
        lp[0] = i as u8
        if i == 2 { break }
    }
    var re = Span<u8>(heap: 8)
    re[0] = 3
    re = Span<u8>(heap: 16)
    re[0] = 4
    var caught: i32 = 0
    do {
        let _x: i32 = try mayFail(bad: true)
        caught += _x
    } catch _ {
        caught = 1
    }
    var okVal: i32 = 0
    do {
        okVal = try mayFail(bad: false)
    } catch _ {
        okVal = 0
    }
    acc + (re[0] as i32) + caught + okVal
}
fun main() -> i32 {
    var s: Span<u8> = makeAliased()
    let v: i32 = s[0] as i32
    s.deallocate()
    let r1: i32 = testControl(flag: true)
    let r2: i32 = testControl(flag: false)
    (v == 77 && r1 == 14 && r2 == 14) ? 0 : 1
}
EOF
"$AL" build --emit=c "$TMP/c11_raii.al" -o "$TMP/c11_raii.c" >/dev/null
clang -std=c11 -Wpedantic -Wall -Wextra -Werror -fsanitize=address,undefined "$TMP/c11_raii.c" -o "$TMP/c11_raii_asan"
"$TMP/c11_raii_asan"
echo "  ok: C11 -std=c11 -Wpedantic -Werror -fsanitize=address,undefined"
clang -std=c11 -Wpedantic -Wall -Wextra -Werror -fsanitize=thread "$TMP/c11_raii.c" -o "$TMP/c11_raii_tsan"
"$TMP/c11_raii_tsan"
echo "  ok: C11 -std=c11 -Wpedantic -Werror -fsanitize=thread"
echo "[sanitizers] ALL PASS"
