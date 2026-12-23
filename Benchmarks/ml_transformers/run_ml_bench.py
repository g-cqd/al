#!/usr/bin/env python3
"""Head-to-head ML & Hugging Face Transformer benchmark: al (-O3 proven mod) vs al --shared (Python ctypes) vs C (-O3 -mcpu=native) vs Swift 6.4 (-O, Basalt pendant)."""
import ctypes
import os
import statistics
import subprocess
import sys
import tempfile
import time

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
DIR = os.path.dirname(os.path.abspath(__file__))
AL_BIN = os.path.expanduser("~/.local/bin/al")
RUNS = 5


def run_cmd(cmd, **kw):
    return subprocess.run(cmd, check=True, capture_output=True, text=True, **kw)


def parse_output(text):
    out = {}
    for line in text.strip().splitlines():
        parts = line.split()
        if len(parts) == 4:
            name, ns, iters, chk = parts
            out[name] = (int(ns), int(iters), int(chk))
    return out


def measure_bin(path):
    samples = {}
    checks = {}
    for _ in range(RUNS):
        res = parse_output(run_cmd([path]).stdout)
        for k, (ns, iters, chk) in res.items():
            samples.setdefault(k, []).append(ns / iters / 1000.0)  # us/iter
            checks[k] = chk
    return {k: statistics.median(v) for k, v in samples.items()}, checks


def measure_python_dylib(dylib_path):
    lib = ctypes.CDLL(dylib_path)
    lib.alBenchQ4Dot.argtypes = [ctypes.c_int64]
    lib.alBenchQ4Dot.restype = ctypes.c_int64
    lib.alBenchHfTransformer.argtypes = [ctypes.c_int64]
    lib.alBenchHfTransformer.restype = ctypes.c_int64

    # Warmup
    lib.alBenchQ4Dot(10)
    lib.alBenchHfTransformer(1)

    q4_us, hf_us = [], []
    chk_q4 = chk_hf = 0
    for _ in range(RUNS):
        t0 = time.perf_counter_ns()
        chk_q4 = lib.alBenchQ4Dot(1000)
        dt = time.perf_counter_ns() - t0
        q4_us.append(dt / 1000.0 / 1000.0)

        t0 = time.perf_counter_ns()
        chk_hf = lib.alBenchHfTransformer(20)
        dt = time.perf_counter_ns() - t0
        hf_us.append(dt / (20 * 32) / 1000.0)

    return (
        {"q4_0_dot": statistics.median(q4_us), "hf_transformer_decode": statistics.median(hf_us)},
        {"q4_0_dot": chk_q4, "hf_transformer_decode": chk_hf},
    )


def main():
    with tempfile.TemporaryDirectory(prefix="al_ml_bench_") as tmp:
        al_exe = os.path.join(tmp, "bench_al")
        al_ext_exe = os.path.join(tmp, "bench_al_ext")
        al_sdot_exe = os.path.join(tmp, "bench_al_sdot")
        al_dylib = os.path.join(tmp, "libal_ml_bench.dylib")
        c_exe = os.path.join(tmp, "bench_c")
        c_ext_exe = os.path.join(tmp, "bench_c_ext")
        c_sdot_exe = os.path.join(tmp, "bench_c_sdot")
        sw_exe = os.path.join(tmp, "bench_swift")
        sw_ext_exe = os.path.join(tmp, "bench_swift_ext")
        sw_sdot_exe = os.path.join(tmp, "bench_swift_sdot")

        print("Compiling al (-O3 --whole-program), al --shared (-O3 .dylib), C (clang -O3 -mcpu=native), Swift 6.4 (swiftc -O -wmo)...")
        run_cmd([AL_BIN, "build", "-O3", "--whole-program", "--auto", os.path.join(DIR, "bench_ml.al"), "-o", al_exe], cwd=REPO)
        run_cmd([AL_BIN, "build", "-O3", "--whole-program", "--auto", os.path.join(DIR, "bench_ml_ext.al"), "-o", al_ext_exe], cwd=REPO)
        run_cmd([AL_BIN, "build", "-O3", "--whole-program", "--auto", os.path.join(DIR, "bench_ml_sdot.al"), "-o", al_sdot_exe], cwd=REPO)
        run_cmd([AL_BIN, "build", "--shared", "-O3", "--whole-program", "--auto", os.path.join(DIR, "bench_ml_shared.al"), "-o", al_dylib], cwd=REPO)
        run_cmd(["clang", "-O3", "-mcpu=native", os.path.join(DIR, "bench_ml.c"), "-lm", "-o", c_exe])
        run_cmd(["clang", "-O3", "-mcpu=native", os.path.join(DIR, "bench_ml_ext.c"), "-lm", "-o", c_ext_exe])
        run_cmd(["clang", "-O3", "-mcpu=native", os.path.join(DIR, "bench_ml_sdot.c"), "-lm", "-o", c_sdot_exe])
        run_cmd(["swiftc", "-O", "-whole-module-optimization", os.path.join(DIR, "bench_ml.swift"), "-o", sw_exe])
        run_cmd(["swiftc", "-O", "-whole-module-optimization", os.path.join(DIR, "bench_ml_ext.swift"), "-o", sw_ext_exe])
        run_cmd(["swiftc", "-O", "-whole-module-optimization", os.path.join(DIR, "bench_ml_sdot.swift"), "-o", sw_sdot_exe])

        al_med, al_chk = measure_bin(al_exe)
        al_med2, al_chk2 = measure_bin(al_ext_exe)
        al_med3, al_chk3 = measure_bin(al_sdot_exe)
        al_med.update(al_med2); al_chk.update(al_chk2)
        al_med.update(al_med3); al_chk.update(al_chk3)
        c_med, c_chk = measure_bin(c_exe)
        c_med2, c_chk2 = measure_bin(c_ext_exe)
        c_med3, c_chk3 = measure_bin(c_sdot_exe)
        c_med.update(c_med2); c_chk.update(c_chk2)
        c_med.update(c_med3); c_chk.update(c_chk3)
        sw_med, sw_chk = measure_bin(sw_exe)
        sw_med2, sw_chk2 = measure_bin(sw_ext_exe)
        sw_med3, sw_chk3 = measure_bin(sw_sdot_exe)
        sw_med.update(sw_med2); sw_chk.update(sw_chk2)
        sw_med.update(sw_med3); sw_chk.update(sw_chk3)
        py_med, py_chk = measure_python_dylib(al_dylib)

        all_keys = [
            "q4_0_dot",
            "q8_0_matvec",
            "smollm2_norm_rope_swiglu",
            "hf_transformer_decode",
            "q4_k_matvec",
            "mlx4_g64_matvec",
            "kivi4_kv_dot",
            "dry_z_penalty",
            "moe_route_128_top8",
            "gated_deltanet_step",
            "radix_prefix_256",
            "flash_attn_online_256",
            "turboquant_fwht_rabitq",
            "speculative_verify_256",
            "json_grammar_mask_1024",
            "embed_topk_512x128",
            "sparse24_gemv_256x1024",
            "vit_patch_bidir_attn",
            "iq4_xs_matvec",
            "quant_q4_transformer_tok",
            "lora_r16_adamw_step",
            "q8_q8_sdot_matvec",
            "q4_q8_tbl_sdot_matvec",
            "iq4_xs_tbl_sdot_matvec",
        ]
        print(f"\nMedian latency (us/iter, {RUNS} runs) — lower is better:")
        print(f"{'Workload':<26} {'al -O3':>10} {'al.dylib(Py)':>13} {'C -O3':>10} {'Swift 6.4':>11} {'al/C':>8} {'al/Swift':>10}")
        print("-" * 92)
        for k in all_keys:
            a = al_med[k]
            c = c_med[k]
            s = sw_med[k]
            p_str = f"{py_med[k]:10.2f} us" if k in py_med else "          n/a"
            print(f"{k:<26} {a:7.2f} us {p_str} {c:7.2f} us {s:8.2f} us {c/a:7.2f}x {s/a:9.2f}x")

        print("\nParity checksums (exact or <=1% float rounding across libm vs pure-al FloatMath):")
        for k in all_keys:
            p_chk = py_chk.get(k, "n/a")
            print(f"  {k:<26} al={al_chk[k]}  py_dylib={p_chk}  c={c_chk[k]}  swift={sw_chk[k]}")


if __name__ == "__main__":
    main()
