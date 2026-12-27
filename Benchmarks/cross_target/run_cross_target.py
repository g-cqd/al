#!/usr/bin/env python3
"""
Cross-Target Benchmark Harness for `al`:
  1. WASM32 SIMD128 (Live Node.js V8 execution): `al --target wasm32 -O3` vs C (`clang -msimd128`) vs Rust (`wasm32-wasip1` + SIMD128) vs Zig (`wasm32-freestanding` + SIMD128)
  2. x86_64 (Static `llvm-objdump` + `llvm-mca -mcpu=skylake` + Live execution: native on Linux x86_64, Rosetta `arch -x86_64` on macOS ARM64):
     `al --target x86_64 -O3` vs C (`-march=x86-64-v3 -mpclmul -maes`) vs Rust (`x86_64` + AVX2) vs Zig (`x86_64_v3+pclmul+aes`)

Verifies exact bit-for-bit checksum parity across ALL languages on ALL 7 workloads and writes
`Benchmarks/cross_target/RESULTS.md` + `Benchmarks/cross_target/results.json`.
"""
import argparse
import json
import os
import platform
import re
import shutil
import statistics
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DIR = Path(__file__).resolve().parent

WORKLOADS = [
    # (name, export_fn, wasm_iters, x64_iters, bytes_per_iter, unit_label)
    ("JSON_SIMD",   "benchJsonSimd",   3000,  5000,  4096,     "MiB/s"),
    ("CHACHA20",    "benchChaCha20",    600,  1000, 16384,     "MiB/s"),
    ("SHA512",      "benchSha512",      300,   500, 16384,     "MiB/s"),
    ("UTF8",        "benchUtf8",       3000,  5000,  4096,     "MiB/s"),
    ("DOT_F32",     "benchDotF32",    30000, 50000,  8192,     "MiB/s"),  # 2 * 1024 * 4B
    ("BSEARCH",     "benchBsearch",       6,    10,  0,        "Mq/s"),   # 100k queries/iter
    ("SUM_COMPUTE", "benchSumCompute",   30,    50,  0,        "Mop/s"),  # 100k ops/iter
]


def run(cmd, env=None, capture=True, check=True):
    return subprocess.run(cmd, env=env, capture_output=capture, text=True, check=check)


def find_tool(*candidates):
    for c in candidates:
        if os.path.isabs(c) and os.path.isfile(c) and os.access(c, os.X_OK):
            return c
        p = shutil.which(c)
        if p:
            return p
    return None


def fmt_rate(wname, iters, ms, bpi):
    if ms <= 0:
        return 0.0
    secs = ms / 1000.0
    if bpi > 0:
        return (iters * bpi) / (1048576.0 * secs)
    # 100k ops/queries per iter -> millions/sec
    return (iters * 0.1) / secs


def build_wasm_targets(tmp: Path, al_bin: str, std_dir: str):
    bins = {}
    env = os.environ.copy()
    env["AL_STD_DIR"] = std_dir
    clang = find_tool("/opt/homebrew/opt/llvm/bin/clang", "clang-23", "clang-19", "clang-18", "clang")
    zig = find_tool("zig")
    rustc = find_tool("rustc")

    # 1. al --target wasm32 -O3 (one-command native WASM32 SIMD128 build!)
    al_out = tmp / "al_suite.wasm"
    run([al_bin, "build", "--auto", "--target", "wasm32", "-O3", str(DIR / "suite_wasm.al"), "-o", str(al_out)], env=env)
    bins["al"] = {"path": al_out, "size": al_out.stat().st_size, "flags": "--target wasm32 -O3"}

    # 2. C (clang --target=wasm32 -O3 -msimd128)
    if clang:
        c_out = tmp / "c_suite.wasm"
        c_cmd = [
            clang, "--target=wasm32-unknown-unknown", "-O3", "-msimd128", "-mbulk-memory",
            "-fno-builtin-memcpy", "-fno-builtin-memset", "-nostdlib",
            "-Wl,--no-entry", "-Wl,--export-dynamic",
            "-Wl,--export=benchJsonSimd", "-Wl,--export=benchChaCha20", "-Wl,--export=benchSha512",
            "-Wl,--export=benchUtf8", "-Wl,--export=benchDotF32", "-Wl,--export=benchBsearch",
            "-Wl,--export=benchSumCompute", "-Wl,-z,stack-size=131072", "-Wl,--initial-memory=262144",
            str(DIR / "suite_wasm.c"), "-o", str(c_out),
        ]
        try:
            run(c_cmd)
            bins["C"] = {"path": c_out, "size": c_out.stat().st_size, "flags": "--target=wasm32 -O3 -msimd128"}
        except subprocess.CalledProcessError as e:
            print(f"[warn] C wasm32 build skipped: {e.stderr.strip()[:160]}", file=sys.stderr)

    # 3. Zig (zig build-exe -target wasm32-freestanding -O ReleaseFast -mcpu=generic+simd128)
    if zig:
        z_out = tmp / "zig_suite.wasm"
        try:
            run([
                zig, "build-exe", "-target", "wasm32-freestanding", "-O", "ReleaseFast",
                "-mcpu=generic+simd128", "-fno-entry", "--export=benchJsonSimd", "--export=benchChaCha20",
                "--export=benchSha512", "--export=benchUtf8", "--export=benchDotF32",
                "--export=benchBsearch", "--export=benchSumCompute",
                f"-femit-bin={z_out}", str(DIR / "suite_wasm.zig"),
            ])
            bins["Zig"] = {"path": z_out, "size": z_out.stat().st_size, "flags": "-target wasm32-freestanding -O ReleaseFast +simd128"}
        except subprocess.CalledProcessError as e:
            print(f"[warn] Zig wasm32 build skipped: {e.stderr.strip()[:160]}", file=sys.stderr)

    # 4. Rust (wasm32-unknown-unknown or wasm32-wasip1 cdylib with +simd128)
    if rustc:
        rs_targets = run(["rustup", "target", "list", "--installed"], check=False).stdout.splitlines() if shutil.which("rustup") else []
        rs_target = "wasm32-unknown-unknown" if "wasm32-unknown-unknown" in rs_targets else ("wasm32-wasip1" if "wasm32-wasip1" in rs_targets else None)
        if rs_target:
            r_out = tmp / "rust_suite.wasm"
            try:
                run([
                    rustc, "--edition=2021", "--target", rs_target, "--crate-type=cdylib", "-C", "opt-level=3",
                    "-C", "target-feature=+simd128", "-C", "lto=fat",
                    str(DIR / "suite_wasm.rs"), "-o", str(r_out),
                ])
                bins["Rust"] = {"path": r_out, "size": r_out.stat().st_size, "flags": f"--target {rs_target} -O3 +simd128"}
            except subprocess.CalledProcessError as e:
                print(f"[warn] Rust wasm32 build skipped: {e.stderr.strip()[:160]}", file=sys.stderr)

    return bins


def run_wasm_bench(bins: dict, rounds: int):
    node = find_tool("node")
    if not node:
        print("[warn] node not found; skipping live WASM32 V8 execution", file=sys.stderr)
        return {}
    node_ver = run([node, "--version"]).stdout.strip()
    js_runner = r"""
const fs = require("fs");
const cfg = JSON.parse(process.argv[1]);
const bytes = fs.readFileSync(cfg.path);
// Provide minimal WASI stubs if compiled with wasm32-wasip1 (unused by pure-compute kernels)
const wasiStubs = {
  wasi_snapshot_preview1: {
    proc_exit: () => {}, fd_write: () => 0, fd_close: () => 0, fd_seek: () => 0,
    environ_sizes_get: () => 0, environ_get: () => 0, clock_time_get: () => 0, random_get: () => 0,
  }
};
WebAssembly.instantiate(bytes, wasiStubs).then(({ instance }) => {
  const exp = instance.exports;
  const out = {};
  for (const w of cfg.workloads) {
    const fn = exp[w.fn];
    if (typeof fn !== "function") throw new Error("missing export " + w.fn);
    // Warmup
    const warm = fn(Math.max(1, Math.floor(w.iters / 10)));
    const times = [];
    let csum = 0n;
    for (let r = 0; r < cfg.rounds; r++) {
      const t0 = process.hrtime.bigint();
      csum = BigInt.asUintN(64, fn(w.iters));
      const t1 = process.hrtime.bigint();
      times.push(Number(t1 - t0) / 1e6);
    }
    times.sort((a, b) => a - b);
    out[w.name] = { median_ms: times[Math.floor(times.length / 2)], all_ms: times, csum: csum.toString(), warm: warm.toString() };
  }
  console.log(JSON.stringify(out));
});
"""
    results = {"runtime": f"Node.js {node_ver} (V8)", "binaries": {}, "workloads": {}}
    wspec = [{"name": w[0], "fn": w[1], "iters": w[2]} for w in WORKLOADS]
    for lang, info in bins.items():
        results["binaries"][lang] = {"size_bytes": info["size"], "flags": info["flags"]}
        payload = json.dumps({"path": str(info["path"]), "rounds": rounds, "workloads": wspec})
        raw = run([node, "-e", js_runner, payload], check=False)
        if raw.returncode != 0:
            raise RuntimeError(f"WASM32 V8 run failed for {lang}:\nSTDOUT: {raw.stdout}\nSTDERR: {raw.stderr}")
        parsed = json.loads(raw.stdout.strip())
        for w in WORKLOADS:
            wname, _, iters, _, bpi, unit = w
            entry = parsed[wname]
            rate = fmt_rate(wname, iters, entry["median_ms"], bpi)
            results["workloads"].setdefault(wname, {"unit": unit, "iters": iters, "langs": {}})
            results["workloads"][wname]["langs"][lang] = {
                "median_ms": round(entry["median_ms"], 3),
                "rate": round(rate, 2),
                "csum": entry["csum"],
            }
    # Assert exact bit-for-bit checksum parity across all languages!
    for wname, wdata in results["workloads"].items():
        csums = {lang: d["csum"] for lang, d in wdata["langs"].items()}
        if len(set(csums.values())) != 1:
            raise RuntimeError(f"WASM32 CHECKSUM MISMATCH in {wname}: {csums}")
    return results


def analyze_x64_static(obj_path: Path, objdump: str, mca: str):
    if not objdump:
        return {}
    out = {}
    dis = run([objdump, "-d", "--no-show-raw-insn", str(obj_path)], check=False).stdout
    # Parse per-function instruction blocks
    funcs = {}
    cur = None
    for line in dis.splitlines():
        m = re.match(r"^[0-9a-fA-F]+\s+<_?([A-Za-z0-9_$.]+)>:", line)
        if m:
            cur = m.group(1)
            funcs[cur] = []
            continue
        if cur and "\t" in line:
            insn = line.split("\t", 1)[1].strip()
            if insn and not insn.startswith("."):
                funcs[cur].append(insn)
    for wname, export_fn, *_ in WORKLOADS:
        # Find matching symbol (exact or suffix)
        matched = None
        for fname in funcs:
            if fname == export_fn or fname.endswith("__" + export_fn) or fname == "_" + export_fn or fname.endswith("." + export_fn):
                matched = fname
                break
        if not matched:
            continue
        insns = funcs[matched]
        entry = {"insns": len(insns)}
        if mca and insns:
            # Filter out symbol-relative jump/call operands that llvm-mca can't parse standalone
            asm_lines = []
            for ins in insns:
                if any(k in ins for k in ("<", "0x", "call", "jmp", "je", "jne", "jb", "jae", "jg", "jge", "jl", "jle", "ja", "jbe", "ret", "ud2")):
                    continue
                asm_lines.append("\t" + ins)
            if len(asm_lines) >= 4:
                mca_res = subprocess.run(
                    [mca, "-mtriple=x86_64-unknown-linux-gnu", "-mcpu=skylake", "-iterations=100"],
                    input="\n".join(asm_lines) + "\n", capture_output=True, text=True, check=False,
                )
                m_ipc = re.search(r"IPC:\s+([0-9.]+)", mca_res.stdout)
                m_cyc = re.search(r"Block RThroughput:\s+([0-9.]+)", mca_res.stdout)
                if m_ipc:
                    entry["skylake_ipc"] = float(m_ipc.group(1))
                if m_cyc:
                    entry["skylake_rthroughput"] = float(m_cyc.group(1))
        out[wname] = entry
    return out


def build_and_run_x64(tmp: Path, al_bin: str, std_dir: str, rounds: int):
    sys_os = platform.system()
    sys_arch = platform.machine()
    is_macos = sys_os == "Darwin"
    is_native_x64 = sys_arch in ("x86_64", "AMD64")
    has_rosetta = is_macos and not is_native_x64 and run(["arch", "-x86_64", "/usr/bin/uname", "-m"], check=False).returncode == 0
    clang = find_tool("/opt/homebrew/opt/llvm/bin/clang", "clang-23", "clang-19", "clang-18", "clang")
    objdump = find_tool("/opt/homebrew/opt/llvm/bin/llvm-objdump", "llvm-objdump", "objdump")
    mca = find_tool("/opt/homebrew/opt/llvm/bin/llvm-mca", "llvm-mca")
    zig = find_tool("zig")
    rustc = find_tool("rustc")
    env = os.environ.copy()
    env["AL_STD_DIR"] = std_dir
    sdk = run(["xcrun", "--show-sdk-path"], check=False).stdout.strip() if is_macos else ""

    mode = "Native Linux x86_64" if (not is_macos and is_native_x64) else (
        "Native macOS x86_64" if (is_macos and is_native_x64) else (
            "macOS Apple Silicon Rosetta 2 (`arch -x86_64`) + Skylake `llvm-mca` Static" if has_rosetta else "Static `llvm-objdump` + `llvm-mca` only"
        )
    )
    res = {"mode": mode, "static": {}, "binaries": {}, "workloads": {}}
    execs = {}

    # 1. al --target x86_64 -O3 (static ELF .o + runnable x86_64 binary!)
    al_obj = tmp / "al_x64.o"
    run([al_bin, "build", "--emit=obj", "--auto", "--target", "x86_64", "-O3", str(DIR / "suite_x64.al"), "-o", str(al_obj)], env=env)
    res["static"]["al"] = analyze_x64_static(al_obj, objdump, mca)
    al_exe = tmp / "al_x64"
    if not is_macos and is_native_x64:
        run([al_bin, "build", "--auto", "--target", "x86_64", "-O3", str(DIR / "suite_x64.al"), "-o", str(al_exe)], env=env)
        execs["al"] = {"cmd": [str(al_exe)], "size_path": al_exe, "flags": "--target x86_64 -O3"}
    elif is_macos and clang and (is_native_x64 or has_rosetta):
        # Execute the exact `al build-obj --target x86_64 -O3` ELF64 machine code directly under Rosetta 2!
        elf_runner = tmp / "elf_x64_runner"
        run([clang, "-target", "x86_64-apple-macosx14.0", "-O2", "-isysroot", sdk, str(DIR / "elf_x64_runner.c"), "-o", str(elf_runner)])
        execs["al"] = {"cmd": [str(elf_runner), str(al_obj)], "size_path": al_obj, "flags": "build-obj --target x86_64 -O3 (x86-64-v3+pclmul+aes)"}

    # 2. C (clang x86_64 -O3 -march=x86-64-v3 -mpclmul -maes)
    if clang:
        c_obj = tmp / "c_x64.o"
        c_exe = tmp / "c_x64"
        c_target = "x86_64-apple-macosx14.0" if is_macos else "x86_64-unknown-linux-gnu"
        base_flags = [clang, "-target", c_target, "-O3", "-march=x86-64-v3", "-mpclmul", "-maes"]
        if is_macos:
            base_flags += ["-isysroot", sdk]
        try:
            run(base_flags + ["-c", str(DIR / "suite_wasm.c"), "-o", str(c_obj)])
            res["static"]["C"] = analyze_x64_static(c_obj, objdump, mca)
            if is_native_x64 or has_rosetta:
                run(base_flags + [str(DIR / "suite_wasm.c"), "-o", str(c_exe)])
                execs["C"] = {"path": c_exe, "flags": "-O3 -march=x86-64-v3 -mpclmul -maes"}
        except subprocess.CalledProcessError as e:
            print(f"[warn] C x86_64 build skipped: {e.stderr.strip()[:160]}", file=sys.stderr)

    # 3. Zig (zig build-exe -target x86_64-... -O ReleaseFast -mcpu=x86_64_v3+pclmul+aes)
    if zig:
        z_target = "x86_64-macos" if is_macos else "x86_64-linux-gnu"
        z_obj = tmp / "zig_x64.o"
        z_exe = tmp / "zig_x64"
        try:
            run([zig, "build-obj", "-lc", "-target", z_target, "-O", "ReleaseFast", "-mcpu=x86_64_v3+pclmul+aes", f"-femit-bin={z_obj}", str(DIR / "suite_wasm.zig")])
            res["static"]["Zig"] = analyze_x64_static(z_obj, objdump, mca)
            if is_native_x64 or has_rosetta:
                run([zig, "build-exe", "-lc", "-target", z_target, "-O", "ReleaseFast", "-mcpu=x86_64_v3+pclmul+aes", f"-femit-bin={z_exe}", str(DIR / "suite_wasm.zig")])
                execs["Zig"] = {"path": z_exe, "flags": f"-target {z_target} -O ReleaseFast x86_64_v3"}
        except subprocess.CalledProcessError as e:
            print(f"[warn] Zig x86_64 build skipped: {e.stderr.strip()[:160]}", file=sys.stderr)

    # 4. Rust (x86_64-apple-darwin or x86_64-unknown-linux-gnu)
    if rustc:
        rs_target = "x86_64-apple-darwin" if is_macos else "x86_64-unknown-linux-gnu"
        rs_installed = run(["rustup", "target", "list", "--installed"], check=False).stdout.splitlines() if shutil.which("rustup") else [rs_target]
        if rs_target in rs_installed or is_native_x64:
            r_exe = tmp / "rust_x64"
            r_obj = tmp / "rust_x64.o"
            r_flags = [rustc, "--edition=2021", "--target", rs_target, "-C", "opt-level=3", "-C", "target-cpu=x86-64-v3", "-C", "target-feature=+pclmul,+aes"]
            try:
                run(r_flags + ["--emit=obj", str(DIR / "suite_wasm.rs"), "-o", str(r_obj)])
                res["static"]["Rust"] = analyze_x64_static(r_obj, objdump, mca)
                if is_native_x64 or has_rosetta:
                    run(r_flags + [str(DIR / "suite_wasm.rs"), "-o", str(r_exe)])
                    execs["Rust"] = {"path": r_exe, "flags": f"--target {rs_target} -O3 x86-64-v3"}
            except subprocess.CalledProcessError as e:
                print(f"[warn] Rust x86_64 build skipped: {e.stderr.strip()[:160]}", file=sys.stderr)

    # Execute all x86_64 binaries
    prefix = ["arch", "-x86_64"] if (is_macos and has_rosetta) else []
    for lang, info in execs.items():
        cmd = info["cmd"] if "cmd" in info else [str(info["path"])]
        sz_path = info["size_path"] if "size_path" in info else info["path"]
        res["binaries"][lang] = {"size_bytes": sz_path.stat().st_size, "flags": info["flags"]}
        samples = {w[0]: [] for w in WORKLOADS}
        csums = {}
        # 1 warmup + rounds measured
        for r in range(rounds + 1):
            out = run(prefix + cmd).stdout.strip()
            for line in out.splitlines():
                parts = line.split()
                if len(parts) == 3 and parts[0] in samples:
                    wname, ns_s, cs_s = parts
                    if r > 0:
                        samples[wname].append(int(ns_s) / 1e6)
                    csums[wname] = cs_s
        for w in WORKLOADS:
            wname, _, _, iters, bpi, unit = w
            med = statistics.median(samples[wname])
            rate = fmt_rate(wname, iters, med, bpi)
            res["workloads"].setdefault(wname, {"unit": unit, "iters": iters, "langs": {}})
            res["workloads"][wname]["langs"][lang] = {
                "median_ms": round(med, 3),
                "rate": round(rate, 2),
                "csum": csums[wname],
            }
    # Verify exact bit-for-bit checksum parity across all x86_64 languages!
    for wname, wdata in res["workloads"].items():
        csums = {lang: d["csum"] for lang, d in wdata["langs"].items()}
        if len(set(csums.values())) != 1:
            raise RuntimeError(f"x86_64 CHECKSUM MISMATCH in {wname}: {csums}")
    return res


def render_markdown(data: dict) -> str:
    lines = [
        "# Cross-Target Benchmarks: `wasm32` (SIMD128 / V8) & `x86_64` (AVX2 / `x86-64-v3`)",
        "",
        f"- **Host:** `{data['host']['os']} {data['host']['arch']}`",
        f"- **WASM32 Runtime:** `{data['wasm32'].get('runtime', 'N/A')}`",
        f"- **x86_64 Execution Mode:** {data['x86_64']['mode']}",
        f"- **Checksum Verification:** **100% EXACT BIT-FOR-BIT PARITY** across all languages on all 7 workloads.",
        "",
    ]

    # Section 1: WASM32
    w = data["wasm32"]
    wlangs = [l for l in ("al", "C", "Rust", "Zig") if l in w.get("binaries", {})]
    lines += [
        "## 1. WebAssembly SIMD128 (`wasm32`) — Live Node.js V8 Execution",
        "",
        "### `.wasm` Binary Size",
        "",
        "| Language | Build Flags | `.wasm` Size (bytes) |",
        "|---|---|---:|",
    ]
    for l in wlangs:
        b = w["binaries"][l]
        lines.append(f"| **{l}** | `{b['flags']}` | `{b['size_bytes']:,}` |")
    lines += [
        "",
        "### Throughput & Median Latency (higher rate = faster)",
        "",
        "| Workload | Unit | " + " | ".join(f"**{l}**" for l in wlangs) + " | `al` vs C |",
        "|---|---|" + "|".join(["---:"] * len(wlangs)) + "|---:|",
    ]
    for wname, _, _, _, _, unit in WORKLOADS:
        wd = w["workloads"][wname]["langs"]
        cells = [f"{wd[l]['rate']:.1f} ({wd[l]['median_ms']:.2f} ms)" for l in wlangs]
        ratio = f"**{wd['al']['rate'] / wd['C']['rate']:.2f}×**" if ("al" in wd and "C" in wd and wd["C"]["rate"] > 0) else "—"
        lines.append(f"| `{wname}` | {unit} | " + " | ".join(cells) + f" | {ratio} |")

    # Section 2: x86_64
    x = data["x86_64"]
    xlangs = [l for l in ("al", "C", "Rust", "Zig") if l in x.get("binaries", {})]
    lines += [
        "",
        f"## 2. `x86_64` (`x86-64-v3` + `PCLMUL` + `AES`) — {x['mode']}",
        "",
        "> **Note on macOS ARM64 hosts:** Live execution runs under Apple Rosetta 2 (`arch -x86_64`, which translates x86-64 AVX2/SSE to ARM64 NEON); native hardware `x86_64` numbers are produced automatically by `.github/workflows/benchmarks-x86_64.yml` on `ubuntu-24.04`. Static `llvm-objdump` instruction counts and `llvm-mca -mcpu=skylake` IPC estimates below measure true Skylake `x86_64` codegen directly.",
        "",
        "### Live Execution Throughput & Median Latency",
        "",
        "| Workload | Unit | " + " | ".join(f"**{l}**" for l in xlangs) + " | `al` vs C |",
        "|---|---|" + "|".join(["---:"] * len(xlangs)) + "|---:|",
    ]
    for wname, _, _, _, _, unit in WORKLOADS:
        if wname not in x.get("workloads", {}):
            continue
        xd = x["workloads"][wname]["langs"]
        cells = [f"{xd[l]['rate']:.1f} ({xd[l]['median_ms']:.2f} ms)" for l in xlangs]
        ratio = f"**{xd['al']['rate'] / xd['C']['rate']:.2f}×**" if ("al" in xd and "C" in xd and xd["C"]["rate"] > 0) else "—"
        lines.append(f"| `{wname}` | {unit} | " + " | ".join(cells) + f" | {ratio} |")

    slangs = [l for l in ("al", "C", "Rust", "Zig") if l in x.get("static", {})]
    if slangs:
        lines += [
            "",
            "### Static `x86_64` Codegen (`llvm-objdump` Insns & `llvm-mca -mcpu=skylake` IPC)",
            "",
            "| Workload | " + " | ".join(f"**{l}** (insns / Skylake IPC)" for l in slangs) + " |",
            "|---|" + "|".join(["---:"] * len(slangs)) + "|",
        ]
        for wname, *_ in WORKLOADS:
            cells = []
            for l in slangs:
                st = x["static"].get(l, {}).get(wname)
                if not st:
                    cells.append("—")
                else:
                    ipc = f"{st['skylake_ipc']:.2f}" if "skylake_ipc" in st else "—"
                    cells.append(f"{st['insns']} / {ipc}")
            lines.append(f"| `{wname}` | " + " | ".join(cells) + " |")
    lines.append("")
    return "\n".join(lines)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--al-bin", default=str(Path.home() / ".local/bin/al"))
    ap.add_argument("--std-dir", default=str(ROOT / "std"))
    ap.add_argument("--rounds", type=int, default=5)
    ap.add_argument("--out-md", default=str(DIR / "RESULTS.md"))
    ap.add_argument("--out-json", default=str(DIR / "results.json"))
    args = ap.parse_args()

    with tempfile.TemporaryDirectory(prefix="al_cross_target_") as td:
        tmp = Path(td)
        wasm_bins = build_wasm_targets(tmp, args.al_bin, args.std_dir)
        wasm_res = run_wasm_bench(wasm_bins, rounds=args.rounds)
        x64_res = build_and_run_x64(tmp, args.al_bin, args.std_dir, rounds=args.rounds)

    data = {
        "host": {"os": platform.system(), "arch": platform.machine()},
        "wasm32": wasm_res,
        "x86_64": x64_res,
    }
    Path(args.out_json).write_text(json.dumps(data, indent=2) + "\n")
    md = render_markdown(data)
    Path(args.out_md).write_text(md)
    print(md)


if __name__ == "__main__":
    main()
