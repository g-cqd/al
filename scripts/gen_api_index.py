#!/usr/bin/env python3
"""Generate docs-site/api-index.json directly from std/**/*.al (ZERO Swift compiler required)."""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
STD_DIR = ROOT / "std"

MOD_RE = re.compile(r"^(?:(draft|safe|proven|sealed)\s+)?(?:(seam)\s+)?mod\s+([A-Za-z0-9_.]+)")
USE_RE = re.compile(r"^use\s+([A-Za-z0-9_.]+)")
TYPE_RE = re.compile(
    r"^pub\s+(?:linear\s+)?(?:unsafe\s+)?(struct|enum|protocol|actor|typealias)\s+([A-Za-z_][A-Za-z0-9_]*)"
)
FN_RE = re.compile(
    r"^pub\s+(?:(native)\s+)?(?:(static|mutating|consuming)\s+)?(fun|init)\s+([A-Za-z_][A-Za-z0-9_]*)?"
)
PROP_RE = re.compile(
    r"^pub\s+(?:static\s+)?(let|var)\s+([A-Za-z_][A-Za-z0-9_]*)\s*:"
)


def slugify(text: str) -> str:
    s = re.sub(r"[^A-Za-z0-9]+", "-", text.strip().lower()).strip("-")
    return s or "symbol"


def parse_doc_block(lines: list[str]) -> dict:
    summary_parts: list[str] = []
    discussion_lines: list[str] = []
    params: list[dict] = []
    returns: str | None = None
    see_also: list[str] = []
    in_discussion = False

    for raw in lines:
        line = raw.lstrip()
        if line.startswith("///"):
            line = line[3:]
            if line.startswith(" "):
                line = line[1:]
        if line.startswith("@param "):
            rest = line[7:].strip().split(None, 1)
            if rest:
                params.append({"name": rest[0], "description": rest[1] if len(rest) > 1 else ""})
        elif line.startswith("@returns "):
            returns = line[9:].strip()
        elif line.startswith("@see "):
            see_also.append(line[5:].strip())
        elif not in_discussion:
            if not line.strip():
                if summary_parts:
                    in_discussion = True
            else:
                summary_parts.append(line.strip())
        else:
            discussion_lines.append(line)

    return {
        "summary": " ".join(summary_parts).strip(),
        "discussion": "\n".join(discussion_lines).strip(),
        "params": params,
        "returns": returns,
        "throwsList": [],
        "seeAlso": see_also,
        "notes": [],
        "warnings": [],
    }


def extract_module(path: Path) -> dict | None:
    rel = path.relative_to(STD_DIR).as_posix()
    source = path.read_text(encoding="utf-8")
    lines = source.splitlines()

    policy = "safe"
    is_seam = False
    mod_name = "al.std." + rel[:-3].replace("/", ".")
    imports: list[str] = []
    mod_doc_lines: list[str] = []
    pending_doc: list[str] = []
    seen_mod = False
    current_owner: str | None = None
    brace_depth = 0
    owner_depth = 0
    symbols: list[dict] = []
    used_anchors: dict[str, int] = {}

    slug = slugify(mod_name.removeprefix("al.std.").replace(".", "-"))
    source_slug = slugify(rel[:-3].replace("/", "-"))
    area = rel.split("/", 1)[0]

    def unique_anchor(base: str) -> str:
        a = slugify(base)
        if a in ("main", "header", "footer", "nav", "search"):
            a = f"sym-{a}"
        cnt = used_anchors.get(a, 0)
        used_anchors[a] = cnt + 1
        return a if cnt == 0 else f"{a}-{cnt}"

    for idx, raw in enumerate(lines, start=1):
        stripped = raw.strip()
        if stripped.startswith("///"):
            if not seen_mod:
                mod_doc_lines.append(stripped)
            else:
                pending_doc.append(stripped)
            continue

        if not seen_mod:
            m = MOD_RE.match(stripped)
            if m:
                policy = m.group(1) or "safe"
                is_seam = bool(m.group(2))
                mod_name = m.group(3)
                slug = slugify(mod_name.removeprefix("al.std.").replace(".", "-"))
                seen_mod = True
                pending_doc = []
                continue
            if stripped and not stripped.startswith("//"):
                seen_mod = True

        u = USE_RE.match(stripped)
        if u:
            imports.append(u.group(1))
            pending_doc = []
            continue

        indent = len(raw) - len(raw.lstrip(" "))
        if current_owner and brace_depth <= owner_depth and stripped == "}":
            current_owner = None

        tm = TYPE_RE.match(stripped)
        if tm and indent == 0:
            kind, name = tm.group(1), tm.group(2)
            sig = stripped.split("{", 1)[0].strip()
            anchor = unique_anchor(name)
            symbols.append({
                "id": f"{mod_name}.{name}",
                "name": name,
                "owner": None,
                "qualifiedName": name,
                "anchor": anchor,
                "moduleName": mod_name,
                "kind": kind,
                "visibility": "public",
                "isNative": False,
                "signature": sig,
                "specSummary": f"policy: {policy}" if policy in ("proven", "sealed") else None,
                "proofStatus": "PROVEN" if policy in ("proven", "sealed") else None,
                "filePath": f"std/{rel}",
                "sourceSlug": source_slug,
                "line": idx,
                "doc": parse_doc_block(pending_doc),
                "members": [],
                "references": [],
            })
            if kind in ("struct", "enum", "protocol", "actor"):
                current_owner = name
                owner_depth = brace_depth
            pending_doc = []
        elif stripped.startswith("pub "):
            fm = FN_RE.match(stripped)
            pm = PROP_RE.match(stripped) if not fm else None
            if fm:
                is_native = bool(fm.group(1))
                kind = "initializer" if fm.group(3) == "init" else ("method" if current_owner and indent > 0 else "function")
                name = "init" if fm.group(3) == "init" else (fm.group(4) or "fun")
                owner = current_owner if indent > 0 else None
                qname = f"{owner}.{name}" if owner else name
                sig = stripped.split("{", 1)[0].strip()
                anchor = unique_anchor(qname)
                symbols.append({
                    "id": f"{mod_name}.{qname}#{idx}",
                    "name": name,
                    "owner": owner,
                    "qualifiedName": qname,
                    "anchor": anchor,
                    "moduleName": mod_name,
                    "kind": kind,
                    "visibility": "public",
                    "isNative": is_native,
                    "signature": sig,
                    "specSummary": None,
                    "proofStatus": "PROVEN" if policy in ("proven", "sealed") else None,
                    "filePath": f"std/{rel}",
                    "sourceSlug": source_slug,
                    "line": idx,
                    "doc": parse_doc_block(pending_doc),
                    "members": [],
                    "references": [],
                })
                pending_doc = []
            elif pm and current_owner and indent > 0:
                kind = "property"
                name = pm.group(2)
                qname = f"{current_owner}.{name}"
                sig = stripped.split("{", 1)[0].strip()
                anchor = unique_anchor(qname)
                symbols.append({
                    "id": f"{mod_name}.{qname}#{idx}",
                    "name": name,
                    "owner": current_owner,
                    "qualifiedName": qname,
                    "anchor": anchor,
                    "moduleName": mod_name,
                    "kind": kind,
                    "visibility": "public",
                    "isNative": False,
                    "signature": sig,
                    "specSummary": None,
                    "proofStatus": "PROVEN" if policy in ("proven", "sealed") else None,
                    "filePath": f"std/{rel}",
                    "sourceSlug": source_slug,
                    "line": idx,
                    "doc": parse_doc_block(pending_doc),
                    "members": [],
                    "references": [],
                })
                pending_doc = []
        elif stripped and not stripped.startswith("//"):
            pending_doc = []

        brace_depth += stripped.count("{") - stripped.count("}")
        if current_owner and brace_depth <= owner_depth and "{" not in stripped and "}" in stripped:
            current_owner = None

    mod_doc = parse_doc_block(mod_doc_lines)
    return {
        "name": mod_name,
        "slug": slug,
        "category": area,
        "policy": policy,
        "isSeam": is_seam,
        "relativeFile": rel,
        "sourceSlug": source_slug,
        "summary": mod_doc["summary"] or f"Standard library module `{mod_name}`.",
        "discussion": mod_doc["discussion"],
        "imports": imports,
        "source": source,
        "symbols": symbols,
    }


def main() -> int:
    out_path = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "docs-site" / "api-index.json"
    modules = []
    symbol_lookup: dict[str, dict] = {}
    for p in sorted(STD_DIR.rglob("*.al")):
        mod = extract_module(p)
        if mod is None:
            continue
        modules.append(mod)
        for sym in mod["symbols"]:
            target = {
                "moduleName": mod["name"],
                "moduleSlug": mod["slug"],
                "anchor": sym["anchor"],
            }
            symbol_lookup.setdefault(sym["qualifiedName"], target)
            symbol_lookup.setdefault(f"{mod['name']}.{sym['qualifiedName']}", target)

    graph = {
        "rootTitle": "al Standard Library API",
        "modules": modules,
        "symbolLookup": symbol_lookup,
    }
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(graph, indent=2) + "\n", encoding="utf-8")
    total_syms = sum(len(m["symbols"]) for m in modules)
    print(f"OK: generated {out_path} ({len(modules)} std modules, {total_syms} public symbols)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
