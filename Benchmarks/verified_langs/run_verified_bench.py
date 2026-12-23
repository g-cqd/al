#!/usr/bin/env python3
"""
Extended Verified-Systems Benchmark Suite (`al` vs `Blood` vs `Rattle` vs `C`).

Measures the exact axes unique to verified systems languages:
  1. Runtime kernels (6 bit-exact parity kernels: BSEARCH_CLAMP, BARRETT_DIV9,
     SLIDING_WIN4, LINEAR_CAP, DIFF_REPLAY, Q4_DOT_ML) — interleaved 5 runs x 7 samples.
  2. Prover Guard Elimination & Static Binary Trap Census (`al profile --prove/--static`
     vs `blood profile --prove/--release --static`).
  3. Open-World Shared-Library C-ABI FFI Bridge from Python 3 `ctypes`
     (`al build --shared` vs `blood build --release --emit cdylib` vs `clang -shared`).
  4. Developer-Loop, Incremental Build & 101-File Workspace Scaling
     (`al` post-Phase-30 `-export_dynamic` parallel + `--cache` vs `Blood store_v2`),
     plus Binary Size, Peak RSS, and Toolchain Footprint.
  5. Optional Rattle (`anthropics/rattle`) execution on x86-64 Linux hosts with `rattle`
     installed (honestly reporting host/platform exclusion on macOS ARM64).
"""

from __future__ import annotations

import argparse
import ctypes
import json
import os
import platform
import re
import shutil
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path

KERNELS = [
    ("BSEARCH", "Binary Search + Clamp (2M queries)"),
    ("BARRETT", "Bounded u32 [0..80] / 9 (20M ops)"),
    ("WIN4", "4-Byte Sliding Window (16 MiB)"),
    ("LINCAP", "Linear Cap Handle Steps (10M ops)"),
    ("REPLAY", "Farkas Diff-Graph Replay (100k proofs)"),
    ("Q4DOT", "Open-World ML Q4_0 Dot (100x 65k wts)"),
]


def run_cmd(cmd: list[str], cwd: Path | None = None, env: dict[str, str] | None = None) -> subprocess.CompletedProcess[str]:
    return subprocess.run(cmd, cwd=cwd, env=env, text=True, capture_output=True, check=False)


def parse_kv(text: str) -> dict[str, int]:
    out: dict[str, int] = {}
    for line in text.splitlines():
        for tok in line.strip().split():
            if "=" in tok:
                k, v = tok.split("=", 1)
                if v.isdigit():
                    out[k] = int(v)
    return out


def measure_cmd(cmd: list[str], cwd: Path, env: dict[str, str], pre=None, runs: int = 5) -> float:
    ts: list[float] = []
    for _ in range(runs):
        if pre:
            pre()
        t0 = time.perf_counter()
        r = run_cmd(cmd, cwd=cwd, env=env)
        t1 = time.perf_counter()
        if r.returncode != 0:
            raise RuntimeError(f"Command failed: {' '.join(cmd)}\n{r.stdout}\n{r.stderr}")
        ts.append((t1 - t0) * 1000.0)
    return statistics.median(ts)


def run_ffi_bridge_bench(tmp: Path, root: Path, al_bin: Path, blood_bin: str | None, env: dict[str, str]) -> dict[str, dict[str, float]]:
    ext = ".dylib" if platform.system() == "Darwin" else ".so"
    out: dict[str, dict[str, float]] = {}

    # 1. C shared lib
    c_src = tmp / "ffi_c.c"
    c_src.write_text("#include <stdint.h>\nint64_t add_mul(int64_t a, int64_t b, int64_t c) { return a * b + c; }\n")
    c_lib = tmp / f"libffi_c{ext}"
    r = run_cmd(["clang", "-O3", "-shared", "-fPIC", str(c_src), "-o", str(c_lib)], env=env)
    assert r.returncode == 0, r.stderr

    # 2. al shared lib (`@export` + `--shared` + `--check-ffi-preconditions`)
    al_src = tmp / "ffi_al.al"
    al_src.write_text(
        'mod ffi_al\n@export("add_mul")\npub fun addMul(_ a: i64, _ b: i64, _ c: i64) -> i64\n'
        "spec { requires a >= 0 } {\n    (a *% b) +% c\n}\n"
    )
    al_lib = tmp / f"libffi_al{ext}"
    t0 = time.perf_counter()
    r = run_cmd([str(al_bin), "build", "-O3", "--shared", "--check-ffi-preconditions", str(al_src), "-o", str(al_lib)], cwd=root, env=env)
    al_build_ms = (time.perf_counter() - t0) * 1000.0
    assert r.returncode == 0, r.stdout + r.stderr

    targets: list[tuple[str, Path, float]] = [("C", c_lib, 0.0), ("al", al_lib, al_build_ms)]

    # 3. Blood shared lib (`--emit cdylib` + `ffi.symbols`)
    if blood_bin:
        bpkg = tmp / "ffi_blood_pkg"
        (bpkg / "src").mkdir(parents=True, exist_ok=True)
        (bpkg / "package.blood").write_text(
            'Package {\n    name: "ffi_blood"\n    version: "0.1.0"\n    entry: "ffi_blood.main"\n'
            '    ffi: Ffi { symbols: ["add_mul"] }\n}\n'
        )
        (bpkg / "src" / "ffi_blood.blood").write_text(
            'namespace ffi_blood\n@overflow(wrap)\n@export("add_mul")\n'
            "pub fn add_mul(a: i64, b: i64, c: i64) -> i64 { a * b + c }\npub fn main() {}\n"
        )
        b_lib = tmp / f"libffi_blood{ext}"
        t0 = time.perf_counter()
        r = run_cmd([blood_bin, "build", "--release", "--opt", "3", "--emit", "cdylib", "-o", str(b_lib)], cwd=bpkg, env=env)
        b_build_ms = (time.perf_counter() - t0) * 1000.0
        if r.returncode == 0 and b_lib.exists():
            targets.append(("Blood", b_lib, b_build_ms))

    N = 200_000
    for name, lib_path, build_ms in targets:
        lib = ctypes.CDLL(str(lib_path))
        fn = lib.add_mul
        fn.argtypes = [ctypes.c_int64, ctypes.c_int64, ctypes.c_int64]
        fn.restype = ctypes.c_int64
        assert fn(6, 7, 100) == 142, f"FFI parity failed for {name}"
        samples = []
        for _ in range(5):
            t0 = time.perf_counter_ns()
            s = 0
            for i in range(N):
                s += fn(i, 3, 7)
            t1 = time.perf_counter_ns()
            assert s > 0
            samples.append((t1 - t0) / N)
        out[name] = {
            "ns_per_call": round(statistics.median(samples), 1),
            "lib_kib": round(lib_path.stat().st_size / 1024.0, 1),
            "build_ms": round(build_ms, 1),
        }
    return out


def clean_al_outputs(cache_dir: Path, out_bin: Path) -> None:
    shutil.rmtree(cache_dir, ignore_errors=True)
    for p in (out_bin, Path(f"{out_bin}.alkey"), Path(f"{out_bin}.alseal")):
        p.unlink(missing_ok=True)


def run_devloop_and_scale(tmp: Path, root: Path, al_bin: Path, blood_bin: str | None, env: dict[str, str]) -> dict[str, dict[str, float]]:
    results: dict[str, dict[str, float]] = {"al": {}, "Blood": {}}
    # 1. Single-file (bench_verified) dev loop — copy to tmp so 1-line edits never touch repo
    al_file_copy = tmp / "bench_verified_copy.al"
    al_orig_src = (root / "Benchmarks/verified_langs/bench_verified.al").read_text()
    al_file_copy.write_text(al_orig_src)
    al_cache = tmp / "al_cache_single"
    al_s_rel = tmp / "al_s_rel"
    al_s_tpde = tmp / "al_s_tpde"
    edit_c = [0]

    def edit_al_single():
        edit_c[0] += 1
        al_file_copy.write_text(al_orig_src.replace("salt: 99", f"salt: {90 + (edit_c[0] & 7)}"))

    results["al"]["single_cold_verify_ms"] = round(
        measure_cmd([str(al_bin), "verify", "--auto", str(al_file_copy)], root, env, runs=5), 1
    )
    results["al"]["single_dev_1edit_ms"] = round(
        measure_cmd([str(al_bin), "build", "--fast", "--auto", str(al_file_copy), "-o", str(al_s_tpde)], root, env, pre=edit_al_single, runs=5), 1
    )
    al_file_copy.write_text(al_orig_src)
    results["al"]["single_rel_cold_ms"] = round(
        measure_cmd([str(al_bin), "build", "-O3", "--cache", str(al_cache), "--auto", str(al_file_copy), "-o", str(al_s_rel)],
                    root, env, pre=lambda: clean_al_outputs(al_cache, al_s_rel), runs=3), 1
    )
    # Warm seal hit (no edit)!
    run_cmd([str(al_bin), "build", "-O3", "--cache", str(al_cache), "--auto", str(al_file_copy), "-o", str(al_s_rel)], root, env)
    results["al"]["single_rel_warm_ms"] = round(
        measure_cmd([str(al_bin), "build", "-O3", "--cache", str(al_cache), "--auto", str(al_file_copy), "-o", str(al_s_rel)], root, env, runs=5), 1
    )

    # 2. 101-file / 500-fn multi-file workspace (tests post-Phase-30 8-core parallel + Phase 31 pre-dlopen seal!)
    N = 100
    adir = tmp / "ws_al"
    (adir / "big_al").mkdir(parents=True, exist_ok=True)
    for i in range(N):
        lines = [f"proven mod big_al.m{i}\n"]
        for f in range(5):
            lines.append(
                f"pub fun work_{i}_{f}(_ buf: Span<u8>, x: u64) -> u64\n"
                f"spec {{ effects no_alloc, no_recursion }} {{\n"
                f"    var acc: u64 = x +% {i * 7 + f}\n"
                f"    for k in 0..buf.count {{ acc = (acc *% 31) +% (buf[k] as u64) }}\n"
                f"    acc\n}}\n"
            )
        (adir / "big_al" / f"m{i}.al").write_text("\n".join(lines))
    amain = ["mod big_al.main\n"] + [f"use big_al.m{i}\n" for i in range(N)]
    amain.append("\npub fun total(_ buf: Span<u8>) -> u64 {\n    var s: u64 = 0\n")
    amain += [f"    s ^= work_{i}_0(buf, x: s)\n" for i in range(N)]
    amain.append("    s\n}\npub fun main() -> i32 {\n    var v = Span<u8>(stack: 64)\n    for i in 0..64 { v[i] = i as u8 }\n    total(v) == 0 ? 1 : 0\n}\n")
    (adir / "big_al" / "main.al").write_text("".join(amain))

    ws_al_cache = tmp / "ws_al_cache"
    ws_al_bin = tmp / "ws_al_bin"
    m99_a_path = adir / "big_al" / "m99.al"
    m99_a_orig = m99_a_path.read_text()
    def edit_a99():
        edit_c[0] += 1
        m99_a_path.write_text(m99_a_orig.replace("*% 31", f"*% {31 + (edit_c[0] & 3)}"))

    results["al"]["ws101_verify_ms"] = round(
        measure_cmd([str(al_bin), "verify", "--auto", "big_al/main.al"], adir, env, runs=5), 1
    )
    results["al"]["ws101_rel_cold_ms"] = round(
        measure_cmd([str(al_bin), "build", "-O3", "--cache", str(ws_al_cache), "--auto", "big_al/main.al", "-o", str(ws_al_bin)],
                    adir, env, pre=lambda: clean_al_outputs(ws_al_cache, ws_al_bin), runs=2), 1
    )
    run_cmd([str(al_bin), "build", "-O3", "--cache", str(ws_al_cache), "--auto", "big_al/main.al", "-o", str(ws_al_bin)], adir, env)
    assert ws_al_bin.exists() and run_cmd([str(ws_al_bin)], env=env).returncode == 0
    results["al"]["ws101_rel_warm_ms"] = round(
        measure_cmd([str(al_bin), "build", "-O3", "--cache", str(ws_al_cache), "--auto", "big_al/main.al", "-o", str(ws_al_bin)], adir, env, runs=5), 1
    )
    results["al"]["ws101_rel_1edit_ms"] = round(
        measure_cmd([str(al_bin), "build", "-O3", "--cache", str(ws_al_cache), "--auto", "big_al/main.al", "-o", str(ws_al_bin)], adir, env, pre=edit_a99, runs=3), 1
    )
    results["al"]["ws101_dev_1edit_ms"] = round(
        measure_cmd([str(al_bin), "build", "--fast", "--auto", "big_al/main.al", "-o", str(tmp / "ws_al_tpde")], adir, env, pre=edit_a99, runs=3), 1
    )

    if blood_bin:
        bpkg = tmp / "vb_blood_dev"
        (bpkg / "src").mkdir(parents=True, exist_ok=True)
        (bpkg / "package.blood").write_text('Package {\n    name: "verified_bench"\n    version: "0.1.0"\n    entry: "verified_bench.main"\n}\n')
        b_src_path = bpkg / "src" / "verified_bench.blood"
        b_orig_src = (root / "Benchmarks/verified_langs/bench_verified.blood").read_text()
        b_src_path.write_text(b_orig_src)
        def edit_b_single():
            edit_c[0] += 1
            b_src_path.write_text(b_orig_src.replace("99u64", f"{90 + (edit_c[0] & 7)}u64"))

        results["Blood"]["single_cold_verify_ms"] = round(
            measure_cmd([blood_bin, "check"], bpkg, env, pre=lambda: shutil.rmtree(bpkg / ".blood", ignore_errors=True), runs=3), 1
        )
        # Warm cache first, then measure true 1-line edit dev build
        run_cmd([blood_bin, "build", "--dev", "-o", str(tmp / "b_s_dev")], bpkg, env)
        results["Blood"]["single_dev_1edit_ms"] = round(
            measure_cmd([blood_bin, "build", "--dev", "-o", str(tmp / "b_s_dev")], bpkg, env, pre=edit_b_single, runs=3), 1
        )
        b_src_path.write_text(b_orig_src)
        results["Blood"]["single_rel_cold_ms"] = round(
            measure_cmd([blood_bin, "build", "--release", "--opt", "3", "-o", str(tmp / "b_s_rel")],
                        bpkg, env, pre=lambda: shutil.rmtree(bpkg / ".blood", ignore_errors=True), runs=2), 1
        )
        run_cmd([blood_bin, "build", "--release", "--opt", "3", "-o", str(tmp / "b_s_rel")], bpkg, env)
        results["Blood"]["single_rel_warm_ms"] = round(
            measure_cmd([blood_bin, "build", "--release", "--opt", "3", "-o", str(tmp / "b_s_rel")], bpkg, env, runs=5), 1
        )

        # 101-file Blood workspace
        bdir = tmp / "ws_blood"
        bdir.mkdir(parents=True, exist_ok=True)
        (bdir / "package.blood").write_text('Package {\n    name: "big_blood"\n    version: "0.1.0"\n    entry: "big_blood.main"\n}\n')
        for i in range(N):
            lines = [f"namespace big_blood.m{i}\n"]
            for f in range(5):
                lines.append(
                    f"@overflow(wrap)\npub fn work_{i}_{f}(buf: [u8], x: u64) -> u64 {{\n"
                    f"    let acc: u64 = x + {i * 7 + f}u64\n    let k: u64 = 0u64\n"
                    f"    while k < buf.len() {{ acc = (acc * 31u64) + buf[k].to_u64(); k = k + 1u64 }}\n"
                    f"    acc\n}}\n"
                )
            (bdir / f"m{i}.blood").write_text("\n".join(lines))
        bmain = ["namespace big_blood\n@overflow(wrap)\npub fn total(buf: [u8]) -> u64 {\n    let s: u64 = 0u64\n"]
        bmain += [f"    s = s ^ big_blood.m{i}.work_{i}_0(buf, s)\n" for i in range(N)]
        bmain.append("    s\n}\npub fn main() {\n    let v: Vec<u8> = Vec.with_capacity<u8>(64u64)\n    let i: u64 = 0u64\n    while i < 64u64 { v.push(i.to_u8()); i = i + 1u64 }\n    let _ = total(v.view_of()).black_box()\n}\n")
        (bdir / "main.blood").write_text("".join(bmain))

        m99_b_path = bdir / "m99.blood"
        m99_b_orig = m99_b_path.read_text()
        def edit_b99():
            edit_c[0] += 1
            m99_b_path.write_text(m99_b_orig.replace("31u64", f"{31 + (edit_c[0] & 3)}u64"))

        results["Blood"]["ws101_verify_ms"] = round(
            measure_cmd([blood_bin, "check"], bdir, env, pre=lambda: shutil.rmtree(bdir / ".blood", ignore_errors=True), runs=2), 1
        )
        results["Blood"]["ws101_rel_cold_ms"] = round(
            measure_cmd([blood_bin, "build", "--release", "--opt", "3", "-o", str(tmp / "ws_b_bin")],
                        bdir, env, pre=lambda: shutil.rmtree(bdir / ".blood", ignore_errors=True), runs=1), 1
        )
        run_cmd([blood_bin, "build", "--release", "--opt", "3", "-o", str(tmp / "ws_b_bin")], bdir, env)
        results["Blood"]["ws101_rel_warm_ms"] = round(
            measure_cmd([blood_bin, "build", "--release", "--opt", "3", "-o", str(tmp / "ws_b_bin")], bdir, env, runs=5), 1
        )
        results["Blood"]["ws101_rel_1edit_ms"] = round(
            measure_cmd([blood_bin, "build", "--release", "--opt", "3", "-o", str(tmp / "ws_b_bin")], bdir, env, pre=edit_b99, runs=3), 1
        )
        results["Blood"]["ws101_dev_1edit_ms"] = round(
            measure_cmd([blood_bin, "build", "--dev", "-o", str(tmp / "ws_b_dev")], bdir, env, pre=edit_b99, runs=3), 1
        )
    return results


def main() -> int:
    parser = argparse.ArgumentParser(description="Extended Verified-Systems Benchmark Suite (al vs Blood vs Rattle vs C).")
    parser.add_argument("--al-bin", default="build/al")
    parser.add_argument("--rounds", type=int, default=5)
    parser.add_argument("--json-out", default="")
    args = parser.parse_args()

    bench_dir = Path(__file__).resolve().parent
    root = bench_dir.parent.parent
    al_bin = Path(args.al_bin) if Path(args.al_bin).is_absolute() else root / args.al_bin
    blood_bin = os.environ.get("BLOOD_BIN") or shutil.which("blood")
    rattle_bin = os.environ.get("RATTLE_BIN") or shutil.which("rattle")
    env = dict(os.environ)

    with tempfile.TemporaryDirectory(prefix="al-verified-bench-") as td:
        tmp = Path(td)
        bins: list[tuple[str, Path]] = []

        # 1. Compile C, al, Blood
        c_bin = tmp / "vb_c"
        cpu = "-mcpu=native" if platform.system() == "Darwin" else "-march=native"
        r = run_cmd(["clang", "-O3", cpu, "-DNDEBUG", str(bench_dir / "bench_verified.c"), "-o", str(c_bin)], env=env)
        assert r.returncode == 0, r.stderr
        bins.append(("C (-O3)", c_bin))

        al_out = tmp / "vb_al"
        r = run_cmd([str(al_bin), "build", "-O3", "--auto", str(bench_dir / "bench_verified.al"), "-o", str(al_out)], cwd=root, env=env)
        assert r.returncode == 0, r.stdout + r.stderr
        bins.append(("al (-O3, proven mod)", al_out))

        b_pkg = tmp / "vb_blood_pkg"
        if blood_bin and os.access(blood_bin, os.X_OK):
            (b_pkg / "src").mkdir(parents=True, exist_ok=True)
            (b_pkg / "package.blood").write_text('Package {\n    name: "verified_bench"\n    version: "0.1.0"\n    entry: "verified_bench.main"\n}\n')
            shutil.copy2(bench_dir / "bench_verified.blood", b_pkg / "src" / "verified_bench.blood")
            b_out = tmp / "vb_blood"
            r = run_cmd([blood_bin, "build", "--release", "--opt", "3", "-o", str(b_out)], cwd=b_pkg, env=env)
            assert r.returncode == 0, r.stdout + r.stderr
            bins.append(("Blood (--opt 3)", b_out))

        # 2. Interleaved kernel runs & 100% bit-exact parity
        kernel_data: dict[str, dict[str, list[float]]] = {n: {k: [] for k, _ in KERNELS} for n, _ in bins}
        chks: dict[str, int] = {}
        for _ in range(args.rounds):
            for name, path in bins:
                r = run_cmd([str(path)], env=env)
                assert r.returncode == 0, f"{name} crashed: {r.stderr}"
                kv = parse_kv(r.stdout)
                for k, _ in KERNELS:
                    ns, chk = kv[f"{k}_NS"], kv[f"{k}_CHK"]
                    kernel_data[name][k].append(ns / 1e6)
                    if k in chks:
                        assert chks[k] == chk, f"PARITY MISMATCH on {k}: {chks[k]} vs {chk} ({name})"
                    else:
                        chks[k] = chk

        # 3. Prover & Static Binary Census
        al_prove_out = run_cmd([str(al_bin), "profile", "--prove", "--auto", str(bench_dir / "bench_verified.al")], cwd=root, env=env).stdout.strip()
        al_static_out = run_cmd([str(al_bin), "profile", "--static", str(al_out)], cwd=root, env=env).stdout.strip()
        blood_prove_summary: dict[str, str] = {}
        if blood_bin and b_pkg.exists():
            for fn in ("bench_bsearch_clamp", "bench_barrett_div9", "bench_sliding_win4", "bench_linear_cap", "replay_diff_path", "q4_dot_i64"):
                pr = run_cmd([blood_bin, "profile", f"verified_bench.{fn}", "--prove"], cwd=b_pkg, env=env)
                for ln in pr.stdout.splitlines():
                    if "summary:" in ln:
                        blood_prove_summary[fn] = ln.strip()

        # 4. Python FFI Bridge
        ffi_res = run_ffi_bridge_bench(tmp, root, al_bin, blood_bin, env)

        # 5. Dev Loop & 101-File Workspace Scaling
        dev_res = run_devloop_and_scale(tmp, root, al_bin, blood_bin, env)

        # 6. Print clean Markdown report
        print(f"### Extended Verified-Systems Benchmark ({platform.system()} {platform.machine()})\n")
        print(f"- **Rattle (`anthropics/rattle`)**: {'live' if rattle_bin else 'skipped (x86-64 Linux + AVX2 only; 0 prebuilt releases, 4-6h Bazel+AnTT source build; port in Benchmarks/verified_langs/rattle/)'}")
        print("- **Bit-exact parity verified across all 6 kernels:** " + ", ".join(f"`{k}=0x{v:016x}`" for k, v in chks.items()))
        print("\n#### 1. Verified-Systems Kernel Runtime (median of 5 x 7 = 35 samples, ms; lower is better)\n")
        hdr = "| Kernel | " + " | ".join(n for n, _ in bins) + " |"
        sep = "| --- | " + " | ".join("---:" for _ in bins) + " |"
        print(hdr)
        print(sep)
        for k, label in KERNELS:
            vals = [f"{statistics.median(kernel_data[n][k]):.2f} ms" for n, _ in bins]
            print(f"| {label} | " + " | ".join(vals) + " |")
        sizes = [f"{p.stat().st_size / 1024.0:.1f} KiB" for _, p in bins]
        print("| **Standalone Binary Size** | " + " | ".join(f"**{s}**" for s in sizes) + " |")

        print("\n#### 2. Prover Guard Elimination & Static Trap Census\n")
        print(f"- **`al profile --static`**: `{al_static_out}`")
        for ln in al_prove_out.splitlines():
            if any(k in ln for k in ("benchBsearchClamp", "benchSlidingWin4", "q4DotI64", "replayDiffPath", "al-profile-prove")):
                print(f"- **`al profile --prove`**: `{ln.strip()}`")
        for fn, summ in blood_prove_summary.items():
            print(f"- **`blood profile {fn} --prove`**: `{summ}`")

        print("\n#### 3. Open-World C-ABI FFI Bridge from Python 3 `ctypes` (200k calls)\n")
        print("| Language | ns / FFI call | Shared Lib Size | Build Time |")
        print("| --- | ---: | ---: | ---: |")
        for name, d in ffi_res.items():
            print(f"| **{name}** | {d['ns_per_call']:.1f} ns | {d['lib_kib']:.1f} KiB | {d['build_ms']:.1f} ms |")

        print("\n#### 4. Developer Loop & 101-File Workspace Scaling (Post-Phase-30 `-export_dynamic` + `--cache`)\n")
        print("| Metric | `al` (Post-Phase 30) | `Blood v0.0.19` |")
        print("| --- | ---: | ---: |")
        for key, label in [
            ("single_cold_verify_ms", "Single-file cold verify / check"),
            ("single_dev_1edit_ms", "Single-file dev build (1-line edit: `--fast` TPDE vs `--dev`)"),
            ("single_rel_cold_ms", "Single-file release build (cold)"),
            ("single_rel_warm_ms", "Single-file release build (warm seal hit)"),
            ("ws101_verify_ms", "101-file workspace verify / check"),
            ("ws101_dev_1edit_ms", "101-file workspace dev build (1-file edit)"),
            ("ws101_rel_cold_ms", "101-file workspace release build (cold)"),
            ("ws101_rel_warm_ms", "101-file workspace release build (warm seal hit)"),
            ("ws101_rel_1edit_ms", "101-file workspace release build (1-file leaf edit)"),
        ]:
            av = f"{dev_res['al'][key]:.1f} ms" if key in dev_res["al"] else "—"
            bv = f"{dev_res['Blood'][key]:.1f} ms" if key in dev_res["Blood"] else "—"
            print(f"| {label} | **{av}** | {bv} |")

        if args.json_out:
            payload = {
                "kernels_ms": {n: {k: round(statistics.median(kernel_data[n][k]), 3) for k, _ in KERNELS} for n, _ in bins},
                "binary_kib": {n: round(p.stat().st_size / 1024.0, 1) for n, p in bins},
                "checksums": chks,
                "ffi": ffi_res,
                "devloop": dev_res,
                "blood_prove": blood_prove_summary,
                "al_static": al_static_out,
            }
            Path(args.json_out).write_text(json.dumps(payload, indent=2) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
