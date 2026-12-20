import subprocess
METH = {1: "GET", 2: "HEAD", 3: "POST", 4: "PUT", 5: "DELETE", 6: "OPTIONS", 7: "PATCH", 8: "CONNECT", 9: "TRACE"}
def val(h): return bytes.fromhex(h).decode("utf-8", "replace").encode().hex()
def norm(line, is_al):
    p = line.split(" ")
    if p[0] != "ok": return p[0]
    meth = METH.get(int(p[1]), "EXT") if is_al else (p[1] if p[1] in METH.values() else "EXT")
    hs = ",".join(sorted(f"{bytes.fromhex(a.split('=')[0]).lower().hex()}={val(a.split('=')[1])}" for a in (p[7].split(",") if len(p) > 7 and p[7] else [])))
    return f"ok {meth} {p[2]} v{p[3]} f{p[4]} cl{p[5]} consumed{p[6]} {hs}"
def run(inputs):
    inp = "".join(m.hex() + "\n" for m in inputs)
    sw = subprocess.run(["swift-h1/.build/release/h1diff"], input=inp, capture_output=True, text=True).stdout.splitlines()
    al = subprocess.run(["al-h1/runner"], input=inp, capture_output=True, text=True).stdout.splitlines()
    return [(norm(s, False), norm(a, True)) for s, a in zip(sw, al)]
def mismatch(m, s, a):
    if b"\r\n\r\n" not in m and s.split()[0] in ("inc", "err") and a.split()[0] in ("inc", "err"): return False
    if s.startswith("ok") and a.startswith("err") and " cl" in s:   # al enforces maximumBodyBytes in the head parse (policy); skip huge CL
        try:
            if int(s.split(" cl")[1].split()[0]) > 16_777_216: return False
        except ValueError: pass
    return s != a
def minimize(m):
    cur = m
    changed = True
    while changed:
        changed = False
        for gran in (max(len(cur) // 2, 1), max(len(cur) // 4, 1), 8, 4, 2, 1):
            i = 0
            while i < len(cur):
                cand = cur[:i] + cur[i + gran:]
                if cand:
                    r = run([cand])[0]
                    if mismatch(cand, *r): cur, changed = cand, True; continue
                i += gran
    return cur
