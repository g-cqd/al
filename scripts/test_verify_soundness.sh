#!/usr/bin/env bash
# Adversarial Formal Verification Soundness Fixture Runner (`fixtures/verify/`).
#
# Demonstrates that `al`'s verification layers (`SpecVerifier`, `InvariantVerifier`,
# `ProtocolAxiomVerifier`, `OwnershipLinear`, `SemIR` IFC, `ConstCheck`, and `PostRaCtCert`)
# actively reject wrong proofs, broken invariants, vacuous/violated axioms, linear resource bugs,
# secret information leaks, and constant cycles — while also tracking genuine verifier soundness
# challenge gaps (`fixtures/verify/xfail_gaps/`) as XFAILs that automatically alert (XPASS) as
# soon as the compiler closes each gap!
#
# Exit status:
#   0 = All `reject/` fixtures rejected, all `accept/` fixtures certified, and Post-RA CT negative
#       check rejected. (`xfail_gaps/` are reported transparently as XFAIL or XPASS-PROMOTE.)
#   1 = Regression: any `reject/` fixture wrongly accepted, or any `accept/` fixture wrongly rejected.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
AL_BIN="${AL_BIN:-$ROOT/build/al}"
STRICT_GAPS="${STRICT_GAPS:-0}"

[[ -x "$AL_BIN" ]] || { echo "test_verify_soundness.sh: compiler missing at $AL_BIN" >&2; exit 2; }

PASS=0
FAIL=0
XFAIL=0
XPASS=0

echo "=== al Formal Verification Adversarial Soundness Suite ==="
echo "Binary : $AL_BIN"
echo ""

echo "--- 1. Negative Fixtures (MUST REJECT with non-zero exit) ---"
for f in "$ROOT"/fixtures/verify/reject/*.al; do
    base="$(basename "$f")"
    rc=0
    out="$(cd "$ROOT" && "$AL_BIN" verify --auto "$f" 2>&1)" || rc=$?
    if [[ "$rc" -ne 0 ]]; then
        printf "  [PASS-REJECT] %-44s (rc=%d)\n" "$base" "$rc"
        PASS=$((PASS + 1))
    else
        printf "  [FAIL-ACCEPT] %-44s UNEXPECTEDLY PASSED: %s\n" "$base" "$out" >&2
        FAIL=$((FAIL + 1))
    fi
done

echo ""
echo "--- 2. Positive Contrast Fixtures (MUST CERTIFY with rc=0) ---"
for f in "$ROOT"/fixtures/verify/accept/*.al; do
    base="$(basename "$f")"
    rc=0
    out="$(cd "$ROOT" && "$AL_BIN" verify --auto "$f" 2>&1)" || rc=$?
    if [[ "$rc" -eq 0 ]]; then
        printf "  [PASS-ACCEPT] %-44s (rc=0)\n" "$base"
        PASS=$((PASS + 1))
    else
        printf "  [FAIL-REJECT] %-44s UNEXPECTEDLY REJECTED (rc=%d): %s\n" "$base" "$rc" "$out" >&2
        FAIL=$((FAIL + 1))
    fi
done

echo ""
echo "--- 3. Machine-Code Post-RA CT Negative Check (secret division -> REJECT mask=2) ---"
TMP="$(mktemp -d /tmp/al-verify-ct.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
rc_ct=0
out_ct="$(cd "$ROOT" && "$AL_BIN" build-obj -O2 --cert-ct --auto "$ROOT/fixtures/verify/xfail_gaps/11_gap_ifc_secret_division.al" -o "$TMP/sdiv.o" 2>&1)" || rc_ct=$?
if [[ "$rc_ct" -ne 0 ]] && printf '%s' "$out_ct" | grep -q "REJECT"; then
    printf "  [PASS-REJECT] %-44s (Post-RA CT caught udiv: rc=%d)\n" "11_gap_ifc_secret_division.al (--cert-ct)" "$rc_ct"
    PASS=$((PASS + 1))
else
    printf "  [FAIL-ACCEPT] %-44s Post-RA CT failed to reject secret udiv: %s\n" "11_gap_ifc_secret_division.al" "$out_ct" >&2
    FAIL=$((FAIL + 1))
fi

echo ""
echo "--- 4. Verifier Soundness Challenge Gaps (tracked XFAILs; XPASS means compiler closed the gap!) ---"
for f in "$ROOT"/fixtures/verify/xfail_gaps/*.al; do
    base="$(basename "$f")"
    rc=0
    out="$(cd "$ROOT" && "$AL_BIN" verify --auto "$f" 2>&1)" || rc=$?
    if [[ "$rc" -ne 0 ]]; then
        printf "  [XPASS-FIXED] %-44s NOW REJECTED (rc=%d) -> promote to reject/!\n" "$base" "$rc"
        XPASS=$((XPASS + 1))
    else
        printf "  [XFAIL-GAP]   %-44s still accepted (rc=0) — tracked soundness gap\n" "$base"
        XFAIL=$((XFAIL + 1))
    fi
done

echo ""
echo "Summary: $PASS passed, $FAIL failed | tracked gaps: $XFAIL XFAIL, $XPASS XPASS"
if [[ "$STRICT_GAPS" == "1" && "$XFAIL" -gt 0 ]]; then
    echo "STRICT_GAPS=1: $XFAIL soundness gaps remain open." >&2
    exit 1
fi
[[ "$FAIL" -eq 0 ]]
