#!/usr/bin/env bash
# End-to-End Native Executable Build Smoke Test for ALL 11 examples/ apps.
# Verifies every example in examples/ compiles, links natively with zero Swift/C/clang, and runs cleanly (CLI apps).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AL_BIN="${AL_BIN:-$ROOT/build/al}"
OPT="${OPT:--O0}"
TMP="$(mktemp -d /tmp/al-examples-smoke.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

if [[ ! -x "$AL_BIN" ]]; then
    echo "error: compiler binary not found at $AL_BIN" >&2
    exit 1
fi

EXAMPLES=(
    examples/hello-project/src/lib.al
    examples/verigate/src/main.al
    examples/stdlib_parity_demo.al
    examples/frontier_perf_demo.al
    examples/ui_mini_counter.al
    examples/ui_calculator.al
    examples/ui_command_studio.al
    examples/ui_declarative_app.al
    examples/ui_font_book.al
    examples/ui_font_showcase.al
    examples/ui_materials_studio.al
    examples/ui_transitions_studio.al
    examples/ui_window.al
    examples/ui_workspace_app.al
)

PASS=0
FAIL=0

echo "=== al Native Executable Examples Build Smoke Test ($OPT) ==="
echo "Binary : $AL_BIN"

pushd "$ROOT" >/dev/null
for ex in "${EXAMPLES[@]}"; do
    base="$(basename "$ex" .al)"
    [[ "$base" == "lib" ]] && base="hello_project"
    [[ "$ex" == "examples/verigate/src/main.al" ]] && base="verigate"
    out="$TMP/$base"
    if log="$("$AL_BIN" build "$OPT" --cache "$TMP/cache" --auto "$ex" -o "$out" 2>&1)" && [[ -x "$out" ]]; then
        ms="$(printf '%s\n' "$log" | python3 -c 'import re,sys; m=re.findall(r"([0-9]+\.[0-9]+)\s*ms", sys.stdin.read()); print(m[-1] if m else "?")')"
        printf "  [PASS] %-36s (%7s ms)\n" "$ex" "$ms"
        PASS=$((PASS + 1))
    else
        printf "  [FAIL] %-36s\n" "$ex"
        printf '%s\n' "$log" | tail -n 5
        FAIL=$((FAIL + 1))
    fi
done
popd >/dev/null

# Execute non-GUI CLI examples to verify runtime output too (capture output first to avoid pipefail+grep -q SIGPIPE races).
if [[ -x "$TMP/hello_project" ]]; then
    if out="$("$TMP/hello_project")" && grep -q "midpoint(3_000_000_000, 4_000_000_000)     = 3500000000" <<< "$out"; then
        printf "  [PASS] %-36s (runtime output verified)\n" "examples/hello-project (exec)"
        PASS=$((PASS + 1))
    else
        printf "  [FAIL] %-36s (unexpected runtime output)\n" "examples/hello-project (exec)"
        FAIL=$((FAIL + 1))
    fi
fi

if [[ -x "$TMP/stdlib_parity_demo" ]]; then
    if out="$("$TMP/stdlib_parity_demo")" && grep -q "stdlib_parity_demo: ALL PASS" <<< "$out"; then
        printf "  [PASS] %-36s (runtime output verified)\n" "examples/stdlib_parity_demo (exec)"
        PASS=$((PASS + 1))
    else
        printf "  [FAIL] %-36s (unexpected runtime output)\n" "examples/stdlib_parity_demo (exec)"
        FAIL=$((FAIL + 1))
    fi
fi

if [[ -x "$TMP/verigate" ]]; then
    if out="$("$TMP/verigate")" && grep -q "verigate: ALL PASS" <<< "$out"; then
        printf "  [PASS] %-36s (runtime output verified)\n" "examples/verigate (exec)"
        PASS=$((PASS + 1))
    else
        printf "  [FAIL] %-36s (unexpected runtime output)\n" "examples/verigate (exec)"
        FAIL=$((FAIL + 1))
    fi
fi

if [[ -x "$TMP/frontier_perf_demo" ]]; then
    if out="$("$TMP/frontier_perf_demo")" && grep -q "frontier_perf_demo: ALL PASS" <<< "$out"; then
        printf "  [PASS] %-36s (runtime output verified)\n" "examples/frontier_perf_demo (exec)"
        PASS=$((PASS + 1))
    else
        printf "  [FAIL] %-36s (unexpected runtime output)\n" "examples/frontier_perf_demo (exec)"
        FAIL=$((FAIL + 1))
    fi
fi

echo ""
echo "Examples smoke summary: $PASS passed, $FAIL failed"
[[ "$FAIL" -eq 0 ]]
