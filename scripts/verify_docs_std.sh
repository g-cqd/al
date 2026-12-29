#!/usr/bin/env bash
# Platform-aware Parallel Executable Docs verifier for `std/`:
# - On macOS ARM64: runs `./build/al doc --verify` in parallel across CPU workers on ALL stdlib modules
#   (ZERO exclusions — incl. Metal/ObjC/ARMv8).
# - On Linux x86-64: runs `./build/al doc --verify` in parallel across CPU workers on every cross-platform
#   stdlib module and `./build/al verify --auto` on the explicit allowlist of macOS-only / ARM64-only /
#   Linux-ORC-libgcc modules.
set -euo pipefail

AL="${1:-./build/al}"
OS="$(uname -s)"
ARCH="$(uname -m)"
IS_DARWIN_ARM64=0
if [ "$OS" = "Darwin" ] && [ "$ARCH" = "arm64" ]; then
    IS_DARWIN_ARM64=1
fi

# Explicit host-excluded modules on non-macOS-ARM64 hosts (e.g. Linux x86-64):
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
    if [ "$IS_DARWIN_ARM64" -eq 1 ]; then
        return 1
    fi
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

JOBS="${VERIFY_DOCS_JOBS:-$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 4)}"
if ! [[ "$JOBS" =~ ^[1-9][0-9]*$ ]]; then
    JOBS=4
fi

FILES=()
if [ "$#" -ge 2 ]; then
    shift
    FILES=("$@")
else
    while IFS= read -r f; do
        FILES+=("$f")
    done < <(grep -rl '///.*```al' std/ | sort)
fi

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/verify_docs_std.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT

run_one_file() {
    local idx="$1"
    local f="$2"
    local status_file="$WORK_DIR/status_${idx}.txt"
    local log_file="$WORK_DIR/log_${idx}.txt"
    if is_host_excluded "$f"; then
        if "$AL" verify --auto "$f" >"$log_file" 2>&1; then
            printf 'VERIFY\n' >"$status_file"
        else
            printf 'FAIL-VERIFY\n' >"$status_file"
        fi
    else
        if "$AL" doc --verify "$f" >"$log_file" 2>&1; then
            printf 'PASS\n' >"$status_file"
        else
            printf 'FAIL-DOCTEST\n' >"$status_file"
        fi
    fi
}

ACTIVE_PIDS=()
reap_slots() {
    local next=()
    local p
    for p in "${ACTIVE_PIDS[@]}"; do
        if kill -0 "$p" 2>/dev/null; then
            next+=("$p")
        else
            wait "$p" 2>/dev/null || true
        fi
    done
    ACTIVE_PIDS=("${next[@]}")
}

total="${#FILES[@]}"
idx=0
while [ "$idx" -lt "$total" ]; do
    while [ "${#ACTIVE_PIDS[@]}" -ge "$JOBS" ]; do
        reap_slots
        if [ "${#ACTIVE_PIDS[@]}" -ge "$JOBS" ]; then
            sleep 0.05
        fi
    done
    run_one_file "$idx" "${FILES[$idx]}" &
    ACTIVE_PIDS+=("$!")
    idx=$((idx + 1))
done

for p in "${ACTIVE_PIDS[@]}"; do
    wait "$p" 2>/dev/null || true
done

pass=0
verified_only=0
fail=0

idx=0
while [ "$idx" -lt "$total" ]; do
    f="${FILES[$idx]}"
    status_file="$WORK_DIR/status_${idx}.txt"
    log_file="$WORK_DIR/log_${idx}.txt"
    st="FAIL-MISSING"
    if [ -f "$status_file" ]; then
        st="$(cat "$status_file")"
    fi
    case "$st" in
        PASS)
            pass=$((pass + 1))
            ;;
        VERIFY)
            verified_only=$((verified_only + 1))
            ;;
        FAIL-VERIFY)
            echo "FAIL-VERIFY $f"
            if [ -s "$log_file" ]; then
                cat "$log_file"
            fi
            fail=$((fail + 1))
            ;;
        FAIL-DOCTEST)
            echo "FAIL-DOCTEST $f"
            if [ -s "$log_file" ]; then
                cat "$log_file"
            fi
            fail=$((fail + 1))
            ;;
        *)
            echo "FAIL-WORKER $f ($st)"
            fail=$((fail + 1))
            ;;
    esac
    idx=$((idx + 1))
done

echo "verify_docs_std ($OS/$ARCH, jobs=$JOBS): $pass doctest-passed, $verified_only static-verified (host-excluded), $fail failed"
[ "$fail" -eq 0 ]
