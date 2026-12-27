#!/usr/bin/env bash
# Wave 21–23 End-to-End CI Gate (`t681`).
#
# Live end-to-end verification across Waves 21–23 features:
#   1. `al test --batch` happy-path + failure isolation (`t622`)
#   2. `al test --concurrency=pct` & `--pct-seed=42` (`t620`)
#   3. `al verify-targets` multi-arch ARM64 + x86_64 `[[assembly]]` CT audit + adversarial rejection (`t613`)
#   4. `al audit --boundaries --binary "$AL"` Mach-O/ELF binary symbol audit (`t672`)
#   5. Agent Introspection CLI: `al map --sig --json`, `al show --callers/--obligations`, `al doc --symbols` (`t653`)
#   6. End-to-end PGO: `al build --pgo-gen` -> run -> `llvm-profdata merge` -> `al build --pgo-use` (`t649`)
#   7. Frontend sanitizers: `--sanitize=ubsan`, `--sanitize=rtsan`, `--sanitize=fast` (`t619`, `t633`)
#   8. Wave 21–22 compiler/ABI/SIMD/TPDE suites under `--sanitize=all` (`t612`, `t615`, `t623`, `t645`–`t647`, `t668`, `t676`)
#   9. Optional Wave 23 hooks when present: `al verify --suggest-specs`, `al verify-witness --pbt-tape`, `al run --fast` (`t677`, `t678`)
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

TMP="$(mktemp -d "${TMPDIR:-/tmp}/al-waves-e2e.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
export AL_STD_DIR="$PWD/std"

echo "[waves-e2e] 1/9: al test --batch happy-path & failure isolation (t622)"
"$AL" test --batch compiler/tests/t_ubsan_and_batch.al compiler/tests/t_test_assertions.al >"$TMP/batch_ok.out"
grep -q "2/2 files passed (batched)" "$TMP/batch_ok.out"
cat > "$TMP/fail_case.al" <<'EOF'
mod test.w23_fail_case
test "deliberate failure for batch isolation" {
    expect(2 + 2 == 5)
}
EOF
if "$AL" test --batch compiler/tests/t_test_assertions.al "$TMP/fail_case.al" >"$TMP/batch_fail.out" 2>&1; then
  echo "FAIL: al test --batch did not return non-zero on failing file" >&2
  exit 1
fi
grep -q "\[BATCH PASS\] compiler/tests/t_test_assertions.al" "$TMP/batch_fail.out"
grep -q "\[BATCH FAIL\] $TMP/fail_case.al" "$TMP/batch_fail.out"
echo "  ok: batched happy-path + per-file failure isolation"

echo "[waves-e2e] 2/9: al test --concurrency=pct & --pct-seed=42 (t620)"
"$AL" test --auto --concurrency=pct compiler/tests/t_async_let.al >"$TMP/pct.out"
grep -q "4/4 schedules passed" "$TMP/pct.out"
"$AL" test --auto --pct-seed=42 compiler/tests/t_async_let.al >"$TMP/pct42.out"
grep -q "base_seed=42" "$TMP/pct42.out"
echo "  ok: 4-schedule PCT + pinned --pct-seed=42"

echo "[waves-e2e] 3/9: al verify-targets multi-arch ARM64 + x86_64 [[assembly]] CT audit (t613)"
mkdir -p "$TMP/asm_pkg/asm"
cat > "$TMP/asm_pkg/asm/clean_arm.s" <<'EOF'
.globl _ct_clean_arm
_ct_clean_arm:
  msr dit, #1
  eor x0, x0, x1
  .inst 0xd50330ff
  msr dit, #0
  ret
EOF
cat > "$TMP/asm_pkg/asm/clean_x64.s" <<'EOF'
.globl _ct_clean_x64
_ct_clean_x64:
  xorq %rsi, %rdi
  movq %rdi, %rax
  lfence
  retq
EOF
cat > "$TMP/asm_pkg/al.toml" <<'EOF'
[package]
name = "ct_multiarch"
[[assembly]]
name = "poly_arm64"
arch = "arm64"
source = "asm/clean_arm.s"
require_barrier = true
require_dit = true
[[assembly]]
name = "poly_x86_64"
arch = "x86_64"
source = "asm/clean_x64.s"
require_barrier = true
EOF
"$AL" verify-targets "$TMP/asm_pkg/al.toml" >"$TMP/vt_ok.out"
grep -q "2/2 assembly targets certified" "$TMP/vt_ok.out"

cat > "$TMP/asm_pkg/asm/leaky_arm.s" <<'EOF'
.globl _ct_leaky_arm
_ct_leaky_arm:
  msr dit, #1
  udiv x0, x0, x1
  .inst 0xd50330ff
  msr dit, #0
  ret
EOF
cat > "$TMP/asm_pkg/asm/leaky_x64.s" <<'EOF'
.globl _ct_leaky_x64
_ct_leaky_x64:
  divq %rsi
  retq
EOF
cat > "$TMP/asm_pkg/al_bad.toml" <<'EOF'
[package]
name = "ct_bad"
[[assembly]]
name = "leaky_arm64"
arch = "arm64"
source = "asm/leaky_arm.s"
[[assembly]]
name = "leaky_x86_64"
arch = "x86_64"
source = "asm/leaky_x64.s"
require_barrier = true
EOF
if "$AL" verify-targets "$TMP/asm_pkg/al_bad.toml" >"$TMP/vt_bad.out" 2>&1; then
  echo "FAIL: al verify-targets did not reject adversarial udiv/divq assembly" >&2
  exit 1
fi
grep -q "0/2 assembly targets certified" "$TMP/vt_bad.out"
echo "  ok: clean ARM64+x86_64 certified (2/2) & adversarial udiv/divq rejected (0/2)"

echo "[waves-e2e] 4/9: al audit --boundaries --binary Mach-O/ELF binary symbol audit (t672)"
"$AL" audit --boundaries --binary "$AL" >"$TMP/bin_audit.out"
grep -q "al-trust-boundary-binary:" "$TMP/bin_audit.out"
grep -q "cap_mask=" "$TMP/bin_audit.out"
echo "  ok: $(cat "$TMP/bin_audit.out")"

echo "[waves-e2e] 5/9: Agent Introspection CLI (map --sig --json, show, doc --symbols) (t653)"
"$AL" inspect map --sig --json compiler/tests/t_ubsan_and_batch.al >"$TMP/map.json"
grep -q '"schema":"al-map-v1"' "$TMP/map.json"
grep -q '"name":"safeShift32"' "$TMP/map.json"
"$AL" inspect show --callers safeShift32 compiler/tests/t_ubsan_and_batch.al >"$TMP/callers.out"
grep -q "safeShift32" "$TMP/callers.out"
"$AL" inspect show --obligations certifyBinary compiler/verify/post_ra_ct.al >"$TMP/oblig.out"
grep -q "requires" "$TMP/oblig.out"
"$AL" doc --symbols --json compiler/verify/post_ra_ct.al >"$TMP/doc_syms.json"
grep -q '"schema":"al-doc-symbols-v1"' "$TMP/doc_syms.json"
grep -q '"name":"PostRaCtCert"' "$TMP/doc_syms.json"
echo "  ok: map --sig --json, show --callers/--obligations, doc --symbols --json"

echo "[waves-e2e] 6/9: End-to-end PGO (--pgo-gen -> run -> llvm-profdata merge -> --pgo-use) (t649)"
LLVM_PROFDATA="${LLVM_PROFDATA:-}"
if [[ -z "$LLVM_PROFDATA" ]]; then
  for cand in /opt/homebrew/opt/llvm/bin/llvm-profdata /usr/local/opt/llvm/bin/llvm-profdata /usr/bin/llvm-profdata; do
    if [[ -x "$cand" ]]; then LLVM_PROFDATA="$cand"; break; fi
  done
fi
if [[ -z "$LLVM_PROFDATA" ]] && command -v llvm-profdata >/dev/null 2>&1; then
  LLVM_PROFDATA="$(command -v llvm-profdata)"
fi
if [[ -z "$LLVM_PROFDATA" ]] && command -v xcrun >/dev/null 2>&1; then
  LLVM_PROFDATA="$(xcrun -f llvm-profdata 2>/dev/null || true)"
fi
if [[ -n "$LLVM_PROFDATA" ]] && [[ -x "$LLVM_PROFDATA" ]]; then
  cat > "$TMP/pgo_demo.al" <<'EOF'
mod test.w23_pgo_demo
pub fun accum(n: u64) -> u64 {
    var s: u64 = 0
    for i in 0..n {
        s = (i & 7) == 0 ? (s +% (i *% 3)) : (s ^ (i +% 5))
    }
    s
}
fun main() -> i32 { accum(n: 4096) != 0 ? 0 : 1 }
EOF
  "$AL" build -O2 --pgo-gen="$TMP/pgo.profraw" "$TMP/pgo_demo.al" -o "$TMP/pgo_gen" >/dev/null
  "$TMP/pgo_gen"
  test -s "$TMP/pgo.profraw"
  "$LLVM_PROFDATA" merge -o "$TMP/pgo.profdata" "$TMP/pgo.profraw"
  test -s "$TMP/pgo.profdata"
  "$AL" build -O2 --pgo-use="$TMP/pgo.profdata" "$TMP/pgo_demo.al" -o "$TMP/pgo_use" >/dev/null
  "$TMP/pgo_use"
  echo "  ok: --pgo-gen -> run -> llvm-profdata merge -> --pgo-use"
else
  echo "  skip: llvm-profdata not found on host"
fi

echo "[waves-e2e] 7/9: Frontend sanitizers (--sanitize=ubsan, --sanitize=rtsan, --sanitize=fast) (t619, t633)"
"$AL" test --sanitize=ubsan compiler/tests/t_ubsan_and_batch.al >"$TMP/ubsan.out" 2>&1
grep -q "ubsan: signed-div-overflow" "$TMP/ubsan.out"
grep -q "ubsan: null-pointer-access" "$TMP/ubsan.out"
"$AL" test --sanitize=rtsan compiler/tests/t_test_assertions.al >/dev/null
"$AL" test --sanitize=fast compiler/tests/t_test_assertions.al >/dev/null
echo "  ok: --sanitize=ubsan (div+null traps), --sanitize=rtsan, --sanitize=fast"

echo "[waves-e2e] 8/9: Wave 21–22 compiler/ABI/SIMD/TPDE suites under --sanitize=all"
for suite in \
  compiler/tests/t_inline_asm.al \
  compiler/tests/t_struct_key_dict_and_abi.al \
  compiler/tests/t_sema_layout_and_niche.al \
  compiler/tests/t_simd2_f64_simd8_u16.al \
  compiler/tpde/driver.al; do
  "$AL" test --auto --sanitize=all "$suite" >/dev/null
  echo "  ok (--sanitize=all): $suite"
done

echo "[waves-e2e] 9/9: Optional Wave 23 hooks (auto-detected when present)"
cat > "$TMP/fast_smoke.al" <<'EOF'
mod test.w23_fast_smoke
fun main() -> i32 {
    var s: i32 = 0
    for i in 1..11 { s +%= i }
    s == 55 ? 0 : 1
}
EOF
"$AL" run --fast "$TMP/fast_smoke.al" >/dev/null
echo "  ok: al run --fast (TPDE)"

if grep -q -- "--suggest-specs" compiler/driver/*.al 2>/dev/null; then
  "$AL" verify --suggest-specs compiler/tests/t_ubsan_and_batch.al >/dev/null
  echo "  ok: al verify --suggest-specs"
else
  echo "  skip (pre-Wave-23): al verify --suggest-specs not yet wired"
fi

if grep -q -- "--pbt-tape" compiler/driver/*.al 2>/dev/null; then
  "$AL" verify-witness --pbt-tape compiler/tests/t_test_assertions.al >/dev/null
  echo "  ok: al verify-witness --pbt-tape"
else
  echo "  skip (pre-Wave-23): al verify-witness --pbt-tape not yet wired"
fi

echo "[waves-e2e] ALL CHECKS PASSED"
