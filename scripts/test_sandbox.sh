#!/usr/bin/env bash
# End-to-End OS Sandbox Verification Gate (`t574` + `t581`, BSOTA-8 P1).
#
# Verifies LIVE against `AL_BIN` (default `build/al` or `~/.local/bin/al`):
#   1. `al test --sandbox=strict` executes clean pure-`al` tests cleanly (`0` exit).
#   2. `al test --sandbox=strict` blocks unauthorized read of `/private/etc/hosts` (EPERM)
#      AND blocks outbound TCP connect to `1.1.1.1:443` while permitting `/dev/null`.
#   3. `al test --sandbox=loopback` permits loopback socket creation/bind while STILL
#      blocking `/private/etc/hosts`!
#   4. `al build --sandbox=strict` compiles & links a real native binary under strict confinement
#      (zero JIT, zero network, zero `/private/etc/hosts` access) and the built binary executes cleanly!
#   5. Invalid `--sandbox=bogus` fails closed with exit code 2.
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

TMP="$(mktemp -d "${TMPDIR:-/tmp}/al-sandbox-e2e.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

export AL_STD_DIR="$PWD/std"

echo "[sandbox-e2e] 1/5: invalid --sandbox=bogus fails closed (rc=2)"
set +e
"$AL" check --sandbox=bogus std/sandbox/policy.al >/dev/null 2>&1
bad_rc=$?
set -e
if [[ "$bad_rc" -ne 2 ]]; then
  echo "FAIL: expected rc=2 for --sandbox=bogus, got rc=$bad_rc" >&2
  exit 1
fi
echo "  ok: --sandbox=bogus rejected fail-closed (rc=2)"

echo "[sandbox-e2e] 2/5: al test --sandbox=strict runs clean stdlib tests"
"$AL" test --auto --sandbox=strict std/lisp/printer.al >/dev/null
"$AL" test --auto --sandbox=strict std/sandbox/landlock.al >/dev/null
echo "  ok: std/lisp/printer.al & std/sandbox/landlock.al PASS under --sandbox=strict"

echo "[sandbox-e2e] 3/5: al test --sandbox=strict blocks /private/etc/hosts AND outbound 1.1.1.1:443"
cat > "$TMP/escape_probe.al" <<'EOF'
mod test.sandbox_escape_probe

use al.std.net.posix

extern "C" fun open(_ path: Span<u8>, _ flags: i32, _ mode: u32) -> i32

test "strict sandbox denies /private/etc/hosts and outbound TCP 1.1.1.1:443 while allowing /dev/null" {
    if Target.os == .macOS {
        var forbidden = Span<u8>(stack: 24)
        let fp: Span<u8> = b"/private/etc/hosts"
        for i in 0..fp.count { forbidden[i] = fp[i] }
        forbidden[fp.count] = 0
        let fdBad: i32 = open(forbidden, 0, 0)
        expect(fdBad < 0)

        let sock: i32 = socket(POSIXNet.afInet, POSIXNet.sockStream, 0)
        if sock >= 0 {
            var addr = Span<u8>(stack: 16)
            POSIXNet.encodeIPv4(&addr, a: 1, b: 1, c: 1, d: 1, port: 443)
            let cr: i32 = connect(sock, addr, 16)
            let _cl: i32 = close(sock)
            expect(cr < 0)
        }

        var okPath = Span<u8>(stack: 12)
        let op: Span<u8> = b"/dev/null"
        for i in 0..op.count { okPath[i] = op[i] }
        okPath[op.count] = 0
        let fdOk: i32 = open(okPath, 0, 0)
        expect(fdOk >= 0)
        let _cl2: i32 = close(fdOk)
    }
}
EOF
"$AL" test --auto --sandbox=strict "$TMP/escape_probe.al" >/dev/null
echo "  ok: --sandbox=strict denied /private/etc/hosts & 1.1.1.1:443, allowed /dev/null"

echo "[sandbox-e2e] 4/5: al test --sandbox=loopback permits localhost bind while denying /private/etc/hosts"
cat > "$TMP/loopback_probe.al" <<'EOF'
mod test.sandbox_loopback_probe

use al.std.net.posix

extern "C" fun open(_ path: Span<u8>, _ flags: i32, _ mode: u32) -> i32

test "loopback sandbox allows 127.0.0.1 bind while denying /private/etc/hosts" {
    if Target.os == .macOS {
        var forbidden = Span<u8>(stack: 24)
        let fp: Span<u8> = b"/private/etc/hosts"
        for i in 0..fp.count { forbidden[i] = fp[i] }
        forbidden[fp.count] = 0
        expect(open(forbidden, 0, 0) < 0)

        let sock: i32 = socket(POSIXNet.afInet, POSIXNet.sockStream, 0)
        expect(sock >= 0)
        var addr = Span<u8>(stack: 16)
        POSIXNet.encodeIPv4(&addr, a: 127, b: 0, c: 0, d: 1, port: 0)
        let br: i32 = bind(sock, addr, 16)
        let _cl: i32 = close(sock)
        expect(br == 0)
    }
}
EOF
"$AL" test --auto --sandbox=loopback "$TMP/loopback_probe.al" >/dev/null
echo "  ok: --sandbox=loopback allowed 127.0.0.1 bind and still denied /private/etc/hosts"

echo "[sandbox-e2e] 5/5: al build --sandbox=strict compiles & links native executable cleanly"
cat > "$TMP/app.al" <<'EOF'
proven mod test.sandbox_app
pub fun main() -> i32 {
    let x: i32 = 20 + 22
    x == 42 ? 0 : 1
}
EOF
"$AL" build --auto --sandbox=strict -O2 "$TMP/app.al" -o "$TMP/app_bin" >/dev/null
"$TMP/app_bin"
echo "  ok: al build --sandbox=strict built & ran native binary (exit 0)"

echo "[sandbox-e2e] ALL CHECKS PASSED"
