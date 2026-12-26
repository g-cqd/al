#!/usr/bin/env bash
# Concurrency Sanitizer (TSan + ASan) & DPOR / Weak-Memory Verification Gate (`t547`).
#
# Verifies:
#   1. Formal concurrency & stdlib suites (`dpor`, `weak_memory`, `atomic`, `sync`,
#      `worksteal`, `thread`, `t_async_let`) pass under BOTH `--sanitize=tsan` AND `--sanitize=asan`.
#   2. Live 4-thread `async let` + `Atomic<u64>` stress harness (20,000 concurrent increments)
#      passes with exact count and ZERO data races under `--sanitize=tsan` and `--sanitize=asan`.
#   3. Live adversarial unsynchronized data race built with `--sanitize=tsan` MUST be caught
#      with `ThreadSanitizer: data race` (proving TSan instrumentation is genuinely active).
set -euo pipefail

cd "$(dirname "$0")/.."
if [[ -n "${AL_BIN:-}" ]]; then
  AL="$AL_BIN"
elif [[ -x "$PWD/build/al" ]]; then
  AL="$PWD/build/al"
else
  AL="${HOME}/.local/bin/al"
fi

if [[ ! -x "$AL" ]]; then
  echo "FAIL: al compiler binary not found or not executable: $AL" >&2
  exit 1
fi

TMP="$(mktemp -d "${TMPDIR:-/tmp}/al-conc-san.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

export AL_STD_DIR="$PWD/std"

echo "[concurrency-san] 1/3: --sanitize=tsan & --sanitize=asan on DPOR, weak-memory & concurrency suites"
for mod in \
  std/formal/dpor.al \
  std/formal/weak_memory.al \
  std/concurrency/atomic.al \
  std/concurrency/sync.al \
  std/concurrency/worksteal.al \
  std/concurrency/thread.al \
  compiler/tests/t_async_let.al; do
  "$AL" test --auto --sanitize=tsan "$mod" >/dev/null
  "$AL" test --auto --sanitize=asan "$mod" >/dev/null
  echo "  ok (tsan + asan): $mod"
done

echo "[concurrency-san] 2/3: live 4-thread synchronized stress harness (tsan + asan, 0 races)"
cat > "$TMP/clean_stress.al" <<'EOF'
proven mod test.conc_clean_stress
use al.std.concurrency.atomic

pub fun main() -> i32 {
    var counter = Atomic<u64>(0)
    async let w0: u64 = {
        for _ in 0..5000 { let _p: u64 = counter.fetchAdd(1) }
        1
    }
    async let w1: u64 = {
        for _ in 0..5000 { let _p: u64 = counter.fetchAdd(1) }
        1
    }
    async let w2: u64 = {
        for _ in 0..5000 { let _p: u64 = counter.fetchAdd(1) }
        1
    }
    async let w3: u64 = {
        for _ in 0..5000 { let _p: u64 = counter.fetchAdd(1) }
        1
    }
    let s: u64 = (await w0) +% (await w1) +% (await w2) +% (await w3)
    (s == 4 && counter.load() == 20000) ? 0 : 1
}
EOF
"$AL" build --auto --sanitize=tsan "$TMP/clean_stress.al" -o "$TMP/stress_tsan" >/dev/null
TSAN_OPTIONS="halt_on_error=1" "$TMP/stress_tsan"
"$AL" build --auto --sanitize=asan "$TMP/clean_stress.al" -o "$TMP/stress_asan" >/dev/null
"$TMP/stress_asan"
echo "  ok: 4-thread Atomic<u64> stress (20,000 increments, 0 TSan/ASan findings)"

echo "[concurrency-san] 3/3: adversarial unsynchronized race MUST trip ThreadSanitizer"
cat > "$TMP/adv_race.al" <<'EOF'
mod test.conc_adv_race
pub fun main() -> i32 {
    let p: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: 64) }
    unsafe { UnsafeRawBuffer.store<u64>(p, at: 0, 0) }
    async let w1: i64 = {
        for _ in 0..10000 {
            let cur: u64 = unsafe { UnsafeRawBuffer.load<u64>(p, at: 0) }
            unsafe { UnsafeRawBuffer.store<u64>(p, at: 0, cur +% 1) }
        }
        1
    }
    async let w2: i64 = {
        for _ in 0..10000 {
            let cur: u64 = unsafe { UnsafeRawBuffer.load<u64>(p, at: 0) }
            unsafe { UnsafeRawBuffer.store<u64>(p, at: 0, cur +% 1) }
        }
        1
    }
    let _a: i64 = await w1
    let _b: i64 = await w2
    let v: u64 = unsafe { UnsafeRawBuffer.load<u64>(p, at: 0) }
    unsafe { UnsafeRawBuffer.free(p) }
    (v & 1) as i32
}
EOF
"$AL" build --sanitize=tsan "$TMP/adv_race.al" -o "$TMP/adv_race_bin" >/dev/null
if TSAN_OPTIONS="halt_on_error=1:abort_on_error=0" "$TMP/adv_race_bin" >/dev/null 2>"$TMP/race.err"; then
  echo "FAIL: --sanitize=tsan binary did NOT trap on intentional multi-threaded data race!" >&2
  exit 1
fi
if ! grep -q "ThreadSanitizer: data race" "$TMP/race.err"; then
  echo "FAIL: stderr missing 'ThreadSanitizer: data race' diagnostic:" >&2
  cat "$TMP/race.err" >&2
  exit 1
fi
echo "  ok: TSan caught intentional multi-threaded data race"

echo "[concurrency-san] 4/4: --concurrency=pct deterministic multi-seed PCT scheduler (t620)"
"$AL" test --auto --concurrency=pct compiler/tests/t_async_let.al >/dev/null
"$AL" test --auto --pct-seed=42 compiler/tests/t_async_let.al >/dev/null
echo "  ok: --concurrency=pct (4 schedules) & --pct-seed=42 passed"

echo "[concurrency-san] ALL CHECKS PASSED"
