#!/usr/bin/env bash
# al zero-Swift test suite runner (`al_tests/` + `compiler/` + `std/` + `docs/snippets/` + `examples/`).
# Uses native `al test --list` auto-discovery (BSOTA-16 P16-7) instead of a hardcoded file array.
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
# - Darwin-only suites skipped on Linux CI (`std/platform/{objc,gpu}`, Metal/AppKit/CoreText, `std/bench`, `tpde/jit`)
# - ARM64-only inline-asm suite (`t_inline_asm.al`) skipped on non-ARM64 hosts
should_skip() {
    case "$1" in
        compiler/emit/llvm_lower_call.al) return 0 ;;
    esac
    if [ "$OS_NAME" != "Darwin" ]; then
        case "$1" in
            compiler/tpde/jit.al|\
            std/bench/capi.al|std/bench/charts.al|std/bench/cli.al|std/bench/cli_matrix.al|\
            std/bench/clock.al|std/bench/cmd_runner.al|std/bench/report.al|std/bench/runner.al|\
            std/concurrency/sync.al|std/concurrency/task.al|\
            std/graphics/font/font.al|std/graphics/font/font_discovery.al|\
            std/graphics/font/font_gpos.al|std/graphics/font/font_outline.al|\
            std/graphics/font/font_raster.al|std/graphics/font/font_var.al|\
            std/graphics/font/font_var_glyph.al|std/graphics/font/text_layout.al|\
            std/graphics/font/unicode_map.al|std/graphics/render/metal_renderer.al|\
            std/graphics/vector/sf_symbols.al|std/ml/metal_ml.al|\
            std/platform/gpu/*|std/platform/objc/*|\
            std/testing/clock.al|std/testing/probe.al|\
            std/ui/core/surface.al|std/ui/dsl/app.al|std/ui/dsl/app_loop.al|\
            std/ui/dsl/environment.al|std/ui/dsl/kit_bridge.al|std/ui/dsl/menu_dsl.al|\
            std/ui/dsl/scene_dsl.al|std/ui/motion/*|\
            std/ui/window/appkit_events.al|std/ui/window/platform.al|\
            std/ui/window/platform_kit.al|std/ui/window/render_backend.al|\
            std/ui/window/window_backdrop.al)
                return 0 ;;
        esac
    fi
    case "$ARCH_NAME" in
        arm64|aarch64) ;;
        *)
            case "$1" in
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
while IFS= read -r s; do
    [ -n "$s" ] || continue
    if ! should_skip "$s"; then
        SUITES+=("$s")
    fi
done < <({ "$AL" test --list al_tests compiler std docs/snippets examples; printf "%s\n" "${EXTRA_SUITES[@]}"; } | sort -u)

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
