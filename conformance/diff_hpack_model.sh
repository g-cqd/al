#!/usr/bin/env bash
# Valid streams from an independent model encoder: both decoders must reproduce the model's header lists exactly.
set -euo pipefail; cd "$(dirname "$0")"; seed=$1; count=$2; table=${3:-4096}
python3 model_hpack.py "$seed" "$count" "$table" /tmp/hm$seed
for who in swift-hpack/.build/release/hpackdiff al-hpack/runner; do
  $who "$table" < /tmp/hm$seed.in | sed -E 's/ [n-]$//' > /tmp/hm$seed.out
  if cmp -s /tmp/hm$seed.out /tmp/hm$seed.exp; then echo "seed $seed table $table: $count connections  $(basename $who): EXACT MATCH with model ($(grep -c '^H ' /tmp/hm$seed.exp) fields)"
  else echo "seed $seed $(basename $who): DIFFERENT"; diff /tmp/hm$seed.out /tmp/hm$seed.exp | head -6; fi
done
