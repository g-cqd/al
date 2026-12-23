#!/usr/bin/env python3
"""
Cross-language real-world systems benchmark runner powered by `al-bench` (`std/bench/cli.al`).

1. Builds `build/al-bench` if missing using the pure-`al` compiler.
2. Compiles every available language (`al`, C, C++, Rust, Go, Zig, Swift, plus optional Blood) at peak release flags.
3. Runs each binary once to collect per-workload timings (`LOG`, `JSON`, `HASH`, `TS`) and
   enforce 100% bit-exact 64-bit checksum parity across all languages.
4. Drives `al-bench cmd` (paired SplitMix64 bootstrap 95% CIs, CPU time, and Peak RSS)
   comparing every language against `al` end-to-end.
"""

from __future__ import annotations

import argparse
import json
import os
import platform
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

WORKLOADS = [
    ("LOG", "HTTP Log Triage (32 MiB)", 33_554_432, "GB/s"),
    ("JSON", "JSON Structural Scan (16 MiB)", 16_777_216, "MB/s"),
    ("HASH", "Streaming FNV-1a Digest (32 MiB)", 33_554_432, "GB/s"),
    ("TS", "Time-Series Binary Search (2M queries)", 2_000_000, "Mq/s"),
]

CMD_LINE_RE = re.compile(
    r"^(cmd_[AB]):\s+([0-9.]+)\s+\+-\s+([0-9.]+)\s+ms\s+\(95% CI \[([0-9.]+),\s*([0-9.]+)\]\)"
    r"\s+\|\s+cpu=([0-9.]+)\s+ms\s+\(([0-9.]+)%\)\s+\|\s+rss=([0-9.]+)\s+KiB"
)
RATIO_RE = re.compile(r"^wall_B/A:\s+ratio=([0-9.]+)\s+\[([0-9.]+),\s*([0-9.]+)\]\s+\(([0-9.]+)x\)\s+->\s+(.+)$")


def run_cmd(cmd: list[str], cwd: Path | None = None) -> subprocess.CompletedProcess[str]:
    return subprocess.run(cmd, cwd=cwd, text=True, capture_output=True, check=False)


def tool_version(cmd: list[str]) -> str:
    try:
        res = run_cmd(cmd)
        out = (res.stdout or res.stderr).strip().splitlines()
        return out[0] if out else "unknown"
    except OSError:
        return "unavailable"


def cpu_flag() -> str:
    return "-mcpu=native" if platform.system() == "Darwin" else "-march=native"


def ensure_al_bench(root_dir: Path, al_bin: Path, al_bench: Path) -> Path:
    if al_bench.exists() and os.access(al_bench, os.X_OK):
        return al_bench
    al_bench.parent.mkdir(parents=True, exist_ok=True)
    res = run_cmd(
        [str(al_bin), "build", "--auto", "-O3", "-o", str(al_bench), str(root_dir / "std/bench/cli.al")],
        cwd=root_dir,
    )
    if res.returncode != 0:
        raise RuntimeError(f"Failed to build al-bench:\n{res.stdout}\n{res.stderr}")
    return al_bench


def compile_languages(
    bench_dir: Path, root_dir: Path, tmp: Path, al_bin: Path, require_all: bool
) -> tuple[list[tuple[str, Path, str]], list[str]]:
    specs: list[tuple[str, str, list[str], list[str]]] = [
        (
            "al",
            str(al_bin),
            [str(al_bin), "build", "-O3", "--auto", str(bench_dir / "bench.al"), "-o", str(tmp / "bench_al")],
            [str(al_bin), "--version"],
        ),
        (
            "C",
            "clang",
            ["clang", "-O3", cpu_flag(), str(bench_dir / "bench.c"), "-o", str(tmp / "bench_c")],
            ["clang", "--version"],
        ),
        (
            "C++",
            "clang++",
            ["clang++", "-std=c++20", "-O3", cpu_flag(), str(bench_dir / "bench.cpp"), "-o", str(tmp / "bench_cpp")],
            ["clang++", "--version"],
        ),
        (
            "Rust",
            "rustc",
            ["rustc", "-C", "opt-level=3", "-C", "target-cpu=native", str(bench_dir / "bench.rs"), "-o", str(tmp / "bench_rs")],
            ["rustc", "--version"],
        ),
        (
            "Go",
            "go",
            ["go", "build", "-o", str(tmp / "bench_go"), str(bench_dir / "bench.go")],
            ["go", "version"],
        ),
        (
            "Zig",
            "zig",
            ["zig", "build-exe", "-lc", "-OReleaseFast", "-mcpu=native", str(bench_dir / "bench.zig"), f"-femit-bin={tmp / 'bench_zig'}"],
            ["zig", "version"],
        ),
        (
            "Swift",
            "swiftc",
            ["swiftc", "-O", "-whole-module-optimization", str(bench_dir / "bench.swift"), "-o", str(tmp / "bench_swift")],
            ["swiftc", "--version"],
        ),
    ]

    built: list[tuple[str, Path, str]] = []
    skipped: list[str] = []
    for name, exe, cmd, ver_cmd in specs:
        exe_path = Path(exe) if "/" in exe else shutil.which(exe)
        if not exe_path or (isinstance(exe_path, Path) and not os.access(exe_path, os.X_OK)):
            msg = f"{name} ({exe} not installed)"
            if require_all:
                raise RuntimeError(f"Missing required compiler: {msg}")
            skipped.append(msg)
            continue
        res = run_cmd(cmd, cwd=root_dir)
        if res.returncode != 0:
            raise RuntimeError(
                f"Failed to compile {name}:\nCMD: {' '.join(cmd)}\nSTDOUT:\n{res.stdout}\nSTDERR:\n{res.stderr}"
            )
        bin_path = Path(cmd[-1].replace("-femit-bin=", "")) if name == "Zig" else Path(cmd[cmd.index("-o") + 1])
        ver = "al pure-al stage-2" if name == "al" else tool_version(ver_cmd)
        built.append((name, bin_path, ver))

    # Optional 8th language: Blood (`bench.blood`), auto-enabled when `blood` is installed (never fails --require-all).
    blood_src = bench_dir / "bench.blood"
    blood_exe = os.environ.get("BLOOD_BIN") or shutil.which("blood")
    if blood_src.exists():
        if blood_exe and os.access(blood_exe, os.X_OK):
            blood_pkg = tmp / "blood_pkg"
            (blood_pkg / "src").mkdir(parents=True, exist_ok=True)
            (blood_pkg / "package.blood").write_text(
                'Package {\n    name: "cross_bench"\n    version: "0.1.0"\n    entry: "cross_bench.main"\n}\n',
                encoding="utf-8",
            )
            shutil.copy2(blood_src, blood_pkg / "src" / "cross_bench.blood")
            blood_out = tmp / "bench_blood"
            res = run_cmd([blood_exe, "build", "--release", "--opt", "3", "-o", str(blood_out)], cwd=blood_pkg)
            if res.returncode != 0:
                raise RuntimeError(
                    f"Failed to compile Blood:\nSTDOUT:\n{res.stdout}\nSTDERR:\n{res.stderr}"
                )
            built.append(("Blood", blood_out, tool_version([blood_exe, "--version"])))
        else:
            skipped.append("Blood (blood not installed, optional)")

    # Optional 9th language: Rattle (`bench.rt`, x86-64 Linux only), auto-enabled when `rattle` is installed.
    rattle_src = bench_dir / "bench.rt"
    rattle_exe = os.environ.get("RATTLE_BIN") or shutil.which("rattle")
    if rattle_src.exists():
        if rattle_exe and os.access(rattle_exe, os.X_OK) and platform.system() == "Linux" and platform.machine() == "x86_64":
            rattle_out = tmp / "bench_rattle"
            res = run_cmd([rattle_exe, "build", "--unproved", "--output", str(rattle_out), str(rattle_src)], cwd=root_dir)
            if res.returncode == 0 and rattle_out.exists():
                built.append(("Rattle", rattle_out, tool_version([rattle_exe, "--version"])))
            else:
                skipped.append("Rattle (rattle build failed or stdlib .rti missing, optional)")
        else:
            skipped.append("Rattle (x86-64 Linux only; rattle not installed, optional)")
    return built, skipped


def parse_workload_output(text: str) -> dict[str, int]:
    out: dict[str, int] = {}
    for line in text.strip().splitlines():
        for tok in line.strip().split():
            if "=" in tok:
                k, v = tok.split("=", 1)
                out[k] = int(v)
    return out


def run_al_bench_pair(
    al_bench: Path, root_dir: Path, base_bin: Path, cand_bin: Path, rounds: int
) -> dict[str, object]:
    res = run_cmd(
        [
            str(al_bench),
            "cmd",
            "--warmup",
            "1",
            "--rounds",
            str(rounds),
            f"{base_bin} >/dev/null 2>&1",
            f"{cand_bin} >/dev/null 2>&1",
        ],
        cwd=root_dir,
    )
    if res.returncode != 0:
        raise RuntimeError(f"al-bench cmd failed:\n{res.stdout}\n{res.stderr}")
    parsed: dict[str, object] = {}
    for line in res.stdout.splitlines():
        m = CMD_LINE_RE.match(line.strip())
        if m:
            parsed[m.group(1)] = {
                "wall_ms": float(m.group(2)),
                "moe_ms": float(m.group(3)),
                "ci_lo": float(m.group(4)),
                "ci_hi": float(m.group(5)),
                "cpu_ms": float(m.group(6)),
                "cpu_pct": float(m.group(7)),
                "rss_kib": float(m.group(8)),
            }
            continue
        rm = RATIO_RE.match(line.strip())
        if rm:
            parsed["wall_ratio"] = {
                "ratio": float(rm.group(1)),
                "ci_lo": float(rm.group(2)),
                "ci_hi": float(rm.group(3)),
                "speedup": float(rm.group(4)),
                "verdict": rm.group(5).strip(),
            }
    return parsed


def format_rate(ns: int, amount: int, unit: str) -> str:
    sec = ns / 1e9
    if unit == "GB/s":
        return f"{(amount / 1e9) / sec:.2f} GB/s"
    if unit == "MB/s":
        return f"{(amount / 1e6) / sec:.1f} MB/s"
    return f"{(amount / 1e6) / sec:.1f} Mq/s"


def main() -> int:
    parser = argparse.ArgumentParser(description="Run cross-language systems benchmarks via al-bench.")
    parser.add_argument("--al-bin", default="build/al", help="Path to pure-al compiler binary.")
    parser.add_argument("--al-bench", default="build/al-bench", help="Path to standalone al-bench binary.")
    parser.add_argument("--al-bench-rounds", type=int, default=5, help="Paired rounds for al-bench cmd (0 to skip).")
    parser.add_argument("--require-all", action="store_true", help="Fail if any of the 7 compilers is missing.")
    parser.add_argument("--markdown-out", default="", help="Write Markdown summary table to file.")
    parser.add_argument("--json-out", default="", help="Write structured JSON results to file.")
    args = parser.parse_args()

    bench_dir = Path(__file__).resolve().parent
    root_dir = bench_dir.parent.parent
    al_bin = Path(args.al_bin) if Path(args.al_bin).is_absolute() else root_dir / args.al_bin
    al_bench_path = Path(args.al_bench) if Path(args.al_bench).is_absolute() else root_dir / args.al_bench

    al_bench = ensure_al_bench(root_dir, al_bin, al_bench_path) if args.al_bench_rounds > 0 else None

    with tempfile.TemporaryDirectory(prefix="al-cross-lang-") as td:
        tmp = Path(td)
        built, skipped = compile_languages(bench_dir, root_dir, tmp, al_bin, args.require_all)

        results: dict[str, dict[str, int]] = {}
        versions: dict[str, str] = {}
        binaries: dict[str, Path] = {}
        for name, binary, ver in built:
            res = run_cmd([str(binary)], cwd=root_dir)
            if res.returncode != 0:
                raise RuntimeError(f"{name} benchmark failed (rc={res.returncode}):\n{res.stderr}\n{res.stdout}")
            combined = f"{res.stdout}\n{res.stderr}"
            parsed = parse_workload_output(combined)
            for key, _, _, _ in WORKLOADS:
                if f"{key}_NS" not in parsed or f"{key}_CHK" not in parsed:
                    raise RuntimeError(f"{name} missing {key}_NS/{key}_CHK in output:\n{combined}")
                if parsed[f"{key}_NS"] < 100_000:
                    raise RuntimeError(
                        f"{name} {key}_NS={parsed[f'{key}_NS']} is suspiciously low (<0.1 ms; possible LICM/DCE)"
                    )
            results[name] = parsed
            versions[name] = ver
            binaries[name] = binary

        # Verify 100% bit-for-bit checksum parity across all executed languages
        langs = list(results.keys())
        parity: dict[str, int] = {}
        for key, label, _, _ in WORKLOADS:
            chks = {lang: results[lang][f"{key}_CHK"] for lang in langs}
            unique = set(chks.values())
            if len(unique) != 1:
                raise RuntimeError(f"CHECKSUM MISMATCH for {label}: {chks}")
            parity[key] = next(iter(unique))

        # Run paired `al-bench cmd` comparisons (every other language vs `al` baseline)
        ab_stats: dict[str, dict[str, object]] = {}
        al_cmd_summary: dict[str, float] | None = None
        if al_bench is not None and "al" in binaries:
            for lang in langs:
                if lang == "al":
                    continue
                pair = run_al_bench_pair(al_bench, root_dir, binaries["al"], binaries[lang], args.al_bench_rounds)
                ab_stats[lang] = pair
                if al_cmd_summary is None and "cmd_A" in pair:
                    al_cmd_summary = pair["cmd_A"]  # type: ignore[assignment]

    # Build Markdown report
    lines: list[str] = []
    lines.append(f"### Cross-Language Real-World Systems Benchmarks ({platform.system()} {platform.machine()}, via `al-bench`)")
    lines.append("")
    lines.append("#### Per-Workload Kernel Throughput (median of 7 runs, bit-exact parity)")
    lines.append("")
    lines.append("| Workload | " + " | ".join(langs) + " |")
    lines.append("| --- | " + " | ".join(["---:"] * len(langs)) + " |")
    for key, label, amount, unit in WORKLOADS:
        cells = []
        for lang in langs:
            ns = results[lang][f"{key}_NS"]
            ms = ns / 1e6
            rate = format_rate(ns, amount, unit)
            cell = f"**{ms:.2f} ms** ({rate})" if lang == "al" else f"{ms:.2f} ms ({rate})"
            cells.append(cell)
        lines.append(f"| {label} | " + " | ".join(cells) + " |")
    lines.append("")

    if ab_stats and al_cmd_summary is not None:
        lines.append(f"#### End-to-End Suite Execution & Peak RSS (`al-bench cmd`, {args.al_bench_rounds} paired rounds, 95% Bootstrap CI)")
        lines.append("")
        lines.append("| Language | Wall Median ± MoE95 | 95% CI (ms) | Peak RSS (MiB) | Ratio vs `al` (95% CI) |")
        lines.append("| --- | ---: | ---: | ---: | ---: |")
        al_rss_mib = al_cmd_summary["rss_kib"] / 1024.0
        lines.append(
            f"| **al** | **{al_cmd_summary['wall_ms']:.1f} ± {al_cmd_summary['moe_ms']:.1f} ms** "
            f"| [{al_cmd_summary['ci_lo']:.1f}, {al_cmd_summary['ci_hi']:.1f}] "
            f"| **{al_rss_mib:.1f} MiB** | **1.00x** (baseline) |"
        )
        for lang in langs:
            if lang == "al" or lang not in ab_stats:
                continue
            pair = ab_stats[lang]
            b = pair.get("cmd_B")
            wr = pair.get("wall_ratio")
            if isinstance(b, dict) and isinstance(wr, dict):
                rss_mib = b["rss_kib"] / 1024.0
                lines.append(
                    f"| {lang} | {b['wall_ms']:.1f} ± {b['moe_ms']:.1f} ms "
                    f"| [{b['ci_lo']:.1f}, {b['ci_hi']:.1f}] "
                    f"| {rss_mib:.1f} MiB | {wr['ratio']:.2f}x [{wr['ci_lo']:.2f}, {wr['ci_hi']:.2f}] |"
                )
        lines.append("")

    lines.append(
        "**Bit-exact parity verified across all "
        + f"{len(langs)} languages:** "
        + ", ".join(f"`{k}=0x{parity[k]:016x}`" for k, _, _, _ in WORKLOADS)
    )
    if skipped:
        lines.append("")
        lines.append("_Skipped locally (not installed): " + ", ".join(skipped) + "_")
    lines.append("")
    lines.append("<details><summary>Compiler versions</summary>")
    lines.append("")
    for lang in langs:
        lines.append(f"- **{lang}:** `{versions[lang]}`")
    lines.append("")
    lines.append("</details>")
    md = "\n".join(lines) + "\n"

    print(md)
    if args.markdown_out:
        Path(args.markdown_out).write_text(md, encoding="utf-8")
    if args.json_out:
        payload = {
            "platform": {"system": platform.system(), "machine": platform.machine()},
            "versions": versions,
            "parity": {k: f"0x{v:016x}" for k, v in parity.items()},
            "results": results,
            "al_bench_paired": ab_stats,
            "skipped": skipped,
        }
        Path(args.json_out).write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
