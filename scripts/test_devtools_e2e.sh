#!/usr/bin/env bash
# End-to-End Adversarial DevTools, Post-RA CT Certifier & Whole-Program Atomic Demotion Gate Suite.
# Runs all 37 independent E2E tests + sharded 100% std/ doc --verify concurrently across a
# portable POSIX worker pool (AL_DEVTOOLS_JOBS, default 6) with isolated per-test temp dirs
# and canonical 1..37 ordered output.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AL_BIN="${AL_BIN:-$ROOT/build/al}"
if [[ -z "${AL_DEVTOOLS_JOBS:-}" ]]; then
    _al_ncpu="$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 6)"
    if [[ "$_al_ncpu" =~ ^[1-9][0-9]*$ ]]; then
        if [[ "$_al_ncpu" -ge 8 ]]; then
            AL_DEVTOOLS_JOBS=8
        elif [[ "$_al_ncpu" -ge 6 ]]; then
            AL_DEVTOOLS_JOBS=6
        else
            AL_DEVTOOLS_JOBS=4
        fi
    else
        AL_DEVTOOLS_JOBS=6
    fi
fi
BASE_TMP="$(mktemp -d /tmp/al-devtools-e2e.XXXXXX)"
trap 'rm -rf "$BASE_TMP"' EXIT

if [[ ! -x "$AL_BIN" ]]; then
    echo "error: compiler binary not found at $AL_BIN" >&2
    exit 1
fi

SH_EXT="dylib"
[[ "$(uname -s)" == "Linux" ]] && SH_EXT="so"

echo "=== al DevTools, Post-RA CT & Whole-Program E2E Suite (jobs=$AL_DEVTOOLS_JOBS) ==="
echo "Binary : $AL_BIN"

# Per-worker result helpers (write status + formatted line to $RES_FILE)
ok() {
    printf "PASS\n  [PASS] %s\n" "$1" > "$RES_FILE"
}

fail() {
    printf "FAIL\n  [FAIL] %s\n" "$1" > "$RES_FILE"
}

run_test_1() {
    local TMP="$BASE_TMP/t_1"
    local RES_FILE="$BASE_TMP/res_1.txt"
    mkdir -p "$TMP"
# 1. al build-obj --cert-ct certifies clean constant-time ARM64 object in one step
cat > "$TMP/ct_clean.al" <<'AL'
sealed mod ct_clean
pub fun ctSelect(_ cond: bool, _ a: u64, _ b: u64) -> u64
spec { effects constant_time, no_alloc, no_recursion } {
    ConstantTime.specBarrier()
    ConstantTime.select<u64>(cond, a, b)
}
AL
if out="$("$AL_BIN" build --emit=obj -O3 --cert-ct "$TMP/ct_clean.al" -o "$TMP/ct_clean.o" 2>&1)" \
    && printf '%s' "$out" | grep -q "CERTIFIED"; then
    ok "1. al build-obj --cert-ct certifies clean CT-6 + Blade sb + DIT ARM64 object"
else
    fail "1. al build-obj --cert-ct clean object failed: $out"
fi
}

run_test_2() {
    local TMP="$BASE_TMP/t_2"
    local RES_FILE="$BASE_TMP/res_2.txt"
    mkdir -p "$TMP"
# 2. al build-obj --cert-ct fails closed on leaky secret variable-latency udiv (mask=27)
cat > "$TMP/ct_div.al" <<'AL'
mod ct_div
pub fun leakyDiv(_ a: u64, _ b: u64) -> u64 { b == 0 ? 0 : (a / b) }
AL
rc=0
out="$("$AL_BIN" build --emit=obj -O3 --cert-ct "$TMP/ct_div.al" -o "$TMP/ct_div.o" 2>&1)" || rc=$?
if [[ "$rc" -ne 0 ]] && printf '%s' "$out" | grep -q "REJECT mask=27"; then
    ok "2. al build-obj --cert-ct rejects leaky udiv + missing barrier/DIT (mask=27)"
else
    fail "2. al build-obj --cert-ct leaky udiv unexpected (rc=$rc): $out"
fi
}

run_test_3() {
    local TMP="$BASE_TMP/t_3"
    local RES_FILE="$BASE_TMP/res_3.txt"
    mkdir -p "$TMP"
# 3. al cert-ct rejects secret-indexed memory S-box load (mask=32 SECRET_MEM_INDEX)
cat > "$TMP/ct_sbox.al" <<'AL'
sealed mod ct_sbox
pub fun rawSbox(_ secret: usize, _ tbl: *u8) -> u8
spec { effects constant_time, unsafe, no_alloc, no_recursion } {
    ConstantTime.specBarrier()
    unsafe { tbl[secret & 255] }
}
AL
"$AL_BIN" build --emit=obj -O3 "$TMP/ct_sbox.al" -o "$TMP/ct_sbox.o" >/dev/null
rc=0
out="$("$AL_BIN" verify --cert=ct "$TMP/ct_sbox.o" 2>&1)" || rc=$?
if [[ "$rc" -ne 0 ]] && printf '%s' "$out" | grep -q "REJECT mask=32"; then
    ok "3. al cert-ct rejects secret-indexed memory load (mask=32 SECRET_MEM_INDEX)"
else
    fail "3. al cert-ct S-box unexpected (rc=$rc): $out"
fi
}

run_test_4() {
    local TMP="$BASE_TMP/t_4"
    local RES_FILE="$BASE_TMP/res_4.txt"
    mkdir -p "$TMP"
# 4. al doc emits BOTH Markdown (-o *.md) and searchable HTML5 (-o *.html) with /// comments
if out_md="$("$AL_BIN" doc "$ROOT/std/crypto/constant_time.al" -o "$TMP/ct_doc.md" 2>&1)" \
    && grep -q "^# al API Documentation" "$TMP/ct_doc.md" \
    && grep -q "ConstantTime" "$TMP/ct_doc.md" \
    && out_html="$("$AL_BIN" doc "$ROOT/std/crypto/constant_time.al" -o "$TMP/ct_doc.html" 2>&1)" \
    && grep -q '<!doctype html>' "$TMP/ct_doc.html" \
    && grep -q 'id="q"' "$TMP/ct_doc.html"; then
    ok "4. al doc emits Markdown (-o *.md) AND searchable HTML5 (-o *.html)"
else
    fail "4. al doc failed: md=$out_md html=$out_html"
fi
}

run_test_5() {
    local TMP="$BASE_TMP/t_5"
    local RES_FILE="$BASE_TMP/res_5.txt"
    mkdir -p "$TMP"
# 5. al mutate reports MutDafny spec-clause census AND executable kill score
if out="$(cd "$ROOT" && "$AL_BIN" mutate --auto compiler/verify/proof_token.al 2>&1)" \
    && printf '%s' "$out" | grep -q "al mutate:" \
    && printf '%s' "$out" | grep -q "op-mutants" \
    && printf '%s' "$out" | grep -q "killed"; then
    ok "5. al mutate reports MutDafny census + executable FormalSAT kill-score"
else
    fail "5. al mutate failed: $out"
fi
}

run_test_6() {
    local TMP="$BASE_TMP/t_6"
    local RES_FILE="$BASE_TMP/res_6.txt"
    mkdir -p "$TMP"
# 6. al format formats source idempotently
cat > "$TMP/fmt_sample.al" <<'AL'
mod fmt_sample

pub fun add(_ a: i32, _ b: i32) -> i32 {
    a +% b
}
AL
cp "$TMP/fmt_sample.al" "$TMP/fmt_orig.al"
if "$AL_BIN" format -i "$TMP/fmt_sample.al" >/dev/null 2>&1 && diff -u "$TMP/fmt_orig.al" "$TMP/fmt_sample.al" >/dev/null; then
    ok "6. al format -i is idempotent on canonical source"
else
    fail "6. al format -i changed canonical source or failed"
fi
}

run_test_7() {
    local TMP="$BASE_TMP/t_7"
    local RES_FILE="$BASE_TMP/res_7.txt"
    mkdir -p "$TMP"
# 7. al lsp 1.3 live LSP 3.17 JSON-RPC session: initialize, didOpen, documentSymbol, semantic hover, definition, completion, rename, codeLens, formatting, parse diag, shutdown, exit
if python3 - "$AL_BIN" "$ROOT" <<'PY'
import json, subprocess, sys

al_bin, root = sys.argv[1], sys.argv[2]
def frame(obj):
    body = json.dumps(obj).encode("utf-8")
    return f"Content-Length: {len(body)}\r\n\r\n".encode("ascii") + body

demo_uri = f"file://{root}/demo.al"
clean_src = (
    "proven mod demo\n"
    "/// Adds two signed 32-bit integers.\n"
    "pub fun addPair(_ a: i32, _ b: i32) -> i32 {\n"
    "    a +% b\n"
    "}\n"
    "pub struct BoxedVal {\n"
    "    pub let v: i32\n"
    "}\n"
    "pub fun caller() -> i32 {\n"
    "    addPair(1, 2)\n"
    "}\n"
    "test \"smoke\" { expect(addPair(1, 2) == 3) }\n"
)
broken_src = "mod broken\npub fun bad( -> i32 {\n    1\n"

msgs = b"".join([
    frame({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"processId": None, "rootUri": f"file://{root}", "capabilities": {}}}),
    frame({"jsonrpc": "2.0", "method": "textDocument/didOpen", "params": {"textDocument": {"uri": demo_uri, "languageId": "al", "version": 1, "text": clean_src}}}),
    frame({"jsonrpc": "2.0", "id": 2, "method": "textDocument/documentSymbol", "params": {"textDocument": {"uri": demo_uri}}}),
    frame({"jsonrpc": "2.0", "id": 3, "method": "textDocument/hover", "params": {"textDocument": {"uri": demo_uri}, "position": {"line": 2, "character": 10}}}),
    frame({"jsonrpc": "2.0", "id": 4, "method": "textDocument/definition", "params": {"textDocument": {"uri": demo_uri}, "position": {"line": 9, "character": 6}}}),
    frame({"jsonrpc": "2.0", "id": 5, "method": "textDocument/formatting", "params": {"textDocument": {"uri": demo_uri}, "options": {"tabSize": 4, "insertSpaces": True}}}),
    frame({"jsonrpc": "2.0", "id": 6, "method": "textDocument/completion", "params": {"textDocument": {"uri": demo_uri}, "position": {"line": 9, "character": 7}}}),
    frame({"jsonrpc": "2.0", "id": 7, "method": "textDocument/rename", "params": {"textDocument": {"uri": demo_uri}, "position": {"line": 2, "character": 10}, "newName": "sumPair"}}),
    frame({"jsonrpc": "2.0", "id": 8, "method": "textDocument/codeLens", "params": {"textDocument": {"uri": demo_uri}}}),
    frame({"jsonrpc": "2.0", "method": "textDocument/didOpen", "params": {"textDocument": {"uri": "file:///tmp/broken.al", "languageId": "al", "version": 1, "text": broken_src}}}),
    frame({"jsonrpc": "2.0", "id": 9, "method": "shutdown", "params": None}),
    frame({"jsonrpc": "2.0", "method": "exit", "params": None}),
])

p = subprocess.run([al_bin, "lsp"], input=msgs, capture_output=True, timeout=10)
out = p.stdout.decode("utf-8", errors="replace")
assert p.returncode == 0, f"rc={p.returncode}"
assert '"id":1' in out and '"al lsp"' in out and '"version":"2.0"' in out, f"missing initialize 2.0: {out}"
assert '"textDocument/publishDiagnostics"' in out and demo_uri in out, f"missing clean diags: {out}"
assert '"id":2' in out and '"addPair"' in out and '"BoxedVal"' in out, f"missing documentSymbol: {out}"
assert '"id":3' in out and 'Adds two signed 32-bit integers.' in out, f"missing semantic hover doc: {out}"
assert '"id":4' in out and f'"uri":"{demo_uri}"' in out and '"line":2' in out, f"missing definition: {out}"
assert '"id":5' in out and '"newText":' in out, f"missing formatting TextEdit: {out}"
assert '"id":6' in out and '"label":"addPair"' in out, f"missing completion: {out}"
assert '"id":7' in out and '"newText":"sumPair"' in out, f"missing rename WorkspaceEdit: {out}"
assert '"id":8' in out and '"al.verify"' in out and '"al.test"' in out, f"missing codeLens: {out}"
assert '"file:///tmp/broken.al"' in out and '"severity":1' in out, f"missing severity-1 parse error diag: {out}"
assert '"id":9' in out and '"result":null' in out, f"missing shutdown: {out}"
PY
then
    ok "7. al lsp 1.3 semantic JSON-RPC (symbol, /// hover, def, fmt, completion, rename, codeLens, parse diag)"
else
    fail "7. al lsp 1.3 E2E session failed"
fi
}

run_test_8() {
    local TMP="$BASE_TMP/t_8"
    local RES_FILE="$BASE_TMP/res_8.txt"
    mkdir -p "$TMP"
# 8. --whole-program single-thread atomic demotion enabled (0 thread spawns proven)
cat > "$TMP/wp_single.al" <<'AL'
mod wp_single
use al.std.concurrency.atomic
pub fun main() -> i32 {
    var c = Atomic<u64>(0)
    for _ in 0..1000 { let _ = c.fetchAdd(1) }
    c.load() == 1000 ? 0 : 1
}
AL
if out="$(cd "$ROOT" && "$AL_BIN" build -O2 --whole-program --opt-notes --auto "$TMP/wp_single.al" -o "$TMP/wp_single" 2>&1)" \
    && printf '%s' "$out" | grep -q "single-thread atomic demotion enabled" \
    && "$TMP/wp_single"; then
    ok "8. --whole-program enables single-thread atomic demotion when 0 thread spawns proven"
else
    fail "8. --whole-program single-thread demotion failed: $out"
fi
}

run_test_9() {
    local TMP="$BASE_TMP/t_9"
    local RES_FILE="$BASE_TMP/res_9.txt"
    mkdir -p "$TMP"
# 9. --whole-program suppresses atomic demotion when concurrent TaskGroup thread spawn is present
cat > "$TMP/wp_multi.al" <<'AL'
mod wp_multi
use al.std.concurrency.atomic
use al.std.concurrency.task
pub fun main() -> i32 {
    var c = Atomic<u64>(0)
    TaskGroup<u64>.run(workers: 4) { _ in
        for _ in 0..5000 { let _ = c.fetchAdd(1) }
    }
    c.load() == 20_000 ? 0 : 1
}
AL
if out="$(cd "$ROOT" && "$AL_BIN" build -O2 --whole-program --opt-notes --auto "$TMP/wp_multi.al" -o "$TMP/wp_multi" 2>&1)" \
    && printf '%s' "$out" | grep -q "atomic demotion suppressed" \
    && "$TMP/wp_multi"; then
    ok "9. --whole-program suppresses atomic demotion under TaskGroup & preserves exact 20,000"
else
    fail "9. --whole-program multi-thread suppression failed: $out"
fi
}

run_test_10() {
    local TMP="$BASE_TMP/t_10"
    local RES_FILE="$BASE_TMP/res_10.txt"
    mkdir -p "$TMP"
# 10. al -e instant ORC LLJIT scripting + shebang script mode (zero mod/fun main boilerplate!)
cat > "$TMP/shebang_demo.al" <<'AL'
#!/usr/bin/env al
use al.std.io.path
let p: Span<u8> = "std/process/process.al"
let ext: PathSlice = Path.extension(p, len: p.count)
IO.println("script-ok:\(ext.length)")
AL
if out_e="$(cd "$ROOT" && "$AL_BIN" -e 'IO.println("eval-ok:\(21 *% 2)")' 2>&1)" \
    && printf '%s' "$out_e" | grep -q "eval-ok:42" \
    && out_s="$(cd "$ROOT" && "$AL_BIN" "$TMP/shebang_demo.al" 2>&1)" \
    && printf '%s' "$out_s" | grep -q "script-ok:2"; then
    ok "10. al -e instant ORC LLJIT scripting & #!/usr/bin/env al shebang script mode"
else
    fail "10. scripting mode failed: eval=$out_e script=$out_s"
fi
}

run_test_11() {
    local TMP="$BASE_TMP/t_11"
    local RES_FILE="$BASE_TMP/res_11.txt"
    mkdir -p "$TMP"
# 11. al expand synthesizes @derive(Codable) JSON+Proto codecs & rejects duplicate @field(N) tags
cat > "$TMP/codable_ok.al" <<'AL'
mod codable_ok
@derive(Codable)
pub struct Event {
    @field(1) pub let id: u64
    @field(2) pub let ok: bool
}
AL
cat > "$TMP/codable_dup.al" <<'AL'
mod codable_dup
@derive(Codable)
pub struct BadEvent {
    @field(1) pub let a: u64
    @field(1) pub let b: u64
}
AL
rc_dup=0
out_dup="$(cd "$ROOT" && "$AL_BIN" inspect expand "$TMP/codable_dup.al" 2>&1)" || rc_dup=$?
if out_ok="$(cd "$ROOT" && "$AL_BIN" inspect expand "$TMP/codable_ok.al" -o "$TMP/codable_ok.gen.al" 2>&1)" \
    && printf '%s' "$out_ok" | grep -q "bytes expanded" \
    && grep -q "encodeJson" "$TMP/codable_ok.gen.al" \
    && grep -q "encodeProto" "$TMP/codable_ok.gen.al" \
    && [[ "$rc_dup" -ne 0 ]]; then
    ok "11. al expand synthesizes @derive(Codable) JSON+Proto & rejects duplicate @field(N)"
else
    fail "11. al expand @derive(Codable) failed: ok=$out_ok dup_rc=$rc_dup dup=$out_dup"
fi
}

run_test_12() {
    local TMP="$BASE_TMP/t_12"
    local RES_FILE="$BASE_TMP/res_12.txt"
    mkdir -p "$TMP"
# 12. al expand synthesizes @derive(Codable, Observable) + @ignored & executes generated code live!
cat > "$TMP/obs_model.al" <<'AL'
mod obs_model
use al.std.encoding.json.codec
use al.std.encoding.protobuf.codec
use al.std.ui.core.observation

@derive(Codable, Observable)
pub struct CounterModel {
    @field(1) pub var count: u64
    @field(2) pub let active: bool
    @ignored pub var cachedHash: u64
}
AL
if out_obs="$(cd "$ROOT" && "$AL_BIN" inspect expand "$TMP/obs_model.al" -o "$TMP/obs_ext.al" 2>&1)" \
    && grep -q "keyPathCount" "$TMP/obs_ext.al" \
    && grep -q "setCount" "$TMP/obs_ext.al" \
    && ! grep -q "keyPathCachedHash" "$TMP/obs_ext.al" \
    && ! grep -q "setActive" "$TMP/obs_ext.al"; then
    cp "$TMP/obs_ext.al" "$TMP/obs_full.al"
    cat >> "$TMP/obs_full.al" <<'AL'
test "expanded @derive(Codable, Observable) round-trips JSON, Protobuf & ObservationRegistrar" {
    var m = CounterModel(count: 10, active: true, cachedHash: 7)
    var reg = ObservationRegistrar()
    reg.beginTracking()
    let c0: u64 = m.getCount(&reg)
    let mask: u64 = reg.endTracking()
    m.setCount(10, &reg)
    let unchanged: u64 = reg.currentVersion()
    m.setCount(42, &reg)
    let dirty: u64 = reg.consumeDirty()
    var enc = JSONEncoder(capacity: 128)
    m.encodeJson(&enc)
    let expectedJson: Span<u8> = #"{"count":42,"active":true,"cachedHash":7}"#
    let jsonOk: bool = enc.asSubstring() == expectedJson
    enc.release()
    var pbuf = Span<u8>(stack: 64)
    let plen: usize = m.encodeProto(&pbuf)
    expect(c0 == 10 && mask == CounterModel.keyPathCount() && CounterModel.trackedFieldCount() == 2)
    expect(unchanged == 0 && reg.currentVersion() == 1 && dirty == mask)
    expect(jsonOk)
    expect(plen > 0 && ProtoCodec.getVarint(pbuf, length: plen, field: 1) == 42 && ProtoCodec.getVarint(pbuf, length: plen, field: 3) == 7)
}
AL
    if (cd "$ROOT" && "$AL_BIN" lint "$TMP/obs_full.al" >/dev/null 2>&1 && "$AL_BIN" test --auto "$TMP/obs_full.al" >/dev/null 2>&1); then
        ok "12. al expand @derive(Codable, Observable) + @ObservationIgnored compiles, lints & passes"
    else
        fail "12. expanded @derive(Codable, Observable) failed lint/test"
    fi
else
    fail "12. al expand @derive(Codable, Observable) failed: $out_obs"
fi
}

run_test_13() {
    local TMP="$BASE_TMP/t_13"
    local RES_FILE="$BASE_TMP/res_13.txt"
    mkdir -p "$TMP"
# 13. Zero-step auto @derive(Codable, Observable) + proven compound ops (+%=/-%=/<<=/>>=) + b"..."
cat > "$TMP/wave1_auto.al" <<'AL'
proven mod wave1_auto
use al.std.encoding.json.codec
use al.std.encoding.protobuf.codec
use al.std.ui.core.observation

@derive(Codable, Observable)
pub struct MetricPoint {
    @field(1) pub var value: u64
    @field(2) pub let enabled: bool
    @ignored pub var scratch: u64
}

pub fun wrapShiftStep(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 1000
    ensures result <= 2048
} {
    var v: u64 = x
    v +%= 10
    v -%= 2
    v <<= 1
    v >>= 1
    v
}

test "zero-step auto @derive(Codable, Observable) + wrapping/shift compound ops + b-string" {
    var pt = MetricPoint(value: 5, enabled: true, scratch: 9)
    var reg = ObservationRegistrar()
    reg.beginTracking()
    let v0: u64 = pt.getValue(&reg)
    let mask: u64 = reg.endTracking()
    pt.setValue(5, &reg)
    let vNoop: u64 = reg.currentVersion()
    pt.setValue(wrapShiftStep(x: 34), &reg)
    let dirty: u64 = reg.consumeDirty()
    var enc = JSONEncoder(capacity: 128)
    pt.encodeJson(&enc)
    let expected: Span<u8> = b"{\"value\":42,\"enabled\":true,\"scratch\":9}"
    let jsonOk: bool = enc.asSubstring() == expected
    enc.release()
    var pbuf = Span<u8>(stack: 64)
    let plen: usize = pt.encodeProto(&pbuf)
    var bits: u64 = 1
    bits <<= 3
    bits |= 2
    bits ^= 1
    bits &= 15
    bits *%= 2
    expect(v0 == 5 && vNoop == 0 && reg.currentVersion() == 1 && dirty == mask)
    expect(MetricPoint.trackedFieldCount() == 2 && jsonOk)
    expect(plen > 0 && ProtoCodec.getVarint(pbuf, length: plen, field: 1) == 42)
    expect(bits == 22 && wrapShiftStep(x: 100) == 108)
}
AL
if (cd "$ROOT" && "$AL_BIN" lint "$TMP/wave1_auto.al" >/dev/null 2>&1 \
    && "$AL_BIN" verify --auto "$TMP/wave1_auto.al" >/dev/null 2>&1 \
    && "$AL_BIN" test --auto "$TMP/wave1_auto.al" >/dev/null 2>&1); then
    ok "13. Zero-step auto @derive(Codable, Observable) + proven +%=/-%=/<<=/>>= + b\"...\" pass"
else
    fail "13. auto-derive / compound ops / b-string failed lint/verify/test"
fi
}

run_test_14() {
    local TMP="$BASE_TMP/t_14"
    local RES_FILE="$BASE_TMP/res_14.txt"
    mkdir -p "$TMP"
# 14. Formal Verification Soundness: al verify MUST reject unsigned liar postconditions & broken invariants!
cat > "$TMP/liar_spec.al" <<'AL'
proven mod liar_spec
pub fun badPost(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 10
    ensures result >= 20
} {
    x +% 1
}
AL
cat > "$TMP/broken_inv.al" <<'AL'
proven mod broken_inv
pub struct BadCounter {
    private var n: u64
    invariant { self.n <= 10 }
    pub init() { BadCounter(n: 0) }
    pub mutating fun overflow() {
        self.n = self.n +% 20
    }
}
AL
cat > "$TMP/sound_ok.al" <<'AL'
proven mod sound_ok
pub struct GoodCounter {
    private var n: u64
    invariant { self.n <= 10 }
    pub init() { GoodCounter(n: 0) }
    pub mutating fun inc() {
        if self.n < 10 {
            self.n +%= 1
        }
    }
}
pub fun clampImp(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 100
    ensures x <= 50 ==> result <= 51
} {
    x <= 50 ? (x +% 1) : 50
}
AL
rc_liar=0
(cd "$ROOT" && "$AL_BIN" verify --auto "$TMP/liar_spec.al" >/dev/null 2>&1) || rc_liar=$?
rc_inv=0
(cd "$ROOT" && "$AL_BIN" verify --auto "$TMP/broken_inv.al" >/dev/null 2>&1) || rc_inv=$?
if [[ "$rc_liar" -ne 0 ]] && [[ "$rc_inv" -ne 0 ]] \
    && (cd "$ROOT" && "$AL_BIN" verify --auto "$TMP/sound_ok.al" >/dev/null 2>&1); then
    ok "14. al verify soundness: rejects unsigned liar ensures (rc=$rc_liar) & broken inv (rc=$rc_inv), certifies if/+%= & ==>"
else
    fail "14. al verify soundness check failed (rc_liar=$rc_liar rc_inv=$rc_inv)"
fi
}

run_test_15() {
    local TMP="$BASE_TMP/t_15"
    local RES_FILE="$BASE_TMP/res_15.txt"
    mkdir -p "$TMP"
# 15. Full 4-trait protocol + macro quad: @derive(Codable, Observable) + : Equatable, Hashable + @ignored!
cat > "$TMP/quad_derive.al" <<'AL'
proven mod quad_derive
use al.std.core.ops
use al.std.encoding.json.codec
use al.std.encoding.protobuf.codec
use al.std.ui.core.observation

@derive(Codable, Observable)
pub struct SessionKey: Equatable, Hashable {
    @field(1) pub var seq: u64
    @field(2) pub let active: bool
    @ignored pub var cacheTag: u64
}

test "4-trait @derive(Codable, Observable) + protocol Equatable/Hashable works end-to-end" {
    var a = SessionKey(seq: 7, active: true, cacheTag: 1)
    let b = SessionKey(seq: 7, active: true, cacheTag: 1)
    let c = SessionKey(seq: 8, active: true, cacheTag: 1)
    var h1 = Hasher(k0: 13, k1: 29)
    var h2 = Hasher(k0: 13, k1: 29)
    a.hash(into: &h1)
    b.hash(into: &h2)
    var reg = ObservationRegistrar()
    reg.beginTracking()
    let s0: u64 = a.getSeq(&reg)
    let mask: u64 = reg.endTracking()
    a.setSeq(7, &reg)
    let v0: u64 = reg.currentVersion()
    a.setSeq(42, &reg)
    let dirty: u64 = reg.consumeDirty()
    var enc = JSONEncoder(capacity: 128)
    a.encodeJson(&enc)
    let expected: Span<u8> = b"{\"seq\":42,\"active\":true,\"cacheTag\":1}"
    let jsonOk: bool = enc.asSubstring() == expected
    enc.release()
    var pbuf = Span<u8>(stack: 64)
    let plen: usize = a.encodeProto(&pbuf)
    expect(b == SessionKey(seq: 7, active: true, cacheTag: 1) && b != c && h1.finalize() == h2.finalize())
    expect(s0 == 7 && v0 == 0 && reg.currentVersion() == 1 && dirty == mask && SessionKey.trackedFieldCount() == 2)
    expect(jsonOk && plen > 0 && ProtoCodec.getVarint(pbuf, length: plen, field: 1) == 42)
}
AL
if (cd "$ROOT" && "$AL_BIN" lint "$TMP/quad_derive.al" >/dev/null 2>&1 \
    && "$AL_BIN" verify --auto "$TMP/quad_derive.al" >/dev/null 2>&1 \
    && "$AL_BIN" test --auto "$TMP/quad_derive.al" >/dev/null 2>&1); then
    ok "15. Full 4-trait @derive(Codable, Observable) + protocol Equatable/Hashable quad passes"
else
    fail "15. 4-trait @derive(Codable, Observable) + protocol Equatable/Hashable quad failed lint/verify/test"
fi
}

run_test_16() {
    local TMP="$BASE_TMP/t_16"
    local RES_FILE="$BASE_TMP/res_16.txt"
    mkdir -p "$TMP"
# 16. RUP-certified implication (ensures A ==> B) soundness + De Morgan || invariant narrowing!
cat > "$TMP/liar_imp.al" <<'AL'
proven mod liar_imp
pub fun badImp(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 100
    ensures x <= 50 ==> result >= 100
} {
    x +% 1
}
AL
cat > "$TMP/demorgan_inv.al" <<'AL'
proven mod demorgan_inv
pub struct DualQuota {
    private var used: u64
    private var reserved: u64
    invariant { self.used <= 32 && self.reserved <= 16 }
    pub init() { DualQuota(used: 0, reserved: 0) }
    pub mutating fun take() {
        if self.used >= 32 || self.reserved >= 16 { return }
        self.used +%= 1
        self.reserved +%= 1
    }
}
pub fun goodImp(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 100
    ensures x <= 50 ==> result <= 51
} {
    x +% 1
}
AL
rc_imp=0
(cd "$ROOT" && "$AL_BIN" verify --auto "$TMP/liar_imp.al" >/dev/null 2>&1) || rc_imp=$?
if [[ "$rc_imp" -ne 0 ]] \
    && (cd "$ROOT" && "$AL_BIN" verify --auto "$TMP/demorgan_inv.al" >/dev/null 2>&1); then
    ok "16. RUP implication soundness: rejects liar A ==> B (rc=$rc_imp), certifies valid A ==> B & De Morgan || invariant"
else
    fail "16. RUP implication / De Morgan || soundness failed (rc_imp=$rc_imp)"
fi
}

run_test_17() {
    local TMP="$BASE_TMP/t_17"
    local RES_FILE="$BASE_TMP/res_17.txt"
    mkdir -p "$TMP"
# 17. Native code-intelligence & style CLI subcommands (al deadcode, clones, leaks, search, style)
cat > "$TMP/analyze_probe.al" <<'AL'
proven mod analyze_probe
private fun deadHelper() -> u64 { 42 }
pub fun liveEntry() -> u64 { 1 }
AL
if out_dc="$(cd "$ROOT" && "$AL_BIN" inspect deadcode "$TMP/analyze_probe.al" 2>&1)" \
    && printf '%s' "$out_dc" | grep -q "deadHelper" \
    && printf '%s' "$out_dc" | grep -q "1 unreferenced private decls" \
    && out_cl="$(cd "$ROOT" && "$AL_BIN" inspect clones "$ROOT/std/tools/pkg.al" 2>&1)" \
    && printf '%s' "$out_cl" | grep -q "al clones:" \
    && out_lk="$(cd "$ROOT" && "$AL_BIN" inspect leaks "$ROOT/std/tools/pkg.al" 2>&1)" \
    && printf '%s' "$out_lk" | grep -q "al leaks:" \
    && out_sr="$(cd "$ROOT" && "$AL_BIN" inspect search -o SemVer "$ROOT/std/tools/pkg.al" 2>&1)" \
    && printf '%s' "$out_sr" | grep -q "SemVer" \
    && out_st="$(cd "$ROOT" && "$AL_BIN" format --check "$ROOT/std/tools/pkg.al" 2>&1)" \
    && printf '%s' "$out_st" | grep -q "al format:"; then
    ok "17. Native analyzer CLI (inspect deadcode, clones, leaks, search, format) passes"
else
    fail "17. Native analyzer CLI failed: dc=$out_dc cl=$out_cl lk=$out_lk sr=$out_sr st=$out_st"
fi
}

run_test_18() {
    local TMP="$BASE_TMP/t_18"
    local RES_FILE="$BASE_TMP/res_18.txt"
    mkdir -p "$TMP"
# 18. al test --filter <pat> + expectTrap { ... } child trap-isolation harness
cat > "$TMP/filter_trap.al" <<'AL'
proven mod filter_trap

suite "Filter & Trap E2E" {
    test "alpha_case passes" {
        expect(2 +% 2 == 4)
    }

    test "beta_trap catches OOB Span access" {
        var xs = Span<u64>(stack: 4)
        var idx: usize = 9
        expectTrap {
            let _v: u64 = xs[idx]
        }
    }
}
AL
if out_flt="$(cd "$ROOT" && "$AL_BIN" test --filter beta_trap "$TMP/filter_trap.al" 2>&1)" \
    && printf '%s' "$out_flt" | grep -q "al test: 1/1" \
    && out_all="$(cd "$ROOT" && "$AL_BIN" test "$TMP/filter_trap.al" 2>&1)" \
    && printf '%s' "$out_all" | grep -q "al test: 2/2"; then
    ok "18. al test --filter <pat> & expectTrap { ... } child trap harness pass"
else
    fail "18. al test --filter / expectTrap failed: flt=$out_flt all=$out_all"
fi
}

run_test_19() {
    local TMP="$BASE_TMP/t_19"
    local RES_FILE="$BASE_TMP/res_19.txt"
    mkdir -p "$TMP"
# 19. Native al pkg (init/check/tree/sbom/build), coverage, obligations, audit --strict-ct --export-smt & test --timeout --check-leaks
PKG_DIR="$TMP/demo_pkg_e2e"
mkdir -p "$PKG_DIR/src"
cat > "$PKG_DIR/src/main.al" <<'AL'
proven mod demo_pkg_e2e
pub fun main() -> i32 { 0 }
AL
if (cd "$PKG_DIR" && "$AL_BIN" pkg init demo_pkg_e2e >/dev/null 2>&1) \
    && (cd "$PKG_DIR" && "$AL_BIN" pkg check >/dev/null 2>&1) \
    && out_tree="$(cd "$PKG_DIR" && "$AL_BIN" pkg tree 2>&1)" \
    && printf '%s' "$out_tree" | grep -q "src/main.al" \
    && out_sbom="$(cd "$PKG_DIR" && "$AL_BIN" pkg sbom 2>&1)" \
    && printf '%s' "$out_sbom" | grep -q '"bomFormat":"CycloneDX"' \
    && (cd "$PKG_DIR" && "$AL_BIN" pkg build >/dev/null 2>&1) \
    && out_cov="$(cd "$ROOT" && "$AL_BIN" coverage "$ROOT/std/tools/pkg.al" 2>&1)" \
    && printf '%s' "$out_cov" | grep -q "al coverage:" \
    && out_obl="$(cd "$ROOT" && "$AL_BIN" obligations "$ROOT/std/compiler/theory_opt.al" 2>&1)" \
    && printf '%s' "$out_obl" | grep -q "al obligations:" \
    && out_aud="$(cd "$ROOT" && "$AL_BIN" audit --strict-ct --export-smt "$ROOT/std/compiler/theory_opt.al" 2>&1)" \
    && printf '%s' "$out_aud" | grep -q "(set-logic QF_BV)" \
    && printf '%s' "$out_aud" | grep -q "\[strict-ct\]" \
    && out_tl="$(cd "$ROOT" && "$AL_BIN" test --timeout 5000 --check-leaks "$ROOT/std/tools/pkg.al" 2>&1)" \
    && printf '%s' "$out_tl" | grep -q "0 unfreed allocations"; then
    ok "19. al pkg (init/check/tree/sbom/build), coverage, obligations, audit --strict-ct --export-smt & test --check-leaks pass"
else
    fail "19. al pkg / coverage / obligations / audit / leak-check failed"
fi
}

run_test_20() {
    local TMP="$BASE_TMP/t_20"
    local RES_FILE="$BASE_TMP/res_20.txt"
    mkdir -p "$TMP"
# 20. language features: switch case if-guards, defer { err in ... } & hygienic declarative macro
if out_p22t="$(cd "$ROOT" && "$AL_BIN" test --auto "$ROOT/compiler/tests/t_guards_defer_err_macros.al" 2>&1)" \
    && printf '%s' "$out_p22t" | grep -q "al test: 4/4"; then
    ok "20. syntax (switch case if-guards, defer { err in }, declarative macro, T4c/T2a) runs 4/4"
else
    fail "20. syntax failed: test=$out_p22t"
fi
}

run_test_21() {
    local TMP="$BASE_TMP/t_21"
    local RES_FILE="$BASE_TMP/res_21.txt"
    mkdir -p "$TMP"
# 21. -> some Protocol, CaseIterable/OptionSet protocol synthesis, al doc --check & proven mod defer { err in }
cat > "$TMP/doc_check_ok.al" <<'AL'
proven mod doc_check_ok
/// See [[GoodSym]] for details.
pub fun GoodSym() -> u64 { 1 }
AL
if out_p23="$(cd "$ROOT" && "$AL_BIN" test --auto "$ROOT/compiler/tests/t_opaque_caseiterable_optionset.al" 2>&1)" \
    && printf '%s' "$out_p23" | grep -q "al test: 3/3" \
    && out_dc2="$(cd "$ROOT" && "$AL_BIN" doc --check "$TMP/doc_check_ok.al" 2>&1)" \
    && printf '%s' "$out_dc2" | grep -q "0 broken"; then
    ok "21. (-> some Protocol, CaseIterable/OptionSet protocol synthesis, al doc --check) passes"
else
    fail "21. failed: sh36=$out_p23 doc_check=$out_dc2"
fi
}

run_test_22() {
    local TMP="$BASE_TMP/t_22"
    local RES_FILE="$BASE_TMP/res_22.txt"
    mkdir -p "$TMP"
# 22. concrete verify witnesses, @resultBuilder, al test --doc, KeyPaths, threadlocal var, @dynamic*
cat > "$TMP/witness_bad.al" <<'AL'
proven mod witness_bad
pub fun divZero(x: u64, y: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 10
    ensures result <= 10
} {
    x / y
}
AL
wit_out="$(cd "$ROOT" && "$AL_BIN" verify --auto "$TMP/witness_bad.al" 2>&1 || true)"
if printf '%s' "$wit_out" | grep -q "verify-witness:" \
    && out_p24="$(cd "$ROOT" && "$AL_BIN" test --doc --auto "$ROOT/compiler/tests/t_witnesses_builders_keypaths.al" 2>&1)" \
    && printf '%s' "$out_p24" | grep -q "al test: 5/5"; then
    ok "22. (verify-witness, @resultBuilder, al test --doc, KeyPaths, threadlocal, @dynamic*) passes"
else
    fail "22. failed: wit=$wit_out sh37=$out_p24"
fi
}

run_test_23() {
    local TMP="$BASE_TMP/t_23"
    local RES_FILE="$BASE_TMP/res_23.txt"
    mkdir -p "$TMP"
# 23. procedural macro fun, --target metal-air (AIR 2.6), 600-element Span literal, Certified TV CLI
if out_p25="$(cd "$ROOT" && "$AL_BIN" test --auto "$ROOT/compiler/tests/t_proc_macros_metal_air.al" 2>&1)" \
    && printf '%s' "$out_p25" | grep -q "al test: 2/2" \
    && (cd "$ROOT" && "$AL_BIN" build --emit=llvm --target metal-air "$ROOT/compiler/tests/t_proc_macros_metal_air.al" -o "$TMP/air.ll" >/dev/null 2>&1) \
    && grep -q 'air64-apple-macosx14.0.0' "$TMP/air.ll" \
    && grep -q '!air.version' "$TMP/air.ll"; then
    ok "23. (proc macro fun, --target metal-air AIR 2.6, 600-elem Span literal) passes"
else
    fail "23. failed: sh38=$out_p25"
fi
}

run_test_24() {
    local TMP="$BASE_TMP/t_24"
    local RES_FILE="$BASE_TMP/res_24.txt"
    mkdir -p "$TMP"
# 24. by-ref inout Span<T> reassignment (--check-leaks), al build --shared (ctypes CDLL), Math.fma64
cat > "$TMP/p26_shared.al" <<'AL'
proven mod p26_shared
use al.std.intrinsics.simd
pub fun addMul(a: u64, b: u64) -> u64 { (a *% 3) +% b }
pub fun fmaDemo(a: f64, b: f64, c: f64) -> f64 { Math.fma64(a, b, c) }
AL
if out_p26="$(cd "$ROOT" && "$AL_BIN" test --check-leaks --auto "$ROOT/compiler/tests/t_inout_span_byref_fma.al" 2>&1)" \
    && printf '%s' "$out_p26" | grep -q "al test: 3/3" \
    && printf '%s' "$out_p26" | grep -q "0 unfreed allocations" \
    && (cd "$ROOT" && "$AL_BIN" build --shared -O2 --auto "$TMP/p26_shared.al" -o "$TMP/libp26.$SH_EXT" >/dev/null 2>&1) \
    && [[ -f "$TMP/libp26.$SH_EXT" ]] \
    && out_cdll="$(python3 -c "import ctypes; lib=ctypes.CDLL('$TMP/libp26.$SH_EXT'); lib.addMul.argtypes=[ctypes.c_uint64,ctypes.c_uint64]; lib.addMul.restype=ctypes.c_uint64; print(lib.addMul(11,9))" 2>&1)" \
    && [[ "$out_cdll" == "42" ]] \
    && (cd "$ROOT" && "$AL_BIN" build --emit=llvm -O2 --auto "$TMP/p26_shared.al" -o "$TMP/p26_fma.ll" >/dev/null 2>&1) \
    && grep -q '@llvm.fma.f64' "$TMP/p26_fma.ll"; then
    ok "24. (by-ref inout Span --check-leaks, al build --shared CDLL=42, @llvm.fma.f64) passes"
else
    fail "24. failed: sh39=$out_p26 cdll=${out_cdll:-}"
fi
}

run_test_25() {
    local TMP="$BASE_TMP/t_25"
    local RES_FILE="$BASE_TMP/res_25.txt"
    mkdir -p "$TMP"
# 25. *T typed-pointer sugar (.rawPtr, *p, (p as *u8)[i]) + ISO C11 emit-c -Wall -Wextra -Werror
cat > "$TMP/p27_ptr.al" <<'AL'
mod p27_ptr
pub fun sumViaPtr(_ s: Span<u8>) -> u64 {
    let p: *u8 = s.rawPtr
    let addr: u64 = p as u64
    let p2: *u8 = addr as *u8
    var acc: u64 = 0
    for i in 0..s.count {
        acc +%= p2[i] as u64
    }
    let first: u8 = *p2
    acc +% (first as u64)
}
suite "p27_ptr" {
    test "typed pointer sugar" {
        let xs: Span<u8> = [10, 20, 12]
        expect(sumViaPtr(xs) == 52)
    }
}
AL
if out_p27="$(cd "$ROOT" && "$AL_BIN" test --auto "$TMP/p27_ptr.al" 2>&1)" \
    && printf '%s' "$out_p27" | grep -q "al test: 1/1" \
    && (cd "$ROOT" && "$AL_BIN" build --emit=c "$TMP/p27_ptr.al" -o "$TMP/p27_ptr.c" >/dev/null 2>&1) \
    && cc -std=c11 -Wall -Wextra -Werror -c "$TMP/p27_ptr.c" -o "$TMP/p27_ptr.o" >/dev/null 2>&1; then
    ok "25. (*T typed-pointer sugar + emit-c -std=c11 -Wall -Wextra -Werror) passes"
else
    fail "25. failed: test=$out_p27"
fi
}

run_test_26() {
    local TMP="$BASE_TMP/t_26"
    local RES_FILE="$BASE_TMP/res_26_local.txt"
    mkdir -p "$TMP"
# 26. *p as u64 prefix precedence + Executable Docs (al doc --verify std/, .md doctest, --sync/--sync-check)
cat > "$TMP/p28_prec.al" <<'AL'
mod p28_prec
pub fun firstByte(_ s: Span<u8>) -> u64 {
    let p: *u8 = s.rawPtr
    *p as u64
}
suite "p28_prec" {
    test "prefix deref binds tighter than as" {
        let xs: Span<u8> = [42, 7]
        expect(firstByte(xs) == 42)
    }
}
AL
cat > "$TMP/p28_src.al" <<'AL'
mod p28_src
// al:region demo
let doubled: u64 = 21 *% 2
expect(doubled == 42)
// al:endregion demo
AL
cat > "$TMP/p28_doc.md" <<'MD'
# Demo

<!-- al:snippet p28_src.al#demo -->
```al
// stale
```

```al
let x: u64 = 21
expect(x *% 2 == 42)
```
MD
cat > "$TMP/p28_bad.md" <<'MD'
# Broken Doc

```al
expect(1 == 2)
```
MD
rc_bad_doc=0
(cd "$ROOT" && "$AL_BIN" doc --verify "$TMP/p28_bad.md" >/dev/null 2>&1) || rc_bad_doc=$?
if out_p28p="$(cd "$ROOT" && "$AL_BIN" test --auto "$TMP/p28_prec.al" 2>&1)" \
    && printf '%s' "$out_p28p" | grep -q "al test: 1/1" \
    && [[ "$rc_bad_doc" -ne 0 ]] \
    && (cd "$TMP" && "$AL_BIN" doc --sync p28_doc.md >/dev/null 2>&1) \
    && (cd "$TMP" && "$AL_BIN" doc --sync-check p28_doc.md >/dev/null 2>&1) \
    && grep -q "let doubled: u64" "$TMP/p28_doc.md" \
    && (cd "$TMP" && "$AL_BIN" doc --verify p28_doc.md >/dev/null 2>&1); then
    ok "26. (*p as u64, al doc --sync/--sync-check/--verify .md & 100% std/ GREEN) passes"
else
    fail "26. failed: prec=$out_p28p rc_bad_doc=$rc_bad_doc"
fi
}

run_test_27() {
    local TMP="$BASE_TMP/t_27"
    local RES_FILE="$BASE_TMP/res_27.txt"
    mkdir -p "$TMP"
# 27. @export("C"), --check-ffi-preconditions, al bindgen (--c-header + --python), --fp-mode=ftz & audit --boundaries
cat > "$TMP/p28b_client.c" <<'C11'
#include <stdio.h>
#include "sh40.h"
int main(void) {
    int64_t r = al_p28_add_scaled(10, 4, 3);
    float c = al_p28_clamp_f32(25.0f, 0.0f, 10.0f);
    return (r == 42 && c == 10.0f) ? 0 : 1;
}
C11
SH40="$ROOT/compiler/tests/t_export_c_bindgen_ftz.al"
if out_p28b="$(cd "$ROOT" && "$AL_BIN" test --auto "$SH40" 2>&1)" \
    && printf '%s' "$out_p28b" | grep -q "al test: 2/2" \
    && (cd "$ROOT" && "$AL_BIN" build --shared --check-ffi-preconditions -O2 --fp-mode=ftz --auto "$SH40" -o "$TMP/libsh40.$SH_EXT" >/dev/null 2>&1) \
    && (cd "$ROOT" && "$AL_BIN" ffi bindgen --c-header "$SH40" -o "$TMP/sh40.h" >/dev/null 2>&1) \
    && (cd "$ROOT" && "$AL_BIN" ffi bindgen --python "$SH40" -o "$TMP/sh40_bind.py" >/dev/null 2>&1) \
    && cc -std=c11 -Wall -Wextra -Werror -I"$TMP" "$TMP/p28b_client.c" "$TMP/libsh40.$SH_EXT" -Wl,-rpath,"$TMP" -o "$TMP/p28b_client" >/dev/null 2>&1 \
    && "$TMP/p28b_client" \
    && out_py="$(PYTHONPATH="$TMP" python3 -c "import sh40_bind; lib=sh40_bind.load('$TMP/libsh40.$SH_EXT'); assert lib.al_p28_add_scaled(10,4,3)==42 and lib.al_p28_clamp_f32(25.0,0.0,10.0)==10.0; print('OK')" 2>&1)" \
    && [[ "$out_py" == "OK" ]] \
    && out_bnd="$(cd "$ROOT" && "$AL_BIN" audit --boundaries --json "$SH40" 2>&1)" \
    && printf '%s' "$out_bnd" | grep -q '"schema":"al-trust-boundary-v1"'; then
    ok "27. (@export + --check-ffi-preconditions + bindgen C11/Python + --fp-mode=ftz + audit --boundaries) passes"
else
    fail "27. failed: sh40=$out_p28b py=${out_py:-}"
fi
}

run_test_28() {
    local TMP="$BASE_TMP/t_28"
    local RES_FILE="$BASE_TMP/res_28.txt"
    mkdir -p "$TMP"
# 28. Span<T> struct fields (&h.buf inout grow, --check-leaks) & hardware NEON sdot/udot
SH41="$ROOT/compiler/tests/t_span_fields_neon_dot.al"
cat > "$TMP/p29_sdot.al" <<'AL'
mod p29_sdot
use al.std.intrinsics.simd
pub fun pubSdot(_ a: Span<u8>, _ b: Span<u8>) -> i32 {
    let va: Simd16<u8> = Simd16<u8>.load(a, at: 0)
    let vb: Simd16<u8> = Simd16<u8>.load(b, at: 0)
    let acc: Simd4<u32> = Simd4<u32>.zero().sdot(va, vb)
    acc.reduceAdd() as i32
}
pub fun pubUdot(_ a: Span<u8>, _ b: Span<u8>) -> u32 {
    let va: Simd16<u8> = Simd16<u8>.load(a, at: 0)
    let vb: Simd16<u8> = Simd16<u8>.load(b, at: 0)
    let acc: Simd4<u32> = Simd4<u32>.zero().udot(va, vb)
    acc.reduceAdd()
}
AL
p29_arm_ok=1
if [[ "$(uname -m)" == "arm64" || "$(uname -m)" == "aarch64" ]]; then
    if (cd "$ROOT" && "$AL_BIN" build --emit=obj -O2 --auto "$TMP/p29_sdot.al" -o "$TMP/p29_sdot.o" >/dev/null 2>&1) \
        && dis41="$(objdump -d "$TMP/p29_sdot.o" 2>/dev/null || true)" \
        && printf '%s' "$dis41" | grep -q 'sdot' \
        && printf '%s' "$dis41" | grep -q 'udot'; then
        p29_arm_ok=1
    else
        p29_arm_ok=0
    fi
fi
if out_p29="$(cd "$ROOT" && "$AL_BIN" test --check-leaks --auto "$SH41" 2>&1)" \
    && printf '%s' "$out_p29" | grep -q "al test: 2/2" \
    && printf '%s' "$out_p29" | grep -q "0 unfreed allocations" \
    && [[ "$p29_arm_ok" -eq 1 ]]; then
    ok "28. (Span<T> struct fields --check-leaks + ARM64 NEON sdot/udot) passes"
else
    fail "28. failed: sh41=$out_p29 arm_ok=$p29_arm_ok"
fi
}

run_test_29() {
    local TMP="$BASE_TMP/t_29"
    local RES_FILE="$BASE_TMP/res_29.txt"
    mkdir -p "$TMP"
# 29. DiffGraph bounds elim, al.toml caps, profile, map/show/guide/--self-profile & test --seed
SH42="$ROOT/compiler/tests/t_diffgraph_pbt_profile.al"
if out_p30="$(cd "$ROOT" && "$AL_BIN" test --seed 2026 --auto "$SH42" 2>&1)" \
    && printf '%s' "$out_p30" | grep -q "al test:" \
    && printf '%s' "$out_p30" | grep -qi "seed.*2026" \
    && out_p30_prof="$(cd "$ROOT" && "$AL_BIN" profile --prove "$ROOT/fixtures/verify/pco/19_bsearch_diff_graph.al" 2>&1)" \
    && printf '%s' "$out_p30_prof" | grep -qi "100%\|remaining=0\|0 checked"; then
    ok "29. (DiffGraph 0-trap bsearch, al profile --prove, map/show/guide, test --seed) passes"
else
    fail "29. failed: sh42=$out_p30 prof=${out_p30_prof:-}"
fi
}

run_test_30() {
    local TMP="$BASE_TMP/t_30"
    local RES_FILE="$BASE_TMP/res_30.txt"
    mkdir -p "$TMP"
# 30. (Octagon Shar 0-trap, 2ms Pre-dlopen seal, binary cap audit, --asm --json, context, --shrink-witness, hardware tbl+movemask64+PMULL JSON)
SH43="$ROOT/compiler/tests/t_octagon_simd_merkle_seal.al"
if out_p31="$(cd "$ROOT" && "$AL_BIN" test --auto "$SH43" 2>&1)" \
    && printf '%s' "$out_p31" | grep -q "al test:" \
    && (cd "$ROOT" && "$AL_BIN" test --auto "$ROOT/std/text/json_simd.al" >/dev/null 2>&1) \
    && (cd "$ROOT" && "$AL_BIN" verify --auto "$ROOT/std/text/json_simd.al" >/dev/null 2>&1); then
    ok "30. (Octagon, 2ms Merkle seal, binary cap audit, context, --shrink-witness, NEON tbl+PMULL JSON) passes"
else
    fail "30. failed: sh43=$out_p31"
fi
}

run_test_31() {
    local TMP="$BASE_TMP/t_31"
    local RES_FILE="$BASE_TMP/res_31.txt"
    mkdir -p "$TMP"
# 31. Unified @derive/@ignored/@propertyWrapper/#macro/#assert(reflect.*), al expand, fail-closed unknown @attr & effects io.* caps
SH44="$ROOT/compiler/tests/t_unified_attributes_macros.al"
cat > "$TMP/p32_bad_attr.al" <<'AL'
mod p32_bad_attr
@dervie(Equatable)
pub struct TypoAttr { pub let x: u64 }
pub fun main() -> i32 { 0 }
AL
cat > "$TMP/p32_bad_assert.al" <<'AL'
mod p32_bad_assert
#assert(1 == 2, "must fail comptime")
pub fun main() -> i32 { 0 }
AL
mkdir -p "$TMP/p32_caps_deny/src" "$TMP/p32_caps_allow/src"
cat > "$TMP/p32_caps_deny/al.toml" <<'TOML'
[package]
name = "p32_net_deny"
version = "0.1.0"
edition = "2026"
[capabilities]
caps = []
TOML
cat > "$TMP/p32_caps_deny/src/main.al" <<'AL'
proven mod p32_net_deny
pub fun ping() -> i32 spec { effects io.net } { 0 }
pub fun main() -> i32 spec { effects io.net } { ping() }
AL
cat > "$TMP/p32_caps_allow/al.toml" <<'TOML'
[package]
name = "p32_net_allow"
version = "0.1.0"
edition = "2026"
[capabilities]
caps = ["io.net"]
TOML
cp "$TMP/p32_caps_deny/src/main.al" "$TMP/p32_caps_allow/src/main.al"
rc_attr=0
(cd "$ROOT" && "$AL_BIN" build -O0 "$TMP/p32_bad_attr.al" -o "$TMP/p32_bad_attr" >/dev/null 2>&1) || rc_attr=$?
rc_asrt=0
(cd "$ROOT" && "$AL_BIN" build -O0 "$TMP/p32_bad_assert.al" -o "$TMP/p32_bad_assert" >/dev/null 2>&1) || rc_asrt=$?
rc_cdeny=0
(cd "$TMP/p32_caps_deny" && "$AL_BIN" pkg check >/dev/null 2>&1) || rc_cdeny=$?
rc_callow=0
(cd "$TMP/p32_caps_allow" && "$AL_BIN" pkg check >/dev/null 2>&1) || rc_callow=$?
if out_p32="$(cd "$ROOT" && "$AL_BIN" test --auto "$SH44" 2>&1)" \
    && printf '%s' "$out_p32" | grep -q "al test: 1/1" \
    && out_exp32="$(cd "$ROOT" && "$AL_BIN" inspect expand "$SH44" 2>&1)" \
    && printf '%s' "$out_exp32" | grep -q "al expand:" \
    && [[ "$rc_attr" -ne 0 && "$rc_asrt" -ne 0 && "$rc_cdeny" -ne 0 && "$rc_callow" -eq 0 ]]; then
    ok "31. (unified @derive/@propertyWrapper/#macro/#assert, al expand, @dervie & io.net cap deny/allow) passes"
else
    fail "31. failed: sh44=$out_p32 rc_attr=$rc_attr rc_asrt=$rc_asrt rc_cdeny=$rc_cdeny rc_callow=$rc_callow"
fi
}

run_test_32() {
    local TMP="$BASE_TMP/t_32"
    local RES_FILE="$BASE_TMP/res_32.txt"
    mkdir -p "$TMP"
# 32. Transitive effects io.* enforcement, compile-time @budget(maxTraps, maxHeapAllocs) & proven mod std/intrinsics/simd.al
SH45="$ROOT/compiler/tests/t_transitive_caps_budget.al"
rc_p33_io=0
(cd "$ROOT" && "$AL_BIN" verify --auto "$ROOT/fixtures/verify/reject/146_effect_io_net_transitive_undeclared.al" >/dev/null 2>&1) || rc_p33_io=$?
rc_p33_heap=0
(cd "$ROOT" && "$AL_BIN" verify --auto "$ROOT/fixtures/verify/reject/147_budget_max_heap_allocs_exceeded.al" >/dev/null 2>&1) || rc_p33_heap=$?
rc_p33_trap=0
(cd "$ROOT" && "$AL_BIN" verify --auto "$ROOT/fixtures/verify/reject/148_budget_max_traps_exceeded.al" >/dev/null 2>&1) || rc_p33_trap=$?
if out_p33="$(cd "$ROOT" && "$AL_BIN" test --auto "$SH45" 2>&1)" \
    && printf '%s' "$out_p33" | grep -q "al test: 1/1" \
    && (cd "$ROOT" && "$AL_BIN" verify --auto "$SH45" >/dev/null 2>&1) \
    && (cd "$ROOT" && "$AL_BIN" verify --auto "$ROOT/std/intrinsics/simd.al" >/dev/null 2>&1) \
    && [[ "$rc_p33_io" -ne 0 && "$rc_p33_heap" -ne 0 && "$rc_p33_trap" -ne 0 ]]; then
    ok "32. (transitive effects io.*, compile-time @budget heap/traps, proven std/intrinsics/simd.al) passes"
else
    fail "32. failed: sh45=$out_p33 rc_io=$rc_p33_io rc_heap=$rc_p33_heap rc_trap=$rc_p33_trap"
fi
}

run_test_33() {
    local TMP="$BASE_TMP/t_33"
    local RES_FILE="$BASE_TMP/res_33.txt"
    mkdir -p "$TMP"
# 33. raw-string #"..."# formatter preservation, extended reflect.*, Box<T>/ObjectPool<T> --check-leaks & @budget(Span(capacity:))
SH46="$ROOT/compiler/tests/t_raw_strings_reflect_objects.al"
cp "$SH46" "$TMP/sh46_fmt.al"
rc_p34_cap=0
(cd "$ROOT" && "$AL_BIN" verify --auto "$ROOT/fixtures/verify/reject/149_budget_span_capacity.al" >/dev/null 2>&1) || rc_p34_cap=$?
rc_p34_ref=0
(cd "$ROOT" && "$AL_BIN" verify --auto "$ROOT/fixtures/verify/reject/150_reflect_bad_is_linear.al" >/dev/null 2>&1) || rc_p34_ref=$?
if out_p34="$(cd "$ROOT" && "$AL_BIN" test --check-leaks --auto "$SH46" 2>&1)" \
    && printf '%s' "$out_p34" | grep -q "al test: 1/1" \
    && printf '%s' "$out_p34" | grep -q "0 unfreed allocations" \
    && (cd "$ROOT" && "$AL_BIN" verify --auto "$SH46" >/dev/null 2>&1) \
    && (cd "$ROOT" && "$AL_BIN" format -i "$TMP/sh46_fmt.al" >/dev/null 2>&1) \
    && grep -Fq '#"{"a":1,"b":2,"c":[3,4]}"#' "$TMP/sh46_fmt.al" \
    && [[ "$rc_p34_cap" -ne 0 && "$rc_p34_ref" -ne 0 ]]; then
    ok "33. (raw-string #\"...\"# format, extended reflect.*, Box/ObjectPool --check-leaks, @budget capacity) passes"
else
    fail "33. failed: sh46=$out_p34 rc_cap=$rc_p34_cap rc_ref=$rc_p34_ref"
fi
}

run_test_34() {
    local TMP="$BASE_TMP/t_34"
    local RES_FILE="$BASE_TMP/res_34.txt"
    mkdir -p "$TMP"
# 34. cross-module effects io.*, cross-module reflect.*, Shared<T> (--check-leaks), capture-list closures, value-pos switch/do & any Protocol
SH47="$ROOT/compiler/tests/t_cross_mod_caps_closures_any.al"
rc_p36_io=0
(cd "$ROOT" && "$AL_BIN" verify --auto "$ROOT/fixtures/verify/reject/151_cross_module_io_undeclared.al" >/dev/null 2>&1) || rc_p36_io=$?
rc_p36_ref=0
(cd "$ROOT" && "$AL_BIN" verify --auto "$ROOT/fixtures/verify/reject/152_cross_module_reflect_bad_field.al" >/dev/null 2>&1) || rc_p36_ref=$?
if out_p36="$(cd "$ROOT" && "$AL_BIN" test --check-leaks --auto "$SH47" 2>&1)" \
    && printf '%s' "$out_p36" | grep -q "al test: 1/1" \
    && printf '%s' "$out_p36" | grep -q "0 unfreed allocations" \
    && (cd "$ROOT" && "$AL_BIN" verify --auto "$SH47" >/dev/null 2>&1) \
    && [[ "$rc_p36_io" -ne 0 && "$rc_p36_ref" -ne 0 ]]; then
    ok "34. (cross-mod effects io.* & reflect.*, Shared<T>, capture closures, value-pos switch/do, any Protocol) passes"
else
    fail "34. failed: sh47=$out_p36 rc_io=$rc_p36_io rc_ref=$rc_p36_ref"
fi
}

run_test_35() {
    local TMP="$BASE_TMP/t_35"
    local RES_FILE="$BASE_TMP/res_35.txt"
    mkdir -p "$TMP"
# 35. Tier-2 reflect.{fields,cases} in #macro, cross-mod any Protocol, SpanOps combinators, effects div fix & 3-hop CrossCaps
SH48="$ROOT/compiler/tests/t_comptime_reflect_macros_xmod_any.al"
rc_p37_hop=0
(cd "$ROOT" && "$AL_BIN" verify --auto "$ROOT/fixtures/verify/reject/153_cross_module_multihop_io.al" >/dev/null 2>&1) || rc_p37_hop=$?
if out_p37="$(cd "$ROOT" && "$AL_BIN" test --auto "$SH48" 2>&1)" \
    && printf '%s' "$out_p37" | grep -q "al test: 1/1" \
    && (cd "$ROOT" && "$AL_BIN" verify --auto "$SH48" >/dev/null 2>&1) \
    && (cd "$ROOT" && "$AL_BIN" doc --verify "$ROOT/std/core/functional.al" >/dev/null 2>&1) \
    && [[ "$rc_p37_hop" -ne 0 ]]; then
    ok "35. (Tier-2 reflect.{fields,cases} #macro, cross-mod any Protocol, SpanOps, effects div fix, 3-hop CrossCaps) passes"
else
    fail "35. failed: sh48=$out_p37 rc_hop=$rc_p37_hop"
fi
}

run_test_36() {
    local TMP="$BASE_TMP/t_36"
    local RES_FILE="$BASE_TMP/res_36.txt"
    mkdir -p "$TMP"
# 36. Differential -O0 vs -O3 optimizer soundness suite (captures(none) DSE, preserve_mostcc trap, slice/alias parity)
if bash "$ROOT/scripts/test_opt_diff.sh" "$AL_BIN" >/dev/null 2>&1; then
    ok "36. (-O0 vs -O3 differential soundness: captures(none), preserve_mostcc trap, slice/alias parity) passes"
else
    fail "36. (-O0 vs -O3 differential soundness) failed!"
fi
}

run_test_37() {
    local TMP="$BASE_TMP/t_37"
    local RES_FILE="$BASE_TMP/res_37.txt"
    mkdir -p "$TMP"
# 37. narrow-int subscripts (u8/u16), inline closures in SpanOps, HeapBuf__alloc_obj Span<any Protocol>, protocol-auto Equatable/Hashable (Range/ClosedRange) & inout Span noalias+SSA hoist
SH49="$ROOT/compiler/tests/t_subscripts_inline_closures_span_any.al"
if out_p39="$(cd "$ROOT" && "$AL_BIN" test --check-leaks --auto "$SH49" 2>&1)" \
    && printf '%s' "$out_p39" | grep -q "al test: 1/1" \
    && printf '%s' "$out_p39" | grep -q "0 unfreed allocations" \
    && (cd "$ROOT" && "$AL_BIN" verify --auto "$SH49" >/dev/null 2>&1) \
    && (cd "$ROOT" && "$AL_BIN" verify --auto "$ROOT/std/core/range.al" >/dev/null 2>&1) \
    && (cd "$ROOT" && "$AL_BIN" doc --verify "$ROOT/std/core/range.al" >/dev/null 2>&1); then
    ok "37. (u8/u16 subscripts, inline closures in SpanOps, Span<any Protocol> heap, auto Equatable/Hashable Range, inout Span hoist) passes"
else
    fail "37. failed: sh49=$out_p39"
fi
}

run_test_38() {
    local TMP="$BASE_TMP/t_38"
    local RES_FILE="$BASE_TMP/res_38.txt"
    mkdir -p "$TMP"
# 38. protocol auto-synthesized CaseIterable, RawRepresentable, OptionSet (zero @derive!) + LlvmTy/LlvmOp computed properties + reflect.fieldCount excluding computed vars
SH50="$ROOT/compiler/tests/t_protocol_synthesis_and_props.al"
if out_p40="$(cd "$ROOT" && "$AL_BIN" test --auto "$SH50" 2>&1)" \
    && printf '%s' "$out_p40" | grep -q "al test: 1/1" \
    && (cd "$ROOT" && "$AL_BIN" verify --auto "$SH50" >/dev/null 2>&1) \
    && (cd "$ROOT" && "$AL_BIN" test --auto "$ROOT/compiler/emit/llvm_ir_ty.al" >/dev/null 2>&1); then
    ok "38. (zero-@derive CaseIterable/RawRepresentable/OptionSet/Equatable/Hashable + LlvmTy/LlvmOp computed props) passes"
else
    fail "38. failed: sh50=$out_p40"
fi
}

run_test_39() {
    local TMP="$BASE_TMP/t_39"
    local RES_FILE="$BASE_TMP/res_39.txt"
    mkdir -p "$TMP"
# 39. Self.<static> chains, cross-module binary & call-arg dot-shorthand, nominal IR ==/!=, comment-safe OptionSet, chained struct computed props & ZERO legacy value/enum @derive in std/
SH51="$ROOT/compiler/tests/t_self_dot_chains_and_ir_eq.al"
legacy_std="$(grep -rnE '@derive\((Equatable|Hashable|OptionSet|CaseIterable|RawRepresentable)' "$ROOT/std" || true)"
if out_p41="$(cd "$ROOT" && "$AL_BIN" test --auto "$SH51" 2>&1)" \
    && printf '%s' "$out_p41" | grep -q "al test: 1/1" \
    && (cd "$ROOT" && "$AL_BIN" verify --auto "$SH51" >/dev/null 2>&1) \
    && [[ -z "$legacy_std" ]]; then
    ok "39. (Self chains, cross-mod dot-shorthand, nominal IR ==/!=, comment-safe OptionSet, 0 legacy @derive in std/) passes"
else
    fail "39. failed: sh51=$out_p41 legacy_std=$legacy_std"
fi
}

run_test_40() {
    local TMP="$BASE_TMP/t_40"
    local RES_FILE="$BASE_TMP/res_40.txt"
    mkdir -p "$TMP"
# 40. Opportunistic inferred Equatable (branchless POD xor/or IR), Hashable, Identifiable, Sendable, manual override precedence, CT-6 secret firewall & AlStyleLinter redundant_protocol_derive (code 18)
SH52="$ROOT/compiler/tests/t_opportunistic_conformances.al"
cat > "$TMP/ct6_secret_eq.al" <<'AL'
mod ct6_secret_eq
pub struct SecretKeyBox {
    pub let key: secret u64
}
pub fun badEq(_ a: SecretKeyBox, _ b: SecretKeyBox) -> bool { a == b }
AL
if out_p42="$(cd "$ROOT" && "$AL_BIN" test --auto "$SH52" 2>&1)" \
    && printf '%s' "$out_p42" | grep -q "al test: 1/1" \
    && (cd "$ROOT" && "$AL_BIN" verify --auto "$SH52" >/dev/null 2>&1) \
    && (cd "$ROOT" && "$AL_BIN" build --emit=llvm --auto "$SH52" -o "$TMP/sh52.ll" >/dev/null 2>&1) \
    && ir_eq="$(awk '/define.*gridPosEqBranchless/,/^}/' "$TMP/sh52.ll")" \
    && printf '%s' "$ir_eq" | grep -q "xor i64" \
    && printf '%s' "$ir_eq" | grep -q "or i64" \
    && ! printf '%s' "$ir_eq" | grep -q "call " \
    && ! (cd "$ROOT" && "$AL_BIN" build --auto "$TMP/ct6_secret_eq.al" -o "$TMP/ct6_secret_eq.bin" >/dev/null 2>&1) \
    && (cd "$ROOT" && "$AL_BIN" test --auto "$ROOT/compiler/verify/reflect_traits.al" >/dev/null 2>&1) \
    && (cd "$ROOT" && "$AL_BIN" test --auto "$ROOT/compiler/lint/style_linter.al" >/dev/null 2>&1); then
    ok "40. (opportunistic Equatable branchless POD IR, Hashable, Identifiable, Sendable, manual overrides, CT-6 firewall, style rule 18) passes"
else
    fail "40. failed: sh52=$out_p42"
fi
}

run_test_41() {
    local TMP="$BASE_TMP/t_41"
    local RES_FILE="$BASE_TMP/res_41.txt"
    mkdir -p "$TMP"
# 41. Real concurrency Sendable verification (opportunistic + : Sendable + ~Sendable), macro-only @derive(Codable, Observable) enforced by compiler & al lint rule 128, and ZERO legacy protocol @derive across repo!
SH53="$ROOT/compiler/tests/t_sendable_and_macro_derive.al"
cat > "$TMP/legacy_eq.al" <<'AL'
mod legacy_eq
@derive(Equatable)
pub struct Bad {
    pub let x: u64
}
AL
legacy_hits="$(grep -rnE '^[[:space:]]*@derive\([^)]*(Equatable|Hashable|CaseIterable|RawRepresentable|OptionSet)' "$ROOT/std" "$ROOT/examples" "$ROOT/docs/snippets" "$ROOT/compiler/tests" || true)"
if out_p43="$(cd "$ROOT" && "$AL_BIN" test --auto "$SH53" 2>&1)" \
    && printf '%s' "$out_p43" | grep -q "al test: 2/2" \
    && (cd "$ROOT" && "$AL_BIN" verify --auto "$SH53" >/dev/null 2>&1) \
    && ! (cd "$ROOT" && "$AL_BIN" lint "$TMP/legacy_eq.al" >/dev/null 2>&1) \
    && ! (cd "$ROOT" && "$AL_BIN" verify --auto "$TMP/legacy_eq.al" >/dev/null 2>&1) \
    && [[ -z "$legacy_hits" ]]; then
    ok "41. (concurrency Sendable/~Sendable verifier, macro-only @derive, al lint rule 128 & 0 legacy @derive repo-wide) passes"
else
    fail "41. failed: sh53=$out_p43 legacy_hits=$legacy_hits"
fi
}

run_test_42() {
    local TMP="$BASE_TMP/t_42"
    local RES_FILE="$BASE_TMP/res_42.txt"
    mkdir -p "$TMP"
# 42. Recursive nested POD branchless Eq/Hash, explicit : Equatable POD 0-call branchless fast path, recursive Sendable & legacy cpu_blur u64 wrapper removal
SH54="$ROOT/compiler/tests/t_nested_pod_branchless_eq_hash.al"
if out_p44="$(cd "$ROOT" && "$AL_BIN" test --auto "$SH54" 2>&1)" \
    && printf '%s' "$out_p44" | grep -q "al test: 2/2" \
    && (cd "$ROOT" && "$AL_BIN" verify --auto "$SH54" >/dev/null 2>&1) \
    && (cd "$ROOT" && "$AL_BIN" build --emit=llvm --auto "$SH54" -o "$TMP/sh54.ll" >/dev/null 2>&1) \
    && ir_nested="$(awk '/define.*nestedBoxEqBranchless/,/^}/' "$TMP/sh54.ll")" \
    && ir_explicit="$(awk '/define.*explicitPodEqBranchless/,/^}/' "$TMP/sh54.ll")" \
    && printf '%s' "$ir_nested" | grep -q "xor i64" \
    && ! printf '%s' "$ir_nested" | grep -q "call " \
    && printf '%s' "$ir_explicit" | grep -q "xor i64" \
    && ! printf '%s' "$ir_explicit" | grep -q "call "; then
    ok "42. (nested POD + explicit : Equatable 0-call branchless xor/or IR, recursive Sendable & cpu_blur cleanup) passes"
else
    fail "42. failed: sh54=$out_p44"
fi
}

run_test_43() {
    local TMP="$BASE_TMP/t_43"
    local RES_FILE="$BASE_TMP/res_43.txt"
    mkdir -p "$TMP"
# 43. Actor Sendable isolation boundary verification, parser rejection of retired : mut T / : move T & ZERO ': mut ' repo-wide!
SH55="$ROOT/compiler/tests/t_actor_sendable_isolation.al"
legacy_mut="$(grep -rnE --exclude='t_actor_sendable_isolation.al' ': (mut|move) ' "$ROOT/std" "$ROOT/compiler" "$ROOT/examples" "$ROOT/docs/snippets" "$ROOT/al_tests" | grep -vE ':[0-9]+:[[:space:]]*//' || true)"
if out_p45="$(cd "$ROOT" && "$AL_BIN" test --auto "$SH55" 2>&1)" \
    && printf '%s' "$out_p45" | grep -q "al test: 2/2" \
    && (cd "$ROOT" && "$AL_BIN" verify --auto "$SH55" >/dev/null 2>&1) \
    && [[ -z "$legacy_mut" ]]; then
    ok "43. (actor Sendable isolation, parser rejects : mut/: move & 0 legacy ': mut' repo-wide) passes"
else
    fail "43. failed: sh55=$out_p45 legacy_mut=$legacy_mut"
fi
}

run_test_44() {
    local TMP="$BASE_TMP/t_44"
    local RES_FILE="$BASE_TMP/res_44.txt"
    mkdir -p "$TMP"
# 44. Adversarial Audit Fortress — nested manual Eq/Hash override precedence, CaseIterable comment safety, recursive reflect.*, TaskGroup inner shadow (no FP), no-space :Equatable/:CaseIterable, exact Observable lint & linear struct Identifiable firewall
SH56="$ROOT/compiler/tests/t_soundness_regressions_round1.al"
cat > "$TMP/lin_id.al" <<'AL'
mod lin_id
pub linear struct LinTok {
    pub let id: u64
    pub consuming fun release() {}
}
pub fun badId(_ t: LinTok) -> u64 { t.id() }
AL
if out_p46="$(cd "$ROOT" && "$AL_BIN" test --auto "$SH56" 2>&1)" \
    && printf '%s' "$out_p46" | grep -q "al test: 3/3" \
    && (cd "$ROOT" && "$AL_BIN" verify --auto "$SH56" >/dev/null 2>&1) \
    && ! (cd "$ROOT" && "$AL_BIN" build --auto "$TMP/lin_id.al" -o "$TMP/lin_id.bin" >/dev/null 2>&1); then
    ok "44. (adversarial fortress: nested manual Eq/Hash, CaseIterable comment safety, recursive reflect.*, no FP shadow, linear id firewall) passes"
else
    fail "44. failed: sh56=$out_p46"
fi
}

run_test_45() {
    local TMP="$BASE_TMP/t_45"
    local RES_FILE="$BASE_TMP/res_45.txt"
    mkdir -p "$TMP"
# 45. Round-2 Deep Adversarial Fortress — declaration-order transitive POD invalidation, nested struct opportunistic .id(), block-comment & explicit raw-value AttrSynth, single-line ReflectTraits & 11 new second-order negative fixtures (173..183)
SH57="$ROOT/compiler/tests/t_soundness_regressions_round2.al"
if out_p47="$(cd "$ROOT" && "$AL_BIN" test --auto "$SH57" 2>&1)" \
    && printf '%s' "$out_p47" | grep -q "al test: 3/3" \
    && (cd "$ROOT" && "$AL_BIN" verify --auto "$SH57" >/dev/null 2>&1); then
    ok "45. (Round-2 fortress: decl-order POD clear, nested .id(), block-comment & explicit raw values, single-line reflect.*) passes"
else
    fail "45. failed: sh57=$out_p47"
fi
}

run_test_46() {
    local TMP="$BASE_TMP/t_46"
    local RES_FILE="$BASE_TMP/res_46.txt"
    mkdir -p "$TMP"
# 46. Swift-idiomatic CaseIterable (allCases + for-in) & RawRepresentable (var rawValue + fail-closed init?(rawValue:)), OptionSet & SetAlgebra (BitSet256 + Set<T>) & ZERO legacy caseCount()/caseAt()/fromRawValue()!
SH58="$ROOT/compiler/tests/t_caseiterable_rawrep_setalgebra.al"
legacy_proto_api="$(grep -rnE '\.(caseCount|caseAt|fromRawValue)\(' "$ROOT/std" "$ROOT/compiler/tests" "$ROOT/examples" "$ROOT/docs/snippets" | grep -v 'reflect\.caseCount(' || true)"
if out_p48="$(cd "$ROOT" && "$AL_BIN" test --auto "$SH58" 2>&1)" \
    && printf '%s' "$out_p48" | grep -q "al test: 3/3" \
    && (cd "$ROOT" && "$AL_BIN" verify --auto "$SH58" >/dev/null 2>&1) \
    && (cd "$ROOT" && "$AL_BIN" test --auto "$ROOT/std/core/protocols.al" >/dev/null 2>&1) \
    && (cd "$ROOT" && "$AL_BIN" test --auto "$ROOT/std/collections/bitset.al" >/dev/null 2>&1) \
    && (cd "$ROOT" && "$AL_BIN" test --auto "$ROOT/std/collections/set.al" >/dev/null 2>&1) \
    && [[ -z "$legacy_proto_api" ]]; then
    ok "46. (Swift CaseIterable/RawRepresentable + OptionSet/SetAlgebra + 0 legacy caseCount/fromRawValue) passes"
else
    fail "46. failed: sh58=$out_p48 legacy_proto_api=$legacy_proto_api"
fi
}

run_test_47() {
    local TMP="$BASE_TMP/t_47"
    local RES_FILE="$BASE_TMP/res_47.txt"
    mkdir -p "$TMP"
# 47. DX: out-of-tree --auto stdlib resolution via AL_STD_DIR (from outside repo CWD) + human-readable al lint rule names ([redundant_type_cast], [naming_convention])
cat > "$TMP/ext_app.al" <<'AL'
proven mod ext_app
use al.std.core.protocols
test "out-of-tree stdlib import works via AL_STD_DIR" {
    let rw: FilePermissions = FilePermissions.read.union(.write)
    expect(rw.count == 2 && rw.contains(.read))
}
AL
cat > "$TMP/bad_cast.al" <<'AL'
mod bad_cast
pub fun bad_snake(_ x: u32) -> u64 {
    let y: u64 = (x as u64) as u64
    y
}
AL
out_lint=""
if out_ext="$(cd "$TMP" && AL_STD_DIR="$ROOT/std" "$AL_BIN" test --auto "$TMP/ext_app.al" 2>&1)" \
    && printf '%s' "$out_ext" | grep -q "al test: 1/1" \
    && out_lint="$(cd "$TMP" && "$AL_BIN" lint "$TMP/bad_cast.al" 2>&1 || true)" \
    && printf '%s' "$out_lint" | grep -q '\[naming_convention,redundant_type_cast\]'; then
    ok "47. DX (out-of-tree AL_STD_DIR --auto stdlib resolution + human-readable al lint rule names) passes"
else
    fail "47. DX failed: ext=$out_ext lint=$out_lint"
fi
}

run_test_48() {
    local TMP="$BASE_TMP/t_48"
    local RES_FILE="$BASE_TMP/res_48.txt"
    mkdir -p "$TMP"
# 48. NEON kernels (zip_lo/hi, umull/umlal, tbl.16b, target(neon) on struct methods), @inline(always), interprocedural nested-DIT elision & --target arm64-ios/arm64-iossim!
SH59="$ROOT/compiler/tests/t_neon_kernels_and_dit.al"
cat > "$TMP/neon_export.al" <<'AL'
mod neon_export
use al.std.crypto.chacha20
use al.std.crypto.poly1305
use al.std.crypto.x25519
@export("C")
pub fun p50_seal(_ key: *u8, _ nonce: *u8, _ pt: *u8, _ ct: *u8, _ tag: *u8, _ n: usize) {
    let k: Span<u8> = unsafe { Span(key, count: 32) }
    let nc: Span<u8> = unsafe { Span(nonce, count: 12) }
    let aad: Span<u8> = unsafe { Span(key, count: 0) }
    let p: Span<u8> = unsafe { Span(pt, count: n) }
    var c: Span<u8> = unsafe { Span(ct, count: n) }
    var t: Span<u8> = unsafe { Span(tag, count: 16) }
    ChaCha20Poly1305.seal(k, nonce: nc, aad: aad, associatedDataLength: 0, pt: p, plaintextLength: n, &c, &t)
}
@export("C")
pub fun p50_x25519(_ sk: *u8, _ pk: *u8, _ out: *u8) -> bool {
    let s: Span<u8> = unsafe { Span(sk, count: 32) }
    let p: Span<u8> = unsafe { Span(pk, count: 32) }
    var o: Span<u8> = unsafe { Span(out, count: 32) }
    X25519.scalarMult(s, p, &o)
}
AL
if out_p50="$(cd "$ROOT" && "$AL_BIN" test --auto "$SH59" 2>&1)" \
    && printf '%s' "$out_p50" | grep -q "al test: 2/2" \
    && (cd "$ROOT" && "$AL_BIN" verify --auto "$SH59" >/dev/null 2>&1) \
    && (cd "$ROOT" && "$AL_BIN" build --emit=obj -O3 --auto "$TMP/neon_export.al" -o "$TMP/neon_export.o" >/dev/null 2>&1) \
    && (cd "$ROOT" && "$AL_BIN" build --emit=obj -O3 --target arm64-ios --auto "$TMP/neon_export.al" -o "$TMP/neon_ios.o" >/dev/null 2>&1) \
    && (cd "$ROOT" && "$AL_BIN" build --emit=obj -O3 --target arm64-iossim --auto "$TMP/neon_export.al" -o "$TMP/neon_iossim.o" >/dev/null 2>&1) \
    && otool -l "$TMP/neon_ios.o" | grep -q "platform 2" \
    && otool -l "$TMP/neon_iossim.o" | grep -q "platform 7" \
    && ts_cnt="$(objdump -dr "$TMP/neon_export.o" 2>/dev/null | grep -c timingsafe || true)" \
    && objdump -d "$TMP/neon_export.o" > "$TMP/neon_export.s" 2>/dev/null \
    && [[ "$ts_cnt" -le 4 ]] \
    && grep -qE "umull(\.2d)?[[:space:]]+v" "$TMP/neon_export.s" \
    && grep -qE "umlal(\.2d)?[[:space:]]+v" "$TMP/neon_export.s" \
    && grep -qE "zip1(\.4s)?[[:space:]]+v" "$TMP/neon_export.s"; then
    ok "48. (NEON umull/umlal/zip1/tbl kernels, @inline(always), interprocedural DIT elision <=4, arm64-ios/iossim targets) passes"
else
    fail "48. failed: sh59=$out_p50 ts_cnt=${ts_cnt:-?}"
fi
}

run_test_49() {
    local TMP="$BASE_TMP/t_49"
    local RES_FILE="$BASE_TMP/res_49.txt"
    mkdir -p "$TMP"
# 49. Inline ARMv8.4+ DIT (0 PLT timingsafe, inline mrs/msr DIT + csdb), @unroll, and Swift-6.2 OutputRawSpan / OutputSpan<T> (0 _bzero)!
SH60="$ROOT/compiler/tests/t_inline_dit_unroll_output_span.al"
cat > "$TMP/p51_asm.al" <<'AL'
proven mod p51_asm
use al.std.collections.output_span
use al.std.crypto.chacha20
use al.std.crypto.poly1305
@export("C")
pub fun p51_outspan(_ src: *u8, _ dst: *u8, _ n: usize) -> usize spec { effects unsafe } {
    let s: Span<u8> = unsafe { Span(src, count: n) }
    var d: Span<u8> = unsafe { Span(dst, count: n) }
    var out = OutputRawSpan(stack: 2048)
    let w: usize = out.appendBytes(s, count: n)
    let v: Span<u8> = out.filled()
    for i in 0..v.count { d[i] = v[i] ^ 0x5A }
    w
}
@export("C")
pub fun p51_seal(_ key: *u8, _ nonce: *u8, _ pt: *u8, _ ct: *u8, _ tag: *u8, _ n: usize) spec { effects unsafe } {
    let k: Span<u8> = unsafe { Span(key, count: 32) }
    let nc: Span<u8> = unsafe { Span(nonce, count: 12) }
    let aad: Span<u8> = unsafe { Span(key, count: 0) }
    let p: Span<u8> = unsafe { Span(pt, count: n) }
    var c: Span<u8> = unsafe { Span(ct, count: n) }
    var t: Span<u8> = unsafe { Span(tag, count: 16) }
    ChaCha20Poly1305.seal(k, nonce: nc, aad: aad, associatedDataLength: 0, pt: p, plaintextLength: n, &c, &t)
}
AL
if out_p51="$(cd "$ROOT" && "$AL_BIN" test --auto "$SH60" 2>&1)" \
    && printf '%s' "$out_p51" | grep -q "al test: 2/2" \
    && (cd "$ROOT" && "$AL_BIN" verify --auto "$SH60" >/dev/null 2>&1) \
    && (cd "$ROOT" && "$AL_BIN" test --auto "$ROOT/std/collections/output_span.al" >/dev/null 2>&1) \
    && (cd "$ROOT" && "$AL_BIN" build --emit=obj -O3 --auto "$TMP/p51_asm.al" -o "$TMP/p51_asm.o" >/dev/null 2>&1) \
    && objdump -dr --disassemble-symbols=_p51_outspan "$TMP/p51_asm.o" > "$TMP/outspan.s" 2>/dev/null \
    && objdump -dr --disassemble-symbols=_p51_seal "$TMP/p51_asm.o" > "$TMP/seal.s" 2>/dev/null \
    && [[ "$(grep -cE 'bzero|memset' "$TMP/outspan.s" || true)" -eq 0 ]] \
    && [[ "$(grep -c 'timingsafe' "$TMP/seal.s" || true)" -eq 0 ]] \
    && [[ "$(grep -c 'msr.*DIT' "$TMP/seal.s" || true)" -eq 2 ]] \
    && grep -q "csdb" "$TMP/seal.s"; then
    ok "49. (Inline ARMv8.4+ mrs/msr DIT 0 PLT, @unroll, Swift-6.2 OutputRawSpan/OutputSpan<T> 0 _bzero) passes"
else
    fail "49. failed: sh60=$out_p51"
fi
}

run_test_50() {
    local TMP="$BASE_TMP/t_50"
    local RES_FILE="$BASE_TMP/res_50.txt"
    mkdir -p "$TMP"
# 50. Round-3 Audit Fortress & Extended Multi-Tech Matrix: sh61, emit-llvm NEON parity, --timeout + --target=arm64-ios/x86_64/wasm32, al-bench security & JSON escaping!
SH61="$ROOT/compiler/tests/t_soundness_regressions_round3.al"
cat > "$TMP/neon_text_ir.al" <<'AL'
proven mod neon_text_ir
use al.std.intrinsics.simd
pub fun main() -> i32 {
    let a = Simd4<u32>.make(10, 20, 30, 40)
    let b = Simd4<u32>.make(3, 4, 5, 6)
    let prod: u64 = a.umullLo(b).umlalHi(a, b).reduceAdd()
    let z: Simd4<u32> = a.zipLo(b)
    let sh: Simd4<u32> = z.shl(1).shr(1).and(Simd4<u32>.splat(0xFF))
    let r2: Simd2<u64> = a.asSimd2().shl(2).shr(2).or(Simd2<u64>.make(1, 0))
    let r4: Simd4<u32> = r2.asSimd4().asSimd16().asSimd4()
    let cl: u64 = Bits.clmul64(0x13, 0x05)
    (prod == 500 && sh.lane(0) == 10 && r4.lane(0) == 11 && cl == 0x5F) ? 0 : 1
}
AL
local step="sh61" step_out=""
if out_sh61="$(cd "$ROOT" && "$AL_BIN" test --auto "$SH61" 2>&1)" \
    && printf '%s' "$out_sh61" | grep -q "al test: 3/3" \
    && step="verify_sh61" && step_out="$(cd "$ROOT" && "$AL_BIN" verify --auto "$SH61" 2>&1)" \
    && step="emit_llvm" && step_out="$(cd "$ROOT" && "$AL_BIN" build --emit=llvm --auto "$TMP/neon_text_ir.al" -o "$TMP/neon_text_ir.ll" 2>&1)" \
    && step="clang_neon" && step_out="$(clang -O2 "$TMP/neon_text_ir.ll" -o "$TMP/neon_text_ir_bin" 2>&1)" \
    && step="run_neon" && step_out="$("$TMP/neon_text_ir_bin" 2>&1)" \
    && step="build_timeout" && step_out="$(cd "$ROOT" && "$AL_BIN" build --timeout 7000 --cache "$TMP/c1" --auto "$TMP/neon_text_ir.al" -o "$TMP/neon_to_bin" 2>&1)" \
    && step="run_timeout" && step_out="$("$TMP/neon_to_bin" 2>&1)" \
    && step="build_ios" && step_out="$(cd "$ROOT" && "$AL_BIN" build --emit=obj -O3 --target=arm64-ios --timeout=7000 --cache "$TMP/c2" --auto "$TMP/neon_text_ir.al" -o "$TMP/neon_ios.o" 2>&1)" \
    && step="otool_ios" && step_out="$(otool -l "$TMP/neon_ios.o" 2>&1)" && printf '%s\n' "$step_out" | grep -q "platform 2" \
    && step="build_x64" && step_out="$(cd "$ROOT" && "$AL_BIN" build --emit=obj -O3 --target=x86_64 --cache "$TMP/c3" --auto "$TMP/neon_text_ir.al" -o "$TMP/neon_x64.o" 2>&1)" \
    && step="file_x64" && step_out="$(file "$TMP/neon_x64.o" 2>&1)" && printf '%s\n' "$step_out" | grep -q "x86-64" \
    && step="build_wasm" && step_out="$(cd "$ROOT" && "$AL_BIN" build --emit=obj -O3 --target=wasm32 --cache "$TMP/c4" --auto "$TMP/neon_text_ir.al" -o "$TMP/neon_wasm.o" 2>&1)" \
    && step="file_wasm" && step_out="$(file "$TMP/neon_wasm.o" 2>&1)" && printf '%s\n' "$step_out" | grep -q "WebAssembly" \
    && step="build_bench" && step_out="$(cd "$ROOT" && "$AL_BIN" build -O3 --cache "$TMP/c5" --auto "$ROOT/std/bench/cli.al" -o "$TMP/al_bench_t50" 2>&1)" \
    && step="bench_interpose" && { "$TMP/al_bench_t50" cmd -w 0 -r 1 --alloc-interpose "/dev/null;touch $TMP/pwned;#" --cmd "ok:true" >/dev/null 2>&1 || true; } \
    && step="bench_no_pwned" && [[ ! -e "$TMP/pwned" ]] \
    && step="bench_path" && step_out="$("$TMP/al_bench_t50" cmd -w 0 -r 1 --cmd "PATH=/usr/bin:/bin true" 2>&1)" \
    && step="bench_url" && step_out="$("$TMP/al_bench_t50" cmd -w 0 -r 1 --cmd "echo https://example.com" 2>&1)" \
    && step="bench_json" && step_out="$("$TMP/al_bench_t50" cmd -w 0 -r 1 --json --cmd 'bad"quote\x:true' 2>"$TMP/bench_json.err")" && printf '%s\n' "$step_out" | python3 -m json.tool >/dev/null 2>&1; then
    ok "50. Audit Fortress & Multi-Tech Matrix (sh61, emit-llvm NEON parity, --timeout+--target=ios/x64/wasm32, al-bench security+JSON) passes"
else
    fail "50. Audit Fortress failed at step=$step: out=$step_out sh61=$out_sh61"
fi
}

run_test_51() {
    local TMP="$BASE_TMP/t_51"
    local RES_FILE="$BASE_TMP/res_51.txt"
    mkdir -p "$TMP"
# 51. Wave 32–33 permanent regressions: human-readable `al test --filter` (JIT + AOT --sanitize=all + 0-match) & `al format --check` modern syntax (`t732`, `t737`)
local o_jit="" o_san="" o_zero="" o_fmt=""
if o_jit="$(cd "$ROOT" && "$AL_BIN" test --filter "second" compiler/tests/t_test_filter_titles.al 2>&1)" \
    && printf '%s\n' "$o_jit" | grep -q '\[PASS\] test #1 "second beta distinctive target match"' \
    && printf '%s\n' "$o_jit" | grep -q '^al test: 1/1$' \
    && ! printf '%s\n' "$o_jit" | grep -qE 'test #0|test #2' \
    && o_san="$(cd "$ROOT" && "$AL_BIN" test --sanitize=all --filter "second" compiler/tests/t_test_filter_titles.al 2>&1)" \
    && printf '%s\n' "$o_san" | grep -q '\[PASS\] test #1 "second beta distinctive target match"' \
    && printf '%s\n' "$o_san" | grep -q '^al test: 1/1$' \
    && ! printf '%s\n' "$o_san" | grep -qE 'test #0|test #2' \
    && o_zero="$(cd "$ROOT" && "$AL_BIN" test --filter "nonexistent_xyz" compiler/tests/t_test_filter_titles.al 2>&1)" \
    && printf '%s\n' "$o_zero" | grep -q '^al test: 0/0$' \
    && o_fmt="$(cd "$ROOT" && "$AL_BIN" format --check compiler/tests/t_fmt_modern_syntax.al 2>&1)" \
    && (cd "$ROOT" && "$AL_BIN" lint compiler/tests/t_fmt_modern_syntax.al >/dev/null 2>&1) \
    && (cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_fmt_modern_syntax.al >/dev/null 2>&1); then
    ok "51. Human-readable al test --filter (JIT + AOT --sanitize=all + 0/0) & al format --check modern syntax pass"
else
    fail "51. Wave 32-33 --filter/format gate failed: jit=$o_jit san=$o_san zero=$o_zero fmt=$o_fmt"
fi
}

run_test_52() {
    local TMP="$BASE_TMP/t_52"
    local RES_FILE="$BASE_TMP/res_52.txt"
    mkdir -p "$TMP"
# 52. Wave 35–36 BSOTA-16: Native Directory Discovery, Parallel Runner (`-j 4`), Matrix JSON & Pipeline DAG (`t751`, `t756`, `t761`)
local o_lint="" o_list="" o_par="" o_mat="" o_dag=""
if o_lint="$(cd "$ROOT" && "$AL_BIN" lint compiler/pkg 2>&1)" \
    && printf '%s\n' "$o_lint" | grep -q '0 violations' \
    && o_list="$(cd "$ROOT" && "$AL_BIN" test --list --json compiler/pkg 2>&1)" \
    && printf '%s\n' "$o_list" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert isinstance(d,list) and len(d)>=7 and all("path" in x for x in d)' \
    && o_par="$(cd "$ROOT" && "$AL_BIN" test -j 4 compiler/pkg 2>&1)" \
    && printf '%s\n' "$o_par" | grep -q 'al test: 7/7 suites passed, 0 failed' \
    && o_mat="$(cd "$ROOT" && "$AL_BIN" test --emit-matrix 2>&1)" \
    && printf '%s\n' "$o_mat" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert isinstance(d.get("include"),list) and len(d["include"])==9' \
    && o_dag="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_pipeline_dag.al 2>&1)" \
    && printf '%s\n' "$o_dag" | grep -q '^al test: 5/5$'; then
    ok "52. BSOTA-16 discovery (al lint/test --list --json/test -j 4 compiler/pkg, --emit-matrix 9 rows, t_pipeline_dag 5/5 + cache) passes"
else
    fail "52. BSOTA-16 discovery/runner/matrix/pipeline gate failed: lint=$o_lint list=$o_list par=$o_par mat=$o_mat dag=$o_dag"
fi
}

run_test_53() {
    local TMP="$BASE_TMP/t_53"
    local RES_FILE="$BASE_TMP/res_53.txt"
    mkdir -p "$TMP"
# 53. Wave 34–36 BSOTA-17/18: Transitive Target Gating, CSV/TOML Targets, Honest `[SKIP]` & `--strict-targets` Fail-Closed (`t746`, `t747`, `t761`)
local o_tr="" o_csv="" o_att="" o_sk="" o_st="" rc_st=0
o_st="$(cd "$ROOT" && "$AL_BIN" test --strict-targets --auto compiler/tests/t_test_target_skip.al 2>&1)" || rc_st=$?
if o_tr="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_target_transitive.al 2>&1)" \
    && printf '%s\n' "$o_tr" | grep -q '^al test: 3/3$' \
    && o_csv="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_target_csv_toml.al 2>&1)" \
    && printf '%s\n' "$o_csv" | grep -q '^al test: 3/3$' \
    && o_att="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_target_attr_syntax.al 2>&1)" \
    && printf '%s\n' "$o_att" | grep -qE '^al test: [1-3]/[1-3]$' \
    && o_sk="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_test_target_skip.al 2>&1)" \
    && printf '%s\n' "$o_sk" | grep -q '^al test: 2/2 (1 skipped)$' \
    && [[ "$rc_st" -ne 0 ]] \
    && printf '%s\n' "$o_st" | grep -q '^al test: 2/2 (1 skipped)$'; then
    ok "53. BSOTA-17/18 target gating (transitive 3/3, csv/toml 3/3, attr syntax, honest [SKIP] 2/2 (1 skipped) & --strict-targets fail-closed) passes"
else
    fail "53. BSOTA-17/18 target gating gate failed: tr=$o_tr csv=$o_csv att=$o_att sk=$o_sk rc_st=$rc_st st=$o_st"
fi
}

run_test_54() {
    local TMP="$BASE_TMP/t_54"
    local RES_FILE="$BASE_TMP/res_54.txt"
    mkdir -p "$TMP"
# 54. Wave 35–36 IEEE-754 `fneg` Sign-Bit Negation & CT-DIT Generic-CPU Certification (`t761`)
local o_fn="" o_ct=""
if o_fn="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_ieee754_fneg.al 2>&1)" \
    && printf '%s\n' "$o_fn" | grep -q '^al test: 3/3$' \
    && (cd "$ROOT" && "$AL_BIN" build --emit=llvm compiler/tests/t_ieee754_fneg.al -o "$TMP/fneg.ll" >/dev/null 2>&1) \
    && grep -q 'fneg float' "$TMP/fneg.ll" \
    && grep -q 'fneg double' "$TMP/fneg.ll" \
    && o_ct="$(cd "$ROOT" && "$AL_BIN" build --emit=obj -O3 --auto --cert-ct compiler/tests/t_ct_dit_generic_cpu.al -o "$TMP/ct_dit.o" 2>&1)" \
    && printf '%s\n' "$o_ct" | grep -q 'CERTIFIED'; then
    ok "54. IEEE-754 fneg (3/3 + fneg float/double IR) & CT-DIT generic-CPU --cert-ct CERTIFIED pass"
else
    fail "54. IEEE-754 fneg / CT-DIT generic-CPU gate failed: fn=$o_fn ct=$o_ct"
fi
}

run_test_55() {
    local TMP="$BASE_TMP/t_55"
    local RES_FILE="$BASE_TMP/res_55.txt"
    mkdir -p "$TMP"
# 55. Wave 39–40 Permanent Gate: `al ci --emit-matrix` (9 rows), `al pipeline --dry-run --json`, 200-file positional `al lint`, `t_cli_many_args`, `t_linear_raii_throws_asan` & `std/net/tcp` (`--sanitize=all`) (`t781`)
local o_ci="" o_pl="" o_l200="" o_ma="" o_raii="" o_tcp=""
local std200=()
while IFS= read -r f; do
    std200+=("$f")
done < <(cd "$ROOT" && find std -name '*.al' | sort | head -n 200)
if o_ci="$(cd "$ROOT" && "$AL_BIN" ci --emit-matrix 2>&1)" \
    && printf '%s\n' "$o_ci" | grep -q '"arm64-macos"' \
    && printf '%s\n' "$o_ci" | grep -q '"wasm32-bun"' \
    && [[ "$(printf '%s\n' "$o_ci" | grep -o '"target":' | wc -l | tr -d ' ')" -eq 9 ]] \
    && o_pl="$(cd "$ROOT" && "$AL_BIN" pipeline ci --manifest examples/hello-project/al.toml --dry-run --json 2>&1)" \
    && printf '%s\n' "$o_pl" | grep -q '"status":"ok","steps":3' \
    && printf '%s\n' "$o_pl" | grep -q '"wave":1,"exclusive":true' \
    && o_l200="$(cd "$ROOT" && "$AL_BIN" lint "${std200[@]}" 2>&1)" \
    && printf '%s\n' "$o_l200" | grep -q 'al lint: 200 files | 0 violations' \
    && o_ma="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_cli_many_args.al 2>&1)" \
    && printf '%s\n' "$o_ma" | grep -q '^al test: 2/2$' \
    && o_raii="$(cd "$ROOT" && "$AL_BIN" test --auto --sanitize=all compiler/tests/t_linear_raii_throws_asan.al 2>&1)" \
    && printf '%s\n' "$o_raii" | grep -q '^al test: 2/2$' \
    && o_tcp="$(cd "$ROOT" && "$AL_BIN" test --auto --sanitize=all std/net/tcp.al 2>&1)" \
    && printf '%s\n' "$o_tcp" | grep -q '^al test: 3/3$'; then
    ok "55. Wave 39-40 gate (ci --emit-matrix 9 rows, pipeline 2-wave JSON, 200-arg lint, t_cli_many_args 2/2, linear RAII throws & std/net/tcp --sanitize=all) passes"
else
    fail "55. Wave 39-40 gate failed: ci=$o_ci pl=$o_pl l200=$o_l200 ma=$o_ma raii=$o_raii tcp=$o_tcp"
fi
}

run_test_56() {
    local TMP="$BASE_TMP/t_56"
    local RES_FILE="$BASE_TMP/res_56.txt"
    mkdir -p "$TMP"
# 56. Wave 42–47 Permanent Gate (`t820`): Shared<T> (--sanitize=all), ObjectPool<T>, AlCertBundle,
#     t_grammar_cleanup (20 hard keywords), t_diag_bag + t_json_diag_clean + t_lsp_diag_sarif_fix (SARIF 2.1.0),
#     al guide agent (<1500 tokens), al ci plan --format ci-plan-v1 (strict JSON), t_affected_and_classify,
#     t_packed_wire_codec, t_yield_addressor, t_effects_poly, std/collections/iter.al, t_tpde_wasm32_e2e,
#     AND emit-llvm target-cpu + lossless 0x400921FB54442D18 + 0 freeze!
local o_sh="" o_op="" o_ac="" o_gr="" o_db="" o_jd="" o_ls="" o_sr="" o_gd="" o_cp="" o_af="" o_pk="" o_yd="" o_ef="" o_it="" o_tw="" o_ll=""
local gd_words=0 ll_ok=0
cat > "$TMP/emit_probe.al" <<'EOF'
proven mod tmp.t56_emit_probe
pub fun piMul(_ x: f64) -> f64 { x * 3.141592653589793 }
EOF
if o_sh="$(cd "$ROOT" && "$AL_BIN" test --auto --sanitize=all std/core/shared.al 2>&1)" \
    && printf '%s\n' "$o_sh" | grep -q '^al test: 2/2$' \
    && o_op="$(cd "$ROOT" && "$AL_BIN" test --auto std/core/object_pool.al 2>&1)" \
    && printf '%s\n' "$o_op" | grep -q '^al test: 2/2$' \
    && o_ac="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/pkg/alcert_bundle.al 2>&1)" \
    && printf '%s\n' "$o_ac" | grep -q '^al test: 2/2$' \
    && o_gr="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_grammar_cleanup.al 2>&1)" \
    && printf '%s\n' "$o_gr" | grep -q '^al test: 2/2$' \
    && o_db="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_diag_bag.al 2>&1)" \
    && printf '%s\n' "$o_db" | grep -q '^al test: 2/2$' \
    && o_jd="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_json_diag_clean.al 2>&1)" \
    && printf '%s\n' "$o_jd" | grep -q '^al test: 2/2$' \
    && o_ls="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_lsp_diag_sarif_fix.al 2>&1)" \
    && printf '%s\n' "$o_ls" | grep -q '^al test: 3/3$' \
    && o_sr="$(cd "$ROOT" && "$AL_BIN" verify --message-format=sarif --auto std/collections/iter.al 2>&1)" \
    && printf '%s\n' "$o_sr" | grep -q '"version":"2.1.0"' \
    && o_gd="$(cd "$ROOT" && "$AL_BIN" guide agent 2>&1)" \
    && gd_words="$(printf '%s\n' "$o_gd" | wc -w | tr -d ' ')" \
    && [[ "$gd_words" -gt 100 && "$gd_words" -lt 1500 ]] \
    && o_cp="$(cd "$ROOT" && "$AL_BIN" ci plan --format ci-plan-v1 2>&1)" \
    && printf '%s\n' "$o_cp" | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["schema"]=="ci-plan/v1" and len(d["jobs"])==7' \
    && o_af="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_affected_and_classify.al 2>&1)" \
    && printf '%s\n' "$o_af" | grep -q '^al test: 3/3$' \
    && o_pk="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_packed_wire_codec.al 2>&1)" \
    && printf '%s\n' "$o_pk" | grep -q '^al test: 2/2$' \
    && o_yd="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_yield_addressor.al 2>&1)" \
    && printf '%s\n' "$o_yd" | grep -q '^al test: 2/2$' \
    && o_ef="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_effects_poly.al 2>&1)" \
    && printf '%s\n' "$o_ef" | grep -q '^al test: 2/2$' \
    && o_it="$(cd "$ROOT" && "$AL_BIN" test --auto --sanitize=all std/collections/iter.al 2>&1)" \
    && printf '%s\n' "$o_it" | grep -q '^al test: 2/2$' \
    && o_tw="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_tpde_wasm32_e2e.al 2>&1)" \
    && printf '%s\n' "$o_tw" | grep -q '^al test: 2/2$' \
    && o_ll="$(cd "$ROOT" && "$AL_BIN" build --emit=llvm --auto "$TMP/emit_probe.al" -o "$TMP/emit_probe.ll" 2>&1)" \
    && grep -q '0x400921FB54442D18' "$TMP/emit_probe.ll" \
    && ! grep -qw 'freeze' "$TMP/emit_probe.ll"; then
    if [[ "$(uname -s)" == "Darwin" && "$(uname -m)" == "arm64" ]]; then
        grep -q '"target-cpu"="apple-m1"' "$TMP/emit_probe.ll" && ll_ok=1
    else
        grep -q '"target-cpu"=' "$TMP/emit_probe.ll" && ll_ok=1
    fi
fi
if [[ "$ll_ok" -eq 1 ]]; then
    ok "56. Wave 42-47 gate (Shared/ObjectPool/AlCertBundle, 20-kw grammar, DiagBag/JSON/SARIF 2.1.0, guide agent ${gd_words}w, ci-plan/v1, affected/classify, packed/yield/effects_poly/iter/tpde_wasm32, emit-llvm target-cpu+hexfloat+0 freeze) passes"
else
    fail "56. Wave 42-47 gate failed: sh=$o_sh op=$o_op ac=$o_ac gr=$o_gr db=$o_db jd=$o_jd ls=$o_ls sr=$o_sr gd_words=$gd_words cp=$o_cp af=$o_af pk=$o_pk yd=$o_yd ef=$o_ef it=$o_it tw=$o_tw ll=$o_ll"
fi
}

run_test_57() {
    local TMP="$BASE_TMP/t_57"
    local RES_FILE="$BASE_TMP/res_57.txt"
    mkdir -p "$TMP"
# 57. Wave 48–49 Permanent Gate: 2-word `any P` & `std/io/stream`, WIT/JS Component Bindgen, Seam Hot-Reload (`dev --hot`), 3-Tier `equiv`/`Faial`/`WarpDRF`/SME/352B `SafetyManifest`, & `bundle --wasm` (`t832`)
cat > "$TMP/wit_probe.al" <<'EOF'
proven mod wit_probe
@export("wit")
pub fun addPair(_ a: i32, _ b: i32) -> i32 { a +% b }
EOF
local o_ex="" o_wt="" o_sm="" o_eq="" o_st="" o_bw="" o_bj="" o_dh="" o_bh=""
if o_ex="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_existential_2word_and_sealed.al 2>&1)" \
    && printf '%s\n' "$o_ex" | grep -q '^al test: 2/2$' \
    && o_wt="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_wit_component_abi.al 2>&1)" \
    && printf '%s\n' "$o_wt" | grep -q '^al test: 3/3$' \
    && o_sm="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_seam_hot_reload.al 2>&1)" \
    && printf '%s\n' "$o_sm" | grep -q '^al test: 2/2$' \
    && o_eq="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_equiv_faial_sme_manifest.al 2>&1)" \
    && printf '%s\n' "$o_eq" | grep -q '^al test: 4/4$' \
    && o_st="$(cd "$ROOT" && "$AL_BIN" test --auto std/io/stream.al 2>&1)" \
    && printf '%s\n' "$o_st" | grep -q '^al test: 2/2$' \
    && o_bw="$(cd "$ROOT" && "$AL_BIN" ffi bindgen --wit "$TMP/wit_probe.al" 2>&1)" \
    && printf '%s\n' "$o_bw" | grep -q 'package al:' \
    && o_bj="$(cd "$ROOT" && "$AL_BIN" ffi bindgen --js "$TMP/wit_probe.al" 2>&1)" \
    && printf '%s\n' "$o_bj" | grep -q 'instantiateAlWasm' \
    && o_dh="$(cd "$ROOT" && "$AL_BIN" dev --hot --once compiler/tests/t_seam_hot_reload.al 2>&1)" \
    && printf '%s\n' "$o_dh" | grep -q 'al dev: mode=hot' \
    && o_bh="$(cd "$ROOT" && "$AL_BIN" bundle --help 2>&1)" \
    && printf '%s\n' "$o_bh" | grep -q -- '--wasm'; then
    ok "57. Wave 48-49 gate (2-word any P + stream 1/1, WIT/JS Component CLI + 3/3, seam dev --hot + 2/2, 3-tier equiv/Faial/WarpDRF/SME/352B SafetyManifest 4/4, bundle --wasm) passes"
else
    fail "57. Wave 48-49 gate failed: ex=$o_ex wt=$o_wt sm=$o_sm eq=$o_eq st=$o_st bw=$o_bw bj=$o_bj dh=$o_dh bh=$o_bh"
fi
}

run_test_58() {
    local TMP="$BASE_TMP/t_58"
    local RES_FILE="$BASE_TMP/res_58.txt"
    mkdir -p "$TMP"
# 58. Wave 51 Permanent Gate (`t847`): `t_verify_equiv_and_gpu_live` (2/2), `t_build_wasm_comp_manifest_timings` (2/2),
#     `al build --fast --target wasm32 --timings`, `al build --fast --target wasm32-component`, `al build --embed-manifest`,
#     `al verify --deep --timings`, and `@packed(be)` wire codecs `std/http/h2/h2.al` + `std/net/tls/tls13_record.al`!
cat > "$TMP/w51_probe.al" <<'EOF'
proven mod w51_probe
@export("wit")
pub fun addPair(_ a: i32, _ b: i32) -> i32 { a +% b }
pub fun main() -> i32 { addPair(20, 22) }
EOF
local o_eq="" o_wc="" o_bw="" o_bc="" o_em="" o_vd="" o_h2="" o_tl=""
if o_eq="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_verify_equiv_and_gpu_live.al 2>&1)" \
    && printf '%s\n' "$o_eq" | grep -q '^al test: 2/2$' \
    && o_wc="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_build_wasm_comp_manifest_timings.al 2>&1)" \
    && printf '%s\n' "$o_wc" | grep -q '^al test: 2/2$' \
    && o_bw="$(cd "$ROOT" && "$AL_BIN" build --fast --target wasm32 --timings "$TMP/w51_probe.al" -o "$TMP/w51_probe.wasm" 2>&1)" \
    && [[ -s "$TMP/w51_probe.wasm" ]] \
    && printf '%s\n' "$o_bw" | grep -q '\[timings\]' \
    && o_bc="$(cd "$ROOT" && "$AL_BIN" build --fast --target wasm32-component "$TMP/w51_probe.al" -o "$TMP/w51_comp.wasm" 2>&1)" \
    && [[ -s "$TMP/w51_comp.wasm" ]] \
    && printf '%s\n' "$o_bc" | grep -q 'wasm32-component' \
    && o_em="$(cd "$ROOT" && "$AL_BIN" build --embed-manifest "$TMP/w51_probe.al" -o "$TMP/w51_bin" 2>&1)" \
    && [[ -s "$TMP/w51_bin" && -s "$TMP/w51_bin.alcert" ]] \
    && printf '%s\n' "$o_em" | grep -q '352 B ALSM SafetyManifest' \
    && o_vd="$(cd "$ROOT" && "$AL_BIN" verify --deep --timings --auto "$TMP/w51_probe.al" 2>&1)" \
    && printf '%s\n' "$o_vd" | grep -q '0 errors' \
    && printf '%s\n' "$o_vd" | grep -q '\[timings\]' \
    && o_h2="$(cd "$ROOT" && "$AL_BIN" test --auto std/http/h2/h2.al 2>&1)" \
    && printf '%s\n' "$o_h2" | grep -q '^al test: 1/1$' \
    && o_tl="$(cd "$ROOT" && "$AL_BIN" test --auto std/net/tls/tls13_record.al 2>&1)" \
    && printf '%s\n' "$o_tl" | grep -q '^al test: 3/3$'; then
    ok "58. Wave 51 gate (equiv+gpu_live 2/2, wasm_comp+manifest+timings 2/2, build --fast wasm32/wasm32-component, --embed-manifest 352B, verify --deep --timings, h2/tls13 @packed(be) wire codecs) passes"
else
    fail "58. Wave 51 gate failed: eq=$o_eq wc=$o_wc bw=$o_bw bc=$o_bc em=$o_em vd=$o_vd h2=$o_h2 tl=$o_tl"
fi
}

run_test_59() {
    local TMP="$BASE_TMP/t_59"
    local RES_FILE="$BASE_TMP/res_59.txt"
    mkdir -p "$TMP"
# 59. Wave 54–57 Permanent Gate: Ed25519 seam hot-reload, red-team verifier/codegen/CT/security,
#     script runtime + uncapped args, Command/Pipeline/FS security, Simd2<f64>, Math64/FastRandom/W0214,
#     Stats/CSV/TerminalSanitizer, PQC crypto wave 1, live `al -e`, strict sandbox block, and live W0214 lint!
cat > "$TMP/w0214_bad.al" <<'EOF'
mod tmp.auth_bad
pub fun mintToken() -> u64 spec { effects constant_time } {
    var r = FastRandom(seed: 1)
    r.nextU64()
}
EOF
local sbx_expr=""
sbx_expr=$'use al.std.io.file\nuse al.std.text.string\nfun probe() -> i64 spec { effects io.fs } {\n    do {\n        let s: String = try File.readText(path: "/private/etc/hosts", maxBytes: 4096)\n        let n: usize = s.count\n        s.release()\n        n > 0 ? 1 : 0\n    } catch _ { 0 }\n}\nprobe()'
local o_sm="" o_vr="" o_p0t="" o_ffi="" o_p0c="" o_p1="" o_dl="" o_sc="" o_pf="" o_f64="" o_m64="" o_st="" o_pq=""
local o_ev="" o_sbx="" o_w214="" w214_rc=0
if o_sm="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_seam_hot_reload.al 2>&1)" \
    && printf '%s\n' "$o_sm" | grep -q '^al test: 2/2$' \
    && o_vr="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_verifier_soundness_redteam.al 2>&1)" \
    && printf '%s\n' "$o_vr" | grep -q '^al test: 3/3$' \
    && o_p0t="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_p0_types_and_export_fixes.al 2>&1)" \
    && printf '%s\n' "$o_p0t" | grep -q '^al test: 4/4$' \
    && o_ffi="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_ffi_struct_and_wit_abi.al 2>&1)" \
    && printf '%s\n' "$o_ffi" | grep -q '^al test: 2/2$' \
    && o_p0c="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_p0_codegen_and_ct_hardening.al 2>&1)" \
    && printf '%s\n' "$o_p0c" | grep -q '^al test: 3/3$' \
    && o_p1="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_p1_security_hardening.al 2>&1)" \
    && printf '%s\n' "$o_p1" | grep -q '^al test: 4/4$' \
    && o_dl="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_derive_line_map_and_u64.al 2>&1)" \
    && printf '%s\n' "$o_dl" | grep -q '^al test: 3/3$' \
    && o_sc="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_script_runtime_and_uncapped_args.al 2>&1)" \
    && printf '%s\n' "$o_sc" | grep -q '^al test: 5/5$' \
    && o_pf="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_process_fs_security.al 2>&1)" \
    && printf '%s\n' "$o_pf" | grep -q '^al test: 4/4$' \
    && o_f64="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_simd2_f64_complete.al 2>&1)" \
    && printf '%s\n' "$o_f64" | grep -q '^al test: 1/1$' \
    && o_m64="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_math64_random_w0214.al 2>&1)" \
    && printf '%s\n' "$o_m64" | grep -q '^al test: 3/3$' \
    && o_st="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_stats_csv_sanitize_security.al 2>&1)" \
    && printf '%s\n' "$o_st" | grep -q '^al test: 5/5$' \
    && o_pq="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_pqc_crypto_wave1.al 2>&1)" \
    && printf '%s\n' "$o_pq" | grep -q '^al test: 4/4$' \
    && o_ev="$(cd "$ROOT" && "$AL_BIN" -e '6 * 7' 2>&1)" \
    && [[ "$o_ev" == "42" ]] \
    && o_sbx="$(cd "$ROOT" && "$AL_BIN" --sandbox=strict -e "$sbx_expr" 2>&1)" \
    && [[ "$o_sbx" == "0" ]]; then
    o_w214="$(cd "$ROOT" && "$AL_BIN" lint "$TMP/w0214_bad.al" 2>&1)" || w214_rc=$?
    if [[ "$w214_rc" -eq 4 ]] && printf '%s\n' "$o_w214" | grep -q 'W0214' && printf '%s\n' "$o_w214" | grep -q 'insecure_prng_in_crypto_context'; then
        ok "59. Wave 54-57 gate (13 security/scripting/math/PQC suites 43/43, live al -e 42, --sandbox=strict blocks /private/etc/hosts, live W0214 [insecure_prng_in_crypto_context] rc=4) passes"
    else
        fail "59. Wave 54-57 W0214 lint probe failed: rc=$w214_rc out=$o_w214"
    fi
else
    fail "59. Wave 54-57 gate failed: sm=$o_sm vr=$o_vr p0t=$o_p0t ffi=$o_ffi p0c=$o_p0c p1=$o_p1 dl=$o_dl sc=$o_sc pf=$o_pf f64=$o_f64 m64=$o_m64 st=$o_st pq=$o_pq ev=$o_ev sbx=$o_sbx"
fi
}

run_test_60() {
    local TMP="$BASE_TMP/t_60"
    local RES_FILE="$BASE_TMP/res_60.txt"
    mkdir -p "$TMP"
# 60. Wave 58–59 Permanent Gate: Generic <T: Protocol>, beginner ergonomics & 25-snippet smoke,
#     NdSpan + BLIS LinAlg, Arrow Table/Plot, PQC Wave 2 (MLKEM1024/XWing/SLHDSA128s), all 6 BSOTA-44
#     hardening suites, BSOTA-45 Slices 1 & 2 (operators-as-fn-args, trailing closures, .enumerated(),
#     SE-0345 if let x, struct defaults, CustomStringConvertible, Result<T,E>, Array<f64>), live
#     `--sandbox=strict <script> -- --sandbox=off` block, and `-O3` stdlib_evo.al parallel-shard build!
cat > "$TMP/read_hosts.al" <<'EOF'
mod read_hosts
use al.std.io.file
use al.std.io.stdio
use al.std.text.string
pub fun main() -> i32 spec { effects io.fs, io.stdio } {
    let ok: i32 = do {
        let s: String = try File.readText(path: "/private/etc/hosts", maxBytes: 4096)
        let n: usize = s.count
        s.release()
        n > 0 ? 1 : 0
    } catch _ { 0 }
    IO.println("\(ok)")
    0
}
EOF
local o_gp="" o_bp="" o_bd="" o_b25="" o_nd="" o_dt="" o_pq2=""
local o_s1="" o_s2="" o_c1="" o_iw="" o_vs="" o_nt="" o_sw1="" o_op="" o_sbx="" o_evo=""
if o_gp="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_generic_static_protocol.al 2>&1)" \
    && printf '%s\n' "$o_gp" | grep -q '^al test: 2/2$' \
    && o_bp="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_beginner_p0_runtime_fixes.al 2>&1)" \
    && printf '%s\n' "$o_bp" | grep -q '^al test: 3/3$' \
    && o_bd="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_beginner_diagnostics_soundness.al 2>&1)" \
    && printf '%s\n' "$o_bd" | grep -q '^al test: 4/4$' \
    && o_b25="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_beginner_25_smoke.al 2>&1)" \
    && printf '%s\n' "$o_b25" | grep -q '^al test: 4/4$' \
    && o_nd="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_ndspan_and_linalg.al 2>&1)" \
    && printf '%s\n' "$o_nd" | grep -q '^al test: 3/3$' \
    && o_dt="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_data_table_and_plot.al 2>&1)" \
    && printf '%s\n' "$o_dt" | grep -q '^al test: 4/4$' \
    && o_pq2="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_pqc_crypto_wave2.al 2>&1)" \
    && printf '%s\n' "$o_pq2" | grep -q '^al test: 4/4$' \
    && o_s1="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota44a_sandbox_script_hardening.al 2>&1)" \
    && printf '%s\n' "$o_s1" | grep -q '^al test: 3/3$' \
    && o_s2="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota44a_process_fs_hardening.al 2>&1)" \
    && printf '%s\n' "$o_s2" | grep -q '^al test: 4/4$' \
    && o_c1="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota44b_crypto_hardening.al 2>&1)" \
    && printf '%s\n' "$o_c1" | grep -q '^al test: 5/5$' \
    && o_iw="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota44_interp_wasm_ct_hardening.al 2>&1)" \
    && printf '%s\n' "$o_iw" | grep -q '^al test: 4/4$' \
    && o_vs="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota44c_verifier_soundness.al 2>&1)" \
    && printf '%s\n' "$o_vs" | grep -q '^al test: 7/7$' \
    && o_nt="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota44c_numeric_text_hardening.al 2>&1)" \
    && printf '%s\n' "$o_nt" | grep -q '^al test: 5/5$' \
    && o_sw1="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota45_sugar_wave1_and_f64_array.al 2>&1)" \
    && printf '%s\n' "$o_sw1" | grep -q '^al test: 5/5$' \
    && o_op="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota45_operators_trailing_closures.al 2>&1)" \
    && printf '%s\n' "$o_op" | grep -q '^al test: 3/3$' \
    && o_sbx="$(cd "$ROOT" && "$AL_BIN" --sandbox=strict "$TMP/read_hosts.al" -- --sandbox=off 2>&1)" \
    && [[ "$o_sbx" == "0" ]] \
    && o_evo="$(cd "$ROOT" && "$AL_BIN" build -O3 --auto Benchmarks/comprehensive/stdlib_evo.al -o "$TMP/stdlib_evo" 2>&1)" \
    && [[ -x "$TMP/stdlib_evo" ]]; then
    ok "60. Wave 58-59 gate (15 generics/beginner/linalg/data/PQC/BSOTA-44/BSOTA-45 suites 60/60, --sandbox=strict blocks trailing --sandbox=off, -O3 stdlib_evo parallel build) passes"
else
    fail "60. Wave 58-59 gate failed: gp=$o_gp bp=$o_bp bd=$o_bd b25=$o_b25 nd=$o_nd dt=$o_dt pq2=$o_pq2 s1=$o_s1 s2=$o_s2 c1=$o_c1 iw=$o_iw vs=$o_vs nt=$o_nt sw1=$o_sw1 op=$o_op sbx=$o_sbx evo=$o_evo"
fi
}

run_test_61() {
    local TMP="$BASE_TMP/t_61"
    local RES_FILE="$BASE_TMP/res_61.txt"
    mkdir -p "$TMP"
# 61. Wave 60–61 Permanent Gate: BSOTA-45 Slices 3–7 (opt chain/try?, custom ops/implicit captures,
#     some P/throwing overloads, switch ranges/if case/typed catch/labeled loops, verifier soundness),
#     real exported PQC --cert-ct, stdlib CustomStringConvertible, BSOTA-46 zero-drift DriverFrontend
#     SSoT + 70/70 TpdeWasm32 parity + Playground freshness + 20/20 LLVM-vs-WASM diff parity,
#     Linux syscall ABI parity, BSOTA-47 SemIR v2 + P0 compiler coverage + TPDE encoder RUP proofs + al-smith 4-way oracle!
local o_oc="" o_co="" o_sp="" o_pm="" o_ev="" o_pq="" o_cs=""
local o_fs="" o_w70="" o_lx="" o_s2="" o_pv="" o_ps="" o_pa="" o_tp="" o_sm=""
local o_fr="" o_wd="" o_sd="" o_cv="" o_ct=""
if o_oc="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota45_opt_chain_and_try_opt.al 2>&1)" \
    && printf '%s\n' "$o_oc" | grep -q '^al test: 3/3$' \
    && o_co="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota45_custom_ops_and_implicit_captures.al 2>&1)" \
    && printf '%s\n' "$o_co" | grep -q '^al test: 2/2$' \
    && o_sp="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota45_some_p_and_throwing_overloads.al 2>&1)" \
    && printf '%s\n' "$o_sp" | grep -q '^al test: 3/3$' \
    && o_pm="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota45_pattern_matching_and_labeled_loops.al 2>&1)" \
    && printf '%s\n' "$o_pm" | grep -q '^al test: 4/4$' \
    && o_ev="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota45_ergonomics_verifier_soundness.al 2>&1)" \
    && printf '%s\n' "$o_ev" | grep -q '^al test: 4/4$' \
    && o_pq="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_pqc_real_cert_ct.al 2>&1)" \
    && printf '%s\n' "$o_pq" | grep -q '^al test: 4/4$' \
    && o_cs="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_stdlib_ergonomics_custom_string.al 2>&1)" \
    && printf '%s\n' "$o_cs" | grep -q '^al test: 3/3$' \
    && o_fs="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota46_frontend_ssot.al 2>&1)" \
    && printf '%s\n' "$o_fs" | grep -q '^al test: 3/3$' \
    && o_w70="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota46_wasm32_70_of_70_parity.al 2>&1)" \
    && printf '%s\n' "$o_w70" | grep -q '^al test: 3/3$' \
    && o_lx="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_linux_syscall_abi_parity.al 2>&1)" \
    && printf '%s\n' "$o_lx" | grep -q '^al test: 1/1$' \
    && o_s2="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota47_semir_v2_block_params.al 2>&1)" \
    && printf '%s\n' "$o_s2" | grep -q '^al test: 5/5$' \
    && o_pv="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_p0_verify_coverage.al 2>&1)" \
    && printf '%s\n' "$o_pv" | grep -q '^al test: 4/4$' \
    && o_ps="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_p0_sema_coverage.al 2>&1)" \
    && printf '%s\n' "$o_ps" | grep -q '^al test: 4/4$' \
    && o_pa="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_p0_ast_coverage.al 2>&1)" \
    && printf '%s\n' "$o_pa" | grep -q '^al test: 5/5$' \
    && o_tp="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota47_tpde_encoder_proofs.al 2>&1)" \
    && printf '%s\n' "$o_tp" | grep -q '^al test: 4/4$' \
    && o_sm="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_al_smith_oracle.al 2>&1)" \
    && printf '%s\n' "$o_sm" | grep -q '^al test: 2/2$' \
    && o_fr="$(cd "$ROOT" && AL="$AL_BIN" bash docs-site/playground/build_wasm.sh --check-fresh 2>&1)" \
    && printf '%s\n' "$o_fr" | grep -q 'PLAYGROUND_WASM_FRESH_PASS' \
    && o_wd="$(cd "$ROOT" && AL_BIN="$AL_BIN" bash scripts/test_wasm_diff_parity.sh 2>&1)" \
    && printf '%s\n' "$o_wd" | grep -q 'PASS: 20/20 LLVM vs TpdeWasm32' \
    && o_sd="$(cd "$ROOT" && AL_BIN="$AL_BIN" bash scripts/test_al_smith_diff.sh --seeds 50 2>&1)" \
    && printf '%s\n' "$o_sd" | grep -q 'al-smith 4-way diff: 50/50 seeds PASS' \
    && o_cv="$(cd "$ROOT" && python3 scripts/check_compiler_test_coverage.py --check-p0 2>&1)" \
    && printf '%s\n' "$o_cv" | grep -q 'PASS: 12/12 P0 structural files' \
    && o_ct="$(cd "$ROOT" && "$AL_BIN" build --emit=obj -O3 --auto --cert-ct compiler/tests/t_pqc_real_cert_ct.al -o "$TMP/pqc_ct.o" 2>&1)" \
    && printf '%s\n' "$o_ct" | grep -q 'CERTIFIED' \
    && printf '%s\n' "$o_ct" | grep -q '0 violations'; then
    ok "61. Wave 60-61 gate (16 BSOTA-45/46/47 suites 52/52, playground --check-fresh, 20/20 WASM diff parity, 50/50 al-smith 4-way, 12/12 P0 coverage, PQC --cert-ct CERTIFIED) passes"
else
    fail "61. Wave 60-61 gate failed: oc=$o_oc co=$o_co sp=$o_sp pm=$o_pm ev=$o_ev pq=$o_pq cs=$o_cs fs=$o_fs w70=$o_w70 lx=$o_lx s2=$o_s2 pv=$o_pv ps=$o_ps pa=$o_pa tp=$o_tp sm=$o_sm fr=$o_fr wd=$o_wd sd=$o_sd cv=$o_cv ct=$o_ct"
fi
}

run_test_62() {
    local TMP="$BASE_TMP/t_62"
    local RES_FILE="$BASE_TMP/res_62.txt"
    mkdir -p "$TMP"
# 62. Wave 62 Permanent Gate: 5 al-smith ISO C11 fixes (0 -fwrapv), typed HIR Arena/TypeID/Verifier/Pretty,
#     unified RUP-verified CallGraph & CfgDomGraph, full SemIR v2 SemC11Emit, 100.0% compiler direct-test coverage
#     locked at --max-untested 0 (driver/lint, emit zero-gap, llvm walkers, capi, capi_rt), and 50-seed 4-way + EMI oracle!
local o_c11="" o_hir="" o_ug="" o_dl="" o_ez="" o_lw="" o_ca="" o_cr="" o_sc="" o_cv="" o_emi=""
if o_c11="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_c11_al_smith_fixes.al 2>&1)" \
    && printf '%s\n' "$o_c11" | grep -q '^al test: 4/4$' \
    && o_hir="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota47_hir_arena.al 2>&1)" \
    && printf '%s\n' "$o_hir" | grep -q '^al test: 4/4$' \
    && o_ug="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota47_unified_graphs.al 2>&1)" \
    && printf '%s\n' "$o_ug" | grep -q '^al test: 4/4$' \
    && o_dl="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_driver_lint_coverage.al 2>&1)" \
    && printf '%s\n' "$o_dl" | grep -q '^al test: 4/4$' \
    && o_ez="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_emit_zero_gap_coverage.al 2>&1)" \
    && printf '%s\n' "$o_ez" | grep -q '^al test: 3/3$' \
    && o_lw="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_emit_llvm_walkers_coverage.al 2>&1)" \
    && printf '%s\n' "$o_lw" | grep -q '^al test: 3/3$' \
    && o_ca="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_driver_capi_coverage.al 2>&1)" \
    && printf '%s\n' "$o_ca" | grep -q '^al test: 4/4$' \
    && o_cr="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_driver_capi_rt_coverage.al 2>&1)" \
    && printf '%s\n' "$o_cr" | grep -q '^al test: 3/3$' \
    && o_sc="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota47_semir_c11_full.al 2>&1)" \
    && printf '%s\n' "$o_sc" | grep -q '^al test: 1/1$' \
    && o_cv="$(cd "$ROOT" && python3 scripts/check_compiler_test_coverage.py --check-p0 --max-untested 0 2>&1)" \
    && printf '%s\n' "$o_cv" | grep -q 'zero-direct-test=0 (ratchet max=0)' \
    && printf '%s\n' "$o_cv" | grep -q 'PASS: 12/12 P0 structural files' \
    && o_emi="$(cd "$ROOT" && AL_BIN="$AL_BIN" bash scripts/test_al_smith_diff.sh --seeds 50 --emi 2>&1)" \
    && printf '%s\n' "$o_emi" | grep -q 'al-smith 4-way + EMI diff: 50/50 seeds PASS'; then
    ok "62. Wave 62 gate (9 HIR/graph/SemC11/C11/coverage suites 30/30, 100.0% compiler coverage --max-untested 0, 50/50 al-smith 4-way + EMI zero -fwrapv) passes"
else
    fail "62. Wave 62 gate failed: c11=$o_c11 hir=$o_hir ug=$o_ug dl=$o_dl ez=$o_ez lw=$o_lw ca=$o_ca cr=$o_cr sc=$o_sc cv=$o_cv emi=$o_emi"
fi
}

run_test_63() {
    local TMP="$BASE_TMP/t_63"
    local RES_FILE="$BASE_TMP/res_63.txt"
    mkdir -p "$TMP"
# 63. Wave 63 Permanent Gate: full canonical Source->AST->HIR->SemIR v2->4 thin backends (HirToSemIr + HirDerive,
#     SemTpdeEmit, SemToLlvm, SemC11Emit, SemIrEval), TV-certified AegraphOpt (14/14 RUP+BV + CT firewall),
#     unified SemOwnCheck + CallGraph SCC effects, SemIR fuzzgen oracle, and live 1,000-seed ASan+UBSan parser/HIR fuzzer!
local o_h2s="" o_tpde="" o_llvm="" o_aeg="" o_ver="" o_pf="" o_sf="" o_fuzz=""
if o_h2s="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota47_hir_to_semir.al 2>&1)" \
    && printf '%s\n' "$o_h2s" | grep -q '^al test: 3/3$' \
    && o_tpde="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota47_semir_to_tpde.al 2>&1)" \
    && printf '%s\n' "$o_tpde" | grep -q '^al test: 1/1$' \
    && o_llvm="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota47_semir_to_llvm.al 2>&1)" \
    && printf '%s\n' "$o_llvm" | grep -q '^al test: 1/1$' \
    && o_aeg="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota47_aegraph_opt_tv.al 2>&1)" \
    && printf '%s\n' "$o_aeg" | grep -q '^al test: 4/4$' \
    && o_ver="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota47_semir_verify_unified.al 2>&1)" \
    && printf '%s\n' "$o_ver" | grep -q '^al test: 3/3$' \
    && o_pf="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_parser_hir_fuzz.al 2>&1)" \
    && printf '%s\n' "$o_pf" | grep -q '^al test: 3/3$' \
    && o_sf="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota47_semir_fuzzgen.al 2>&1)" \
    && printf '%s\n' "$o_sf" | grep -q '^al test: 2/2$' \
    && o_fuzz="$(cd "$ROOT" && AL_BIN="$AL_BIN" bash "$ROOT/scripts/test_parser_hir_fuzz.sh" --seeds 1000 2>&1)" \
    && printf '%s\n' "$o_fuzz" | grep -q 'al_parse_fuzz: 1000/1000 PASS' \
    && printf '%s\n' "$o_fuzz" | grep -q 'PASS: parser/HIR fuzz gate (1000/1000 seeds'; then
    ok "63. Wave 63 gate (7 HIR->SemIR v2/4-backend/AegraphOpt/unified-verify/fuzzgen suites 17/17 + live 1000/1000 ASan+UBSan parser/HIR fuzz gate) passes"
else
    fail "63. Wave 63 gate failed: h2s=$o_h2s tpde=$o_tpde llvm=$o_llvm aeg=$o_aeg ver=$o_ver pf=$o_pf sf=$o_sf fuzz=$o_fuzz"
fi
}

run_test_64() {
    local TMP="$BASE_TMP/t_64"
    local RES_FILE="$BASE_TMP/res_64.txt"
    mkdir -p "$TMP"
# 64. Wave 64–65 Permanent Gate: --timeout/ternary-span fixes, Batch-C HIR + `al inspect expand --hir`,
#     18/18 TV AegraphOpt + 4-way/8-way SemIR parity + ARM64 Mach-O SemTpdeEmit, Alive2 SMT TV fortress,
#     Keystone 2.0 Darwin Prereqs (Dir root-safe cleanup & getattrlistbulk, PeerAuth/libxpc/SMAppService,
#     StatusBarItem/[bundle.macos]/--sign/DarwinSysInfo/plist), live 100-seed SemIR fuzzgen & certified TV!
local o_w64="" o_bc="" o_4w="" o_tv="" o_dir="" o_xpc="" o_ui="" o_sfz="" o_ctv="" o_hir=""
if o_w64="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_w64_timeout_and_ternary_span_fixes.al 2>&1)" \
    && printf '%s\n' "$o_w64" | grep -q '^al test: 4/4$' \
    && o_bc="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota47_hir_batch_c_and_expand.al 2>&1)" \
    && printf '%s\n' "$o_bc" | grep -q '^al test: 2/2$' \
    && o_4w="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota47_4way_semir_parity.al 2>&1)" \
    && printf '%s\n' "$o_4w" | grep -q '^al test: 2/2$' \
    && o_tv="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota47_tv_smt_refinement.al 2>&1)" \
    && printf '%s\n' "$o_tv" | grep -q '^al test: 4/4$' \
    && o_dir="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_keystone_dir_bulk_scan.al 2>&1)" \
    && printf '%s\n' "$o_dir" | grep -q '^al test: 3/3$' \
    && o_xpc="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_darwin_peer_auth_xpc_sm.al 2>&1)" \
    && printf '%s\n' "$o_xpc" | grep -q '^al test: 5/5$' \
    && o_ui="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_keystone_ui_bundle_sysinfo_plist.al 2>&1)" \
    && printf '%s\n' "$o_ui" | grep -q '^al test: 3/3$' \
    && o_sfz="$(cd "$ROOT" && AL_BIN="$AL_BIN" bash "$ROOT/scripts/test_semir_fuzzgen.sh" --seeds 100 2>&1)" \
    && printf '%s\n' "$o_sfz" | grep -q 'scripts/test_semir_fuzzgen.sh: 100/100 seeds 4-way + AegraphOpt PASS' \
    && o_ctv="$(cd "$ROOT" && bash "$ROOT/scripts/test_certified_tv.sh" "$AL_BIN" --strict 2>&1)" \
    && printf '%s\n' "$o_ctv" | grep -q 'Summary: 6 mandatory passed, 0 mandatory failed | Cert CLI gates: 4 GREEN-DONE / 0 RED-TODO' \
    && o_hir="$(cd "$ROOT" && "$AL_BIN" inspect expand --hir compiler/tests/t_bsota47_hir_batch_c_and_expand.al 2>&1)" \
    && printf '%s\n' "$o_hir" | grep -q '%1 = '; then
    ok "64. Wave 64-65 gate (7 HIR/SemIR/TV/Keystone-Darwin suites 23/23, 100/100 SemIR fuzzgen, 6/6+4/4 certified TV, live inspect expand --hir) passes"
else
    fail "64. Wave 64-65 gate failed: w64=$o_w64 bc=$o_bc 4w=$o_4w tv=$o_tv dir=$o_dir xpc=$o_xpc ui=$o_ui sfz=$o_sfz ctv=$o_ctv hir=$o_hir"
fi
}

run_test_65() {
    local TMP="$BASE_TMP/t_65"
    local RES_FILE="$BASE_TMP/res_65.txt"
    mkdir -p "$TMP"
# 65. Wave 66 Permanent Gate: BSOTA-48A/B/C all 41 security/sandbox/verifier/sugar/AegraphOpt/SemTpde/WASM/HIR
#     hardening fixes, BSOTA-49 full modular Apple Plist (XML + bplist00 + OpenStep + /usr/bin/plutil parity),
#     and live `al ci plan --format ci-plan-v1` Wave 61-65 gate parity check!
local o_48a="" o_48bv="" o_48bs="" o_48ca="" o_48cw="" o_48ch="" o_49="" o_cip=""
if o_48a="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota48a_fixes.al 2>&1)" \
    && printf '%s\n' "$o_48a" | grep -q '^al test: 3/3$' \
    && o_48bv="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota48b_verifier_fixes.al 2>&1)" \
    && printf '%s\n' "$o_48bv" | grep -q '^al test: 4/4$' \
    && o_48bs="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota48b_sugar_codegen_fixes.al 2>&1)" \
    && printf '%s\n' "$o_48bs" | grep -q '^al test: 5/5$' \
    && o_48ca="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota48c_aegraph_fixes.al 2>&1)" \
    && printf '%s\n' "$o_48ca" | grep -q '^al test: 4/4$' \
    && o_48cw="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota48c_tpde_wasm_fixes.al 2>&1)" \
    && printf '%s\n' "$o_48cw" | grep -q '^al test: 3/3$' \
    && o_48ch="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota48c_hir_fixes.al 2>&1)" \
    && printf '%s\n' "$o_48ch" | grep -q '^al test: 4/4$' \
    && o_49="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota49_plist_full.al 2>&1)" \
    && printf '%s\n' "$o_49" | grep -q '^al test: 4/4$' \
    && o_cip="$(cd "$ROOT" && "$AL_BIN" ci plan --format ci-plan-v1 2>&1)" \
    && printf '%s\n' "$o_cip" | python3 -c 'import json,sys; d=json.load(sys.stdin); s=json.dumps(d); assert d.get("schema")=="ci-plan/v1" and all(g in s for g in ["check_compiler_test_coverage.py --check-p0 --max-untested 0","test_wasm_diff_parity.sh","test_al_smith_diff.sh --seeds 100 --emi","test_parser_hir_fuzz.sh --seeds 1000","test_semir_fuzzgen.sh --seeds 100","build_wasm.sh --check-fresh"])'; then
    ok "65. Wave 66 gate (7 BSOTA-48/49 security/verifier/codegen/Aegraph/TPDE/HIR/Plist suites 27/27 + live ci-plan/v1 Wave 61-65 parity) passes"
else
    fail "65. Wave 66 gate failed: 48a=$o_48a 48bv=$o_48bv 48bs=$o_48bs 48ca=$o_48ca 48cw=$o_48cw 48ch=$o_48ch 49=$o_49 cip=$o_cip"
fi
}

run_test_66() {
    local TMP="$BASE_TMP/t_66"
    local RES_FILE="$BASE_TMP/res_66.txt"
    mkdir -p "$TMP"
# 66. Wave 67 Permanent Gate (`t989`): AAPCS64 HFA value-struct C11 ABI & `al ffi bindgen --c-header` `typedef struct`
#     (`t_ffi_hfa_and_typedef_bindgen` 3/3), 42/42 BSOTA-48 closure (`t_pqc_real_cert_ct` 4/4 + live `-O3 --cert-ct`
#     on BOTH ARM64 and x86-64 across all 6 PQC CT entrypoints incl. `AEGIS256.sealBlock32Reg`/`openBlock32Reg`),
#     and `NativeWindow.setVisible` formal verification (`al verify --auto std/ui/window/window.al`)!
local o_hfa="" o_pqc="" o_arm="" o_x64="" o_win=""
if o_hfa="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_ffi_hfa_and_typedef_bindgen.al 2>&1)" \
    && printf '%s\n' "$o_hfa" | grep -q '^al test: 3/3$' \
    && o_pqc="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_pqc_real_cert_ct.al 2>&1)" \
    && printf '%s\n' "$o_pqc" | grep -q '^al test: 4/4$' \
    && o_arm="$(cd "$ROOT" && "$AL_BIN" build --emit=obj -O3 --auto --cert-ct compiler/tests/t_pqc_real_cert_ct.al -o "$TMP/ct_arm64.o" 2>&1)" \
    && printf '%s\n' "$o_arm" | grep -q 'CERTIFIED' \
    && printf '%s\n' "$o_arm" | grep -q '0 violations' \
    && o_x64="$(cd "$ROOT" && "$AL_BIN" build --emit=obj -O3 --auto --target x86_64 --cert-ct compiler/tests/t_pqc_real_cert_ct.al -o "$TMP/ct_x86_64.o" 2>&1)" \
    && printf '%s\n' "$o_x64" | grep -q 'CERTIFIED' \
    && printf '%s\n' "$o_x64" | grep -q '0 violations' \
    && o_win="$(cd "$ROOT" && "$AL_BIN" verify --auto std/ui/window/window.al 2>&1)" \
    && printf '%s\n' "$o_win" | grep -q '0 errors'; then
    ok "66. Wave 67 gate (AAPCS64 HFA + bindgen typedef struct 3/3, 6/6 PQC CT entrypoints CERTIFIED on ARM64+x86_64 4/4, NativeWindow.setVisible verified) passes"
else
    fail "66. Wave 67 gate failed: hfa=$o_hfa pqc=$o_pqc arm=$o_arm x64=$o_x64 win=$o_win"
fi
}

run_test_67() {
    local TMP="$BASE_TMP/t_67"
    local RES_FILE="$BASE_TMP/res_67.txt"
    mkdir -p "$TMP"
# 67. Wave 68 Permanent Gate (`t995`): BSOTA-52A/B/C chromeless Apple Liquid Glass/Material windows &
#     "Being Shared Content" capsule TitlebarProbe, native Metal Retina R8 SF Symbols, 9.92x faster 120 Hz
#     TrueType shaping & AABB culling, pure-al std/ui/a11y/ (VoiceOver + WAI-ARIA APG + 8-rule auditor),
#     6-mode WCAG+APCA UITheme + 1px specular glass rim + CraftKit, and P0 f32 struct-field assign fix (19/19)!
local o_fp="" o_sf="" o_cm="" o_a11y="" o_th="" o_f32=""
if o_fp="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota52_120hz_font_perf.al 2>&1)" \
    && printf '%s\n' "$o_fp" | grep -q '^al test: 4/4$' \
    && o_sf="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota52_sf_symbols_metal.al 2>&1)" \
    && printf '%s\n' "$o_sf" | grep -q '^al test: 2/2$' \
    && o_cm="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota52_chromeless_materials_capsule.al 2>&1)" \
    && printf '%s\n' "$o_cm" | grep -q '^al test: 3/3$' \
    && o_a11y="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota52_a11y_fortress.al 2>&1)" \
    && printf '%s\n' "$o_a11y" | grep -q '^al test: 4/4$' \
    && o_th="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota52_theme_wcag_apca.al 2>&1)" \
    && printf '%s\n' "$o_th" | grep -q '^al test: 3/3$' \
    && o_f32="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_struct_f32_field_assign.al 2>&1)" \
    && printf '%s\n' "$o_f32" | grep -q '^al test: 3/3$'; then
    ok "67. Wave 68 gate (6 BSOTA-52 UI/Metal/Glass/SF-Symbols/A11y/Theme + P0 f32 struct-field suites 19/19) passes"
else
    fail "67. Wave 68 gate failed: fp=$o_fp sf=$o_sf cm=$o_cm a11y=$o_a11y th=$o_th f32=$o_f32"
fi
}

run_test_68() {
    local TMP="$BASE_TMP/t_68"
    local RES_FILE="$BASE_TMP/res_68.txt"
    mkdir -p "$TMP"
# 68. Wave 69 Permanent Gate (`t1000`): BSOTA-53 automatic AutoScroll (`ScrollStateTable`) & 2-pass live-resize
#     ResponsiveGrid (2/2), `@UIBuilder` + `UIContext` + dual-slot SF Pro/SF Mono + chromeless `WindowGroup` DSL (3/3),
#     `t_bsota53_glass_showcase` (2/2), and live build + run of `examples/ui_glass_showcase.al --headless-smoke`!
local o_as="" o_ub="" o_gs="" o_bld="" o_smk=""
if o_as="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota53_autoscroll_responsive_grid.al 2>&1)" \
    && printf '%s\n' "$o_as" | grep -q '^al test: 2/2$' \
    && o_ub="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota53_declarative_uibuilder.al 2>&1)" \
    && printf '%s\n' "$o_ub" | grep -q '^al test: 3/3$' \
    && o_gs="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota53_glass_showcase.al 2>&1)" \
    && printf '%s\n' "$o_gs" | grep -q '^al test: 2/2$' \
    && o_bld="$(cd "$ROOT" && "$AL_BIN" build --auto examples/ui_glass_showcase.al -o "$TMP/ui_glass_showcase" 2>&1)" \
    && o_smk="$("$TMP/ui_glass_showcase" --headless-smoke 2>&1)" \
    && printf '%s\n' "$o_smk" | grep -qF 'PASS 6/6 modes (a11y=0 violations'; then
    ok "68. Wave 69 gate (3 BSOTA-53 AutoScroll/ResponsiveGrid/@UIBuilder/GlassShowcase suites 7/7 + live ui_glass_showcase --headless-smoke PASS 6/6 modes a11y=0) passes"
else
    fail "68. Wave 69 gate failed: as=$o_as ub=$o_ub gs=$o_gs bld=$o_bld smk=$o_smk"
fi
}

run_test_69() {
    local TMP="$BASE_TMP/t_69"
    local RES_FILE="$BASE_TMP/res_69.txt"
    mkdir -p "$TMP"
# 69. Wave 70 Permanent Gate (`t1003`): Cross-file `@resultBuilder` (`@UIBuilder` 2/2), multicolor/hierarchical
#     RGBA8 SF Symbols (2/2), BSOTA-50 unified `std/encoding/{view,pointer,query,span_patch}` (4/4), TrueType
#     `F2Dot14` 2x2 composite glyph matrices & `FontDraw.drawBytesWrapped` (1/1 + 1/1), plus live Linux x86_64
#     `-O0` LLVM check asserting 0 `objc_.*AssociatedObject` calls in `std/ui/a11y/mod.al`!
local o_rb="" o_mc="" o_eq="" o_fo="" o_fd="" o_ll=""
if o_rb="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_cross_file_result_builder.al 2>&1)" \
    && printf '%s\n' "$o_rb" | grep -q '^al test: 2/2$' \
    && o_mc="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota52_sf_symbols_multicolor.al 2>&1)" \
    && printf '%s\n' "$o_mc" | grep -q '^al test: 2/2$' \
    && o_eq="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota50_unified_encoding_query.al 2>&1)" \
    && printf '%s\n' "$o_eq" | grep -q '^al test: 4/4$' \
    && o_fo="$(cd "$ROOT" && "$AL_BIN" test --auto std/graphics/font/font_outline.al 2>&1)" \
    && printf '%s\n' "$o_fo" | grep -q '^al test: 1/1$' \
    && o_fd="$(cd "$ROOT" && "$AL_BIN" test --auto std/graphics/font/font_draw.al 2>&1)" \
    && printf '%s\n' "$o_fd" | grep -q '^al test: 1/1$' \
    && o_ll="$(cd "$ROOT" && "$AL_BIN" build --emit=llvm -O0 --auto --target x86_64 std/ui/a11y/mod.al -o "$TMP/a11y_x64.ll" 2>&1)" \
    && ! grep -qE 'call .*@objc_.*AssociatedObject' "$TMP/a11y_x64.ll"; then
    ok "69. Wave 70 gate (cross-file @resultBuilder 2/2, multicolor SF Symbols 2/2, BSOTA-50 encoding query 4/4, TrueType composite/wrap 2/2, 0 x86_64 -O0 objc AssociatedObject calls) passes"
else
    fail "69. Wave 70 gate failed: rb=$o_rb mc=$o_mc eq=$o_eq fo=$o_fo fd=$o_fd ll=$o_ll"
fi
}

run_test_70() {
    local TMP="$BASE_TMP/t_70"
    local RES_FILE="$BASE_TMP/res_70.txt"
    mkdir -p "$TMP"
# 70. Wave 71-72 Permanent Gate (`t1007`): Same- & cross-module `String?`/`Struct?` `guard/if let` + `Str == Str`
#     UTF-8 equality + direct `return "\(...)" -> String` + cross-type text `==` (5/5), block-comment attribute
#     bypass rejection (`168_legacy_derive_after_block_comment.al`), and early `return` in `test` blocks (`v0.71.2`)!
cat > "$TMP/early_ret_ok.al" <<'EOF'
proven mod early_ret_ok
test "early return before expect passes cleanly" {
    if true { return }
    expect(false)
}
test "early return after passing expect passes cleanly" {
    expect(1 + 1 == 2)
    return
}
EOF
cat > "$TMP/early_ret_fail.al" <<'EOF'
proven mod early_ret_fail
test "failed expect before early return still fails" {
    expect(1 == 2)
    return
}
EOF
local o_w71="" o_er=""
if o_w71="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_w71_string_optional_equality_ergonomics.al 2>&1)" \
    && printf '%s\n' "$o_w71" | grep -q '^al test: 5/5$' \
    && ! (cd "$ROOT" && "$AL_BIN" verify --auto fixtures/verify/reject/168_legacy_derive_after_block_comment.al >/dev/null 2>&1) \
    && o_er="$(cd "$ROOT" && "$AL_BIN" test "$TMP/early_ret_ok.al" 2>&1)" \
    && printf '%s\n' "$o_er" | grep -q '^al test: 2/2$' \
    && ! (cd "$ROOT" && "$AL_BIN" test "$TMP/early_ret_fail.al" >/dev/null 2>&1); then
    ok "70. Wave 71-72 gate (String?/Struct? cross-module guard/if let + Str/String/Span == + return interp 5/5, 168_legacy_derive rejected, early-return test pass/fail) passes"
else
    fail "70. Wave 71-72 gate failed: w71=$o_w71 er=$o_er"
fi
}

run_test_71() {
    local TMP="$BASE_TMP/t_71"
    local RES_FILE="$BASE_TMP/res_71.txt"
    mkdir -p "$TMP"
# 71. Wave 73 Permanent Gate (`t1016`): Zero-vtable generic `<V: Protocol>` instance method monomorphization
#     (`t_generic_instance_protocol_dispatch` 2/2 + live `al build --emit=obj -O2 --cert-ct --auto` CERTIFIED 0 violations),
#     native `1..64`-word `Array<Struct>` (`t_array_multiword_struct` 4/4 `--check-leaks` & `llvm_array_mw` 1/1)!
cat > "$TMP/gen_ct_probe.al" <<'EOF'
proven mod gen_ct_probe
use al.std.crypto.constant_time
pub protocol CtView {
    fun at(_ i: u32) -> u64 spec { effects constant_time, no_alloc, no_recursion }
}
pub struct PairV: CtView {
    pub var a: u64
    pub var b: u64
    pub fun at(_ i: u32) -> u64 spec { effects constant_time, no_alloc, no_recursion } {
        ConstantTime.selectU64((i & 1) == 0, self.a, self.b)
    }
}
fun ctPick<V: CtView>(_ v: V, _ i: u32) -> u64 spec { effects constant_time, no_alloc, no_recursion } {
    ConstantTime.specBarrier()
    v.at(i)
}
@export("C")
pub fun ctGenericPick(_ a: u64, _ b: u64, _ i: u32) -> u64 spec { effects constant_time, no_alloc, no_recursion } {
    ConstantTime.specBarrier()
    ctPick(PairV(a: a, b: b), i)
}
EOF
local o_gp="" o_ct="" o_arr="" o_mw=""
if o_gp="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_generic_instance_protocol_dispatch.al 2>&1)" \
    && printf '%s\n' "$o_gp" | grep -q '^al test: 2/2$' \
    && o_ct="$(cd "$ROOT" && "$AL_BIN" build --emit=obj -O2 --cert-ct --auto "$TMP/gen_ct_probe.al" -o "$TMP/gen_ct_probe.o" 2>&1)" \
    && printf '%s\n' "$o_ct" | grep -q 'CERTIFIED' \
    && printf '%s\n' "$o_ct" | grep -q '0 violations' \
    && o_arr="$(cd "$ROOT" && "$AL_BIN" test --auto --check-leaks compiler/tests/t_array_multiword_struct.al 2>&1)" \
    && printf '%s\n' "$o_arr" | grep -q '^al test: 4/4$' \
    && o_mw="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/emit/llvm_array_mw.al 2>&1)" \
    && printf '%s\n' "$o_mw" | grep -q '^al test: 1/1$'; then
    ok "71. Wave 73 gate (generic <V: Protocol> instance dispatch 2/2 + --cert-ct CERTIFIED 0 violations, multi-word Array<Struct> 4/4 0 leaks + llvm_array_mw 1/1) passes"
else
    fail "71. Wave 73 gate failed: gp=$o_gp ct=$o_ct arr=$o_arr mw=$o_mw"
fi
}

run_test_72() {
    local TMP="$BASE_TMP/t_72"
    local RES_FILE="$BASE_TMP/res_72.txt"
    mkdir -p "$TMP"
# 72. Wave 74 Permanent Gate (`t1022`): BSOTA-54 `@discardableResult` & bare `_ = expr` (3/3), direct no-`.iter()`
#     functional pipelines & SSO-safe `String.lines()`/`split(byte:)` (4/4 ORC JIT + `--sanitize=all --check-leaks`),
#     universal multi-line capture fusion & `Optional`/`Result`/`bool.then` combinators (4/4), and BSOTA-55 C1+C2
#     multi-`some P` & generic struct field protocol dispatch (2/2 + live `-O2 --cert-ct` CERTIFIED 0 violations)!
cat > "$TMP/bsota55_ct_probe.al" <<'EOF'
proven mod bsota55_ct_probe
use al.std.crypto.constant_time
pub protocol CtSrc {
    fun readWord(_ sel: u64) -> u64 spec { effects constant_time, no_alloc, no_recursion }
}
pub protocol CtMix {
    fun mixWord(_ x: u64) -> u64 spec { effects constant_time, no_alloc, no_recursion }
}
pub struct SrcVal: CtSrc {
    pub var v: u64
    pub fun readWord(_ sel: u64) -> u64 spec { effects constant_time, no_alloc, no_recursion } {
        ConstantTime.selectU64((sel & 1) == 0, self.v, ~self.v)
    }
}
pub struct XorMix: CtMix {
    pub var mask: u64
    pub fun mixWord(_ x: u64) -> u64 spec { effects constant_time, no_alloc, no_recursion } { x ^ self.mask }
}
fun combineSome(_ s: some CtSrc, _ m: some CtMix, _ sel: u64) -> u64 spec { effects constant_time, no_alloc, no_recursion } {
    ConstantTime.specBarrier()
    m.mixWord(s.readWord(sel))
}
@export("C")
pub fun ctMultiSome(_ v: u64, _ mask: u64, _ sel: u64) -> u64 spec { effects constant_time, no_alloc, no_recursion } {
    ConstantTime.specBarrier()
    combineSome(SrcVal(v: v), XorMix(mask: mask), sel)
}
EOF
local o_dr="" o_fp="" o_fps="" o_cf="" o_ms="" o_ct=""
if o_dr="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota54_discard_and_result.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_dr" \
    && o_fp="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota54_functional_pipelines_protocol.al 2>&1)" \
    && grep -q '^al test: 4/4$' <<< "$o_fp" \
    && o_fps="$(cd "$ROOT" && "$AL_BIN" test --auto --sanitize=all --check-leaks compiler/tests/t_bsota54_functional_pipelines_protocol.al 2>&1)" \
    && grep -q '^al test: 4/4$' <<< "$o_fps" \
    && o_cf="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota54_capture_fusion_and_monads.al 2>&1)" \
    && grep -q '^al test: 4/4$' <<< "$o_cf" \
    && o_ms="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota55_multi_some_and_generic_field_proto.al 2>&1)" \
    && grep -q '^al test: 2/2$' <<< "$o_ms" \
    && o_ct="$(cd "$ROOT" && "$AL_BIN" build --emit=obj -O2 --cert-ct --auto "$TMP/bsota55_ct_probe.al" -o "$TMP/bsota55_ct_probe.o" 2>&1)" \
    && grep -q 'CERTIFIED' <<< "$o_ct" \
    && grep -q '0 violations' <<< "$o_ct"; then
    ok "72. Wave 74 gate (4 BSOTA-54/55 @discardableResult/pipelines[JIT+san]/fusion+monads/multi-some+generic-field suites 13/13 + multi-some --cert-ct CERTIFIED 0 violations) passes"
else
    fail "72. Wave 74 gate failed: dr=$o_dr fp=$o_fp fps=$o_fps cf=$o_cf ms=$o_ms ct=$o_ct"
fi
}

run_test_73() {
    local TMP="$BASE_TMP/t_73"
    local RES_FILE="$BASE_TMP/res_73.txt"
    mkdir -p "$TMP"
# 73. Wave 75 Permanent Gate (`t1027`): BSOTA-55 protocol-oriented stdlib rollout — `TextOutputStream`/
#     `ByteReader`/`ByteWriter`/`LimitedReader`/`Stream.copyAll`/SE-0206 `StreamingHasher` (4/4),
#     16-protocol spine (`RandomNumberGenerator`, `CryptographicHash` SHA256/Blake2b/TurboSHAKE256/KT256,
#     canonical `Clock` 3/3), `DataPointer`/`DataQuery` 6->2 collapse on `some StructuredView` (4/4),
#     and zero-regression guard confirming obsolete `std/core/functional.al` stays retired!
local o_sh="" o_ps="" o_eq=""
if o_sh="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota55_streams_and_hasher.al 2>&1)" \
    && grep -q '^al test: 4/4$' <<< "$o_sh" \
    && o_ps="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota55_protocol_spine.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_ps" \
    && o_eq="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota50_unified_encoding_query.al 2>&1)" \
    && grep -q '^al test: 4/4$' <<< "$o_eq" \
    && [[ ! -f "$ROOT/std/core/functional.al" ]]; then
    ok "73. Wave 75 gate (BSOTA-55 Text/Byte streams+SE-0206 Hasher 4/4, RandomNumberGenerator/CryptographicHash/Clock spine 3/3, DataPointer/DataQuery 6->2 4/4, std/core/functional.al retired) passes"
else
    fail "73. Wave 75 gate failed: sh=$o_sh ps=$o_ps eq=$o_eq"
fi
}

run_test_74() {
    local TMP="$BASE_TMP/t_74"
    local RES_FILE="$BASE_TMP/res_74.txt"
    mkdir -p "$TMP"
# 74. Wave 76 Permanent Gate (`t1033`): Multi-clause `guard`/`if` + zero-alloc `switch` on `Str`/`Span<u8>`/`String`
#     (`t_w76_multiclause_guard_and_string_switch` 3/3), cross-module & nested `some P` monomorphization + multi-word
#     `LimitedReader` + `ExistentialSynth` guard (`t_bsota55_xmod_nested_some_p` 3/3), and scratch-free `Stream.copyAll`/
#     `copyLimited` (`std/io/stream.al` 2/2) & `DataPointer.resolve`/`lookup` (`std/encoding/pointer.al` 1/1)!
local o_mg="" o_xm="" o_st="" o_dp=""
if o_mg="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_w76_multiclause_guard_and_string_switch.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_mg" \
    && o_xm="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota55_xmod_nested_some_p.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_xm" \
    && o_st="$(cd "$ROOT" && "$AL_BIN" test --auto std/io/stream.al 2>&1)" \
    && grep -q '^al test: 2/2$' <<< "$o_st" \
    && o_dp="$(cd "$ROOT" && "$AL_BIN" test --auto std/encoding/pointer.al 2>&1)" \
    && grep -q '^al test: 1/1$' <<< "$o_dp"; then
    ok "74. Wave 76 gate (multi-clause guard/if + Str/Span/String switch 3/3, cross-module/nested some P 3/3, scratch-free stream 2/2 & pointer 1/1) passes"
else
    fail "74. Wave 76 gate failed: mg=$o_mg xm=$o_xm st=$o_st dp=$o_dp"
fi
}

run_test_75() {
    local TMP="$BASE_TMP/t_75"
    local RES_FILE="$BASE_TMP/res_75.txt"
    mkdir -p "$TMP"
# 75. Wave 77 Permanent Gate (`t1039`): BSOTA-57 Apple-native `.system` UITheme/StyleEnv (3/3) & unified Apple-native
#     GPU Metal controls (4/4), BSOTA-56 scratch-free JSON/TOML/SHA256/CSPRNG/File/IPv4/IPv6 stdlib (4/4),
#     `SymbolsTarget.inferBodyIter` `forRange`/`do-catch` fix (`t_target_transitive` 3/3), cross-file
#     `ExprSugarSynth.expandSourceSeeded` (`al doc --verify std/ui/dsl/app.al`), and `test_crypto_ct.sh` (17/17)!
local o_se="" o_ac="" o_sf="" o_tt="" o_dv="" o_ct=""
if o_se="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota57_apple_style_env.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_se" \
    && o_ac="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota57_apple_native_controls.al 2>&1)" \
    && grep -q '^al test: 4/4$' <<< "$o_ac" \
    && o_sf="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_scratch_free_stdlib.al 2>&1)" \
    && grep -q '^al test: 4/4$' <<< "$o_sf" \
    && o_tt="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_target_transitive.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_tt" \
    && o_dv="$(cd "$ROOT" && "$AL_BIN" doc --verify std/ui/dsl/app.al 2>&1)" \
    && grep -q '1 passed, 0 failed' <<< "$o_dv" \
    && o_ct="$(cd "$ROOT" && AL_BIN="$AL_BIN" bash scripts/test_crypto_ct.sh 2>&1)" \
    && grep -q '17 passed, 0 failed' <<< "$o_ct"; then
    ok "75. Wave 77 gate (BSOTA-57 Apple style/env 3/3 + controls 4/4, BSOTA-56 scratch-free stdlib 4/4, target_transitive 3/3, doc --verify app.al 1/1, crypto_ct 17/17) passes"
else
    fail "75. Wave 77 gate failed: se=$o_se ac=$o_ac sf=$o_sf tt=$o_tt dv=$o_dv ct=$o_ct"
fi
}

run_test_76() {
    local TMP="$BASE_TMP/t_76"
    local RES_FILE="$BASE_TMP/res_76.txt"
    mkdir -p "$TMP"
# 76. Wave 78 Permanent Gate (`t1043`): BSOTA-56 `TextOutputStream` `std/bench/` modernization (2/2), BSOTA-57
#     Apple-native `ui_glass_showcase` (2/2, `CraftKit` + `UIStyleEnv` + `a11y=0`), `kit_bridge.al` (1/1) &
#     `widgets.al` (1/1), zero-alias ratchet across `std`/`examples`/`compiler`/`docs-site/{content,Sources}`,
#     and per-file `al doc --verify` on all 5 Wave 78 modules!
local o_bt="" o_gs="" o_kb="" o_wg="" o_dv="" f_doc="" docs_ok=1
if o_bt="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_bench_text_stream.al 2>&1)" \
    && grep -q '^al test: 2/2$' <<< "$o_bt" \
    && o_gs="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota53_glass_showcase.al 2>&1)" \
    && grep -q '^al test: 2/2$' <<< "$o_gs" \
    && o_kb="$(cd "$ROOT" && "$AL_BIN" test --auto std/ui/dsl/kit_bridge.al 2>&1)" \
    && grep -q '^al test: 1/1$' <<< "$o_kb" \
    && o_wg="$(cd "$ROOT" && "$AL_BIN" test --auto std/ui/controls/widgets.al 2>&1)" \
    && grep -q '^al test: 1/1$' <<< "$o_wg" \
    && ! grep -rnE --include='*.al' --include='*.md' --include='*.swift' '\b(PrimaryButton|SecondaryButton|DestructiveButton|TabButton|SliderBar|KeyValueRow)\b' "$ROOT/std" "$ROOT/examples" "$ROOT/compiler" "$ROOT/docs-site/content" "$ROOT/docs-site/Sources" >/dev/null 2>&1; then
    for f_doc in std/ui/controls/components.al std/ui/controls/controls.al std/ui/controls/widgets.al std/ui/dsl/kit_bridge.al std/bench/report.al; do
        if ! o_dv="$(cd "$ROOT" && "$AL_BIN" doc --verify "$f_doc" 2>&1)" || ! grep -q '1 passed, 0 failed' <<< "$o_dv"; then
            docs_ok=0
            break
        fi
    done
    if [[ "$docs_ok" -eq 1 ]]; then
        ok "76. Wave 78 gate (bench TextOutputStream 2/2, GlassShowcase 2/2, kit_bridge 1/1, widgets 1/1, 0 legacy UI aliases, 5/5 doc --verify) passes"
    else
        fail "76. Wave 78 gate failed on doc --verify $f_doc: $o_dv"
    fi
else
    fail "76. Wave 78 gate failed: bt=$o_bt gs=$o_gs kb=$o_kb wg=$o_wg"
fi
}

run_test_77() {
    local TMP="$BASE_TMP/t_77"
    local RES_FILE="$BASE_TMP/res_77.txt"
    mkdir -p "$TMP"
# 77. Wave 79 Permanent Gate (`t1049`): 48 accent x theme `A11yAuditor` 0-violation guarantee & chained struct-return
#     calls (`t_w79_chained_call_and_accent_a11y` 2/2), buffer-free `Base64`/`Hex`, `SSECodec.writeEvent` & RFC 4648
#     pad-bit hardened `HTTPAuth` (`t_bsota56_encoding_http_ergonomics` 4/4), macOS 26 `28pt` `TextField` + `isSecure`
#     + `Popover` (`t_bsota57_apple_text_overlays` 3/3), modernized TOML/YAML/KDL/`ConfigCodec`
#     (`t_bsota56_config_codecs` 3/3), and `Struct? == nil / != nil` multi-word OR fix (`std/collections/iter.al` 2/2)!
local o_ca="" o_eh="" o_to="" o_cc="" o_it=""
if o_ca="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_w79_chained_call_and_accent_a11y.al 2>&1)" \
    && grep -q '^al test: 2/2$' <<< "$o_ca" \
    && o_eh="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_encoding_http_ergonomics.al 2>&1)" \
    && grep -q '^al test: 4/4$' <<< "$o_eh" \
    && o_to="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota57_apple_text_overlays.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_to" \
    && o_cc="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_config_codecs.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_cc" \
    && o_it="$(cd "$ROOT" && "$AL_BIN" test --auto std/collections/iter.al 2>&1)" \
    && grep -q '^al test: 2/2$' <<< "$o_it"; then
    ok "77. Wave 79 gate (48 accent A11y + chained calls 2/2, Base64/Hex/SSE/HTTPAuth 4/4, TextField/isSecure/Popover 3/3, config codecs 3/3, iter Struct? nil-cmp 2/2) passes"
else
    fail "77. Wave 79 gate failed: ca=$o_ca eh=$o_eh to=$o_to cc=$o_cc it=$o_it"
fi
}

run_test_78() {
    local TMP="$BASE_TMP/t_78"
    local RES_FILE="$BASE_TMP/res_78.txt"
    mkdir -p "$TMP"
# 78. Wave 80 Permanent Gate (`t1054`): BSOTA-56 buffer-free crypto `Digest32`/`Digest64` (`t_bsota56_crypto_digests`
#     2/2), BSOTA-57 `UIStyleEnv`-driven Apple controls across all 4 `ControlSize` tiers + Loom `.busy(true)` +
#     `A11yAuditor` `0` violations (`t_bsota57_style_env_controls` 4/4), BSOTA-56 modernized `ScalarCodec`/Protobuf/
#     `HTTPProxy` `TextOutputStream` (`t_bsota56_proto_proxy_ergonomics` 3/3), `scripts/test_protocol_oracles.sh` (4/4),
#     and per-file `al doc --verify` on all 5 Wave 80 modules (`hmac`, `sha512`, `blake2s`, `blake2b`, `audit`)!
local o_cd="" o_se="" o_pp="" o_po="" o_dv="" f_doc="" docs_ok=1
if o_cd="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_crypto_digests.al 2>&1)" \
    && grep -q '^al test: 2/2$' <<< "$o_cd" \
    && o_se="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota57_style_env_controls.al 2>&1)" \
    && grep -q '^al test: 4/4$' <<< "$o_se" \
    && o_pp="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_proto_proxy_ergonomics.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_pp" \
    && o_po="$(cd "$ROOT" && bash scripts/test_protocol_oracles.sh "$AL_BIN" 2>&1)" \
    && grep -q 'ALL 4 PROTOCOL & DIFFERENTIAL ORACLES PASSED' <<< "$o_po"; then
    for f_doc in std/crypto/hmac.al std/crypto/sha512.al std/crypto/blake2s.al std/crypto/blake2b.al std/ui/a11y/audit.al; do
        if ! o_dv="$(cd "$ROOT" && "$AL_BIN" doc --verify "$f_doc" 2>&1)" || ! grep -q '1 passed, 0 failed' <<< "$o_dv"; then
            docs_ok=0
            break
        fi
    done
    if [[ "$docs_ok" -eq 1 ]]; then
        ok "78. Wave 80 gate (crypto Digest32/64 2/2, UIStyleEnv controls+A11y 4/4, ScalarCodec/Protobuf/Proxy 3/3, 4/4 protocol oracles, 5/5 doc --verify) passes"
    else
        fail "78. Wave 80 gate failed on doc --verify $f_doc: $o_dv"
    fi
else
    fail "78. Wave 80 gate failed: cd=$o_cd se=$o_se pp=$o_pp po=$o_po"
fi
}

run_test_79() {
    local TMP="$BASE_TMP/t_79"
    local RES_FILE="$BASE_TMP/res_79.txt"
    mkdir -p "$TMP"
# 79. Wave 81 Permanent Gate (`t1059`): BSOTA-56 FIPS 202 SHA3-256/512 + RFC 5869 HKDF `Digest32`/`Digest64`
#     (`t_bsota56_sha3_hkdf_digests` 2/2), `ISO8601`/`Path`/`TerminalSanitizer` `TextOutputStream` & buffer-free
#     companions (`t_bsota56_time_path_term` 3/3), `@UIBuilder` `withControlSize`/`withBusy`
#     (`t_bsota53_declarative_uibuilder` 3/3), `RFC3339.parse(_:length:)` parity (`t_bsota49_plist_full` 4/4),
#     and per-file `al doc --verify` on all 6 Wave 81 modules (`keccak`, `hkdf`, `iso8601`, `path`, `terminal_sanitize`, `ui_builder`)!
local o_sh="" o_tp="" o_ub="" o_pl="" o_dv="" f_doc="" docs_ok=1
if o_sh="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_sha3_hkdf_digests.al 2>&1)" \
    && grep -q '^al test: 2/2$' <<< "$o_sh" \
    && o_tp="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_time_path_term.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_tp" \
    && o_ub="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota53_declarative_uibuilder.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_ub" \
    && o_pl="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota49_plist_full.al 2>&1)" \
    && grep -q '^al test: 4/4$' <<< "$o_pl"; then
    for f_doc in std/crypto/keccak.al std/crypto/hkdf.al std/time/iso8601.al std/io/path.al std/text/terminal_sanitize.al std/ui/dsl/ui_builder.al; do
        if ! o_dv="$(cd "$ROOT" && "$AL_BIN" doc --verify "$f_doc" 2>&1)" || ! grep -q '1 passed, 0 failed' <<< "$o_dv"; then
            docs_ok=0
            break
        fi
    done
    if [[ "$docs_ok" -eq 1 ]]; then
        ok "79. Wave 81 gate (SHA3/HKDF Digest32/64 2/2, ISO8601/Path/TerminalSanitizer 3/3, @UIBuilder withControlSize/withBusy 3/3, Plist RFC3339 parity 4/4, 6/6 doc --verify) passes"
    else
        fail "79. Wave 81 gate failed on doc --verify $f_doc: $o_dv"
    fi
else
    fail "79. Wave 81 gate failed: sh=$o_sh tp=$o_tp ub=$o_ub pl=$o_pl"
fi
}

run_test_80() {
    local TMP="$BASE_TMP/t_80"
    local RES_FILE="$BASE_TMP/res_80.txt"
    mkdir -p "$TMP"
# 80. Wave 82 Permanent Gate (`t1060`): BSOTA-56 `TextOutputStream` & buffer-free CSV/FrontMatter/XMLWriter
#     (`t_bsota56_csv_xml_frontmatter` 3/3), scratch-free HTTP Headers/HTTP1Serializer/LineDiff
#     (`t_bsota56_http_diff_ergonomics` 3/3), BSOTA-57 `WindowGroup` `.appearance`/`.controlSize`
#     (`t_bsota57_scene_style_env` 2/2), `conformance/run-all.sh` (21/21), and per-file `al doc --verify` on
#     all 7 Wave 82 modules (`csv`, `front_matter`, `xml_writer`, `headers`, `h1/serializer`, `diff`, `scene_dsl`)!
local o_cx="" o_hd="" o_ss="" o_cf="" o_dv="" f_doc="" docs_ok=1
if o_cx="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_csv_xml_frontmatter.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_cx" \
    && o_hd="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_http_diff_ergonomics.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_hd" \
    && o_ss="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota57_scene_style_env.al 2>&1)" \
    && grep -q '^al test: 2/2$' <<< "$o_ss" \
    && o_cf="$(cd "$ROOT" && AL_BIN="$AL_BIN" bash conformance/run-all.sh 2>&1)" \
    && grep -q '21 passed, 0 failed' <<< "$o_cf"; then
    for f_doc in std/encoding/csv.al std/encoding/front_matter.al std/text/markup/xml_writer.al std/http/headers.al std/http/h1/serializer.al std/text/diff.al std/ui/dsl/scene_dsl.al; do
        if ! o_dv="$(cd "$ROOT" && "$AL_BIN" doc --verify "$f_doc" 2>&1)" || ! grep -q '1 passed, 0 failed' <<< "$o_dv"; then
            docs_ok=0
            break
        fi
    done
    if [[ "$docs_ok" -eq 1 ]]; then
        ok "80. Wave 82 gate (CSV/FrontMatter/XML 3/3, HTTP/Diff 3/3, WindowGroup appearance/controlSize 2/2, conformance 21/21, 7/7 doc --verify) passes"
    else
        fail "80. Wave 82 gate failed on doc --verify $f_doc: $o_dv"
    fi
else
    fail "80. Wave 82 gate failed: cx=$o_cx hd=$o_hd ss=$o_ss cf=$o_cf"
fi
}

run_test_81() {
    local TMP="$BASE_TMP/t_81"
    local RES_FILE="$BASE_TMP/res_81.txt"
    mkdir -p "$TMP"
# 81. Wave 83 Permanent Gate (`t1069`): BSOTA-56 `TextOutputStream` & buffer-free Glob/HtmlEscape/HTMLSanitizer
#     (`t_bsota56_glob_markup_ergonomics` 3/3), SpanPatch/PlistXmlWriter/PlistOpenStepWriter
#     (`t_bsota56_plist_patch_stream` 3/3), BSOTA-57 `MenuBar.standardMacOS` (`t_bsota57_menu_command_studio` 2/2),
#     modernized scratch-free `Benchmarks/twelve-dollar/src/app/jwt.al` (1/1), AND parallel `scripts/verify_docs_std.sh`
#     on all 7 Wave 83 modules (`glob`, `escape`, `sanitize`, `span_patch`, `xml_writer`, `openstep_writer`, `menu_dsl`)!
local o_gm="" o_pp="" o_mc="" o_jw="" o_vd=""
if o_gm="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_glob_markup_ergonomics.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_gm" \
    && o_pp="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_plist_patch_stream.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_pp" \
    && o_mc="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota57_menu_command_studio.al 2>&1)" \
    && grep -q '^al test: 2/2$' <<< "$o_mc" \
    && o_jw="$(cd "$ROOT" && "$AL_BIN" test --auto Benchmarks/twelve-dollar/src/app/jwt.al 2>&1)" \
    && grep -q '^al test: 1/1$' <<< "$o_jw" \
    && o_vd="$(cd "$ROOT" && VERIFY_DOCS_JOBS=4 bash scripts/verify_docs_std.sh "$AL_BIN" std/text/glob.al std/text/markup/escape.al std/text/markup/sanitize.al std/encoding/span_patch.al std/encoding/plist/xml_writer.al std/encoding/plist/openstep_writer.al std/ui/dsl/menu_dsl.al 2>&1)" \
    && grep -qE '(7 doctest-passed, 0|6 doctest-passed, 1) static-verified \(host-excluded\), 0 failed' <<< "$o_vd"; then
    ok "81. Wave 83 gate (Glob/Markup 3/3, SpanPatch/Plist 3/3, MenuBar.standardMacOS 2/2, twelve-dollar jwt 1/1, parallel verify_docs_std 7/7) passes"
else
    fail "81. Wave 83 gate failed: gm=$o_gm pp=$o_pp mc=$o_mc jw=$o_jw vd=$o_vd"
fi
}

run_test_82() {
    local TMP="$BASE_TMP/t_82"
    local RES_FILE="$BASE_TMP/res_82.txt"
    mkdir -p "$TMP"
# 82. Wave 84 Permanent Gate (`t1074`): `-l`/`-L` linker passthrough on `al build`/`test`/`run` (`al_link_args` 1/1,
#     `t_w84_link_lib_flags` 2/2, live `al test --auto -l m` + fail-closed `-l -evil` reject), BSOTA-56 ByteScan/UTF8/
#     AsciiNum (3/3) & TurboShake/TAI64N/SipHash24 (3/3), BSOTA-57 StatusBarConfig/BackdropConfig presets (2/2),
#     and per-file `al doc --verify` on all 6 cross-platform Wave 84 stdlib modules (`scan`, `utf8`, `ascii_num`,
#     `turboshake`, `tai64n`, `siphash`)!
cat > "$TMP/link_m_test.al" <<'EOF'
mod link_m_test
extern "C" {
    fun cos(_ x: f64) -> f64
}
test "live -l m links libm cos(0.0) == 1.0" {
    let v: f64 = unsafe { cos(0.0) }
    expect(v > 0.99 && v < 1.01)
}
EOF
local o_la="" o_lf="" o_lm="" o_tx="" o_cr="" o_sb="" o_dv="" f_doc="" docs_ok=1
if o_la="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/driver/al_link_args.al 2>&1)" \
    && grep -q '^al test: 1/1$' <<< "$o_la" \
    && o_lf="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_w84_link_lib_flags.al 2>&1)" \
    && grep -q '^al test: 2/2$' <<< "$o_lf" \
    && o_lm="$(cd "$ROOT" && "$AL_BIN" test --auto -l m "$TMP/link_m_test.al" 2>&1)" \
    && grep -q '^al test: 1/1$' <<< "$o_lm" \
    && ! (cd "$ROOT" && "$AL_BIN" test --auto -l -evil "$TMP/link_m_test.al" >/dev/null 2>&1) \
    && o_tx="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_text_scan_utf8_num.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_tx" \
    && o_cr="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_turboshake_tai64n_siphash.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_cr" \
    && o_sb="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota57_statusbar_backdrop_ergonomics.al 2>&1)" \
    && grep -q '^al test: 2/2$' <<< "$o_sb"; then
    for f_doc in std/text/scan.al std/text/utf8.al std/text/ascii_num.al std/crypto/turboshake.al std/crypto/tai64n.al std/crypto/siphash.al; do
        if ! o_dv="$(cd "$ROOT" && "$AL_BIN" doc --verify "$f_doc" 2>&1)" || ! grep -q '1 passed, 0 failed' <<< "$o_dv"; then
            docs_ok=0
            break
        fi
    done
    if [[ "$docs_ok" -eq 1 ]]; then
        ok "82. Wave 84 gate (-l/-L 3/3 + live -l m & -l -evil reject, ByteScan/UTF8/AsciiNum 3/3, TurboShake/TAI64N/SipHash 3/3, StatusBar/Backdrop 2/2, 6/6 doc --verify) passes"
    else
        fail "82. Wave 84 gate failed on doc --verify $f_doc: $o_dv"
    fi
else
    fail "82. Wave 84 gate failed: la=$o_la lf=$o_lf lm=$o_lm tx=$o_tx cr=$o_cr sb=$o_sb"
fi
}

run_test_83() {
    local TMP="$BASE_TMP/t_83"
    local RES_FILE="$BASE_TMP/res_83.txt"
    mkdir -p "$TMP"
# 83. Wave 85 Permanent Gate (`t1079`): macOS `-framework <Name>` linker passthrough (`t_w84_link_lib_flags` 2/2 +
#     live `-framework CoreFoundation` on Darwin & fail-closed `-framework ../bad` reject on all platforms),
#     BSOTA-56 WebSocket/IPv4Prefix/AtomicFile (3/3) & File/Dir (2/2), BSOTA-57 ConcentricSpec/Spring/ScrollMetrics
#     (3/3), and per-file `al doc --verify` on all 6 Wave 85 modules (`websocket`, `lpm`, `atomic_file`, `file`,
#     `dir`, `concentric`)!
cat > "$TMP/fw_cf_test.al" <<'EOF'
mod fw_cf_test
extern "C" {
    fun CFAbsoluteTimeGetCurrent() -> f64
}
test "live -framework CoreFoundation calls CFAbsoluteTimeGetCurrent" {
    let t: f64 = unsafe { CFAbsoluteTimeGetCurrent() }
    expect(t > 0.0)
}
EOF
local o_lf="" o_fw="" o_na="" o_fd="" o_mc="" o_dv="" f_doc="" fw_ok=1 docs_ok=1
if [[ "$(uname -s)" == "Darwin" ]]; then
    if ! o_fw="$(cd "$ROOT" && "$AL_BIN" test --auto -framework CoreFoundation "$TMP/fw_cf_test.al" 2>&1)" \
        || ! grep -q '^al test: 1/1$' <<< "$o_fw"; then
        fw_ok=0
    fi
fi
if [[ "$fw_ok" -eq 1 ]] \
    && ! (cd "$ROOT" && "$AL_BIN" test --auto -framework ../bad "$TMP/fw_cf_test.al" >/dev/null 2>&1) \
    && o_lf="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_w84_link_lib_flags.al 2>&1)" \
    && grep -q '^al test: 2/2$' <<< "$o_lf" \
    && o_na="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_net_atomic_ergonomics.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_na" \
    && o_fd="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_file_dir_ergonomics.al 2>&1)" \
    && grep -q '^al test: 2/2$' <<< "$o_fd" \
    && o_mc="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota57_apple_motion_concentric.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_mc"; then
    for f_doc in std/net/websocket.al std/net/lpm.al std/io/atomic_file.al std/io/file.al std/io/dir.al std/ui/core/concentric.al; do
        if ! o_dv="$(cd "$ROOT" && "$AL_BIN" doc --verify "$f_doc" 2>&1)" || ! grep -q '1 passed, 0 failed' <<< "$o_dv"; then
            docs_ok=0
            break
        fi
    done
    if [[ "$docs_ok" -eq 1 ]]; then
        ok "83. Wave 85 gate (-framework 2/2 + live CF/reject, WebSocket/IPv4Prefix/AtomicFile 3/3, File/Dir 2/2, Concentric/Spring/ScrollMetrics 3/3, 6/6 doc --verify) passes"
    else
        fail "83. Wave 85 gate failed on doc --verify $f_doc: $o_dv"
    fi
else
    fail "83. Wave 85 gate failed: fw_ok=$fw_ok fw=$o_fw lf=$o_lf na=$o_na fd=$o_fd mc=$o_mc"
fi
}

run_test_84() {
    local TMP="$BASE_TMP/t_84"
    local RES_FILE="$BASE_TMP/res_84.txt"
    mkdir -p "$TMP/ok_proj/src" "$TMP/bad_proj/src"
# 84. Wave 86 Permanent Gate (`t1080`): Declarative `al.toml` `[link]` section (`t_w86_manifest_link_section` 2/2 +
#     live zero-CLI-flag `[link] libs = ["m"]` `al test --auto` & fail-closed `libs = ["-evil"]` reject), BSOTA-56
#     CLI help/diagnostics (`t_bsota56_cli_text_stream` 2/2) & Data/Plot/Markdown streaming
#     (`t_bsota56_data_plot_stream` 3/3), BSOTA-57 ProMotion `FramePacer`/Reduce-Motion transitions
#     (`t_bsota57_motion_pacer_transitions` 3/3), and per-file `al doc --verify` on all 5 Wave 86 stdlib modules!
cat > "$TMP/ok_proj/al.toml" <<'EOF'
[package]
name = "ok_proj"
version = "0.1.0"

[link]
libs = ["m"]
EOF
cat > "$TMP/ok_proj/src/main.al" <<'EOF'
mod ok_proj
extern "C" {
    fun cos(_ x: f64) -> f64
}
test "zero-CLI-flag al.toml [link] links libm" {
    let v: f64 = unsafe { cos(0.0) }
    expect(v > 0.99 && v < 1.01)
}
EOF
cat > "$TMP/bad_proj/al.toml" <<'EOF'
[package]
name = "bad_proj"
version = "0.1.0"

[link]
libs = ["-evil"]
EOF
cp "$TMP/ok_proj/src/main.al" "$TMP/bad_proj/src/main.al"
local o_ml="" o_lp="" o_cl="" o_dp="" o_mp="" o_dv="" f_doc="" docs_ok=1
if o_ml="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_w86_manifest_link_section.al 2>&1)" \
    && grep -q '^al test: 2/2$' <<< "$o_ml" \
    && o_lp="$(cd "$TMP/ok_proj" && "$AL_BIN" test --auto src/main.al 2>&1)" \
    && grep -q '^al test: 1/1$' <<< "$o_lp" \
    && ! (cd "$TMP/bad_proj" && "$AL_BIN" test --auto src/main.al >/dev/null 2>&1) \
    && o_cl="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_cli_text_stream.al 2>&1)" \
    && grep -q '^al test: 2/2$' <<< "$o_cl" \
    && o_dp="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_data_plot_stream.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_dp" \
    && o_mp="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota57_motion_pacer_transitions.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_mp"; then
    for f_doc in std/cli/args.al std/cli/command.al std/data/plot.al std/data/csv_table.al std/data/table.al; do
        if ! o_dv="$(cd "$ROOT" && "$AL_BIN" doc --verify "$f_doc" 2>&1)" || ! grep -q '1 passed, 0 failed' <<< "$o_dv"; then
            docs_ok=0
            break
        fi
    done
    if [[ "$docs_ok" -eq 1 ]]; then
        ok "84. Wave 86 gate (al.toml [link] 2/2 + live zero-flag & -evil reject, CLI 2/2, Data/Plot 3/3, FramePacer/Transitions 3/3, 5/5 doc --verify) passes"
    else
        fail "84. Wave 86 gate failed on doc --verify $f_doc: $o_dv"
    fi
else
    fail "84. Wave 86 gate failed: ml=$o_ml lp=$o_lp cl=$o_cl dp=$o_dp mp=$o_mp"
fi
}

run_test_85() {
    local TMP="$BASE_TMP/t_85"
    local RES_FILE="$BASE_TMP/res_85.txt"
    mkdir -p "$TMP/proj/a/b/c"
# 85. Wave 87 Permanent Gate (`t1089`): BSOTA-56 `TextOutputStream` SARIF/CalendarDate/Duration
#     (`t_bsota56_sarif_time_stream` 3/3) & `Decimal64`/`UInt128`/`Int128`/`Point2D`/`Size`/`Rect`
#     (`t_bsota56_math_text_stream` 3/3), BSOTA-57 `SystemA11yPrefs` & `FocusEngine` modal trap
#     (`t_bsota57_focus_sysprefs_ergonomics` 2/2), live 4-level-deep ancestor `al.toml` `[link] libs = ["m"]`
#     discovery (`proj/a/b/c/main.al`, 1/1), and per-file `al doc --verify` on all 6 cross-platform Wave 87
#     modules (`sarif`, `date`, `clock`, `decimal`, `geometry`, `focus_engine`)!
cat > "$TMP/proj/al.toml" <<'EOF'
[package]
name = "deep_proj"
version = "0.1.0"

[link]
libs = ["m"]
EOF
cat > "$TMP/proj/a/b/c/main.al" <<'EOF'
mod deep_main
extern "C" {
    fun cos(_ x: f64) -> f64
}
test "4-level ancestor al.toml [link] links libm" {
    let v: f64 = unsafe { cos(0.0) }
    expect(v > 0.99 && v < 1.01)
}
EOF
local o_st="" o_mt="" o_fs="" o_dp="" o_dv="" f_doc="" docs_ok=1
if o_st="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_sarif_time_stream.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_st" \
    && o_mt="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_math_text_stream.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_mt" \
    && o_fs="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota57_focus_sysprefs_ergonomics.al 2>&1)" \
    && grep -q '^al test: 2/2$' <<< "$o_fs" \
    && o_dp="$(cd "$TMP" && "$AL_BIN" test --auto "$TMP/proj/a/b/c/main.al" 2>&1)" \
    && grep -q '^al test: 1/1$' <<< "$o_dp"; then
    for f_doc in std/diagnostics/sarif.al std/time/date.al std/time/clock.al std/math/decimal.al std/math/geometry.al std/ui/a11y/focus_engine.al; do
        if ! o_dv="$(cd "$ROOT" && "$AL_BIN" doc --verify "$f_doc" 2>&1)" || ! grep -q '1 passed, 0 failed' <<< "$o_dv"; then
            docs_ok=0
            break
        fi
    done
    if [[ "$docs_ok" -eq 1 ]]; then
        ok "85. Wave 87 gate (SARIF/Date/Duration 3/3, Decimal/Int128/Geometry 3/3, Focus/SysPrefs 2/2, 4-level ancestor al.toml [link] 1/1, 6/6 doc --verify) passes"
    else
        fail "85. Wave 87 gate failed on doc --verify $f_doc: $o_dv"
    fi
else
    fail "85. Wave 87 gate failed: st=$o_st mt=$o_mt fs=$o_fs dp=$o_dp"
fi
}

run_test_86() {
    local TMP="$BASE_TMP/t_86"
    local RES_FILE="$BASE_TMP/res_86.txt"
    mkdir -p "$TMP/os_proj/src"
# 86. Wave 88 Permanent Gate (`t1094`): OS-scoped `al.toml` `[link.macos]`/`[link.linux]` (`t_w86_manifest_link_section`
#     2/2 + live OS-scoped `[link]` ignoring inactive `[link.<other_os>]` section 1/1), BSOTA-56 Process
#     (`t_bsota56_process_text_stream` 3/3), Testing/PBT (`t_bsota56_testing_text_stream` 3/3), Collections
#     (`t_bsota56_collections_ergonomics` 3/3), and per-file `al doc --verify` on all 8 Wave 88 stdlib modules!
local inactive_os="linux"
[[ "$(uname -s)" == "Linux" ]] && inactive_os="macos"
cat > "$TMP/os_proj/al.toml" <<EOF
[package]
name = "os_proj"
version = "0.1.0"

[link]
libs = ["m"]

[link.${inactive_os}]
libs = ["nonexistent_${inactive_os}_only"]
EOF
cat > "$TMP/os_proj/src/main.al" <<'EOF'
mod os_main
extern "C" {
    fun cos(_ x: f64) -> f64
}
test "OS-scoped [link] ignores inactive OS section" {
    let v: f64 = unsafe { cos(0.0) }
    expect(v > 0.99 && v < 1.01)
}
EOF
local o_ml="" o_os="" o_pr="" o_ts="" o_co="" o_dv="" f_doc="" docs_ok=1
if o_ml="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_w86_manifest_link_section.al 2>&1)" \
    && grep -q '^al test: 2/2$' <<< "$o_ml" \
    && o_os="$(cd "$TMP/os_proj" && "$AL_BIN" test --auto src/main.al 2>&1)" \
    && grep -q '^al test: 1/1$' <<< "$o_os" \
    && o_pr="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_process_text_stream.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_pr" \
    && o_ts="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_testing_text_stream.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_ts" \
    && o_co="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_collections_ergonomics.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_co"; then
    for f_doc in std/process/types.al std/process/command.al std/testing/expect.al std/testing/pbt.al std/testing/property.al std/collections/bitset.al std/collections/deque.al std/collections/ring.al; do
        if ! o_dv="$(cd "$ROOT" && "$AL_BIN" doc --verify "$f_doc" 2>&1)" || ! grep -q '1 passed, 0 failed' <<< "$o_dv"; then
            docs_ok=0
            break
        fi
    done
    if [[ "$docs_ok" -eq 1 ]]; then
        ok "86. Wave 88 gate ([link.macos/linux] 2/2 + live OS-scoped 1/1, Process 3/3, Testing/PBT 3/3, Collections 3/3, 8/8 doc --verify) passes"
    else
        fail "86. Wave 88 gate failed on doc --verify $f_doc: $o_dv"
    fi
else
    fail "86. Wave 88 gate failed: ml=$o_ml os=$o_os pr=$o_pr ts=$o_ts co=$o_co"
fi
}

run_test_87() {
    local TMP="$BASE_TMP/t_87"
    local RES_FILE="$BASE_TMP/res_87.txt"
    mkdir -p "$TMP/bad_doc"
# 87. Wave 89 Permanent Gate (`t1099`): `al --help` & `al doctor` `[link]` diagnostics (`al_doctor` 1/1,
#     `t_w89_doctor_help_link` 2/2, live `al --help` & `Benchmarks/twelve-dollar` `al doctor` + fail-closed invalid
#     `[link]` dir), BSOTA-56 Sandbox/Seatbelt/Units (`t_bsota56_sandbox_units_stream` 3/3), Observation/Core
#     (`t_bsota56_obs_core_stream` 3/3), Pkg Manifest/Lock/SBOM (`t_bsota56_tools_pkg_stream` 3/3), and per-file
#     `al doc --verify` on all 9 Wave 89 stdlib modules!
cat > "$TMP/bad_doc/al.toml" <<'EOF'
[package]
name = "bad_doc"
version = "0.1.0"

[link]
libs = ["-evil"]
EOF
local o_dr="" o_dh="" o_hp="" o_td="" o_bd="" o_su="" o_oc="" o_tp="" o_dv="" f_doc="" bd_ok=0 docs_ok=1
if ! o_bd="$(cd "$TMP/bad_doc" && "$AL_BIN" doctor 2>&1)"; then
    if grep -qF 'invalid [link] entry in al.toml' <<< "$o_bd"; then
        bd_ok=1
    fi
fi
if [[ "$bd_ok" -eq 1 ]] \
    && o_dr="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/driver/al_doctor.al 2>&1)" \
    && grep -q '^al test: 1/1$' <<< "$o_dr" \
    && o_dh="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_w89_doctor_help_link.al 2>&1)" \
    && grep -q '^al test: 2/2$' <<< "$o_dh" \
    && o_hp="$("$AL_BIN" --help 2>&1)" \
    && grep -qF -- '-framework' <<< "$o_hp" \
    && grep -qF '[link.macos]' <<< "$o_hp" \
    && o_td="$(cd "$ROOT/Benchmarks/twelve-dollar" && "$AL_BIN" doctor 2>&1)" \
    && grep -qF '1 flag(s) from al.toml: -l sqlite3' <<< "$o_td" \
    && o_su="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_sandbox_units_stream.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_su" \
    && o_oc="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_obs_core_stream.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_oc" \
    && o_tp="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_tools_pkg_stream.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_tp"; then
    for f_doc in std/sandbox/policy.al std/core/units.al std/core/error.al std/core/range.al std/observation/metrics.al std/observation/undo_history.al std/tools/pkg_manifest.al std/tools/pkg_lock.al std/tools/pkg_sbom.al; do
        if ! o_dv="$(cd "$ROOT" && "$AL_BIN" doc --verify "$f_doc" 2>&1)" || ! grep -q '1 passed, 0 failed' <<< "$o_dv"; then
            docs_ok=0
            break
        fi
    done
    if [[ "$docs_ok" -eq 1 ]]; then
        ok "87. Wave 89 gate (doctor/help [link] 3/3 + live ok/fail, Sandbox/Units 3/3, Obs/Core 3/3, Pkg 3/3, 9/9 doc --verify) passes"
    else
        fail "87. Wave 89 gate failed on doc --verify $f_doc: $o_dv"
    fi
else
    fail "87. Wave 89 gate failed: bd_ok=$bd_ok bd=$o_bd dr=$o_dr dh=$o_dh td=$o_td su=$o_su oc=$o_oc tp=$o_tp"
fi
}

run_test_88() {
    local TMP="$BASE_TMP/t_88"
    local RES_FILE="$BASE_TMP/res_88.txt"
    mkdir -p "$TMP"
# 88. Wave 90 Permanent Gate (`t1100`): Unannotated `let/var PayloadEnum.unitCase` tagged-union inference & POD `==`/`!=`
#     (`t_w90_payload_enum_infer` 3/3), BSOTA-56 `Result`/Metrics/Heap/BTree (`t_bsota56_core_heap_btree_stream` 4/4)
#     & Concurrency/Stats (`t_bsota56_concurrency_stats_stream` 3/3), and per-file `al doc --verify` on all 6 Wave 90
#     doc-snippet modules (`metrics`, `heap`, `btree`, `raft`, `session`, `stats`)!
local o_pe="" o_ch="" o_cs="" o_dv="" f_doc="" docs_ok=1
if o_pe="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_w90_payload_enum_infer.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_pe" \
    && o_ch="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_core_heap_btree_stream.al 2>&1)" \
    && grep -q '^al test: 4/4$' <<< "$o_ch" \
    && o_cs="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_concurrency_stats_stream.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_cs"; then
    for f_doc in std/core/metrics.al std/collections/heap.al std/collections/btree.al std/concurrency/raft.al std/concurrency/session.al std/math/stats.al; do
        if ! o_dv="$(cd "$ROOT" && "$AL_BIN" doc --verify "$f_doc" 2>&1)" || ! grep -q '1 passed, 0 failed' <<< "$o_dv"; then
            docs_ok=0
            break
        fi
    done
    if [[ "$docs_ok" -eq 1 ]]; then
        ok "88. Wave 90 gate (payload-enum infer 3/3, Core/Heap/BTree 4/4, Concurrency/Stats 3/3, 6/6 doc --verify) passes"
    else
        fail "88. Wave 90 gate failed on doc --verify $f_doc: $o_dv"
    fi
else
    fail "88. Wave 90 gate failed: pe=$o_pe ch=$o_ch cs=$o_cs"
fi
}

run_test_89() {
    local TMP="$BASE_TMP/t_89"
    local RES_FILE="$BASE_TMP/res_89.txt"
    mkdir -p "$TMP/bad_json"
# 89. Wave 91 Permanent Gate (`t1109`): Live `al doctor --json` (repo root `link_summary == "none"`,
#     `Benchmarks/twelve-dollar/` `"-l sqlite3"`, & temp invalid `[link]` dir exit 1 with valid JSON
#     `ok == False && link_ok == False`), BSOTA-56 OrderedDictionary/OrderedSet/Set (3/3), Vector/SVG
#     streaming (3/3), SplitMix64/FastRandom/SolveReport (2/2), and per-file `al doc --verify` on all 8
#     Wave 91 stdlib modules!
cat > "$TMP/bad_json/al.toml" <<'EOF'
[package]
name = "bad_json"
version = "0.1.0"

[link]
libs = ["-evil"]
EOF
local o_jr="" o_jt="" o_jb="" o_od="" o_vs="" o_rl="" o_dv="" f_doc="" jb_ok=0 docs_ok=1
if ! o_jb="$(cd "$TMP/bad_json" && "$AL_BIN" doctor --json 2>&1)"; then
    if python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["ok"] is False and d["link_ok"] is False and d["version"]' <<< "$o_jb"; then
        jb_ok=1
    fi
fi
if [[ "$jb_ok" -eq 1 ]] \
    && o_jr="$(cd "$ROOT" && "$AL_BIN" doctor --json 2>&1)" \
    && python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["ok"] is True and d["link_ok"] is True and d["link_summary"] == "none" and d["version"]' <<< "$o_jr" \
    && o_jt="$(cd "$ROOT/Benchmarks/twelve-dollar" && "$AL_BIN" doctor --json 2>&1)" \
    && python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["ok"] is True and d["link_ok"] is True and "-l sqlite3" in d["link_summary"] and d["version"]' <<< "$o_jt" \
    && o_od="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_ordered_set_dict_stream.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_od" \
    && o_vs="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_vector_svg_stream.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_vs" \
    && o_rl="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_random_linalg_stream.al 2>&1)" \
    && grep -q '^al test: 2/2$' <<< "$o_rl"; then
    for f_doc in std/collections/ordered_dictionary.al std/collections/ordered_set.al std/collections/set.al std/graphics/vector/vector_types.al std/graphics/vector/svg_shapes.al std/graphics/vector/svg.al std/math/random.al std/math/linalg_solve.al; do
        if ! o_dv="$(cd "$ROOT" && "$AL_BIN" doc --verify "$f_doc" 2>&1)" || ! grep -q '1 passed, 0 failed' <<< "$o_dv"; then
            docs_ok=0
            break
        fi
    done
    if [[ "$docs_ok" -eq 1 ]]; then
        ok "89. Wave 91 gate (doctor --json root/twelve-dollar/invalid 3/3, OrderedDict/Set 3/3, Vector/SVG 3/3, Random/LinAlg 2/2, 8/8 doc --verify) passes"
    else
        fail "89. Wave 91 gate failed on doc --verify $f_doc: $o_dv"
    fi
else
    fail "89. Wave 91 gate failed: jb_ok=$jb_ok jb=$o_jb jr=$o_jr jt=$o_jt od=$o_od vs=$o_vs rl=$o_rl"
fi
}

run_test_90() {
    local TMP="$BASE_TMP/t_90"
    local RES_FILE="$BASE_TMP/res_90.txt"
    mkdir -p "$TMP/my-demo"
# 90. Wave 92 Permanent Gate (`t1110`): Modernized `al init` scaffolding (`al_init_scaffold` 1/1,
#     `t_w92_init_scaffold` 2/2, live Day-1 gauntlet on hyphenated `al init my-demo`: format/lint/verify/
#     test/run/doctor --json), BSOTA-56 Lisp/Dictionary/Net (3/3), ML configs/samplers (3/3), Formal
#     verification types (3/3), and per-file `al doc --verify` on all 10 Wave 92 stdlib modules!
local o_is="" o_ts="" o_in="" o_fm="" o_ln="" o_vf="" o_tt="" o_rn="" o_dj="" o_ld="" o_ml="" o_fr="" o_dv="" f_doc="" docs_ok=1
if o_is="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/driver/al_init_scaffold.al 2>&1)" \
    && grep -q '^al test: 1/1$' <<< "$o_is" \
    && o_ts="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_w92_init_scaffold.al 2>&1)" \
    && grep -q '^al test: 2/2$' <<< "$o_ts" \
    && o_in="$(cd "$TMP/my-demo" && "$AL_BIN" init my-demo 2>&1)" \
    && o_fm="$(cd "$TMP/my-demo" && "$AL_BIN" format --check src/ 2>&1)" \
    && o_ln="$(cd "$TMP/my-demo" && "$AL_BIN" lint src/ 2>&1)" \
    && o_vf="$(cd "$TMP/my-demo" && "$AL_BIN" verify --auto src/main.al 2>&1)" \
    && grep -q '0 errors' <<< "$o_vf" \
    && o_tt="$(cd "$TMP/my-demo" && "$AL_BIN" test --auto src/main.al 2>&1)" \
    && grep -q '^al test: 1/1$' <<< "$o_tt" \
    && o_rn="$(cd "$TMP/my-demo" && "$AL_BIN" run --auto src/main.al 2>&1)" \
    && grep -qF 'Hello from my-demo!' <<< "$o_rn" \
    && o_dj="$(cd "$TMP/my-demo" && "$AL_BIN" doctor --json 2>&1)" \
    && python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["ok"] is True and d["link_ok"] is True' <<< "$o_dj" \
    && o_ld="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_lisp_dict_net_stream.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_ld" \
    && o_ml="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_ml_config_stream.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_ml" \
    && o_fr="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_formal_stream.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_fr"; then
    for f_doc in std/lisp/printer.al std/collections/dictionary.al std/net/tcp.al std/net/udp.al std/ml/hf_config.al std/ml/gguf_loader.al std/ml/sampling_spec.al std/formal/verdict.al std/formal/witness.al std/formal/contracts.al; do
        if ! o_dv="$(cd "$ROOT" && "$AL_BIN" doc --verify "$f_doc" 2>&1)" || ! grep -q '1 passed, 0 failed' <<< "$o_dv"; then
            docs_ok=0
            break
        fi
    done
    if [[ "$docs_ok" -eq 1 ]]; then
        ok "90. Wave 92 gate (al init my-demo Day-1 gauntlet + 3/3, Lisp/Dict/Net 3/3, ML 3/3, Formal 3/3, 10/10 doc --verify) passes"
    else
        fail "90. Wave 92 gate failed on doc --verify $f_doc: $o_dv"
    fi
else
    fail "90. Wave 92 gate failed: is=$o_is ts=$o_ts in=$o_in fm=$o_fm ln=$o_ln vf=$o_vf tt=$o_tt rn=$o_rn dj=$o_dj ld=$o_ld ml=$o_ml fr=$o_fr"
fi
}

run_test_91() {
    local TMP="$BASE_TMP/t_91"
    local RES_FILE="$BASE_TMP/res_91.txt"
    mkdir -p "$TMP/my-glass-app"
# 91. Wave 93 Permanent Gate (`t1115`): Apple-native `al init my-glass-app --ui` Day-1 gauntlet
#     (`t_w92_init_scaffold` 2/2 + live `format --check`/`lint`/`verify --auto`/`test --auto` 1/1/`doctor --json`),
#     BSOTA-56 Text Interner/LogScan/UTF8Scalar (3/3), TLS 1.3/QUIC (3/3), Graphics Render (3/3), and per-file
#     `al doc --verify` on all 9 Wave 93 stdlib modules!
local o_ts="" o_in="" o_fm="" o_ln="" o_vf="" o_tt="" o_dj="" o_tx="" o_tq="" o_gr="" o_dv="" f_doc="" docs_ok=1
if o_ts="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_w92_init_scaffold.al 2>&1)" \
    && grep -q '^al test: 2/2$' <<< "$o_ts" \
    && o_in="$(cd "$TMP/my-glass-app" && "$AL_BIN" init my-glass-app --ui 2>&1)" \
    && o_fm="$(cd "$TMP/my-glass-app" && "$AL_BIN" format --check src/ 2>&1)" \
    && o_ln="$(cd "$TMP/my-glass-app" && "$AL_BIN" lint src/ 2>&1)" \
    && o_vf="$(cd "$TMP/my-glass-app" && "$AL_BIN" verify --auto src/main.al 2>&1)" \
    && grep -q '0 errors' <<< "$o_vf" \
    && o_tt="$(cd "$TMP/my-glass-app" && "$AL_BIN" test --auto src/main.al 2>&1)" \
    && grep -q '^al test: 1/1$' <<< "$o_tt" \
    && o_dj="$(cd "$TMP/my-glass-app" && "$AL_BIN" doctor --json 2>&1)" \
    && python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["ok"] is True and d["link_ok"] is True' <<< "$o_dj" \
    && o_tx="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_text_interner_log_stream.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_tx" \
    && o_tq="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_tls_quic_stream.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_tq" \
    && o_gr="$(cd "$ROOT" && "$AL_BIN" test --auto compiler/tests/t_bsota56_graphics_render_stream.al 2>&1)" \
    && grep -q '^al test: 3/3$' <<< "$o_gr"; then
    for f_doc in std/text/interner.al std/text/log_scan.al std/text/utf8_decoder.al std/net/tls/tls13.al std/net/quic/quic.al std/net/quic/quic_stream.al std/graphics/render/oklab.al std/graphics/render/glass_style.al std/graphics/render/window_style.al; do
        if [[ "$f_doc" == "std/net/tls/tls13.al" && "$(uname -m)" != "arm64" && "$(uname -m)" != "aarch64" ]]; then
            if ! o_dv="$(cd "$ROOT" && "$AL_BIN" verify --auto "$f_doc" 2>&1)" || ! grep -q '0 errors' <<< "$o_dv"; then
                docs_ok=0
                break
            fi
        else
            if ! o_dv="$(cd "$ROOT" && "$AL_BIN" doc --verify "$f_doc" 2>&1)" || ! grep -q '1 passed, 0 failed' <<< "$o_dv"; then
                docs_ok=0
                break
            fi
        fi
    done
    if [[ "$docs_ok" -eq 1 ]]; then
        ok "91. Wave 93 gate (al init --ui Day-1 gauntlet + 2/2, Text/Log 3/3, TLS/QUIC 3/3, Graphics 3/3, 9/9 doc --verify) passes"
    else
        fail "91. Wave 93 gate failed on doc --verify $f_doc: $o_dv"
    fi
else
    fail "91. Wave 93 gate failed: ts=$o_ts in=$o_in fm=$o_fm ln=$o_ln vf=$o_vf tt=$o_tt dj=$o_dj tx=$o_tx tq=$o_tq gr=$o_gr"
fi
}

# Exact 1:1 disjoint partition of every *.al and *.md file under $ROOT/std/
# into leaf subdirectories + direct files in non-leaf subdirectories, so test #26
# verifies 100% of std/ concurrently inside the same worker pool with zero skips.
STD_DOC_HEAVY=()
STD_DOC_REST=()

collect_std_doc_targets() {
    local dir="$1"
    local subdirs=()
    local direct_files=()
    local entry=""
    for entry in "$dir"/*; do
        if [[ -d "$entry" ]]; then
            subdirs+=("$entry")
        elif [[ -f "$entry" ]]; then
            case "$entry" in
                *.al|*.md) direct_files+=("$entry") ;;
            esac
        fi
    done
    if [[ "${#subdirs[@]}" -eq 0 ]]; then
        case "$dir" in
            */std/ui/*|*/std/graphics/*|*/std/text|*/std/formal|*/std/http/*|*/std/bench|*/std/encoding/*|*/std/ml/*)
                STD_DOC_HEAVY+=("$dir") ;;
            *)
                STD_DOC_REST+=("$dir") ;;
        esac
    else
        for entry in "${direct_files[@]+"${direct_files[@]}"}"; do
            STD_DOC_REST+=("$entry")
        done
        for entry in "${subdirs[@]}"; do
            collect_std_doc_targets "$entry"
        done
    fi
}

run_std_doc_shard() {
    local idx="$1"
    local target="$2"
    local out=""
    if out="$(cd "$ROOT" && "$AL_BIN" doc --verify "$target" 2>&1)"; then
        printf "0\n" > "$BASE_TMP/std_doc_${idx}.rc"
    else
        printf "1\n" > "$BASE_TMP/std_doc_${idx}.rc"
        printf "%s: %s\n" "$target" "$out" > "$BASE_TMP/std_doc_${idx}.err"
    fi
}

collect_std_doc_targets "$ROOT/std"
PIDS=()

reap_finished() {
    local still=()
    local p=""
    for p in "${PIDS[@]+"${PIDS[@]}"}"; do
        if kill -0 "$p" 2>/dev/null; then
            still+=("$p")
        else
            wait "$p" 2>/dev/null || true
        fi
    done
    PIDS=("${still[@]+"${still[@]}"}")
}

wait_for_slot() {
    while [[ "${#PIDS[@]}" -ge "$AL_DEVTOOLS_JOBS" ]]; do
        reap_finished
        if [[ "${#PIDS[@]}" -ge "$AL_DEVTOOLS_JOBS" ]]; then
            sleep 0.03
        fi
    done
}

# Dispatch heaviest std/ doc shards FIRST (std/ui/dsl=6.7s starts at t=0), then heaviest tests,
# then remaining std/ shards & light tests (LPT schedule for minimal tail latency).
shard_idx=0
for target in "${STD_DOC_HEAVY[@]+"${STD_DOC_HEAVY[@]}"}"; do
    shard_idx=$((shard_idx + 1))
    wait_for_slot
    (run_std_doc_shard "$shard_idx" "$target") &
    PIDS+=("$!")
done

SCHEDULE=(75 76 77 78 79 80 81 82 83 84 85 86 87 88 89 90 91 65 66 67 68 69 70 71 72 73 74 36 19 27 24 31 32 33 34 35 37 38 39 40 41 42 43 44 45 46 47 48 49 50 51 52 53 54 55 56 57 58 59 60 61 62 63 64 28 29 30 22 23 15 16 14 13 12 11 18 17 20 21 25 26 8 9 10 7 5 4 3 2 1 6)
for tid in "${SCHEDULE[@]}"; do
    wait_for_slot
    ("run_test_${tid}") &
    PIDS+=("$!")
done

for target in "${STD_DOC_REST[@]+"${STD_DOC_REST[@]}"}"; do
    shard_idx=$((shard_idx + 1))
    wait_for_slot
    (run_std_doc_shard "$shard_idx" "$target") &
    PIDS+=("$!")
done

for p in "${PIDS[@]+"${PIDS[@]}"}"; do
    wait "$p" 2>/dev/null || true
done

# Combine test #26 local result + 100% std/ doc-verify shard results into canonical res_26.txt
std_doc_fail=""
if [[ "$shard_idx" -eq 0 ]]; then
    std_doc_fail="no std/ doc targets discovered"
else
    for sidx in $(seq 1 "$shard_idx"); do
        rcf="$BASE_TMP/std_doc_${sidx}.rc"
        if [[ ! -f "$rcf" ]] || [[ "$(cat "$rcf")" != "0" ]]; then
            if [[ -f "$BASE_TMP/std_doc_${sidx}.err" ]]; then
                std_doc_fail="$(grep -E 'FAIL|error|al doc --verify:' "$BASE_TMP/std_doc_${sidx}.err" | tail -n 3 | tr '\n' ' ')"
                [[ -z "$std_doc_fail" ]] && std_doc_fail="$(tail -n 3 "$BASE_TMP/std_doc_${sidx}.err" | tr '\n' ' ')"
            else
                std_doc_fail="std/ doc shard $sidx exited unexpectedly"
            fi
            break
        fi
    done
fi
if [[ -n "$std_doc_fail" ]]; then
    printf "FAIL\n  [FAIL] 26. std/ doc --verify failed: %s\n" "$std_doc_fail" > "$BASE_TMP/res_26.txt"
elif [[ -f "$BASE_TMP/res_26_local.txt" ]]; then
    mv "$BASE_TMP/res_26_local.txt" "$BASE_TMP/res_26.txt"
fi

PASS=0
FAIL=0
for tid in $(seq 1 91); do
    rf="$BASE_TMP/res_${tid}.txt"
    if [[ ! -f "$rf" ]]; then
        printf "  [FAIL] %d. worker exited unexpectedly without writing result\n" "$tid"
        FAIL=$((FAIL + 1))
        continue
    fi
    status="$(head -n 1 "$rf")"
    tail -n +2 "$rf"
    if [[ "$status" == "PASS" ]]; then
        PASS=$((PASS + 1))
    else
        FAIL=$((FAIL + 1))
    fi
done

echo ""
echo "DevTools & CT E2E summary: $PASS passed, $FAIL failed"
[[ "$FAIL" -eq 0 && "$PASS" -eq 91 ]]
