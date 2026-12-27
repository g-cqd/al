#!/usr/bin/env python3
"""
Comprehensive Cross-Language & al-Evolution Benchmark Suite powered by `al-bench 0.4.0`.

Part 1: Benchmarks `al` (`proven mod`) against all README languages (C, C++20, Rust, Go, Zig,
        Swift, plus optional Blood) across 8 bit-exact scenarios (`LOG`, `JSON`, `HASH`,
        `BSEARCH`, `PROTO`, `SORT`, `MATMUL`, `CHACHA`) using `al-bench matrix -i --sort --chart`.
Part 2: Benchmarks `al HEAD` against the latest released version (`v0.52.0` @ `093973af`, or
        `--baseline-rev <git-rev>`) in an isolated temp git worktree across:
        - The same 8 cross-language scenarios (`suite.al`)
        - 8 verified stdlib crypto/encoding/parsing kernels (`stdlib_evo.al`)
        - 5 compiler & toolchain scenarios (`--fast`, `-O3` cold, `$PATH --cache` warm, `verify`, `lint`)
Part 3: Measures post-`v0.52.0` new capabilities (`: Codable` zero-alloc vs legacy, `SmtWorkspace`,
        `Ed25519`, `ECDSA P-256`, `Blake2s`, `SHA-512`, `XChaCha20-Poly1305`, `LPM`).
"""

from __future__ import annotations

import argparse
import json
import os
import platform
import shutil
import statistics
import subprocess
import sys
import tempfile
from datetime import datetime, timezone
from pathlib import Path

WORKLOADS = ["LOG", "JSON", "HASH", "BSEARCH", "PROTO", "SORT", "MATMUL", "CHACHA"]
STDLIB_WORKLOADS = [
    "PROTO_INDEX", "JSON_TAPE", "TOML_SCAN", "SHA256_64K",
    "CHACHA_POLY_16K", "TLS13_16K", "X25519", "ARGON2_1M",
]


def run_cmd(cmd: list[str], cwd: Path | None = None, env: dict[str, str] | None = None) -> subprocess.CompletedProcess[str]:
    return subprocess.run(cmd, cwd=cwd, env=env, text=True, capture_output=True, check=False)


def tool_version(cmd: list[str]) -> str:
    try:
        r = run_cmd(cmd)
        lines = (r.stdout or r.stderr).strip().splitlines()
        return lines[0] if lines else "unknown"
    except OSError:
        return "unavailable"


def cpu_flag() -> str:
    return "-mcpu=native" if platform.system() == "Darwin" else "-march=native"


def parse_kv_lines(text: str, prefix: str) -> tuple[dict[str, float], dict[str, str]]:
    ns_map: dict[str, float] = {}
    chk_map: dict[str, str] = {}
    for line in text.splitlines():
        if line.startswith(prefix):
            parts = dict(tok.split("=", 1) for tok in line.split() if "=" in tok)
            name = parts[prefix.rstrip("=")]
            ns_map[name] = int(parts["NS"]) / 1e6
            chk_map[name] = parts["CHK"]
    return ns_map, chk_map


def run_per_workload_medians(bins: list[tuple[str, Path]], prefix: str, keys: list[str], reps: int = 3) -> tuple[dict[str, dict[str, float]], dict[str, str]]:
    samples: dict[str, dict[str, list[float]]] = {name: {k: [] for k in keys} for name, _ in bins}
    ref_chk: dict[str, str] = {}
    for rep in range(reps):
        rot = rep % len(bins)
        for step in range(len(bins)):
            name, path = bins[(rot + step) % len(bins)]
            r = run_cmd([str(path)])
            if r.returncode != 0:
                raise RuntimeError(f"{name} failed (rc={r.returncode}): {r.stdout}\n{r.stderr}")
            ns_map, chk_map = parse_kv_lines(r.stdout, prefix)
            if not ref_chk:
                ref_chk = chk_map
            else:
                for k in keys:
                    if chk_map.get(k) != ref_chk.get(k):
                        raise RuntimeError(f"Checksum mismatch on {name} {k}: {chk_map.get(k)} != {ref_chk.get(k)}")
            for k in keys:
                samples[name][k].append(ns_map[k])
    medians = {name: {k: statistics.median(samples[name][k]) for k in keys} for name, _ in bins}
    return medians, ref_chk


def run_al_bench_matrix(
    al_bench: Path,
    cmds: list[tuple[str, str]],
    rounds: int,
    warmup: int,
    tmp: Path,
    tag: str,
    sort_fastest: bool = True,
    prepare: str | None = None,
) -> tuple[list[dict[str, object]], str]:
    j_path = tmp / f"{tag}.json"
    m_path = tmp / f"{tag}.md"
    c_path = tmp / f"{tag}.csv"
    argv = [
        str(al_bench), "matrix", "-i", "--chart",
        "--warmup", str(warmup),
        "--rounds", str(rounds),
        "--export-json", str(j_path),
        "--export-md", str(m_path),
        "--export-csv", str(c_path),
    ]
    if sort_fastest:
        argv.append("--sort")
    if prepare:
        argv.extend(["--prepare", prepare])
    for label, cmd in cmds:
        argv.extend(["--cmd", f"{label}:{cmd}"])
    r = run_cmd(argv)
    if r.returncode != 0:
        raise RuntimeError(f"al-bench matrix ({tag}) failed (rc={r.returncode}):\n{r.stdout}\n{r.stderr}")
    data = json.loads(j_path.read_text(encoding="utf-8"))
    return data, r.stdout


def compile_cross_lang(comp_dir: Path, root: Path, tmp: Path, al_bin: Path) -> tuple[list[tuple[str, Path, str]], list[str]]:
    specs = [
        ("al", str(al_bin), [str(al_bin), "build", "-O3", "--auto", str(comp_dir / "suite.al"), "-o", str(tmp / "suite_al")], [str(al_bin), "--version"]),
        ("C", "clang", ["clang", "-O3", cpu_flag(), str(comp_dir / "suite.c"), "-o", str(tmp / "suite_c")], ["clang", "--version"]),
        ("C++20", "clang++", ["clang++", "-std=c++20", "-O3", cpu_flag(), str(comp_dir / "suite.cpp"), "-o", str(tmp / "suite_cpp")], ["clang++", "--version"]),
        ("Rust", "rustc", ["rustc", "--edition=2021", "-C", "opt-level=3", "-C", "target-cpu=native", str(comp_dir / "suite.rs"), "-o", str(tmp / "suite_rs")], ["rustc", "--version"]),
        ("Zig", "zig", ["zig", "build-exe", "-lc", "-OReleaseFast", "-mcpu=native", str(comp_dir / "suite.zig"), f"-femit-bin={tmp / 'suite_zig'}"], ["zig", "version"]),
        ("Swift", "swiftc", ["swiftc", "-O", "-whole-module-optimization", str(comp_dir / "suite.swift"), "-o", str(tmp / "suite_swift")], ["swiftc", "--version"]),
        ("Go", "go", ["go", "build", "-o", str(tmp / "suite_go"), str(comp_dir / "suite.go")], ["go", "version"]),
    ]
    built: list[tuple[str, Path, str]] = []
    skipped: list[str] = []
    for name, exe, cmd, ver_cmd in specs:
        found = Path(exe) if "/" in exe else shutil.which(exe)
        if not found:
            skipped.append(f"{name} ({exe} missing)")
            continue
        r = run_cmd(cmd, cwd=root)
        if r.returncode != 0:
            raise RuntimeError(f"Failed to build {name}:\n{r.stdout}\n{r.stderr}")
        out = Path(cmd[-1].replace("-femit-bin=", "")) if name == "Zig" else Path(cmd[cmd.index("-o") + 1])
        built.append((name, out, tool_version(ver_cmd)))

    # Blood (`anomalyco/blood`, macOS arm64 + Linux x86_64/arm64)
    blood_src = comp_dir / "suite.blood"
    blood_exe = os.environ.get("BLOOD_BIN") or shutil.which("blood")
    if blood_src.exists() and blood_exe and os.access(blood_exe, os.X_OK):
        bpkg = tmp / "blood_pkg"
        (bpkg / "src").mkdir(parents=True, exist_ok=True)
        (bpkg / "package.blood").write_text(
            'Package {\n    name: "comp_suite"\n    version: "0.1.0"\n    entry: "comp_suite.main"\n}\n',
            encoding="utf-8",
        )
        shutil.copy2(blood_src, bpkg / "src" / "comp_suite.blood")
        blood_out = tmp / "suite_blood"
        rb = run_cmd([blood_exe, "build", "--release", "--opt", "3", "-o", str(blood_out)], cwd=bpkg)
        if rb.returncode != 0:
            raise RuntimeError(f"Failed to build Blood:\n{rb.stdout}\n{rb.stderr}")
        built.append(("Blood", blood_out, tool_version([blood_exe, "--version"])))
    else:
        skipped.append("Blood (blood not installed, optional)")

    # Rattle (`anthropics/rattle`, x86-64 Linux with AVX2 only)
    rattle_src = comp_dir / "suite.rt"
    rattle_exe = os.environ.get("RATTLE_BIN") or shutil.which("rattle")
    rattle_lib = os.environ.get("RATTLE_LIB_DIR", "")
    if rattle_src.exists() and rattle_exe and os.access(rattle_exe, os.X_OK) and platform.system() == "Linux" and platform.machine() == "x86_64":
        rattle_out = tmp / "suite_rattle"
        rt_cmd = [rattle_exe, "build", "--unproved", "--crate-name", "comp_suite", "--output", str(rattle_out)]
        lib_crates = ["core", "os", "access", "heap", "global", "alloc", "std"]
        if rattle_lib and all((Path(rattle_lib) / c / f"{c}.rti").exists() for c in lib_crates):
            rt_cmd.extend(["--library-crates", ",".join(lib_crates)])
            for c in lib_crates:
                rt_cmd.append(f"{c}={Path(rattle_lib) / c / f'{c}.rti'}")
            rt_cmd.append(f"comp_suite={rattle_src},core,std")
        else:
            rt_cmd.append(str(rattle_src))
        rr = run_cmd(rt_cmd, cwd=root)
        if rr.returncode == 0 and rattle_out.exists():
            built.append(("Rattle", rattle_out, tool_version([rattle_exe, "--version"])))
        else:
            skipped.append(f"Rattle (build failed or stdlib .rti missing: {(rr.stderr or rr.stdout).strip()[:120]})")
    else:
        skipped.append("Rattle (x86-64 Linux + AVX2 only; run via benchmarks-x86_64.yml)")
    return built, skipped


def bootstrap_baseline_al(root: Path, rev: str, tmp: Path) -> tuple[Path, Path, str]:
    wt = tmp / "baseline_wt"
    r = run_cmd(["git", "worktree", "add", "--detach", str(wt), rev], cwd=root)
    if r.returncode != 0:
        raise RuntimeError(f"git worktree add {rev} failed:\n{r.stderr}")
    full_sha = run_cmd(["git", "rev-parse", "--short", "HEAD"], cwd=wt).stdout.strip()
    base_bin = wt / "build" / "al_base"
    b = run_cmd(["bash", "seed/bootstrap.sh", str(base_bin)], cwd=wt)
    if b.returncode != 0 or not base_bin.exists():
        raise RuntimeError(f"baseline bootstrap failed:\n{b.stdout}\n{b.stderr}")
    return wt, base_bin, full_sha


def fmt_ratio(base: float, cand: float) -> str:
    if cand <= 0.0:
        return "—"
    return f"{base / cand:.2f}×"


def main() -> int:
    ap = argparse.ArgumentParser(description="Comprehensive Cross-Language & al-Evolution Benchmark Suite")
    ap.add_argument("--al-bin", default=shutil.which("al") or "build/al")
    ap.add_argument("--al-bench", default=shutil.which("al-bench") or "build/al-bench")
    ap.add_argument("--baseline-rev", default="093973af", help="Git ref/SHA for latest released version (default: v0.52.0 @ 093973af)")
    ap.add_argument("--baseline-label", default="al v0.52.0")
    ap.add_argument("--rounds", type=int, default=7)
    ap.add_argument("--warmup", type=int, default=2)
    ap.add_argument("--skip-baseline", action="store_true")
    ap.add_argument("--out-md", default="Benchmarks/comprehensive/RESULTS.md")
    ap.add_argument("--out-json", default="Benchmarks/comprehensive/results.json")
    args = ap.parse_args()

    comp_dir = Path(__file__).resolve().parent
    root = comp_dir.parent.parent
    al_bin = Path(args.al_bin).resolve()
    al_bench = Path(args.al_bench).resolve()
    head_sha = run_cmd(["git", "rev-parse", "--short", "HEAD"], cwd=root).stdout.strip()
    cpu_name = run_cmd(["sysctl", "-n", "machdep.cpu.brand_string"]).stdout.strip() or platform.machine()
    os_desc = f"{platform.system()} {platform.release()} ({platform.machine()})"

    tmp = Path(tempfile.mkdtemp(prefix="al-comp-bench."))
    wt_path: Path | None = None
    head_wt: Path | None = None
    try:
        print(f"=== [1/4] Compiling & Parity-Checking 8-Scenario Cross-Language Suite ===")
        built, skipped = compile_cross_lang(comp_dir, root, tmp, al_bin)
        cl_bins = [(n, p) for n, p, _ in built]
        cl_per_w, cl_chks = run_per_workload_medians(cl_bins, "WORKLOAD=", WORKLOADS, reps=3)
        print("  Bit-exact 64-bit checksum parity verified across:", ", ".join(n for n, _, _ in built))

        print(f"=== [2/4] Running al-bench 0.4.0 Interleaved Cross-Language Matrix (rounds={args.rounds}) ===")
        cl_cmds = [(n, f"{p} >/dev/null") for n, p, _ in built]
        cl_matrix, cl_stdout = run_al_bench_matrix(al_bench, cl_cmds, rounds=args.rounds, warmup=args.warmup, tmp=tmp, tag="cross_lang", sort_fastest=True)
        print(cl_stdout)

        evo_results: dict[str, object] = {}
        if not args.skip_baseline:
            print(f"=== [3/4] Bootstrapping {args.baseline_label} ({args.baseline_rev}) & Benchmarking Evolution ===")
            wt_path, base_bin, base_sha = bootstrap_baseline_al(root, args.baseline_rev, tmp)
            base_ver = tool_version([str(base_bin), "--version"])
            head_ver = tool_version([str(al_bin), "--version"])

            # 3A: Same 8-scenario suite.al compiled by v0.52.0 (in its own worktree!) vs HEAD
            s_base = tmp / "suite_v052"
            s_head = tmp / "suite_head"
            env_base = dict(os.environ, AL_STD_DIR=str(wt_path / "std"))
            env_head = dict(os.environ, AL_STD_DIR=str(root / "std"))
            for lbl, bpath, outp, cdir, env in [
                (args.baseline_label, base_bin, s_base, wt_path, env_base),
                ("al HEAD", al_bin, s_head, root, env_head),
            ]:
                rc = run_cmd([str(bpath), "build", "-O3", "--auto", str(comp_dir / "suite.al"), "-o", str(outp)], cwd=cdir, env=env)
                if rc.returncode != 0:
                    raise RuntimeError(f"Failed building suite.al with {lbl}:\n{rc.stdout}\n{rc.stderr}")
            evo_suite_w, _ = run_per_workload_medians([(args.baseline_label, s_base), ("al HEAD", s_head)], "WORKLOAD=", WORKLOADS, reps=3)
            evo_suite_m, evo_suite_out = run_al_bench_matrix(
                al_bench, [(args.baseline_label, f"{s_base} >/dev/null"), ("al HEAD", f"{s_head} >/dev/null")],
                rounds=args.rounds, warmup=args.warmup, tmp=tmp, tag="evo_suite", sort_fastest=False,
            )
            print(evo_suite_out)

            # 3B: 8 verified stdlib kernels (compile each revision's own stdlib_evo.al when present so historical baselines match their std/)
            st_base = tmp / "stdlib_v052"
            st_head = tmp / "stdlib_head"
            base_std_evo = wt_path / "Benchmarks" / "comprehensive" / "stdlib_evo.al"
            for lbl, bpath, outp, cdir, env, src_evo in [
                (args.baseline_label, base_bin, st_base, wt_path, env_base, base_std_evo if base_std_evo.exists() else comp_dir / "stdlib_evo.al"),
                ("al HEAD", al_bin, st_head, root, env_head, comp_dir / "stdlib_evo.al"),
            ]:
                rc = run_cmd([str(bpath), "build", "-O3", "--auto", str(src_evo), "-o", str(outp)], cwd=cdir, env=env)
                if rc.returncode != 0:
                    raise RuntimeError(f"Failed building stdlib_evo.al with {lbl}:\n{rc.stdout}\n{rc.stderr}")
            evo_std_w, _ = run_per_workload_medians([(args.baseline_label, st_base), ("al HEAD", st_head)], "STDLIB=", STDLIB_WORKLOADS, reps=3)
            evo_std_m, evo_std_out = run_al_bench_matrix(
                al_bench, [(args.baseline_label, f"{st_base} >/dev/null"), ("al HEAD", f"{st_head} >/dev/null")],
                rounds=args.rounds, warmup=args.warmup, tmp=tmp, tag="evo_stdlib", sort_fastest=False,
            )
            print(evo_std_out)

            # 3C: Compiler & toolchain benchmarks (v0.52.0 vs HEAD) — both run from clean detached worktrees!
            head_wt = tmp / "head_wt"
            r_hwt = run_cmd(["git", "worktree", "add", "--detach", str(head_wt), "HEAD"], cwd=root)
            if r_hwt.returncode != 0:
                raise RuntimeError(f"git worktree add HEAD failed:\n{r_hwt.stderr}")
            pdir_b = tmp / "pbin_base"
            pdir_h = tmp / "pbin_head"
            pdir_b.mkdir()
            pdir_h.mkdir()
            shutil.copy2(base_bin, pdir_b / "al_base_path")
            shutil.copy2(al_bin, pdir_h / "al_head_path")
            c_base = tmp / "cache_base"
            c_head = tmp / "cache_head"
            run_cmd(["sh", "-c", f"cd '{wt_path}' && PATH='{pdir_b}:$PATH' al_base_path build -O3 --auto --cache '{c_base}' compiler/driver/al_cli.al -o '{tmp}/cli_b' >/dev/null 2>&1"])
            run_cmd(["sh", "-c", f"cd '{head_wt}' && PATH='{pdir_h}:$PATH' al_head_path build -O3 --auto --cache '{c_head}' compiler/driver/al_cli.al -o '{tmp}/cli_h' >/dev/null 2>&1"])

            tc_scenarios = [
                ("build --fast (self-host al_cli, 230 files)",
                 f"cd '{wt_path}' && exec '{base_bin}' build --fast --auto compiler/driver/al_cli.al -o '{tmp}/tc_fb' >/dev/null 2>&1",
                 f"cd '{head_wt}' && exec '{al_bin}' build --fast --auto compiler/driver/al_cli.al -o '{tmp}/tc_fh' >/dev/null 2>&1",
                 5, 1),
                ("build -O3 cold (stdlib_evo, 32 files)",
                 f"cd '{wt_path}' && exec '{base_bin}' build -O3 --auto '{comp_dir}/stdlib_evo.al' -o '{tmp}/tc_ob' >/dev/null 2>&1",
                 f"cd '{head_wt}' && exec '{al_bin}' build -O3 --auto '{comp_dir}/stdlib_evo.al' -o '{tmp}/tc_oh' >/dev/null 2>&1",
                 5, 1),
                ("build --cache warm via $PATH (al_cli, Merkle seal)",
                 f"cd '{wt_path}' && PATH='{pdir_b}:$PATH' exec al_base_path build -O3 --auto --cache '{c_base}' compiler/driver/al_cli.al -o '{tmp}/cli_b' >/dev/null 2>&1",
                 f"cd '{head_wt}' && PATH='{pdir_h}:$PATH' exec al_head_path build -O3 --auto --cache '{c_head}' compiler/driver/al_cli.al -o '{tmp}/cli_h' >/dev/null 2>&1",
                 7, 2),
                ("verify --auto (self-host al_cli)",
                 f"cd '{wt_path}' && exec '{base_bin}' verify --auto compiler/driver/al_cli.al >/dev/null 2>&1",
                 f"cd '{head_wt}' && exec '{al_bin}' verify --auto compiler/driver/al_cli.al >/dev/null 2>&1",
                 7, 2),
                ("lint compiler/ (all compiler .al files)",
                 f"cd '{wt_path}' && exec '{base_bin}' lint compiler/ >/dev/null 2>&1",
                 f"cd '{head_wt}' && exec '{al_bin}' lint compiler/ >/dev/null 2>&1",
                 7, 2),
            ]
            tc_rows = []
            for idx, (label, cmd_b, cmd_h, rds, wm) in enumerate(tc_scenarios):
                m_data, _ = run_al_bench_matrix(
                    al_bench, [(args.baseline_label, cmd_b), ("al HEAD", cmd_h)],
                    rounds=rds, warmup=wm, tmp=tmp, tag=f"tc_{idx}", sort_fastest=False,
                )
                tc_rows.append({"scenario": label, "baseline": m_data[0], "head": m_data[1]})

            evo_results = {
                "baseline_label": args.baseline_label,
                "baseline_sha": base_sha,
                "baseline_version": base_ver,
                "head_sha": head_sha,
                "head_version": head_ver,
                "suite_per_workload": evo_suite_w,
                "suite_matrix": evo_suite_m,
                "stdlib_per_workload": evo_std_w,
                "stdlib_matrix": evo_std_m,
                "toolchain": tc_rows,
            }

        print("=== [4/4] Measuring Post-v0.52.0 New Capabilities on HEAD ===")
        nf_bin = tmp / "new_features"
        rc_nf = run_cmd([str(al_bin), "build", "-O3", "--auto", str(comp_dir / "new_features_bench.al"), "-o", str(nf_bin)], cwd=root)
        if rc_nf.returncode != 0:
            raise RuntimeError(f"Failed building new_features_bench.al:\n{rc_nf.stdout}\n{rc_nf.stderr}")
        nf_runs: dict[str, list[int]] = {}
        nf_meta: dict[str, tuple[int, str]] = {}
        for _ in range(3):
            out = run_cmd([str(nf_bin)]).stdout
            for line in out.splitlines():
                if line.startswith("FEAT="):
                    p = dict(tok.split("=", 1) for tok in line.split() if "=" in tok)
                    nf_runs.setdefault(p["FEAT"], []).append(int(p["NS_PER_OP"]))
                    nf_meta[p["FEAT"]] = (int(p["ITERS"]), p["UNIT"])
        new_feats = [
            {"name": k, "ns_per_op": int(statistics.median(v)), "iters": nf_meta[k][0], "unit": nf_meta[k][1]}
            for k, v in nf_runs.items()
        ]

        # Build Markdown report
        ts_utc = datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M UTC")
        al_row = next(r for r in cl_matrix if r["name"] == "al")
        al_wall = float(al_row["wall_ms_median"])

        md: list[str] = [
            "# Comprehensive `al` Benchmark Report",
            "",
            f"- **Date:** {ts_utc}",
            f"- **Host:** {cpu_name} · {os_desc}",
            f"- **`al` HEAD:** `{head_sha}` (`{tool_version([str(al_bin), '--version'])}`)",
            f"- **Benchmarker:** `{tool_version([str(al_bench), '--version'])}` (`matrix -i --sort --chart`, rotated N-way round-robin interleaving, `rounds={args.rounds}`, `warmup={args.warmup}`)",
            f"- **Bit-exact 64-bit checksum parity:** 100% verified across all `{len(built)}` languages × `8` workloads",
            "",
            "## 1. Cross-Language 8-Scenario End-to-End Matrix (Powered by `al-bench 0.4.0`)",
            "",
            "Workloads: `LOG` (32 MiB), `JSON` (16 MiB), `HASH` (32 MiB), `BSEARCH` (2M queries), `PROTO` (500k varint/zigzag/fixed64), `SORT` (500k 64-bit radix), `MATMUL` (160×160×8 `f64`), `CHACHA` (16 MiB RFC 8439).",
            "",
            "| Rank | Language | Wall (ms ± 95% CI) | vs `al` | Energy (mJ) | Power (mW) | Instr (M) | IPC | Max Phys (MiB) | RSS (MiB) |",
            "|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|",
        ]
        for rank, row in enumerate(cl_matrix, 1):
            w = float(row["wall_ms_median"])
            moe = float(row["wall_ms_moe95"])
            ratio = w / al_wall if al_wall > 0 else 1.0
            ratio_s = "**1.00× (base)**" if row["name"] == "al" else f"{ratio:.2f}×"
            nm = f"**{row['name']}**" if row["name"] == "al" else str(row["name"])
            md.append(
                f"| {rank} | {nm} | {w:.2f} ± {moe:.2f} | {ratio_s} | "
                f"{float(row['energy_mj_median']):.2f} | {float(row['power_mw_median']):.0f} | "
                f"{float(row['instructions_median'])/1e6:.1f} | {float(row['ipc_median']):.2f} | "
                f"{float(row['max_phys_kib'])/1024:.1f} | {float(row['max_rss_kib'])/1024:.1f} |"
            )

        md.extend([
            "",
            "### Per-Scenario Median Compute Time (ms, interleaved 3×, bit-exact parity)",
            "",
            "| Language | " + " | ".join(WORKLOADS) + " | Sum (ms) |",
            "|---|" + "|".join(["---:"] * (len(WORKLOADS) + 1)) + "|",
        ])
        for row in cl_matrix:
            name = str(row["name"])
            vals = [cl_per_w[name][w] for w in WORKLOADS]
            nm = f"**{name}**" if name == "al" else name
            md.append(f"| {nm} | " + " | ".join(f"{v:.2f}" for v in vals) + f" | {sum(vals):.2f} |")

        if skipped:
            md.extend(["", f"_Skipped optional toolchains on this host: {', '.join(skipped)}_"])

        md.extend(["", "### Toolchains", ""])
        for name, _, ver in built:
            md.append(f"- **{name}:** `{ver}`")

        if evo_results:
            b_lbl = args.baseline_label
            b_sha = evo_results["baseline_sha"]
            md.extend([
                "",
                f"## 2. `al` Evolution: `{b_lbl}` (`{b_sha}`) vs `al HEAD` (`{head_sha}`)",
                "",
                "### 2A. End-to-End 8-Scenario Suite (`suite.al`) & 8-Kernel Verified Stdlib (`stdlib_evo.al`)",
                "",
                f"| Suite | `{b_lbl}` Wall (ms) | `HEAD` Wall (ms) | Speedup | `{b_lbl}` Energy (mJ) | `HEAD` Energy (mJ) | `{b_lbl}` Instr (M) | `HEAD` Instr (M) |",
                "|---|---:|---:|---:|---:|---:|---:|---:|",
            ])
            for sname, mat in [
                ("8-Scenario Systems (`suite.al`)", evo_results["suite_matrix"]),
                ("8-Kernel Verified Stdlib (`stdlib_evo.al`)", evo_results["stdlib_matrix"]),
            ]:
                b0, h0 = mat[0], mat[1]
                md.append(
                    f"| {sname} | {float(b0['wall_ms_median']):.2f} ± {float(b0['wall_ms_moe95']):.2f} | "
                    f"{float(h0['wall_ms_median']):.2f} ± {float(h0['wall_ms_moe95']):.2f} | "
                    f"**{fmt_ratio(float(b0['wall_ms_median']), float(h0['wall_ms_median']))}** | "
                    f"{float(b0['energy_mj_median']):.2f} | {float(h0['energy_mj_median']):.2f} | "
                    f"{float(b0['instructions_median'])/1e6:.1f} | {float(h0['instructions_median'])/1e6:.1f} |"
                )

            md.extend([
                "",
                "### 2B. Per-Kernel Verified Stdlib Comparison (`stdlib_evo.al`, bit-exact parity)",
                "",
                f"| Kernel | `{b_lbl}` (ms) | `HEAD` (ms) | Speedup |",
                "|---|---:|---:|---:|",
            ])
            for k in STDLIB_WORKLOADS:
                vb = evo_results["stdlib_per_workload"][b_lbl][k]
                vh = evo_results["stdlib_per_workload"]["al HEAD"][k]
                md.append(f"| `{k}` | {vb:.2f} | {vh:.2f} | **{fmt_ratio(vb, vh)}** |")

            md.extend([
                "",
                "### 2C. Compiler & Toolchain Evolution (`al-bench matrix -i`)",
                "",
                f"| Toolchain Scenario | `{b_lbl}` (ms) | `HEAD` (ms) | Speedup | `{b_lbl}` Energy (mJ) | `HEAD` Energy (mJ) | `{b_lbl}` Phys (MiB) | `HEAD` Phys (MiB) |",
                "|---|---:|---:|---:|---:|---:|---:|---:|",
            ])
            for tr in evo_results["toolchain"]:
                b0, h0 = tr["baseline"], tr["head"]
                md.append(
                    f"| {tr['scenario']} | {float(b0['wall_ms_median']):.2f} ± {float(b0['wall_ms_moe95']):.2f} | "
                    f"{float(h0['wall_ms_median']):.2f} ± {float(h0['wall_ms_moe95']):.2f} | "
                    f"**{fmt_ratio(float(b0['wall_ms_median']), float(h0['wall_ms_median']))}** | "
                    f"{float(b0['energy_mj_median']):.2f} | {float(h0['energy_mj_median']):.2f} | "
                    f"{float(b0['max_phys_kib'])/1024:.1f} | {float(h0['max_phys_kib'])/1024:.1f} |"
                )

        md.extend([
            "",
            f"## 3. New Post-`{args.baseline_label}` Capabilities on `HEAD` (`{head_sha}`)",
            "",
            "| Capability | Median Latency | Throughput / Notes |",
            "|---|---:|---|",
        ])
        nf_map = {x["name"]: x["ns_per_op"] for x in new_feats}
        for item in new_feats:
            nm = item["name"]
            ns = item["ns_per_op"]
            lat = f"{ns} ns" if ns < 2000 else f"{ns/1000:.2f} µs"
            note = f"{item['unit']}"
            if nm == "Codable.encodeJsonBytes" and "Legacy.JSONEncoder" in nf_map:
                note = f"**{nf_map['Legacy.JSONEncoder'] / max(ns, 1):.2f}× faster** than legacy `JSONEncoder` (0 heap allocs)"
            elif nm == "SmtSolver.reuseSlabs" and "SmtSolver.freshAlloc" in nf_map:
                note = f"**{nf_map['SmtSolver.freshAlloc'] / max(ns, 1):.2f}× faster** than fresh-alloc `checkScript`"
            elif nm == "Blake2s.64KiB":
                note = f"{(65536 / max(ns, 1)) * 1000 / 1.048576:.0f} MiB/s"
            elif nm == "SHA512.64KiB":
                note = f"{(65536 / max(ns, 1)) * 1000 / 1.048576:.0f} MiB/s"
            elif nm == "XChaCha20Poly1305.16KiB":
                note = f"{(16384 / max(ns, 1)) * 1000 / 1.048576:.0f} MiB/s"
            elif nm in ("Ed25519.sign", "ECDSA.P256.sign"):
                note = f"{1e9 / max(ns, 1):,.0f} signs/s (verified CT)"
            md.append(f"| `{nm}` | {lat} | {note} |")

        out_md = root / args.out_md
        out_json = root / args.out_json
        out_md.write_text("\n".join(md) + "\n", encoding="utf-8")
        out_json.write_text(json.dumps({
            "timestamp_utc": ts_utc,
            "host": {"cpu": cpu_name, "os": os_desc},
            "head_sha": head_sha,
            "cross_lang": {"matrix": cl_matrix, "per_workload_ms": cl_per_w, "checksums": cl_chks, "skipped": skipped},
            "evolution": evo_results,
            "new_features": new_feats,
        }, indent=2) + "\n", encoding="utf-8")
        print(f"\nWrote {out_md} and {out_json}")
        return 0
    finally:
        if wt_path is not None:
            run_cmd(["git", "worktree", "remove", "--force", str(wt_path)], cwd=root)
        if head_wt is not None:
            run_cmd(["git", "worktree", "remove", "--force", str(head_wt)], cwd=root)
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
