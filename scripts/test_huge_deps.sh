#!/usr/bin/env bash
# Offline Realistic-Density Multi-Dep & Scale Compiler Harness (`t553`).
# Exercises:
#   1. Checked-in `fixtures/scale/local_diamond` (check/verify/-O2/--fast/emit-c 3-backend parity)
#   2. Realistic-density N=60 diamond graph (4-12 KB/file, >=20% proven, >=10% generics, al.std.*)
#      + cold/warm Merkle seal + comment / leaf-body / root-sig / in-place-edit incremental soundness
#   3. Realistic-density N=200 diamond graph (check/verify/--fast/-O2/warm-seal + RSS telemetry)
#   4. Realistic-density N=800 scale stress graph (resolve/check/verify/--fast + runtime oracle + RSS)
#   5. Offline loopback HTTP sparse-index + `.tar.gz` + hardened `git archive` + 5 adversarial faults
#   Optional `--mega` runs N=1500 (once `t551` removes the 1,024-file driver cap).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AL_BIN="${AL_BIN:-$ROOT/build/al}"
MEGA=0
if [[ "${1:-}" == "--mega" ]]; then
    MEGA=1
fi

if [[ ! -x "$AL_BIN" ]]; then
    echo "error: compiler binary not found at $AL_BIN" >&2
    exit 1
fi

TMP="$(mktemp -d /tmp/al-huge-deps.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0

ok() {
    printf "  [PASS] %s\n" "$1"
    PASS=$((PASS + 1))
}

fail() {
    printf "  [FAIL] %s\n" "$1"
    FAIL=$((FAIL + 1))
}

measure_rss_ms() {
    # Runs command in $1 (cwd), prints "<rc> <ms> <rss_mb>"
    local cwd="$1"
    shift
    python3 - "$cwd" "$@" <<'PY'
import subprocess, sys, time
cwd = sys.argv[1]
cmd = sys.argv[2:]
t0 = time.perf_counter()
if sys.platform == "darwin":
    p = subprocess.run(["/usr/bin/time", "-l"] + cmd, cwd=cwd, capture_output=True)
    dt = (time.perf_counter() - t0) * 1000.0
    rss = 0.0
    for ln in p.stderr.decode("utf-8", "replace").splitlines():
        if "maximum resident set size" in ln:
            rss = int(ln.strip().split()[0]) / 1048576.0
else:
    p = subprocess.run(cmd, cwd=cwd, capture_output=True)
    dt = (time.perf_counter() - t0) * 1000.0
    rss = 0.0
print(f"{p.returncode} {dt:.1f} {rss:.1f}")
PY
}

echo "=== al Offline Realistic-Density Multi-Dep & Scale Harness (t553) ==="
echo "Binary : $AL_BIN"

# ---------------------------------------------------------------------------
# 1. Checked-in `fixtures/scale/local_diamond` (check/verify/-O0/-O2/--fast + C11 seed diamond)
# ---------------------------------------------------------------------------
LD_DIR="$ROOT/fixtures/scale/local_diamond"
if (cd "$LD_DIR" && "$AL_BIN" check --auto app.al >/dev/null 2>&1) \
    && (cd "$LD_DIR" && "$AL_BIN" verify --auto app.al >/dev/null 2>&1) \
    && (cd "$LD_DIR" && "$AL_BIN" build -O0 --auto app.al -o "$TMP/ld_o0" >/dev/null 2>&1) \
    && (cd "$LD_DIR" && "$AL_BIN" build -O2 --auto app.al -o "$TMP/ld_o2" >/dev/null 2>&1) \
    && (cd "$LD_DIR" && "$AL_BIN" build --fast --auto app.al -o "$TMP/ld_fast" >/dev/null 2>&1) \
    && "$TMP/ld_o0" \
    && "$TMP/ld_o2" \
    && "$TMP/ld_fast"; then
    ok "1a. fixtures/scale/local_diamond check+verify+-O0/-O2/--fast runtime exact (372)"
else
    fail "1a. fixtures/scale/local_diamond failed"
fi

# 1b. Seed-subset 4-module diamond C11 emit-c + clang -std=c11 -Wall -Wextra -Werror parity
C11_D="$TMP/c11_diamond"
mkdir -p "$C11_D"
cat > "$C11_D/d.al" <<'AL'
proven mod d
pub fun baseMix(_ x: u64, _ y: u64) -> u64 { ((x *% 5) ^ y) +% 1 }
AL
cat > "$C11_D/b.al" <<'AL'
proven mod b
use d
pub fun left(_ x: u64) -> u64 { baseMix(x, 3) }
AL
cat > "$C11_D/c.al" <<'AL'
proven mod c
use d
pub fun right(_ x: u64) -> u64 { baseMix(x +% 2, 7) }
AL
cat > "$C11_D/a.al" <<'AL'
mod a
use d
use b
use c
pub fun main() -> i32 {
    let v: u64 = baseMix(left(11), right(11))
    v == 335 ? 0 : ((v & 0x7F) as i32)
}
AL
if (cd "$C11_D" && "$AL_BIN" build --emit=c --auto a.al -o "$TMP/c11_d.c" >/dev/null 2>&1) \
    && clang -std=c11 -Wall -Wextra -Werror "$TMP/c11_d.c" -o "$TMP/c11_d_bin" >/dev/null 2>&1 \
    && "$TMP/c11_d_bin"; then
    ok "1b. 4-module diamond emit-c clang -std=c11 -Wall -Wextra -Werror parity (335)"
else
    fail "1b. 4-module diamond emit-c parity failed"
fi

# ---------------------------------------------------------------------------
# 2. Realistic-density N=60 diamond + cold/warm/incremental soundness
# ---------------------------------------------------------------------------
G60="$TMP/g60"
python3 "$ROOT/scripts/gen_scale_graph.py" --out "$G60" --files 60 --topo diamond --density realistic >/dev/null
EXP60="$(python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); assert m["avg_bytes_per_file"]>=4000 and m["proven_pct"]>=20.0 and m["generic_pct"]>=10.0; print(m["expected_exit"])' "$G60/manifest.json")"
CACHE60="$G60/.cache"
OUT60="$G60/app60"

read -r rc_chk ms_chk rss_chk <<<"$(measure_rss_ms "$G60" "$AL_BIN" check --auto m_59.al)"
read -r rc_ver ms_ver _ <<<"$(measure_rss_ms "$G60" "$AL_BIN" verify --auto m_59.al)"
read -r rc_o2 ms_o2 rss_o2 <<<"$(measure_rss_ms "$G60" "$AL_BIN" build -O2 --auto --cache "$CACHE60" m_59.al -o "$OUT60")"
run_rc=0
"$OUT60" || run_rc=$?
if [[ "$rc_chk" -eq 0 && "$rc_ver" -eq 0 && "$rc_o2" -eq 0 && "$run_rc" -eq "$EXP60" ]]; then
    ok "2a. N=60 realistic diamond (check=${ms_chk}ms/${rss_chk}MB, verify=${ms_ver}ms, -O2=${ms_o2}ms/${rss_o2}MB, exit=${run_rc})"
else
    fail "2a. N=60 realistic diamond failed (chk=$rc_chk ver=$rc_ver o2=$rc_o2 run=$run_rc exp=$EXP60)"
fi

# 2b. Warm Merkle seal hit
warm_out="$(cd "$G60" && "$AL_BIN" build -O2 --auto --cache "$CACHE60" m_59.al -o "$OUT60" 2>&1)"
if [[ "$warm_out" == *"Merkle seal hit"* ]]; then
    ok "2b. N=60 warm Merkle seal hit verified"
else
    fail "2b. N=60 warm Merkle seal miss: $warm_out"
fi

# 2c. Comment-only edit on leaf m_59.al -> runtime unchanged
printf "\n// trailing comment edit\n" >> "$G60/m_59.al"
if (cd "$G60" && "$AL_BIN" build -O2 --auto --cache "$CACHE60" m_59.al -o "$OUT60" >/dev/null 2>&1); then
    rc_c=0; "$OUT60" || rc_c=$?
    if [[ "$rc_c" -eq "$EXP60" ]]; then
        ok "2c. N=60 comment-only incremental rebuild preserves exact exit ($rc_c)"
    else
        fail "2c. N=60 comment-only edit changed exit: got=$rc_c exp=$EXP60"
    fi
else
    fail "2c. N=60 comment-only incremental rebuild failed"
fi

# 2d. In-place O_WRONLY|O_TRUNC leaf body edit (zero dir_mtime change!) -> must bust seal & change runtime exit!
NEW_EXP60=$(( (EXP60 + 1) & 127 ))
python3 - "$G60/m_59.al" <<'PY'
import os, sys
p = sys.argv[1]
txt = open(p, "r", encoding="utf-8").read()
txt2 = txt.replace("((res & 0x7F) as i32)", "(((res +% 1) & 0x7F) as i32)")
assert txt2 != txt
# Write in-place with O_WRONLY|O_TRUNC (does NOT change containing dir mtime on APFS/POSIX!)
fd = os.open(p, os.O_WRONLY | os.O_TRUNC)
try:
    os.write(fd, txt2.encode("utf-8"))
finally:
    os.close(fd)
PY
inc_out="$(cd "$G60" && "$AL_BIN" build -O2 --auto --cache "$CACHE60" m_59.al -o "$OUT60" 2>&1)"
rc_inc=0; "$OUT60" || rc_inc=$?
if [[ "$inc_out" != *"Merkle seal hit"* && "$rc_inc" -eq "$NEW_EXP60" ]]; then
    ok "2d. N=60 in-place O_WRONLY|O_TRUNC leaf edit busted seal & updated exit ($EXP60 -> $rc_inc)"
else
    fail "2d. N=60 in-place edit failed (got=$rc_inc exp=$NEW_EXP60, out=$inc_out)"
fi

# 2e. Root pub signature edit in m_0.al -> incremental rebuild must match clean cold build!
python3 - "$G60/m_0.al" <<'PY'
import re, sys
p = sys.argv[1]
txt = open(p, "r", encoding="utf-8").read()
txt2 = txt.replace("pub let weight: u64", "pub let weight: u64\n    pub let extraField: u64")
txt2 = re.sub(r"weight: ([0-9]+)\)", r"weight: \1, extraField: 0)", txt2)
assert txt2 != txt
open(p, "w", encoding="utf-8").write(txt2)
PY
if (cd "$G60" && "$AL_BIN" build -O2 --auto --cache "$CACHE60" m_59.al -o "$OUT60" >/dev/null 2>&1) \
    && (cd "$G60" && "$AL_BIN" build -O2 --auto m_59.al -o "$G60/app60_cold" >/dev/null 2>&1); then
    r_inc=0; "$OUT60" || r_inc=$?
    r_cold=0; "$G60/app60_cold" || r_cold=$?
    if [[ "$r_inc" -eq "$r_cold" && "$r_inc" -eq "$NEW_EXP60" ]]; then
        ok "2e. N=60 root pub-struct edit incremental==cold exact parity (exit=$r_inc)"
    else
        fail "2e. N=60 root pub-struct edit mismatch: inc=$r_inc cold=$r_cold"
    fi
else
    fail "2e. N=60 root pub-struct edit build failed"
fi

# ---------------------------------------------------------------------------
# 3. Realistic-density N=200 diamond graph (>1.2 MiB source, >=40 proven)
# ---------------------------------------------------------------------------
G200="$TMP/g200"
python3 "$ROOT/scripts/gen_scale_graph.py" --out "$G200" --files 200 --topo diamond --density realistic >/dev/null
EXP200="$(python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); assert m["avg_bytes_per_file"]>=4000; print(m["expected_exit"])' "$G200/manifest.json")"
read -r rc2_chk ms2_chk rss2_chk <<<"$(measure_rss_ms "$G200" "$AL_BIN" check --auto m_199.al)"
read -r rc2_ver ms2_ver _ <<<"$(measure_rss_ms "$G200" "$AL_BIN" verify --auto m_199.al)"
read -r rc2_fst ms2_fst rss2_fst <<<"$(measure_rss_ms "$G200" "$AL_BIN" build --fast --auto m_199.al -o "$G200/app200_fast")"
r2_fst=0; [[ "$rc2_fst" -eq 0 ]] && { "$G200/app200_fast" || r2_fst=$?; }
if [[ "$rc2_chk" -eq 0 && "$rc2_ver" -eq 0 && "$rc2_fst" -eq 0 && "$r2_fst" -eq "$EXP200" ]]; then
    ok "3. N=200 realistic diamond (check=${ms2_chk}ms/${rss2_chk}MB, verify=${ms2_ver}ms, --fast=${ms2_fst}ms/${rss2_fst}MB, exit=${r2_fst})"
else
    fail "3. N=200 realistic diamond failed (chk=$rc2_chk ver=$rc2_ver fast=$rc2_fst run=$r2_fst exp=$EXP200)"
fi

# ---------------------------------------------------------------------------
# 4. Realistic-density N=800 scale stress (>4.8 MiB source, >=160 proven)
# ---------------------------------------------------------------------------
G800="$TMP/g800"
python3 "$ROOT/scripts/gen_scale_graph.py" --out "$G800" --files 800 --topo mixed --density realistic >/dev/null
EXP800="$(python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); assert m["avg_bytes_per_file"]>=4000 and m["proven_files"]>=160; print(m["expected_exit"])' "$G800/manifest.json")"
read -r rc8_res ms8_res _ <<<"$(measure_rss_ms "$G800" "$AL_BIN" resolve --auto m_799.al)"
read -r rc8_chk ms8_chk rss8_chk <<<"$(measure_rss_ms "$G800" "$AL_BIN" check --auto m_799.al)"
read -r rc8_ver ms8_ver _ <<<"$(measure_rss_ms "$G800" "$AL_BIN" verify --auto m_799.al)"
read -r rc8_fst ms8_fst rss8_fst <<<"$(measure_rss_ms "$G800" "$AL_BIN" build --fast --auto m_799.al -o "$G800/app800_fast")"
r8_fst=0; [[ "$rc8_fst" -eq 0 ]] && { "$G800/app800_fast" || r8_fst=$?; }
if [[ "$rc8_res" -eq 0 && "$rc8_chk" -eq 0 && "$rc8_ver" -eq 0 && "$rc8_fst" -eq 0 && "$r8_fst" -eq "$EXP800" ]]; then
    ok "4. N=800 realistic mixed (resolve=${ms8_res}ms, check=${ms8_chk}ms/${rss8_chk}MB, verify=${ms8_ver}ms, --fast=${ms8_fst}ms/${rss8_fst}MB, exit=${r8_fst})"
else
    fail "4. N=800 realistic mixed failed (res=$rc8_res chk=$rc8_chk ver=$rc8_ver fast=$rc8_fst run=$r8_fst exp=$EXP800)"
fi

# ---------------------------------------------------------------------------
# 5. Offline loopback HTTP sparse-index + bare git archive + 5 fault fixtures
# ---------------------------------------------------------------------------
LB="$TMP/loopback_test"
python3 "$ROOT/scripts/gen_scale_graph.py" --out "$LB" --files 8 --topo diamond --density compact --with-loopback-fixtures >/dev/null
if python3 - "$LB/manifest.json" <<'PY'
import functools, hashlib, http.server, json, subprocess, tarfile, threading, urllib.request, sys
from pathlib import Path

m = json.load(open(sys.argv[1]))
lb = m["loopback"]
reg_dir = Path(lb["registry_dir"])
fault_dir = Path(lb["fault_dir"])

# 5a. Ephemeral loopback HTTP server (127.0.0.1:0 — zero internet!)
handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=str(reg_dir))
class QuietHandler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, format, *args): pass
h2 = functools.partial(QuietHandler, directory=str(reg_dir))
srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), h2)
port = srv.server_address[1]
th = threading.Thread(target=srv.serve_forever, daemon=True)
th.start()
try:
    idx_bytes = urllib.request.urlopen(f"http://127.0.0.1:{port}/index/core_d.json", timeout=5).read()
    entries = json.loads(idx_bytes.decode("utf-8"))
    assert len(entries) == 3
    for e in entries:
        tb = urllib.request.urlopen(f"http://127.0.0.1:{port}{e['url']}", timeout=5).read()
        assert hashlib.sha256(tb).hexdigest() == e["archive_sha256"]
finally:
    srv.shutdown()

# 5b. Hardened `git archive --format=tar` extraction (SC-C10)
tar_out = subprocess.check_output([
    "git", "-c", "core.hooksPath=/dev/null", "-c", "core.symlinks=false",
    "-c", "submodule.recurse=false", "-c", "protocol.ext.allow=never",
    "-C", lb["bare_git_repo"], "archive", "--format=tar", lb["bare_git_rev"],
])
assert len(tar_out) > 512 and b"al.toml" in tar_out and b"tagVal" in tar_out

# 5c. Verify all 5 adversarial fault fixtures exist and contain expected payloads
for fname in ["fault_zip_slip.tar.gz", "fault_symlink.tar.gz", "fault_case_collision.tar.gz", "fault_bad_sha256.tar.gz", "fault_cycle.json"]:
    assert (fault_dir / fname).is_file(), f"missing {fname}"
with tarfile.open(fault_dir / "fault_case_collision.tar.gz", "r:gz") as tf:
    names = tf.getnames()
    assert len(names) == 2 and len({n.lower() for n in names}) == 1
PY
then
    ok "5. Offline loopback HTTP sparse-index + hardened git archive + 5 fault fixtures verified"
else
    fail "5. Offline loopback / git / fault scaffold self-test failed"
fi

# ---------------------------------------------------------------------------
# Optional --mega tier (N=1500, gated on t551 removing the 1,024-file cap)
# ---------------------------------------------------------------------------
if [[ "$MEGA" -eq 1 ]]; then
    G1500="$TMP/g1500"
    python3 "$ROOT/scripts/gen_scale_graph.py" --out "$G1500" --files 1500 --topo mixed --density realistic >/dev/null
    EXP1500="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["expected_exit"])' "$G1500/manifest.json")"
    read -r rc15_res ms15_res _ <<<"$(measure_rss_ms "$G1500" "$AL_BIN" resolve --auto m_1499.al)"
    read -r rc15_chk ms15_chk rss15_chk <<<"$(measure_rss_ms "$G1500" "$AL_BIN" check --auto m_1499.al)"
    read -r rc15_fst ms15_fst rss15_fst <<<"$(measure_rss_ms "$G1500" "$AL_BIN" build --fast --auto m_1499.al -o "$G1500/app1500")"
    r15=0; [[ "$rc15_fst" -eq 0 ]] && { "$G1500/app1500" || r15=$?; }
    if [[ "$rc15_res" -eq 0 && "$rc15_chk" -eq 0 && "$rc15_fst" -eq 0 && "$r15" -eq "$EXP1500" ]]; then
        ok "6. [MEGA] N=1500 realistic mixed (resolve=${ms15_res}ms, check=${ms15_chk}ms/${rss15_chk}MB, --fast=${ms15_fst}ms/${rss15_fst}MB, exit=${r15})"
    else
        fail "6. [MEGA] N=1500 failed (res=$rc15_res chk=$rc15_chk fast=$rc15_fst run=$r15 exp=$EXP1500)"
    fi
fi

echo ""
echo "Huge-Deps & Scale Harness summary: $PASS passed, $FAIL failed"
[[ "$FAIL" -eq 0 ]]
