#!/usr/bin/env bash
# Zero-Swift pure-`al` test runner executing all `al_tests/` + new `std/` compiler/formal/tools suites
# directly via a native pure-`al` compiler binary (`build/al`, or bootstrapped from `seed/al_seed.c.gz`).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

AL_BIN="${1:-$ROOT/build/al}"
if [ ! -x "$AL_BIN" ]; then
    echo "=== Bootstrapping pure-al compiler from seed/al_seed.c.gz -> $AL_BIN ==="
    bash seed/bootstrap.sh "$AL_BIN"
fi

SUITES=(
    al_tests/core_lang_test.al
    al_tests/formal_and_security_test.al
    std/meta/macros.al
    std/meta/macro_vm.al
    std/diagnostics/sarif.al
    std/diagnostics/analyzer.al
    std/compiler/egraph.al
    std/compiler/wasm_emit.al
    std/compiler/metal_emit.al
    std/compiler/tpde_arm64.al
    std/tools/audit.al
    std/tools/pkg.al
    std/tools/doc.al
    std/tools/mutate.al
    std/tools/lsp.al
    std/tools/harness.al
    std/tools/bindgen.al
    std/formal/cdcl.al
    std/formal/lrat.al
    std/formal/kernel.al
    std/formal/tactics.al
    std/formal/ic3.al
    std/formal/liveness.al
    std/formal/weak_memory.al
    std/formal/cdcl_t.al
    std/formal/ieee_fp.al
    std/crypto/ml_kem_ntt.al
    std/crypto/curve25519_field.al
    std/formal/smt_lexer.al
    std/formal/kernel_term.al
    std/formal/cdcl_heap.al
    std/formal/weak_memory_axioms.al
    std/formal/smt_blast_gates.al
    std/collections/ring.al
    std/math/geometry.al
    std/ui/core/theme.al
    std/ui/motion/scroll_metrics.al
    std/bench/clock.al
    std/bench/counters.al
    std/bench/alloc_tracker.al
    std/bench/stats.al
    std/bench/stats_compare.al
    std/bench/hdr_histogram.al
    std/bench/capi.al
)

PASS=0
echo "=== Running ${#SUITES[@]} pure-al test suites via $AL_BIN (ZERO Swift!) ==="
for s in "${SUITES[@]}"; do
    OUT="$("$AL_BIN" test --auto "$s" 2>&1)"
    echo "$OUT"
    if echo "$OUT" | grep -q "\[FAIL\]"; then
        echo "FAIL: suite $s had failing test(s)!" >&2
        exit 1
    fi
    PASS=$((PASS + 1))
done
echo "PASS: $PASS/${#SUITES[@]} pure-al test suites passed (ZERO Swift)!"
