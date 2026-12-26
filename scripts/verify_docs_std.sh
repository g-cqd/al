#!/usr/bin/env bash
# Platform-aware Executable Docs verifier for `std/`:
# - On macOS ARM64: runs `./build/al doc --verify std/` across ALL stdlib modules (incl. Metal/ObjC/ARMv8).
# - On Linux x86-64: runs `./build/al doc --verify` on every cross-platform stdlib module and
#   `./build/al verify --auto` on the explicit allowlist of macOS-only / ARM64-only / Linux-ORC-libgcc modules.
set -euo pipefail

AL="${1:-./build/al}"
OS="$(uname -s)"
ARCH="$(uname -m)"

if [ "$OS" = "Darwin" ] && [ "$ARCH" = "arm64" ]; then
    exec "$AL" doc --verify std/
fi

# Explicit host-excluded modules on Linux x86-64:
# - macOS ObjC/Metal/AppKit/CoreGraphics/CoreText/CGS/Darwin locks/QoS/kqueue:
#   std/ml/metal_ml.al, std/platform/gpu/*, std/platform/objc/*,
#   std/graphics/render/metal_renderer.al, std/graphics/vector/sf_symbols.al,
#   std/graphics/font/*, std/bench/{capi,charts,cli,clock,report,runner}.al,
#   std/ui/window/*, std/ui/core/surface.al,
#   std/ui/dsl/{app,app_loop,environment,kit_bridge,menu_dsl,scene_dsl}.al,
#   std/concurrency/{sync,task}.al, std/testing/{clock,probe}.al,
#   std/net/reactor.al, std/http/client.al
# - ARMv8 SHA2/AES intrinsics:
#   std/crypto/{sha256,hmac,hkdf,aes_gcm}.al, std/tools/audit.al,
#   std/http/{auth,h3/h3_exchange}.al, std/net/{quic/quic_packet,tls/tls13*}.al
# - Linux ORC JIT missing libgcc __divti3: std/math/wide_int.al
is_host_excluded() {
    case "$1" in
        std/ml/metal_ml.al|\
        std/platform/gpu/*|std/platform/objc/*|\
        std/graphics/render/metal_renderer.al|std/graphics/vector/sf_symbols.al|\
        std/graphics/font/*|\
        std/bench/capi.al|std/bench/charts.al|std/bench/cli.al|\
        std/bench/clock.al|std/bench/cmd_runner.al|std/bench/process_watch.al|\
        std/bench/report.al|std/bench/runner.al|\
        std/ui/window/*|std/ui/core/surface.al|\
        std/ui/dsl/app.al|std/ui/dsl/app_loop.al|std/ui/dsl/environment.al|\
        std/ui/dsl/kit_bridge.al|std/ui/dsl/menu_dsl.al|std/ui/dsl/scene_dsl.al|\
        std/concurrency/sync.al|std/concurrency/task.al|\
        std/testing/clock.al|std/testing/probe.al|\
        std/net/reactor.al|std/http/client.al|\
        std/crypto/sha256.al|std/crypto/hmac.al|std/crypto/hkdf.al|std/crypto/aes_gcm.al|\
        std/tools/audit.al|\
        std/http/auth.al|std/http/h3/h3_exchange.al|\
        std/net/quic/quic_packet.al|std/net/tls/tls13.al|std/net/tls/tls13_keys.al|std/net/tls/tls13_record.al|\
        std/math/wide_int.al)
            return 0 ;;
        *)
            return 1 ;;
    esac
}

pass=0
verified_only=0
fail=0

while IFS= read -r f; do
    if is_host_excluded "$f"; then
        if "$AL" verify --auto "$f" >/dev/null 2>&1; then
            verified_only=$((verified_only + 1))
        else
            echo "FAIL-VERIFY $f"
            fail=$((fail + 1))
        fi
    else
        if "$AL" doc --verify "$f" >/dev/null 2>&1; then
            pass=$((pass + 1))
        else
            echo "FAIL-DOCTEST $f"
            "$AL" doc --verify "$f" || true
            fail=$((fail + 1))
        fi
    fi
done < <(grep -rl '///.*```al' std/ | sort)

echo "verify_docs_std ($OS/$ARCH): $pass doctest-passed, $verified_only static-verified (host-excluded), $fail failed"
[ "$fail" -eq 0 ]
