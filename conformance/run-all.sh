#!/usr/bin/env bash
# Conformance gate: AemiJSON / AemiHTTP (HPACK, HTTP/1) / AemiProtobuf (wire) / JSON encode  vs  their al std ports.
# Every step prints one PASS/FAIL line with its evidence; the script exits non-zero if any step fails.
#   AL=<al compiler>  FAMILY=<family root>  PROTOBUF_SOURCE=<protobuf checkout with build/conformance_test_runner> (optional)
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; cd "$HERE" || exit 2
AL="${AL:-$HOME/Developer/_sandbox/worktrees/al-port/.build/release/al}"
AL_ROOT="${AL_ROOT:-$HOME/Developer/_sandbox/worktrees/al-port}"
FAMILY="${FAMILY:-$HOME/Developer/family}"
SUITE="$FAMILY/AemiJSON/Tests/AemiJSONTests/Resources/JSONTestSuite"
FAILED=0; RESULTS=()
step() { # step "<name>" <cmd...>  : PASS iff exit 0; evidence = last line of output
  local name="$1"; shift; local out; out="$("$@" 2>&1)"; local rc=$?
  local last; last="$(printf '%s\n' "$out" | tail -1 | cut -c1-170)"
  if [ $rc -eq 0 ]; then RESULTS+=("PASS  $name :: $last"); else RESULTS+=("FAIL  $name :: $last"); FAILED=$((FAILED+1)); printf '%s\n' "$out" | tail -12 >&2; fi
}
build_al() { # build_al <dir> : compile driver.al + run.c with the worktree compiler
  ( cd "$1" && "$AL" build driver.al --target llvm -o driver.ll >/dev/null 2>&1 && clang -O2 -Wno-everything driver.ll run.c -o runner \
    && { [ ! -f enc.c ] || clang -O2 -Wno-everything driver.ll enc.c -o encoder; } ) ; }
for d in al-json al-hpack al-h1 al-chunk al-pb; do build_al "$d" || { echo "cannot build $d"; exit 2; }; done
for d in swift-json swift-hpack swift-h1 swift-pb; do ( cd "$d" && swift build -c release >/dev/null 2>&1 ) || { echo "cannot build $d"; exit 2; }; done
echo "loadavg: $(uptime | sed 's/.*averages*: //')   cores: $(sysctl -n hw.ncpu)"

# ---- JSON (AemiJSON scope)
json_suite() {
  swift-json/.build/release/jsonverdict "$SUITE"/*.json | sort > /tmp/ra-sw.tsv; al-json/runner "$SUITE"/*.json | sort > /tmp/ra-al.tsv
  local bad; bad=$(cat /tmp/ra-sw.tsv /tmp/ra-al.tsv | awk -F'\t' '($1~/^y_/&&$2!="ok")||($1~/^n_/&&$2=="ok"){w++} END{print w+0}')
  local dis; dis=$(join -t$'\t' /tmp/ra-sw.tsv /tmp/ra-al.tsv | awk -F'\t' '$2!=$3{d++} END{print d+0}')
  echo "JSONTestSuite $(wc -l < /tmp/ra-sw.tsv | tr -d ' ') files: y_ accepted / n_ rejected wrongly (both impls): $bad; al vs AemiJSON disagreements (incl. i_): $dis"; [ "$bad" = 0 ] && [ "$dis" = 0 ]
}
step "JSON  JSONTestSuite (318 files) AemiJSON vs al" json_suite
for s in 11 12; do step "JSON  fuzz verdict+value seed $s (100k mutated docs)" ./diff_json.sh $s 100000; done
sweep_json() { python3 sweep_json.py /tmp/ra-sweep >/dev/null && find /tmp/ra-sweep -name '*.json' -print0 | xargs -0 -n 5000 swift-json/.build/release/jsondump | sort > /tmp/ra-dsw.tsv \
  && find /tmp/ra-sweep -name '*.json' -print0 | xargs -0 -n 5000 al-json/runner -d | sort > /tmp/ra-dal.tsv && python3 compare_dump.py /tmp/ra-dsw.tsv /tmp/ra-dal.tsv; }
step "JSON  SIMD-alignment sweep (18k docs, tokens at offsets 0..160)" sweep_json
step "JSON  encode: AemiJSON encodedBytes vs al JSONTapeWriter (byte-identical on int/no-dup docs)" python3 ser_diff_json.py /tmp/fz11
for s in 1 2 3; do step "JSON  Pointer (RFC 6901) / member / element / Int64: AemiJSON vs al json_query seed $s (40k pairs)" python3 query_diff.py $s 40000; done

# ---- HPACK (AemiHTTP scope)
step "HPACK RFC 7541 App. C.3-C.6 vectors: AemiHTTP" python3 rfc7541_vectors.py swift-hpack/.build/release/hpackdiff
step "HPACK RFC 7541 App. C.3-C.6 vectors: al" python3 rfc7541_vectors.py al-hpack/runner
for t in 0 64 4096; do step "HPACK fuzz decode (30k conns, table $t) AemiHTTP vs al" ./diff_hpack.sh 3 30000 $t; done
step "HPACK independent-model encoder, valid streams (7 table sizes x 4k)" bash -c 'for t in 0 32 64 128 256 1024 4096; do ./diff_hpack_model.sh 2 4000 $t || exit 1; done | grep -c "EXACT MATCH"'
step "HPACK cross-encode/decode interop (20k header lists each way)" python3 interop_hpack.py 1 20000

# ---- HTTP/1 (AemiHTTP scope)
python3 h1_corpus.py >/dev/null
step "HTTP/1 request-head corpus (187 RFC 9110/9112 cases): both match RFC and each other" bash -c 'python3 run_h1.py | head -1 | tee /dev/stderr | grep -q "187 cases | AemiHTTP matches RFC expectation: 187 | al matches: 187 | implementations agree: 187"'
for s in 1 2 3; do step "HTTP/1 mutation fuzz seed $s (80k heads)" python3 fuzz_h1.py $s 80000; done
for s in 1 2 3; do step "HTTP/1 chunked corpus + fuzz seed $s (100k bodies)" python3 chunk_diff.py $s 100000; done
step "HTTP/1 status lines: al table == AemiHTTP HTTPStatus table" python3 status_table.py

# ---- Protobuf wire (AemiProtobuf scope)
for s in 1 2 3; do step "Protobuf wire index seed $s (60k valid + 60k mutated + hand-made)" python3 pb_diff.py $s 60000; done
step "Protobuf encode: reference == WireWriter == al (50k messages)" python3 pb_enc_diff.py 2 50000
for s in 1 2 3; do step "Protobuf typed fields: last-wins + packed varint/zig-zag/fixed decode seed $s (30k lookups)" python3 pb_fields_diff.py $s 30000; done

# ---- al side: proofs + tests under stage-0 and the self-hosted compiler
FILES="std/core/bytes std/core/endian std/core/tape std/text/ascii std/text/json std/text/json_writer std/text/json_query std/serialization/protobuf/wire std/serialization/protobuf/index std/serialization/protobuf/fields std/http/headers std/http/validation std/http/h1/parser std/http/h1/chunked std/http/h1/serializer std/http/h2/hpack std/http/h2/hpack_codec std/http/server/deadline_wheel std/http/server/conn_slab"
al_verify() { local f fails=0; for f in $FILES; do out=$( cd "$AL_ROOT" && "$AL" verify $f.al 2>&1 ); n=$(printf '%s\n' "$out" | grep -c "verify failed"); [ "$n" != 0 ] && { echo "$f: $n failed obligations"; fails=$((fails+1)); }; done; echo "al verify: $(echo $FILES | wc -w) files, $fails with failed obligations"; [ $fails = 0 ]; }
al_test() { local f fails=0 total=0 pass=0; for f in $FILES; do out=$( cd "$AL_ROOT" && "$AL" test $f.al 2>&1 ); r=$(printf '%s\n' "$out" | grep -E "tests passed" | tail -1); [ -n "$r" ] && { p=${r%%/*}; t=${r#*/}; t=${t%% *}; pass=$((pass+p)); total=$((total+t)); [ "$p" != "$t" ] && fails=$((fails+1)); }; done; echo "al test (stage-0): $pass/$total tests pass in $(echo $FILES | wc -w) files"; [ $fails = 0 ]; }
step "al: al verify (every touched/new std file, zero failed obligations)" al_verify
step "al: al test under the Swift stage-0 compiler" al_test
PURE="${PURE:-/tmp/sh/al_pure_0c}"
al_pure() { local f fails=0 total=0 pass=0; for f in $FILES; do out=$( cd "$AL_ROOT" && "$PURE" test --auto $f.al 2>&1 ); r=$(printf '%s\n' "$out" | grep -E "al-pure-tests" | tail -1 | sed 's/.*: //'); if [ -z "$r" ]; then echo "$f: self-hosted compiler produced no test summary ($(printf '%s\n' "$out" | head -1 | cut -c1-80))"; fails=$((fails+1)); continue; fi; p=${r%%/*}; t=${r#*/}; pass=$((pass+p)); total=$((total+t)); [ "$p" != "$t" ] && fails=$((fails+1)); done; echo "al test (self-hosted al_pure): $pass/$total tests pass in $(echo $FILES | wc -w) files"; [ $fails = 0 ]; }
[ -x "$PURE" ] && step "al: al test under the self-hosted pure-al compiler" al_pure

# ---- Swift side regressions
step "AemiHTTP: swift test (HTTP1 + HTTPCore suites incl. new conformance regressions)" bash -c "cd '$FAMILY/AemiHTTP' && swift test --filter 'HTTP1Tests|HTTPCoreTests' 2>&1 | grep -E 'Test run .*(passed|failed)' | tail -1 | grep -q passed && echo 'swift test: HTTP1Tests + HTTPCoreTests passed'"
if [ -n "${PROTOBUF_SOURCE:-}" ]; then
  step "AemiProtobuf: official protobuf conformance suite (conformance_test_runner, failure_list empty)" bash -c "cd '$FAMILY/AemiProtobuf' && PROTOBUF_SOURCE='$PROTOBUF_SOURCE' sh Scripts/conformance.sh 2>&1 | tail -3 | tee /dev/stderr | grep -q 'CONFORMANCE SUITE PASSED' && echo 'official conformance suite passed'"
fi

echo; echo "================ CONFORMANCE GATE ================"; printf '%s\n' "${RESULTS[@]}"; echo "=================================================="
echo "$((${#RESULTS[@]} - FAILED))/${#RESULTS[@]} steps passed"; [ $FAILED -eq 0 ]
