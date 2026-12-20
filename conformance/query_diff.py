#!/usr/bin/env python3
"""JSON Pointer / member / element / integer differential: AemiJSON (JSON.subscript(pointer:)) vs al json_query. usage: query_diff.py SEED COUNT"""
import random, subprocess, sys, json
seed, count = int(sys.argv[1]), int(sys.argv[2]); R = random.Random(seed)
KEYS = ["a", "b", "", "a/b", "m~n", "~", "~0", "~1", "k\u00e9", "\U0001F600", " ", "0", "01", "-", "x" * 40, "key with space", "a\\b", 'q"r']
def jstr(s, escape=False):
    t = json.dumps(s, ensure_ascii=escape)
    return t
def val(d):
    r = R.random()
    if d == 3 and r < .9: r = R.random() * .6   # top level is mostly a container
    if d > 0 and r < .3: return "[" + ",".join(val(d - 1) for _ in range(R.randint(0, 5))) + "]"
    if d > 0 and r < .6:
        items = []
        for _ in range(R.randint(0, 5)):
            k = R.choice(KEYS); items.append(jstr(k, R.random() < .3) + ":" + val(d - 1))
        return "{" + ",".join(items) + "}"
    return R.choice(["null", "true", "false", "0", "-0", "7", "-9223372036854775808", "9223372036854775807", "9223372036854775808", "-9223372036854775809", "1.5", "1e3", "12345678901234567890", jstr(R.choice(KEYS)), '"\\u00e9\\n"'])
def esc(t): return t.replace("~", "~0").replace("/", "~1")
def pointer(doc):
    toks = []; node = doc
    for _ in range(R.choice([1, 2, 3, 3, 4])):
        if isinstance(node, dict) and node and R.random() < .95:
            k = R.choice(list(node)); toks.append(esc(k)); node = node[k]
        elif isinstance(node, list) and node and R.random() < .95:
            i = R.randrange(len(node)); toks.append(str(i)); node = node[i]
        elif not isinstance(node, (dict, list)) and R.random() < .9: break   # a leaf: stop, so most pointers resolve
        else: toks.append(R.choice(["0", "1", "01", "-", "+1", "a", "~", "~2", "~0~1", "", "99999999999", " 0", "00"])); node = None
    p = "".join("/" + t for t in toks)
    if R.random() < .05: p = R.choice(["a", "x/y", " /a"]) + p
    return p
docs = []
for _ in range(count):
    d = val(3)
    try: parsed = json.loads(d, object_pairs_hook=lambda pairs: dict(pairs))
    except Exception: parsed = None
    docs.append((d, pointer(parsed) if parsed is not None else "/a"))
inp = "".join(d.encode().hex() + "\t" + p.encode().hex() + "\n" for d, p in docs)
sw = subprocess.run(["swift-json/.build/release/jsonquery"], input=inp, capture_output=True, text=True).stdout.splitlines()
al = subprocess.run(["al-json/runner", "-q"], input=inp, capture_output=True, text=True).stdout.splitlines()
assert len(sw) == len(al) == count, (len(sw), len(al), count)
bad = 0; kinds = {}
for (d, p), s, a in zip(docs, sw, al):
    kinds[s.split(":")[0]] = kinds.get(s.split(":")[0], 0) + 1
    if s != a:
        bad += 1
        if bad <= 6: print("MISMATCH doc", d[:100], "ptr", repr(p), "\n  swift:", s[:80], "\n  al   :", a[:80])
print(f"seed {seed}: {count} (document, pointer) pairs {dict(sorted(kinds.items()))}, {bad} mismatches")
sys.exit(1 if bad else 0)
