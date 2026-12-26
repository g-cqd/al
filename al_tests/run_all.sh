#!/usr/bin/env bash
# al zero-Swift test suite runner (`al_tests/` + `compiler/` + `std/` + `docs/snippets/` + `examples/`).
# Uses native `al test --list --classify` auto-discovery & compiler-driven Target/OS classification (BSOTA-29 t820).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AL="${1:-$ROOT/build/al}"
JOBS="${AL_TEST_JOBS:-6}"
if [ ! -x "$AL" ]; then
    echo "al binary not found at $AL — run seed/bootstrap.sh first" >&2
    exit 1
fi

OS_NAME="$(uname -s)"
ARCH_NAME="$(uname -m)"

# Files excluded from standalone `al test --auto`:
# - `compiler/emit/llvm_lower_call.al`: cyclic with `llvm_expr_init.al` (covered by `t_llvm_emit_suite.al`)
# - On Linux: suites classified `darwin` by `al test --list --classify` plus transitive Darwin UI/font/bench/JIT trees
# - On non-ARM64 hosts: ARM64 inline-asm suite (`t_inline_asm.al`)
should_skip() {
    local path="$1"
    local cls="${2:-portable}"
    case "$path" in
        compiler/emit/llvm_lower_call.al) return 0 ;;
    esac
    if [ "$OS_NAME" != "Darwin" ]; then
        if [ "$cls" = "darwin" ]; then
            return 0
        fi
        case "$path" in
            compiler/tpde/jit.al|std/bench/*|std/concurrency/task.al|std/graphics/font/*|std/platform/gpu/*|std/platform/objc/*|std/testing/clock.al|std/testing/probe.al|std/ui/*)
                return 0 ;;
        esac
    fi
    case "$ARCH_NAME" in
        arm64|aarch64) ;;
        *)
            case "$path" in
                compiler/tests/t_inline_asm.al) return 0 ;;
            esac
            ;;
    esac
    return 1
}

# Suites with modifier-prefixed `serialized throws test` or triple-quoted docstrings before `suite`:
EXTRA_SUITES=(
    std/diagnostics/sarif.al
    std/http/h2/h2_exchange.al
    std/http/h3/h3_exchange.al
    std/tools/pkg_sbom.al
)

cd "$ROOT"
SUITES=()
while IFS=$'\t' read -r s cls; do
    [ -n "$s" ] || continue
    if ! should_skip "$s" "$cls"; then
        SUITES+=("$s")
    fi
done < <({
    "$AL" test --list --classify al_tests compiler std docs/snippets examples
    for ex in "${EXTRA_SUITES[@]}"; do
        printf "%s\tportable\n" "$ex"
    done
} | sort -u -t $'\t' -k1,1)

TMPDIR_RUN="$(mktemp -d)"
trap 'rm -rf "$TMPDIR_RUN"' EXIT

# shellcheck disable=SC2016
printf "%s\n" "${SUITES[@]}" | xargs -P "$JOBS" -I {} bash -c '
    al_bin="$1"; s="$2"; outdir="$3"
    key="${s//\//_}"
    if out="$("$al_bin" test --auto "$s" 2>&1)" && ! grep -q "\[FAIL\]" <<<"$out"; then
        printf "  PASS  %s (%s)\n" "$s" "$(printf "%s\n" "$out" | tail -n 1)" > "$outdir/$key.ok"
    else
        { printf "  FAIL  %s\n" "$s"; printf "%s\n" "$out" | sed "s/^/        /"; } > "$outdir/$key.fail"
    fi
' _ "$AL" {} "$TMPDIR_RUN"

PASS=$(find "$TMPDIR_RUN" -name "*.ok" | wc -l | tr -d " ")
FAIL=$(find "$TMPDIR_RUN" -name "*.fail" | wc -l | tr -d " ")
if [ "$FAIL" -gt 0 ]; then
    cat "$TMPDIR_RUN"/*.fail >&2
fi
echo "al_tests summary: $PASS passed, $FAIL failed (total ${#SUITES[@]}, jobs=$JOBS)"
[ "$FAIL" -eq 0 ]
