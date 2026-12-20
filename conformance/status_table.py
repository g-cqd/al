#!/usr/bin/env python3
"""Every status line al's HTTP/1 serializer can emit must carry the same reason phrase and length as AemiHTTP's HTTPStatus table."""
import re, sys
sw = open("/Users/gc/Developer/family/AemiHTTP/Sources/Core/HTTPCore/HTTPStatus+ReasonPhrase.swift").read()
table = {int(c): p for c, p in re.findall(r'(\d{3}): "([^"]+)"', sw)}
al = open("/Users/gc/Developer/_sandbox/worktrees/al-port/std/http/h1/serializer.al").read()
bad = 0; n = 0
for code, phrase, ln in re.findall(r'let s: Span<u8> = " (\d{3}) ([^\\"]+)\\r\\n"\s*\n\s*HTTP1Serializer\.writeBytes\(inout out, at: cursor, s, length: (\d+)\)', al):
    n += 1; want = table.get(int(code))
    ok = want == phrase and int(ln) == len(f" {code} {phrase}\r\n")
    bad += not ok
    if not ok: print(f"  {code}: al '{phrase}' (len {ln}) vs AemiHTTP '{want}'")
print(f"{n} al status lines checked against AemiHTTP's table: {'ALL MATCH' if not bad else str(bad)+' DIFFER'}")
sys.exit(1 if bad or n < 15 else 0)
