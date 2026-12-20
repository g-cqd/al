#!/usr/bin/env python3
"""Extract RFC 7541 Appendix C.3-C.6 request/response series from the RFC text; run them through a decoder CLI; compare to the RFC's header lists."""
import re, sys, subprocess
txt = open("rfc7541.txt").read()
sec = re.split(r"\n(?=C\.[1-6]\.[0-9]\.  )", txt)
series = {}  # "C.3" -> list of (hexblock, headers)
for s in sec:
    m = re.match(r"C\.([3-6])\.([0-9])\.  ", s)
    if not m: continue
    key = f"C.{m.group(1)}"
    hl = re.search(r"Header list to encode:\n\n(.*?)\n\n   Hex dump", s, re.S)
    hx = re.search(r"Hex dump of encoded data:\n\n(.*?)\n\n", s, re.S)
    headers = []
    for l in hl.group(1).splitlines():
        l = l.strip()
        if not l or l.startswith("Peon & Ruellan") or l.startswith("RFC 7541"): continue
        n, _, v = l.partition(": ")
        headers.append((n, v.rstrip(":") if v == "" else v))
    hexs = "".join(re.sub(r"[^0-9a-f]", "", ln.split("|")[0]) for ln in hx.group(1).splitlines())
    series.setdefault(key, []).append((hexs, headers))
fails = 0
for key, blocks in series.items():
    table = 4096 if key in ("C.3", "C.4") else 256
    line = " ".join(b[0] for b in blocks) + "\n"
    out = subprocess.run(sys.argv[1:] + [str(table)], input=line, capture_output=True, text=True).stdout
    got, cur = [], []
    for l in out.splitlines():
        if l.startswith("H "):
            _, n, v, *_ = l.split(" ")
            cur.append((bytes.fromhex(n).decode(), bytes.fromhex(v).decode()))
        elif l == ".": got.append(cur); cur = []
        elif l == "E": got.append("ERR")
    for i, (hexs, headers) in enumerate(blocks):
        ok = i < len(got) and got[i] == headers
        fails += not ok
        print(f"  {key}.{i+1} {'PASS' if ok else 'FAIL'}  ({len(headers)} headers, {len(hexs)//2} bytes)")
        if not ok: print("     expected", headers, "\n     got     ", got[i] if i < len(got) else None)
print("RFC 7541 Appendix C.3-C.6:", "ALL PASS" if not fails else f"{fails} FAILED")
sys.exit(1 if fails else 0)
