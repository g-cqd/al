#!/usr/bin/env bash
set -euo pipefail

# 3-Way Verifier Soundness & Backend-Equivalence Differential Fuzzer (`FV-C11` / `t539`).
# Generates `COUNT` (default 128) deterministic randomized `proven mod` programs across 7 families,
# verifies every program with `al verify`, and executes EVERY verified program 3 ways:
#   1. `al build -O0` (traps preserved — catches prover unsoundness even if -O3 deletes UB traps!)
#   2. `al build -O3` (catches LLVM -O3 optimization miscompilations!)
#   3. `al emit-c` + `clang -std=c11 -Wpedantic -Wall -Wextra -Werror -fsanitize=address,undefined -fno-sanitize-recover=all`
# Flags `PROVER_SOUNDNESS_BUG` on any runtime trap, sanitizer error, or 3-way exit-code divergence!

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AL="${AL_BIN:-$HOME/.local/bin/al}"
if [ ! -x "$AL" ]; then
    AL="$ROOT/build/al"
fi
COUNT="${COUNT:-128}"
SEED="${SEED:-20260417}"
JOBS="${JOBS:-8}"
TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/al_sound_fuzz.XXXXXX")"
trap 'rm -rf "$TMP_DIR"' EXIT

python3 - "$AL" "$TMP_DIR" "$COUNT" "$SEED" "$JOBS" << 'PY'
import concurrent.futures
import os
import subprocess
import sys
import time

AL_BIN = sys.argv[1]
TMP_DIR = sys.argv[2]
COUNT = int(sys.argv[3])
SEED = int(sys.argv[4])
JOBS = int(sys.argv[5])

class Rng:
    def __init__(self, seed: int):
        self.s = seed & 0xFFFFFFFFFFFFFFFF
    def next_u64(self) -> int:
        self.s = (self.s + 0x9E3779B97F4A7C15) & 0xFFFFFFFFFFFFFFFF
        z = self.s
        z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & 0xFFFFFFFFFFFFFFFF
        z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & 0xFFFFFFFFFFFFFFFF
        return z ^ (z >> 31)
    def randint(self, lo: int, hi: int) -> int:
        return lo + (self.next_u64() % (hi - lo + 1))

def gen_span_bounds(idx: int, rng: Rng) -> str:
    n = rng.randint(4, 32)
    a = rng.randint(1, 200)
    b = rng.randint(1, 50)
    stride = rng.randint(1, 3)
    return f"""proven mod fuzz_p{idx}

pub fun sumBuf(_ buf: Span<u8>, n: usize) -> u64
spec {{
    effects no_alloc, no_recursion
    requires n <= buf.count && buf.count <= 64
}} {{
    var acc: u64 = 0
    for i in 0..n {{
        acc +%= (buf[i] as u64)
    }}
    var p: usize = 0
    for p < n invariant p <= n limit 65 {{
        acc = (acc *% 3) ^ (buf[p] as u64)
        p +%= {stride}
    }}
    acc
}}

pub fun main() -> i32 {{
    var buf = Span<u8>(stack: {n})
    for i in 0..{n} {{
        buf[i] = (((i as u64) *% {a} +% {b}) & 255) as u8
    }}
    let r: u64 = sumBuf(buf, n: {n})
    (r % 200) as i32
}}
"""

def gen_arith_wrap_checked(idx: int, rng: Rng) -> str:
    x = rng.randint(1, 50000)
    y = rng.randint(1, 50000)
    z = rng.randint(1, 1000)
    return f"""proven mod fuzz_p{idx}

pub fun calc(a: i64, b: i64, c: u64) -> u64
spec {{
    effects no_alloc, no_recursion
    requires a >= 0 && a <= 100_000 && b >= 0 && b <= 100_000
}} {{
    let s: i64 = a + b
    let d: i64 = s - b
    let w1: u64 = ((d as u64) *% {z}) +% c
    let w2: u64 = (w1 -% (a as u64)) ^ ((b as u64) *% 17)
    w2 +% (s as u64)
}}

pub fun main() -> i32 {{
    let r: u64 = calc(a: {x}, b: {y}, c: {x * 3 + y})
    (r % 200) as i32
}}
"""

def gen_div_mod(idx: int, rng: Rng) -> str:
    a = rng.randint(10, 100000)
    d = rng.randint(1, 97)
    p2 = 1 << rng.randint(1, 6)
    return f"""proven mod fuzz_p{idx}

pub fun divWork(a: u64, d: u64) -> u64
spec {{
    effects no_alloc, no_recursion
    requires d >= 1 && d <= 255
}} {{
    let q: u64 = a / d
    let r: u64 = a % d
    let pm: u64 = a % {p2}
    let pmFast: u64 = a & ({p2} - 1)
    let ok: u64 = pm == pmFast ? 1 : 99
    (q *% d +% r) == a ? ((q +% r +% ok) % 200) : 199
}}

pub fun main() -> i32 {{
    divWork(a: {a}, d: {d}) as i32
}}
"""

def gen_switch_enum(idx: int, rng: Rng) -> str:
    k0 = rng.randint(0, 3)
    v0 = rng.randint(1, 100)
    v1 = rng.randint(1, 100)
    return f"""proven mod fuzz_p{idx}

pub fun evalTag(_ t: u32, x: u64, y: u64) -> u64
spec {{ effects no_alloc, no_recursion }} {{
    switch t {{
        case 0 {{ return x +% y +% 1 }}
        case 1 {{ return (x > y ? x -% y : y -% x) +% 2 }}
        case 2 {{ return (x ^ y) +% 3 }}
        default {{ return (x *% 5) +% (y *% 3) +% 4 }}
    }}
}}

pub fun main() -> i32 {{
    let r1: u64 = evalTag({k0}, x: {v0}, y: {v1})
    let r2: u64 = evalTag(2, x: r1, y: {v0})
    ((r1 +% r2) % 200) as i32
}}
"""

def gen_casts_shifts(idx: int, rng: Rng) -> str:
    v = rng.randint(100, 0x7FFFFFFF)
    sh = rng.randint(0, 31)
    sh64 = rng.randint(0, 63)
    return f"""proven mod fuzz_p{idx}

pub fun mixBits(v: u64, sh32: u32, sh64: u64) -> u64
spec {{
    effects no_alloc, no_recursion
    requires sh32 < 32 && sh64 < 64
}} {{
    let lo32: u32 = (v & 0xFFFF_FFFF) as u32
    let r32: u32 = (lo32 >> sh32) ^ ((lo32 & 0xFFFF) << (sh32 & 15))
    let b8: u8 = (r32 & 0xFF) as u8
    let hi: u64 = v >> sh64
    (hi +% (r32 as u64) +% (b8 as u64)) % 200
}}

pub fun main() -> i32 {{
    mixBits(v: {v}, sh32: {sh}, sh64: {sh64}) as i32
}}
"""

def gen_struct_inout(idx: int, rng: Rng) -> str:
    a0 = rng.randint(1, 500)
    b0 = rng.randint(1, 500)
    iters = rng.randint(2, 16)
    return f"""proven mod fuzz_p{idx}

pub fun stepBuf(state: inout Span<u64>, bVal: u64)
spec {{ effects no_alloc, no_recursion; requires state.count >= 2 }} {{
    state[0] = (state[0] *% 3 +% bVal) & 0xFFFF
    state[1] = (state[1] +% state[0] +% 7) & 0xFFFF
}}

pub fun runSteps(state: inout Span<u64>, n: usize) -> u64
spec {{
    effects no_alloc, no_recursion
    requires state.count >= 2 && n <= 32
}} {{
    for _i in 0..n {{
        let curB: u64 = state[1]
        stepBuf(&state, bVal: curB)
    }}
    (state[0] +% state[1]) % 200
}}

pub fun main() -> i32 {{
    var st = Span<u64>(stack: 2)
    st[0] = {a0}
    st[1] = {b0}
    runSteps(&st, n: {iters}) as i32
}}
"""

def gen_mixed(idx: int, rng: Rng) -> str:
    n = rng.randint(5, 24)
    d = rng.randint(1, 19)
    seedv = rng.randint(1, 999)
    return f"""proven mod fuzz_p{idx}

pub fun process(_ buf: Span<u8>, n: usize, div: u64) -> u64
spec {{
    effects no_alloc, no_recursion
    requires n <= buf.count && buf.count <= 64 && div >= 1 && div <= 32
}} {{
    var acc: u64 = {seedv}
    for i in 0..n {{
        let byteVal = buf[i] as u64
        let q: u64 = (acc +% byteVal) / div
        acc = (acc ^ q +% ((i as u64) << (i & 7))) & 0xFFFF_FFFF
    }}
    acc % 200
}}

pub fun main() -> i32 {{
    var buf = Span<u8>(stack: {n})
    for i in 0..{n} {{
        buf[i] = (((i as u64) *% 29 +% {seedv}) & 255) as u8
    }}
    process(buf, n: {n}, div: {d}) as i32
}}
"""

FAMILIES = [
    ("span_bounds", gen_span_bounds),
    ("arith_wrap", gen_arith_wrap_checked),
    ("div_mod", gen_div_mod),
    ("switch_enum", gen_switch_enum),
    ("casts_shifts", gen_casts_shifts),
    ("struct_inout", gen_struct_inout),
    ("mixed", gen_mixed),
]

CANARIES = [
    ("oob_unguarded", """proven mod canary_oob
pub fun bad(_ buf: Span<u8>, idx: usize) -> u8 { buf[idx] }
"""),
    ("stack_span_escape", """proven mod canary_escape
pub fun bad() -> Span<u8> {
    var s = Span<u8>(stack: 4)
    s
}
"""),
    ("immut_assign", """proven mod canary_immut
pub fun bad() -> u64 {
    let x: u64 = 1
    x = 2
    x
}
"""),
    ("no_alloc_heap_span", """proven mod canary_no_alloc
pub fun bad() -> usize
spec { effects no_alloc, no_recursion } {
    var s = Span<u8>(heap: 16)
    let n: usize = s.count
    s.deallocate()
    n
}
"""),
]

# 1. Negative Soundness Canaries (`al check` + `al verify` MUST reject all 4!)
print("=== [Soundness Fuzz] Step 1: Negative Soundness Canaries (must reject 4/4) ===")
for name, code in CANARIES:
    p = os.path.join(TMP_DIR, f"canary_{name}.al")
    with open(p, "w") as f:
        f.write(code)
    rc = subprocess.run([AL_BIN, "check", p], capture_output=True, text=True).returncode
    rv = subprocess.run([AL_BIN, "verify", p], capture_output=True, text=True).returncode
    if rc == 0 and rv == 0:
        print(f"PROVER_SOUNDNESS_BUG: canary '{name}' was falsely accepted by `al check` AND `al verify`!")
        sys.exit(1)
print("  [PASS] 4/4 negative soundness canaries rejected by `al check` / `al verify`")

# 2. Generate COUNT deterministic randomized `proven mod` programs
rng = Rng(SEED)
programs = []
for i in range(COUNT):
    fam_name, gen_fn = FAMILIES[i % len(FAMILIES)]
    path = os.path.join(TMP_DIR, f"fuzz_{i:03d}_{fam_name}.al")
    with open(path, "w") as f:
        f.write(gen_fn(i, rng))
    programs.append((i, fam_name, path))

def run_one(item):
    i, fam_name, path = item
    # Verify
    rv = subprocess.run([AL_BIN, "verify", path], capture_output=True, text=True)
    if rv.returncode != 0:
        return ("VERIFY_FAIL", i, fam_name, rv.stdout + rv.stderr)

    b0 = os.path.join(TMP_DIR, f"bin_{i:03d}_O0")
    b3 = os.path.join(TMP_DIR, f"bin_{i:03d}_O3")
    c_src = os.path.join(TMP_DIR, f"src_{i:03d}.c")
    bc = os.path.join(TMP_DIR, f"bin_{i:03d}_c11")

    r_b0 = subprocess.run([AL_BIN, "build", "-O0", path, "-o", b0], capture_output=True, text=True)
    if r_b0.returncode != 0:
        return ("BUILD_O0_FAIL", i, fam_name, r_b0.stdout + r_b0.stderr)

    r_b3 = subprocess.run([AL_BIN, "build", "-O3", path, "-o", b3], capture_output=True, text=True)
    if r_b3.returncode != 0:
        return ("BUILD_O3_FAIL", i, fam_name, r_b3.stdout + r_b3.stderr)

    r_ec = subprocess.run([AL_BIN, "build", "--emit=c", path, "-o", c_src], capture_output=True, text=True)
    if r_ec.returncode != 0:
        return ("EMIT_C_FAIL", i, fam_name, r_ec.stdout + r_ec.stderr)

    r_cc = subprocess.run(
        ["clang", "-std=c11", "-Wpedantic", "-Wall", "-Wextra", "-Werror",
         "-fsanitize=address,undefined", "-fno-sanitize-recover=all", c_src, "-o", bc],
        capture_output=True, text=True
    )
    if r_cc.returncode != 0:
        return ("C11_CC_FAIL", i, fam_name, r_cc.stdout + r_cc.stderr)

    e0 = subprocess.run([b0], capture_output=True, text=True)
    e3 = subprocess.run([b3], capture_output=True, text=True)
    ec = subprocess.run([bc], capture_output=True, text=True, env={
        **os.environ,
        "ASAN_OPTIONS": "abort_on_error=1:detect_leaks=0",
        "UBSAN_OPTIONS": "print_stacktrace=1:halt_on_error=1",
    })

    if e0.returncode < 0 or e3.returncode < 0 or ec.returncode < 0:
        return ("PROVER_SOUNDNESS_BUG_TRAP", i, fam_name, f"rc(-O0)={e0.returncode} rc(-O3)={e3.returncode} rc(C11)={ec.returncode} stderr={ec.stderr}")
    if ec.stderr.strip():
        return ("PROVER_SOUNDNESS_BUG_SAN", i, fam_name, ec.stderr)
    if not (e0.returncode == e3.returncode == ec.returncode):
        return ("PROVER_SOUNDNESS_BUG_DIV", i, fam_name, f"exit(-O0)={e0.returncode} != exit(-O3)={e3.returncode} != exit(C11)={ec.returncode}")
    return ("OK", i, fam_name, e0.returncode)

print(f"=== [Soundness Fuzz] Step 2: 3-Way Verification & Execution of {COUNT} Randomized `proven mod` Programs (-O0 vs -O3 vs C11 ASan+UBSan) ===")
t0 = time.perf_counter()
ok_cnt = 0
failures = []
with concurrent.futures.ThreadPoolExecutor(max_workers=JOBS) as ex:
    for res in ex.map(run_one, programs):
        if res[0] == "OK":
            ok_cnt += 1
        else:
            failures.append(res)
dt = time.perf_counter() - t0

if failures:
    print(f"PROVER_SOUNDNESS_BUG: {len(failures)}/{COUNT} programs failed!")
    for f in failures[:5]:
        print(" ", f)
    sys.exit(1)

print(f"  [PASS] {ok_cnt}/{COUNT} randomized `proven mod` programs verified & matched 3-way (-O0 == -O3 == C11 ASan+UBSan) in {dt:.2f}s (0 traps, 0 sanitizer errors, 0 divergences)")
print("=== [Soundness Fuzz] ALL CHECKS PASSED ===")
PY
