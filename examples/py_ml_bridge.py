#!/usr/bin/env python3
"""Live end-to-end Open-World Verified ML demo using Phase 28B's full toolchain:
  1. `al audit --boundaries --auto std/ml/c_api.al` — prints the transparent Trust Boundary Ledger.
  2. `al build --shared -O3 --fp-mode=ftz --check-ffi-preconditions --auto std/ml/c_api.al -o libal_ml.dylib`.
  3. `al bindgen --c-header std/ml/c_api.al` AND `al bindgen --python std/ml/c_api.al` — auto-generates bindings!
  4. Imports the auto-generated Python `ctypes` wrapper directly and verifies RMSNorm, Q4_0 dot, IQ4_XS dot,
     fail-closed argmax (refuses all `-inf`/`NaN` -> `-1`), and Qwen3.5 MoE Top-K routing (refuses `NaN` -> `0`).
"""
import ctypes
import importlib.util
import math
import os
import subprocess
import tempfile

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
AL_BIN = os.path.expanduser("~/.local/bin/al")


def main():
    with tempfile.TemporaryDirectory(prefix="al_py_ml_") as tmp:
        dylib = os.path.join(tmp, "libal_ml.dylib")
        hdr_h = os.path.join(tmp, "al_ml.h")
        bind_py = os.path.join(tmp, "al_ml.py")

        # 1. Transparent Trust Boundary Ledger
        audit = subprocess.run(
            [AL_BIN, "audit", "--boundaries", "--auto", "std/ml/c_api.al"],
            cwd=REPO, check=True, capture_output=True, text=True,
        )
        print(audit.stdout.strip())
        assert "5 @export" in audit.stdout and "11/12 proven mods" in audit.stdout, f"Unexpected audit output: {audit.stdout}"

        # 2. Build .dylib with --shared --fp-mode=ftz --check-ffi-preconditions
        subprocess.run(
            [AL_BIN, "build", "--shared", "-O3", "--fp-mode=ftz", "--check-ffi-preconditions", "--auto", "std/ml/c_api.al", "-o", dylib],
            cwd=REPO, check=True,
        )

        # 3. Auto-generate C header AND Python ctypes wrapper via `al bindgen`
        subprocess.run([AL_BIN, "bindgen", "--c-header", "std/ml/c_api.al", "-o", hdr_h], cwd=REPO, check=True)
        subprocess.run([AL_BIN, "bindgen", "--python", "std/ml/c_api.al", "-o", bind_py], cwd=REPO, check=True)
        with open(hdr_h, "r", encoding="utf-8") as fh:
            h_src = fh.read()
        assert "alMlRmsNormF32" in h_src and "alMlMoeRouteTopK" in h_src and "alMlDotIq4XsF32" in h_src

        # 4. Load the AUTO-GENERATED Python ctypes binding module
        spec = importlib.util.spec_from_file_location("al_ml", bind_py)
        al_ml = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(al_ml)
        lib = al_ml.load(dylib)

        # Check 1: RMSNorm parity vs Python math (576-dim SmolLM2 hidden vector)
        n = 576
        x = (ctypes.c_float * n)(*[-2.0 + 4.0 * i / (n - 1) for i in range(n)])
        w = (ctypes.c_float * n)(*([1.25] * n))
        out = (ctypes.c_float * n)()
        ok = lib.alMlRmsNormF32(ctypes.addressof(x), ctypes.addressof(w), ctypes.addressof(out), n, 1e-5)
        mean_sq = sum(v * v for v in x) / n
        inv = 1.0 / math.sqrt(mean_sq + 1e-5)
        max_err = max(abs(out[i] - x[i] * inv * 1.25) for i in range(n))
        assert ok == 1 and max_err < 1e-4, f"RMSNorm mismatch: ok={ok}, max_err={max_err}"

        # Check 2: Q4_0 dot product (scale=0.5 f16 0x3800, nibble 0xA9 => lo=+1, hi=+2; x=2.0 => 48.0)
        q4 = (ctypes.c_uint8 * 18)(0x00, 0x38, *([0xA9] * 16))
        act = (ctypes.c_float * 32)(*([2.0] * 32))
        dot = lib.alMlDotQ4ZeroF32(ctypes.addressof(q4), ctypes.addressof(act), 1)
        assert abs(dot - 48.0) < 1e-4, f"Q4_0 dot mismatch: {dot}"

        # Check 3: IQ4_XS dot product (136-byte super-block = 256 non-linear weights -> -8064.0)
        iq4 = (ctypes.c_uint8 * 136)(0x00, 0x34, 0xAA, 0xAA, *([0x22] * 4), *([0x80] * 128))
        act256 = (ctypes.c_float * 256)(*([1.0] * 256))
        dot_iq4 = lib.alMlDotIq4XsF32(ctypes.addressof(iq4), ctypes.addressof(act256), 1)
        assert abs(dot_iq4 - (-8064.0)) < 1e-2, f"IQ4_XS dot mismatch: {dot_iq4}"

        # Check 4: Fail-closed argmax (refuses all -inf / NaN -> -1, never silently emits token 0)
        logits = (ctypes.c_float * 5)(float("-inf"), 1.5, float("nan"), 4.25, 4.25)
        assert lib.alMlArgmaxCheckedF32(ctypes.addressof(logits), 5) == 3
        all_ban = (ctypes.c_float * 3)(float("-inf"), float("-inf"), float("nan"))
        assert lib.alMlArgmaxCheckedF32(ctypes.addressof(all_ban), 3) == -1

        # Check 5: Qwen3.5 MoE Top-K router + NaN refusal
        moe_logits = (ctypes.c_float * 8)(0.2, 1.5, 2.0, 0.1, -0.5, 2.0, 0.0, float("-inf"))
        out_e = (ctypes.c_uint32 * 2)()
        out_w = (ctypes.c_float * 2)()
        assert lib.alMlMoeRouteTopK(ctypes.addressof(moe_logits), 8, 2, ctypes.addressof(out_e), ctypes.addressof(out_w)) == 1
        assert list(out_e) == [2, 5] and abs(out_w[0] - 0.5) < 1e-4 and abs(out_w[1] - 0.5) < 1e-4
        moe_logits[3] = float("nan")
        assert lib.alMlMoeRouteTopK(ctypes.addressof(moe_logits), 8, 2, ctypes.addressof(out_e), ctypes.addressof(out_w)) == 0

        print("Python 3 (al bindgen --python) <-> libal_ml.dylib (--shared --fp-mode=ftz --check-ffi-preconditions): ALL 5 CHECKS + AUDIT + C HEADER PASSED!")


if __name__ == "__main__":
    main()
