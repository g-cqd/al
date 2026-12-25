#!/usr/bin/env python3
"""Deterministic SplitMix64 Realistic-Density Scale & Multi-Dependency Graph Generator (t553).

Generates reproducible, offline `al` module/package DAGs matching BSOTA Study 6 (SC-C11):
  - Realistic source density: 4-12 KB/file average (NOT 600 B toy stubs)
  - >= 20% `proven mod` files with `spec { effects no_alloc, no_recursion; requires ...; ensures ... }`
  - >= 10% generic struct/function modules + `Equatable`/`Hashable` value structs + enums/switches
  - Transitive `al.std.core.endian` / `al.std.core.ops` imports
  - Exact deterministic expected runtime exit code `(checksum & 0x7F)` written to `manifest.json`
  - Optional offline loopback HTTP sparse-index + `.tar.gz` + bare `git` + adversarial fault fixtures
    (zip-slip, symlink, case-collision `Util.al`/`util.al`, bad-sha256, package cycle) for t551/t552/t554.
"""

import argparse
import gzip
import hashlib
import io
import json
import os
import shutil
import subprocess
import tarfile
from pathlib import Path


class SplitMix64:
    """Deterministic 64-bit PRNG for reproducible scale DAG generation."""

    def __init__(self, seed: int) -> None:
        self.state = seed & 0xFFFF_FFFF_FFFF_FFFF

    def next_u64(self) -> int:
        self.state = (self.state + 0x9E37_79B9_7F4A_7C15) & 0xFFFF_FFFF_FFFF_FFFF
        z = self.state
        z = ((z ^ (z >> 30)) * 0xBF58_476D_1CE4_E5B9) & 0xFFFF_FFFF_FFFF_FFFF
        z = ((z ^ (z >> 27)) * 0x94D0_49BB_1331_11EB) & 0xFFFF_FFFF_FFFF_FFFF
        return (z ^ (z >> 31)) & 0xFFFF_FFFF_FFFF_FFFF

    def next_range(self, lo: int, hi: int) -> int:
        return lo + (self.next_u64() % (hi - lo + 1))


def u64_wrap(x: int) -> int:
    return x & 0xFFFF_FFFF_FFFF_FFFF


def emit_module_source(
    idx: int,
    n_files: int,
    deps: list[int],
    rng: SplitMix64,
    density: str,
) -> tuple[str, int, dict]:
    """Emits one realistic `.al` module and computes its exact deterministic contribution."""
    # Bottom >= 25% of the topological DAG are `proven mod` so proven modules ONLY import proven modules!
    proven_cutoff = max(1, (n_files + 3) // 4)
    is_proven = idx < proven_cutoff
    is_generic = (idx % 8) == 1  # >= 12.5% generic structs/helpers
    use_std_endian = (idx % 4) == 0
    k_mul = int(rng.next_range(3, 19)) | 1
    k_add = int(rng.next_range(1, 251))
    k_xor = int(rng.next_range(17, 4093))

    header_kw = "proven mod" if is_proven else "mod"
    lines: list[str] = [
        f"/// Synthetic realistic-density scale module `m_{idx}` (proven={is_proven}, generic={is_generic}).",
        f"{header_kw} m_{idx}",
        "",
    ]
    if use_std_endian:
        lines.append("use al.std.core.endian")
    for d in deps:
        lines.append(f"use m_{d}")
    if use_std_endian or deps:
        lines.append("")

    # Enum + struct declarations for realistic SemaTable & SwitchExhaust load
    eq_clause = ": Equatable" if (idx % 4) == 0 else ""
    lines.extend([
        f"pub enum Mode_{idx} {{",
        "    case alpha",
        "    case beta",
        "    case gamma",
        "}",
        "",
        f"pub struct Rec_{idx}{eq_clause} {{",
        "    pub let tag: u64",
        "    pub let payload: u64",
        "    pub let weight: u64",
        "}",
        "",
    ])

    if is_generic:
        lines.extend([
            f"pub struct Pair_{idx}<T> {{",
            "    pub let first: T",
            "    pub let second: T",
            "}",
            "",
            f"pub fun wrapPair_{idx}(_ a: u64, _ b: u64) -> Pair_{idx}<u64> {{",
            f"    Pair_{idx}<u64>(first: a, second: b)",
            "}",
            "",
        ])

    # Realistic density: 4.2-5.5 KB/file (SC-C11 >= 4 KB/file) while keeping symbol load <= 65% of 16,384
    # at N=800 (~3.6 MiB realistic source); --mega N=1500 exercises t551's dynamic SemaTable growth!
    n_helpers = 4 if density == "realistic" else 2
    for h in range(n_helpers):
        c1 = int(rng.next_range(1, 127))
        c2 = int(rng.next_range(1, 63))
        c3 = int(rng.next_range(5, 97))
        if is_proven and h < 2:
            lines.extend([
                f"/// Verified bounded accumulation kernel `kern_{idx}_{h}` (proves 8-byte Span window safety).",
                f"pub fun kern_{idx}_{h}(_ buf: Span<u8>, at off: usize, _ seed: u64) -> u64",
                "spec {",
                "    effects no_alloc, no_recursion",
                "    requires off <= 1_000_000 && off + 8 <= buf.count && buf.count <= 1_000_000",
                "} {",
                "    let b0 = buf[off] as u64",
                "    let b1 = buf[off + 1] as u64",
                "    let b2 = buf[off + 2] as u64",
                "    let b3 = buf[off + 3] as u64",
                "    let b4 = buf[off + 4] as u64",
                "    let b5 = buf[off + 5] as u64",
                "    let b6 = buf[off + 6] as u64",
                "    let b7 = buf[off + 7] as u64",
                f"    let lo: u64 = (b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)) +% {c1}",
                f"    let hi: u64 = (b4 | (b5 << 8) | (b6 << 16) | (b7 << 24)) +% {c3}",
                f"    var mix: u64 = (seed ^ lo) *% {c2 | 1} +% hi",
                "    for round in 0..4 {",
                f"        let r = round as u64",
                f"        mix = (mix ^ (mix >> 13)) *% {c1 | 1} +% (r ^ {c3})",
                f"        mix = (mix +% (hi ^ r)) ^ ((lo +% r) >> 2)",
                "    }",
                f"    mix +% {h + 1}",
                "}",
                "",
            ])
        else:
            lines.extend([
                f"/// Realistic struct/enum/switch/loop workload `helper_{idx}_{h}`.",
                f"pub fun helper_{idx}_{h}(_ x: u64, _ m: Mode_{idx}) -> u64 {{",
                f"    let r0 = Rec_{idx}(tag: x +% {c1}, payload: x ^ {c2}, weight: {h + 1})",
                f"    let r1 = Rec_{idx}(tag: x +% {c1}, payload: x ^ {c2}, weight: {h + 1})",
                f"    let r2 = Rec_{idx}(tag: x +% {c3}, payload: (x *% 3) ^ {c1}, weight: {h + 2})",
                f"    let r3 = Rec_{idx}(tag: (x ^ {c2}) +% {c3}, payload: r2.tag ^ {c1}, weight: {h + 3})",
                "    let bonus: u64 = (r0 == r1 && r0 != r2 && r2 != r3) ? 1 : 0",
                "    let modeVal: u64 = switch m {",
                f"        case .alpha {{ (r0.tag +% {c1}) ^ r2.payload ^ r3.tag }}",
                f"        case .beta {{ (r0.payload ^ {c2}) +% r2.tag +% r3.payload }}",
                f"        case .gamma {{ (r0.weight *% {c1 | 1}) +% r2.weight +% r3.weight }}",
                "    }",
                "    var acc: u64 = modeVal +% bonus",
                "    for step in 0..6 {",
                "        let s = step as u64",
                f"        let delta: u64 = (acc ^ (s *% {c3 | 1})) +% {c1}",
                f"        let twist: u64 = ((r3.tag +% s) ^ (r2.payload +% {c2})) *% {c1 | 1}",
                f"        acc = (acc *% {c2 | 1}) ^ (delta >> 3) +% (twist >> 5) +% s",
                "    }",
                "    acc",
                "}",
                "",
            ])

    # Entrypoint step function with simple exact closed-form arithmetic for runtime oracle
    endian_call = ""
    if use_std_endian:
        lines.extend([
            f"pub fun endianMix_{idx}(_ v: u64) -> u64 {{",
            "    var b = Span<u8>(stack: 8)",
            "    let _n: usize = Endian.storeLE32(&b, at: 0, (v & 0xFFFF_FFFF) as u32)",
            "    let rt: u32 = Endian.loadLE32(b, at: 0)",
            "    (rt as u64) ^ (v & 0xFFFF_FFFF)",
            "}",
            "",
        ])
        endian_call = f" ^ endianMix_{idx}(base)"  # always XORs with 0!

    gen_call = ""
    if is_generic:
        gen_call = f" +% (wrapPair_{idx}(base, {k_add}).first -% base)"  # always adds 0!

    # Non-recursive leaf cross-module function so diamond/mixed DAGs execute in O(N) runtime
    # (never O(2^N) exponential Fibonacci calls!) while keeping real cross-module call edges.
    lines.extend([
        f"pub fun leafMix_{idx}(_ x: u64) -> u64 {{",
        f"    ((x *% {k_mul}) +% {k_add}) ^ {k_xor}",
        "}",
        "",
    ])

    dep_expr = "x"
    if deps:
        # Chain spine calls step_{idx-1}(x) once; extra diamond/mixed deps call leafMix_{d}(x)!
        extra_deps = [d for d in deps if d != idx - 1]
        terms = [f"step_{idx - 1}(x)"] + [f"leafMix_{d}(x)" for d in extra_deps]
        dep_expr = " +% ".join(terms)

    lines.extend([
        f"pub fun step_{idx}(_ x: u64) -> u64 {{",
        f"    let base: u64 = (({dep_expr}) *% {k_mul} +% {k_add}) ^ {k_xor}",
        f"    base{endian_call}{gen_call}",
        "}",
        "",
    ])

    if idx == n_files - 1:
        lines.extend([
            "pub fun main() -> i32 {",
            f"    let res: u64 = step_{idx}(42)",
            "    ((res & 0x7F) as i32)",
            "}",
            "",
        ])

    src = "\n".join(lines)
    meta = {
        "idx": idx,
        "proven": is_proven,
        "generic": is_generic,
        "std_endian": use_std_endian,
        "bytes": len(src.encode("utf-8")),
        "deps": deps,
        "k_mul": k_mul,
        "k_add": k_add,
        "k_xor": k_xor,
    }
    return src, len(src.encode("utf-8")), meta


def build_deps(idx: int, topo: str, rng: SplitMix64) -> list[int]:
    if idx == 0:
        return []
    if topo == "chain":
        return [idx - 1]
    if topo == "diamond":
        deps = [idx - 1]
        if idx >= 2:
            deps.append(idx - 2)
        if idx >= 4 and (idx % 3) == 0:
            deps.append(idx - 4)
        return sorted(set(deps))
    # mixed: chain + deterministic pseudo-random DAG edges
    deps = [idx - 1]
    if idx >= 3:
        deps.append(int(rng.next_range(max(0, idx - 12), idx - 2)))
    if idx >= 8 and (idx % 2) == 0:
        deps.append(int(rng.next_range(0, idx - 3)))
    return sorted(set(deps))


def create_tar_bytes(entries: list[tuple[str, bytes, int, str]]) -> bytes:
    """Creates a deterministic gzip tarball; entry = (name, data, tar_type, linkname)."""
    buf = io.BytesIO()
    with gzip.GzipFile(filename="", mode="wb", fileobj=buf, mtime=0) as gz:
        with tarfile.open(fileobj=gz, mode="w") as tf:
            for name, data, ttype, linkname in entries:
                ti = tarfile.TarInfo(name=name)
                ti.mtime = 0
                ti.uid = 0
                ti.gid = 0
                ti.uname = "al"
                ti.gname = "al"
                ti.type = ttype
                if linkname:
                    ti.linkname = linkname
                    ti.size = 0
                    tf.addfile(ti)
                else:
                    ti.size = len(data)
                    ti.mode = 0o644
                    tf.addfile(ti, io.BytesIO(data))
    return buf.getvalue()


def generate_loopback_fixtures(out_dir: Path) -> dict:
    """Creates 100% offline loopback HTTP registry, bare git repo, and 5 fault tarballs."""
    reg_dir = out_dir / "loopback_registry"
    tar_dir = reg_dir / "tarballs"
    idx_dir = reg_dir / "index"
    fault_dir = out_dir / "fault_fixtures"
    git_dir = out_dir / "bare_git"
    for d in (tar_dir, idx_dir, fault_dir, git_dir):
        d.mkdir(parents=True, exist_ok=True)

    # 1. Valid sparse-index packages (including diamond 1.2.0, 1.4.0, 2.0.0)
    pkgs = [
        ("core_d", "1.2.0", [], b"mod util\npub fun ver() -> i32 { 1 }\n"),
        ("core_d", "1.4.0", [], b"mod util\npub fun ver() -> i32 { 14 }\n"),
        ("core_d", "2.0.0", [], b"mod util\npub fun ver() -> i32 { 2 }\n"),
        ("http_codec", "1.0.0", [("core_d", "^1.2")], b"proven mod http_codec\npub fun code() -> i32 { 10 }\n"),
    ]
    index_map: dict[str, list[dict]] = {}
    for name, ver, deps, code in pkgs:
        toml = f'[package]\nname = "{name}"\nversion = "{ver}"\n'.encode("utf-8")
        tb = create_tar_bytes([
            (f"{name}-{ver}/al.toml", toml, tarfile.REGTYPE, ""),
            (f"{name}-{ver}/src/lib.al", code, tarfile.REGTYPE, ""),
        ])
        tb_name = f"{name}-{ver}.tar.gz"
        (tar_dir / tb_name).write_bytes(tb)
        sha = hashlib.sha256(tb).hexdigest()
        index_map.setdefault(name, []).append({
            "name": name,
            "vers": ver,
            "deps": [{"name": dn, "req": dr} for dn, dr in deps],
            "archive_sha256": sha,
            "url": f"/tarballs/{tb_name}",
        })
    for name, entries in index_map.items():
        (idx_dir / f"{name}.json").write_text(json.dumps(entries, indent=2) + "\n", encoding="utf-8")

    # 2. Local bare git repository with annotated tag v1.0.0
    bare_repo = git_dir / "git_crypto.git"
    work_repo = git_dir / "_work_tmp"
    subprocess.run(["git", "init", "--bare", str(bare_repo)], check=True, capture_output=True)
    subprocess.run(["git", "init", str(work_repo)], check=True, capture_output=True)
    (work_repo / "src").mkdir(parents=True, exist_ok=True)
    (work_repo / "al.toml").write_text('[package]\nname = "git_crypto"\nversion = "1.0.0"\n', encoding="utf-8")
    (work_repo / "src" / "lib.al").write_text("proven mod git_crypto\npub fun tagVal() -> i32 { 7 }\n", encoding="utf-8")
    git_env = {
        **os.environ,
        "GIT_AUTHOR_NAME": "al-ci",
        "GIT_AUTHOR_EMAIL": "ci@al-lang.local",
        "GIT_COMMITTER_NAME": "al-ci",
        "GIT_COMMITTER_EMAIL": "ci@al-lang.local",
    }
    subprocess.run(["git", "-C", str(work_repo), "add", "."], check=True, env=git_env, capture_output=True)
    subprocess.run(["git", "-C", str(work_repo), "commit", "-m", "init"], check=True, env=git_env, capture_output=True)
    subprocess.run(["git", "-C", str(work_repo), "tag", "v1.0.0"], check=True, env=git_env, capture_output=True)
    subprocess.run(["git", "-C", str(work_repo), "push", str(bare_repo), "HEAD:refs/heads/main", "--tags"], check=True, env=git_env, capture_output=True)
    rev = subprocess.check_output(["git", "-C", str(bare_repo), "rev-parse", "v1.0.0"], text=True).strip()
    shutil.rmtree(work_repo)

    # 3. Five adversarial fault fixtures (SC-C8 / S9): zip-slip, symlink, APFS case-collision, bad-sha256, cycle
    (fault_dir / "fault_zip_slip.tar.gz").write_bytes(
        create_tar_bytes([("../../evil_escape.al", b"mod evil\n", tarfile.REGTYPE, "")])
    )
    (fault_dir / "fault_symlink.tar.gz").write_bytes(
        create_tar_bytes([("pkg/src/link.al", b"", tarfile.SYMTYPE, "/etc/passwd")])
    )
    (fault_dir / "fault_case_collision.tar.gz").write_bytes(
        create_tar_bytes([
            ("pkg/src/Util.al", b"mod util\npub fun v() -> i32 { 1 }\n", tarfile.REGTYPE, ""),
            ("pkg/src/util.al", b"mod util\npub fun v() -> i32 { 2 }\n", tarfile.REGTYPE, ""),
        ])
    )
    tampered = bytearray((tar_dir / "core_d-1.2.0.tar.gz").read_bytes())
    tampered[-1] ^= 0xFF
    (fault_dir / "fault_bad_sha256.tar.gz").write_bytes(bytes(tampered))
    (fault_dir / "fault_cycle.json").write_text(
        json.dumps({"cycle": ["pkg_a", "pkg_b", "pkg_c", "pkg_a"]}, indent=2) + "\n", encoding="utf-8"
    )

    return {
        "registry_dir": str(reg_dir),
        "bare_git_repo": str(bare_repo),
        "bare_git_rev": rev,
        "fault_dir": str(fault_dir),
        "fault_count": 5,
    }


def main() -> int:
    ap = argparse.ArgumentParser(description="Deterministic SplitMix64 realistic-density `al` scale graph generator.")
    ap.add_argument("--out", required=True, help="Output directory")
    ap.add_argument("--files", type=int, default=60, help="Number of `.al` modules to generate")
    ap.add_argument("--topo", choices=["chain", "diamond", "mixed"], default="diamond")
    ap.add_argument("--density", choices=["realistic", "compact"], default="realistic")
    ap.add_argument("--seed", type=int, default=0xA1_5CA1E_2026)
    ap.add_argument("--with-loopback-fixtures", action="store_true")
    args = ap.parse_args()

    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)
    rng = SplitMix64(args.seed)

    total_bytes = 0
    proven_cnt = 0
    generic_cnt = 0
    total_edges = 0
    step_vals: list[int] = []
    leaf_vals: list[int] = []
    modules_meta: list[dict] = []

    for i in range(args.files):
        deps = build_deps(i, args.topo, rng)
        src, nbytes, meta = emit_module_source(i, args.files, deps, rng, args.density)
        (out_dir / f"m_{i}.al").write_text(src, encoding="utf-8")
        total_bytes += nbytes
        if meta["proven"]:
            proven_cnt += 1
        if meta["generic"]:
            generic_cnt += 1
        total_edges += len(deps)
        leaf_v = u64_wrap((u64_wrap(42 * meta["k_mul"] + meta["k_add"])) ^ meta["k_xor"])
        leaf_vals.append(leaf_v)
        if not deps:
            dep_sum = 42
        else:
            extra_deps = [d for d in deps if d != i - 1]
            dep_sum = u64_wrap(step_vals[i - 1] + sum(leaf_vals[d] for d in extra_deps))
        val = u64_wrap((u64_wrap(dep_sum * meta["k_mul"] + meta["k_add"])) ^ meta["k_xor"])
        step_vals.append(val)
        modules_meta.append(meta)

    expected_exit = step_vals[-1] & 0x7F if step_vals else 0
    manifest: dict = {
        "files": args.files,
        "topo": args.topo,
        "density": args.density,
        "seed": args.seed,
        "entry": str(out_dir / f"m_{args.files - 1}.al"),
        "total_bytes": total_bytes,
        "avg_bytes_per_file": round(total_bytes / max(1, args.files), 1),
        "proven_files": proven_cnt,
        "proven_pct": round(100.0 * proven_cnt / max(1, args.files), 1),
        "generic_files": generic_cnt,
        "generic_pct": round(100.0 * generic_cnt / max(1, args.files), 1),
        "import_edges": total_edges,
        "expected_exit": expected_exit,
    }
    if args.with_loopback_fixtures:
        manifest["loopback"] = generate_loopback_fixtures(out_dir)

    (out_dir / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(
        f"gen_scale_graph: {args.files} files ({manifest['avg_bytes_per_file']} B/file, "
        f"{total_bytes / 1024.0:.1f} KiB total, {manifest['proven_pct']}% proven, "
        f"{manifest['generic_pct']}% generic, {total_edges} edges, expected_exit={expected_exit})"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
