#!/usr/bin/env python3
"""Audit and enforce the non-increasing zero-direct-test compiler CI ratchet (BSOTA-47).

A non-test `.al` file under `compiler/` counts as directly tested iff EITHER:
  1. It contains at least one inline `test "..."` (or `throws test "..."`) block, OR
  2. At least one file under `compiler/tests/` directly imports it via
     `use compiler.<subdir>.<stem>` (or `use al.compiler.<subdir>.<stem>`).

Usage:
  python3 scripts/check_compiler_test_coverage.py
  python3 scripts/check_compiler_test_coverage.py --max-untested 45
  python3 scripts/check_compiler_test_coverage.py --check-p0 --max-untested 36
"""

from __future__ import annotations

import argparse
import pathlib
import re
import sys
from collections import defaultdict

# The 12 P0 structural blind-spot files identified in BSOTA-47 (Waves 61 closure target).
P0_FILES: tuple[str, ...] = (
    "ast/parse_expr.al",
    "ast/parse_mod_members.al",
    "ast/parse_stmt.al",
    "sema/symbols_defaults.al",
    "sema/symbols_index.al",
    "sema/symbols_meta.al",
    "sema/symbols_overload.al",
    "semir/lower_cfg.al",
    "verify/checker_soundness.al",
    "verify/ergo_soundness.al",
    "verify/ownership.al",
    "verify/switch_exhaust.al",
)

USE_RE = re.compile(
    r"^\s*(?:pub\s+)?use\s+(?:al\.)?compiler\.([A-Za-z0-9_]+)\.([A-Za-z0-9_]+)\b"
)
INLINE_TEST_RE = re.compile(r'^\s*(?:throws\s+)?test\s+"')


def collect_direct_test_imports(tests_dir: pathlib.Path) -> set[tuple[str, str]]:
    imported: set[tuple[str, str]] = set()
    if not tests_dir.is_dir():
        return imported
    for tf in sorted(tests_dir.rglob("*.al")):
        for line in tf.read_text(encoding="utf-8", errors="replace").splitlines():
            m = USE_RE.match(line)
            if m:
                imported.add((m.group(1), m.group(2)))
    return imported


def has_inline_test(path: pathlib.Path) -> bool:
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        if INLINE_TEST_RE.match(line):
            return True
    return False


def audit_compiler(compiler_dir: pathlib.Path) -> tuple[dict[str, list[int]], list[str]]:
    imported = collect_direct_test_imports(compiler_dir / "tests")
    # stats[subdir] = [total, inline_count, direct_import_only_count, untested_count]
    stats: dict[str, list[int]] = defaultdict(lambda: [0, 0, 0, 0])
    untested: list[str] = []

    for path in sorted(compiler_dir.rglob("*.al")):
        rel = path.relative_to(compiler_dir)
        subdir = rel.parts[0]
        if subdir == "tests":
            continue
        stats[subdir][0] += 1
        inline = has_inline_test(path)
        direct = (subdir, path.stem) in imported
        if inline:
            stats[subdir][1] += 1
        elif direct:
            stats[subdir][2] += 1
        else:
            stats[subdir][3] += 1
            untested.append(rel.as_posix())

    return dict(stats), untested


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Audit compiler direct test coverage and enforce zero-test CI ratchet."
    )
    parser.add_argument(
        "--root",
        type=pathlib.Path,
        default=pathlib.Path(__file__).resolve().parent.parent / "compiler",
        help="Path to compiler/ directory (default: <repo>/compiler).",
    )
    parser.add_argument(
        "--max-untested",
        type=int,
        default=36,
        help="Maximum allowed zero-direct-test compiler files (default: 36 post-Wave-61, monotonically shrinking to 0).",
    )
    parser.add_argument(
        "--check-p0",
        action="store_true",
        help="Fail if ANY of the 12 BSOTA-47 P0 structural files (ast/sema/verify/semir) lacks direct tests.",
    )
    parser.add_argument(
        "--quiet",
        action="store_true",
        help="Suppress the full list of remaining zero-direct-test files.",
    )
    return parser.parse_args(argv)


def main(argv: list[str]) -> int:
    args = parse_args(argv)
    compiler_dir: pathlib.Path = args.root
    if not compiler_dir.is_dir():
        print(f"error: compiler directory not found: {compiler_dir}", file=sys.stderr)
        return 2

    stats, untested = audit_compiler(compiler_dir)
    total_files = sum(v[0] for v in stats.values())
    total_inline = sum(v[1] for v in stats.values())
    total_direct_only = sum(v[2] for v in stats.values())
    total_untested = len(untested)
    tested = total_files - total_untested
    pct = (100.0 * tested / total_files) if total_files else 100.0

    print("Subsystem       | Total | Inline | DirectOnly | Untested")
    print("----------------+-------+--------+------------+---------")
    for sub in sorted(stats.keys()):
        tot, inl, d_only, unt = stats[sub]
        print(f"{sub:<15s} | {tot:5d} | {inl:6d} | {d_only:10d} | {unt:8d}")
    print("----------------+-------+--------+------------+---------")
    print(
        f"{'TOTAL':<15s} | {total_files:5d} | {total_inline:6d} | {total_direct_only:10d} | {total_untested:8d}"
    )
    print(
        f"\nCompiler direct-test coverage: {tested}/{total_files} ({pct:.1f}%), "
        f"zero-direct-test={total_untested} (ratchet max={args.max_untested})"
    )

    if not args.quiet and untested:
        print("\nRemaining zero-direct-test files:")
        for rel in untested:
            tag = " [P0]" if rel in P0_FILES else ""
            print(f"  - {rel}{tag}")

    failed = False
    if total_untested > args.max_untested:
        print(
            f"\nFAIL: zero-direct-test count {total_untested} exceeds ratchet limit {args.max_untested}!",
            file=sys.stderr,
        )
        failed = True

    if args.check_p0:
        untested_set = set(untested)
        missing_p0 = [p for p in P0_FILES if p in untested_set]
        if missing_p0:
            print(
                f"\nFAIL: {len(missing_p0)}/12 P0 structural files still lack direct tests:",
                file=sys.stderr,
            )
            for p in missing_p0:
                print(f"  - {p}", file=sys.stderr)
            failed = True
        else:
            print("PASS: 12/12 P0 structural files directly tested (0 P0 blind spots)!")

    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
