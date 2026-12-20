#!/usr/bin/env bash
# usage: diff_json.sh SEED COUNT  -> compares al vs AemiJSON verdicts over a seeded corpus (xargs-batched)
set -euo pipefail
cd "$(dirname "$0")"; seed=$1; count=$2; d=/tmp/fz$seed
python3 fuzz_json.py "$seed" "$count" "$d"
find "$d" -name '*.json' -print0 | xargs -0 -n 5000 swift-json/.build/release/jsonverdict | sort > "/tmp/sw$seed.tsv"
find "$d" -name '*.json' -print0 | xargs -0 -n 5000 al-json/runner | sort > "/tmp/al$seed.tsv"
join -t$'\t' "/tmp/sw$seed.tsv" "/tmp/al$seed.tsv" | awk -F'\t' -v s="$seed" '{n++; if($2=="ok")v++} $2!=$3{x++; if(x<6)print "DIFF",$0} END{printf "seed %s: %d docs (%d valid), %d disagreements\n", s, n, v, x+0}'
# value-level: canonical dumps (decoded strings, numbers, structure, duplicate keys last-wins) must match for every valid doc
find "$d" -name '*.json' -print0 | xargs -0 -n 5000 swift-json/.build/release/jsondump | sort > "/tmp/dsw$seed.tsv"
find "$d" -name '*.json' -print0 | xargs -0 -n 5000 al-json/runner -d | sort > "/tmp/dal$seed.tsv"
python3 compare_dump.py "/tmp/dsw$seed.tsv" "/tmp/dal$seed.tsv"
