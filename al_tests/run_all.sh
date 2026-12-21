#!/usr/bin/env bash
# Pure-al zero-Swift test suite runner (`al_tests/` + `compiler/` + `std/` — 240+ suites).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AL="${1:-$ROOT/build/al}"
JOBS="${AL_TEST_JOBS:-6}"
if [ ! -x "$AL" ]; then
    echo "al binary not found at $AL — run seed/bootstrap.sh first" >&2
    exit 1
fi

SUITES=(
    al_tests/core_lang_test.al
    al_tests/formal_and_security_test.al
    compiler/analyze/clones.al
    compiler/ast/arena.al
    compiler/crypto/sha256.al
    compiler/driver/al_pure_cache.al
    compiler/emit/llvm_builder.al
    compiler/emit/llvm_ir_ty.al
    compiler/sema/symbols_query.al
    compiler/semir/check_tests.al
    compiler/semir/emit_tests.al
    compiler/semir/lower_tests.al
    compiler/semir/pipeline.al
    compiler/semir/tests.al
    compiler/semir/verify_tests.al
    compiler/tests/sh17_structs_enums_throws.al
    compiler/tests/sh19_slices_forin_decomp.al
    compiler/tests/sh22_test_assertions.al
    compiler/tests/sh23_nested_mut_and_noop.al
    compiler/tests/sh24_overloads_and_defaults.al
    compiler/tests/sh25_family1_syntax.al
    compiler/tests/sh26_contextual_sugar.al
    compiler/tests/sh26_nested_scopes.al
    compiler/tests/sh28_string_escapes.al
    compiler/verify/axiom_tests.al
    compiler/verify/invariant_tests.al
    compiler/verify/sat_rup.al
    compiler/verify/session_ic3.al
    std/bench/alloc_tracker.al
    std/bench/capi.al
    std/bench/clock.al
    std/bench/cmd_runner.al
    std/bench/counters.al
    std/bench/hdr_histogram.al
    std/bench/http_load.al
    std/bench/report.al
    std/bench/runner.al
    std/bench/stats.al
    std/bench/stats_compare.al
    std/collections/ring.al
    std/compiler/egraph.al
    std/compiler/metal_emit.al
    std/compiler/tpde_arm64.al
    std/compiler/wasm_emit.al
    std/concurrency/atomic.al
    std/concurrency/parallel.al
    std/concurrency/thread.al
    std/concurrency/worksteal.al
    std/core/arena.al
    std/core/bytes.al
    std/core/endian.al
    std/core/interner.al
    std/core/lazy.al
    std/core/metrics.al
    std/core/ops.al
    std/core/path.al
    std/core/protocols.al
    std/core/tape.al
    std/core/units.al
    std/crypto/aes_gcm.al
    std/crypto/argon2.al
    std/crypto/blake2b.al
    std/crypto/chacha20.al
    std/crypto/csprng.al
    std/crypto/curve25519_field.al
    std/crypto/hkdf.al
    std/crypto/hmac.al
    std/crypto/keccak.al
    std/crypto/ml_kem.al
    std/crypto/ml_kem_ntt.al
    std/crypto/obfuscation.al
    std/crypto/poly1305.al
    std/crypto/sha256.al
    std/crypto/siphash.al
    std/crypto/x25519.al
    std/diagnostics/analyzer.al
    std/diagnostics/sarif.al
    std/encoding/base64.al
    std/encoding/csv.al
    std/encoding/json/builder.al
    std/encoding/json/json_tests.al
    std/encoding/json/number.al
    std/encoding/json/patch.al
    std/encoding/json/query.al
    std/encoding/json/rpc.al
    std/encoding/json/schema.al
    std/encoding/json/writer.al
    std/encoding/leb128.al
    std/encoding/protobuf/fields.al
    std/encoding/protobuf/frames.al
    std/encoding/protobuf/index.al
    std/encoding/protobuf/text_format.al
    std/encoding/protobuf/wire.al
    std/encoding/toml.al
    std/encoding/yaml.al
    std/formal/cdcl.al
    std/formal/cdcl_heap.al
    std/formal/cdcl_t.al
    std/formal/euf.al
    std/formal/fingerprint_set.al
    std/formal/ic3.al
    std/formal/ieee_fp.al
    std/formal/kernel.al
    std/formal/kernel_term.al
    std/formal/liveness.al
    std/formal/lrat.al
    std/formal/rup.al
    std/formal/sat.al
    std/formal/smt.al
    std/formal/smt_blast.al
    std/formal/smt_blast_gates.al
    std/formal/smt_lexer.al
    std/formal/smt_parser.al
    std/formal/smt_solver.al
    std/formal/tactics.al
    std/formal/unsat_core.al
    std/formal/weak_memory.al
    std/formal/weak_memory_axioms.al
    std/formal/witness.al
    std/graphics/render/color_science.al
    std/graphics/render/glyph.al
    std/graphics/render/material.al
    std/graphics/render/oklab.al
    std/graphics/render/raster.al
    std/graphics/render/render.al
    std/graphics/sdf/sdf.al
    std/graphics/vector/svg.al
    std/graphics/vector/svg_math.al
    std/graphics/vector/vector_morph.al
    std/graphics/vector/vector_outline.al
    std/graphics/vector/vector_raster.al
    std/http/auth.al
    std/http/h09.al
    std/http/h1/chunked.al
    std/http/h1/parser.al
    std/http/h1/parser_conformance.al
    std/http/h1/serializer.al
    std/http/h2/h2.al
    std/http/h2/h2_connection.al
    std/http/h2/h2_exchange.al
    std/http/h2/h2_frames.al
    std/http/h2/h2_headers.al
    std/http/h2/h2_streams.al
    std/http/h2/hpack.al
    std/http/h2/hpack_codec.al
    std/http/h2/hpack_encode.al
    std/http/h2/hpack_huffman.al
    std/http/h2/hpack_huffman_table.al
    std/http/h2/hpack_static.al
    std/http/h2/hpack_store.al
    std/http/h3/h3.al
    std/http/h3/h3_exchange.al
    std/http/h3/qpack.al
    std/http/headers.al
    std/http/proxy.al
    std/http/server/buffer_pool.al
    std/http/server/conn_slab.al
    std/http/server/deadline_wheel.al
    std/http/server/responder.al
    std/http/server/router.al
    std/http/server/server.al
    std/http/server/supervisor.al
    std/http/sse.al
    std/http/types.al
    std/http/validation.al
    std/io/posix.al
    std/math/decimal.al
    std/math/float_math.al
    std/math/geometry.al
    std/meta/macro_vm.al
    std/meta/macros.al
    std/net/addr.al
    std/net/epoll.al
    std/net/io_uring.al
    std/net/posix.al
    std/net/quic/quic.al
    std/net/quic/quic_packet.al
    std/net/reactor.al
    std/net/tcp.al
    std/net/tls/tls13.al
    std/net/tls/tls13_keys.al
    std/net/tls/tls13_record.al
    std/net/udp.al
    std/net/websocket.al
    std/observation/signal.al
    std/testing/expect.al
    std/testing/property.al
    std/testing/registry.al
    std/testing/simulator.al
    std/testing/task_spy.al
    std/text/ascii.al
    std/text/markup/escape.al
    std/text/markup/extract.al
    std/text/markup/parser.al
    std/text/markup/sanitize.al
    std/text/markup/tree.al
    std/text/scan.al
    std/text/utf8.al
    std/time/clock.al
    std/time/date.al
    std/time/iso8601.al
    std/tools/audit.al
    std/tools/bindgen.al
    std/tools/doc.al
    std/tools/harness.al
    std/tools/lsp.al
    std/tools/mutate.al
    std/tools/pkg.al
    std/ui/core/concentric.al
    std/ui/core/input.al
    std/ui/core/interaction.al
    std/ui/core/layout.al
    std/ui/core/theme.al
    std/ui/dsl/commands.al
    std/ui/dsl/environment.al
    std/ui/dsl/menu_dsl.al
    std/ui/motion/animation.al
    std/ui/motion/color_transition.al
    std/ui/motion/frame_pacer.al
    std/ui/motion/reactive.al
    std/ui/motion/scroll_metrics.al
    std/ui/motion/scroll_physics.al
    std/ui/motion/transition_identity.al
    std/ui/motion/transition_shape.al
)

if [ "$(uname -s)" = "Darwin" ]; then
    SUITES+=(
        std/graphics/font/font.al
        std/graphics/font/font_gpos.al
        std/graphics/font/font_var.al
        std/graphics/font/font_var_glyph.al
        std/graphics/font/text_layout.al
        std/graphics/font/unicode_map.al
        std/graphics/vector/sf_symbols.al
        std/platform/gpu/device.al
        std/platform/gpu/kernels.al
        std/platform/gpu/metal.al
        std/ui/motion/symbol_outline_bridge.al
        std/ui/motion/symbol_renderer.al
        std/ui/motion/symbol_transition.al
        std/ui/window/platform.al
        std/ui/window/platform_kit.al
        std/ui/window/render_backend.al
    )
fi

TMPDIR_RUN="$(mktemp -d)"
trap 'rm -rf "$TMPDIR_RUN"' EXIT
cd "$ROOT"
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
