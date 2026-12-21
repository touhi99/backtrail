#!/bin/bash
set -u
DIR="$(cd "$(dirname "$0")" && pwd)"
TM="$DIR/../target/release/backtrail"
[ -x "$TM" ] || TM="$DIR/../backtrail"
MODEL="${BACKTRAIL_STALE_MODEL:-haiku}"
export BACKTRAIL_COMPILE=1
LIMIT=30; IDS=(); DRY=; AGAIN=
while [ $# -gt 0 ]; do
  case "$1" in
    --dry) DRY=1; shift ;;
    --again) AGAIN=--again; shift ;;
    --limit) LIMIT="$2"; shift 2 ;;
    *) IDS+=("$1"); shift ;;
  esac
done
if [ ${#IDS[@]} -eq 0 ]; then
  while IFS= read -r i; do [ -n "$i" ] && IDS+=("$i"); done < <("$TM" stale-queue --limit "$LIMIT" $AGAIN)
fi
TMP="$(mktemp -d)" || exit 1
trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1
for id in "${IDS[@]+"${IDS[@]}"}"; do
  packet="$("$TM" stale-packet "$id")" || { echo "$id: no packet"; continue; }
  rc=0
  raw="$(printf '%s' "$packet" | "$DIR/ask.py" --tier small --model "$MODEL" --budget 0.10 --system "$DIR/stale-prompt.md")" || rc=$?
  [ "$rc" -eq 75 ] && { echo "quota reached, stopping"; exit 75; }
  DRY="$DRY" ID="$id" TM="$TM" RAW="$raw" python3 - <<'PY'
import json, os, re, subprocess, sys
id_, tm, raw = os.environ["ID"], os.environ["TM"], os.environ["RAW"]
try:
    d = json.loads(raw)
    cost = f"usd={d.get('total_cost_usd', 0):.4f}"
    v = json.loads(re.sub(r"^```(?:json)?|```$", "", d["result"].strip(), flags=re.M).strip())
    assert isinstance(v, dict)
    v["id"] = id_
except Exception as e:
    print(f"{id_}: failed ({type(e).__name__})"); sys.exit(0)
if os.environ.get("DRY"):
    print(json.dumps(dict(v, _cost=cost))); sys.exit(0)
r = subprocess.run([tm, "stale-apply"], input=json.dumps(v), capture_output=True, text=True)
print(f"{id_}: {cost} · {(r.stdout or r.stderr).strip()}")
PY
done
