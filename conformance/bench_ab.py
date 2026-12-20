#!/usr/bin/env python3
"""Interleaved A/B for the -b modes: bench_ab.py NAME ITERS stdin_file swift_cmd... -- al_cmd...  (each prints 9 ns totals per invocation; first dropped)"""
import subprocess, sys, statistics, os
name, iters, inp = sys.argv[1], int(sys.argv[2]), sys.argv[3]
i = sys.argv.index("--"); sw = sys.argv[4:i]; al = sys.argv[i+1:]
res = {"swift": [], "al": []}
for r in range(6):
    order = (("swift", sw), ("al", al)) if r % 2 == 0 else (("al", al), ("swift", sw))
    for k, cmd in order:
        out = subprocess.run(cmd + ["-b", str(iters)], stdin=open(inp), capture_output=True, text=True).stdout.split()
        res[k] += [int(x) / iters for x in out[1:]]
print(f"loadavg {os.getloadavg()[0]:.1f}  {name}: iterations/sample={iters}, n={len(res['swift'])} each")
for k in ("swift", "al"):
    v = sorted(res[k]); print(f"  {k:6s} median {statistics.median(v):9.0f} ns/op   min {v[0]:9.0f}   p95 {v[int(len(v)*.95)]:9.0f}")
print(f"  ratio al/swift (lower is better for al): {statistics.median(res['al'])/statistics.median(res['swift']):.2f}")
