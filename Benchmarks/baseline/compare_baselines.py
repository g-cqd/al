#!/usr/bin/env python3
"""Compare two `record_baselines.sh` result directories (task t52 / t56).

Usage: Benchmarks/baseline/compare_baselines.py <before_dir> <after_dir> [--tolerance 0.05]

Exit status 1 when any IR fingerprint differs or a runtime median regresses beyond the tolerance.
The Family 1 migration is meant to be IR-identical, so every IR difference is reported as a tool bug.
"""
import argparse
import sys
from pathlib import Path


def read_tsv(path):
    rows = [line.rstrip("\n").split("\t") for line in path.read_text().splitlines() if line.strip()]
    return rows


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("before")
    ap.add_argument("after")
    ap.add_argument("--tolerance", type=float, default=0.05, help="allowed median slowdown (fraction)")
    args = ap.parse_args()
    before, after = Path(args.before), Path(args.after)
    failed = False

    ir_b = {r[0]: r[1] for r in read_tsv(before / "ir_hashes.tsv")}
    ir_a = {r[0]: r[1] for r in read_tsv(after / "ir_hashes.tsv")}
    changed = sorted(k for k in ir_b.keys() & ir_a.keys() if ir_b[k] != ir_a[k])
    print(f"IR fingerprints: {len(ir_b.keys() & ir_a.keys())} compared, {len(changed)} differ, "
          f"{len(ir_b.keys() - ir_a.keys())} removed, {len(ir_a.keys() - ir_b.keys())} added")
    for k in changed:
        print(f"  IR DIFF  {k}: {ir_b[k][:12]} -> {ir_a[k][:12]}")
        failed = True

    rt_b = {(r[0], r[1]): r for r in read_tsv(before / "runtime.tsv")[1:]}
    rt_a = {(r[0], r[1]): r for r in read_tsv(after / "runtime.tsv")[1:]}
    print(f"\n{'benchmark':<34} {'unit':<12} {'before':>12} {'after':>12} {'delta':>8}")
    for key in sorted(rt_b.keys() & rt_a.keys()):
        b, a = rt_b[key], rt_a[key]
        if key[1] == "checksum":
            same = b[2] == a[2]
            print(f"{key[0]:<34} {'checksum':<12} {b[2]:>12} {a[2]:>12} {'ok' if same else 'CHANGED':>8}")
            failed |= not same
            continue
        mb, ma = float(b[3]), float(a[3])
        delta = (ma - mb) / mb if mb else 0.0
        flag = "  REGRESSION" if delta > args.tolerance else ""
        print(f"{key[0]:<34} {key[1]:<12} {mb:>12.4g} {ma:>12.4g} {delta:>+7.1%}{flag}")
        failed |= delta > args.tolerance
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
