#!/bin/bash
set -u
DIR="$(cd "$(dirname "$0")" && pwd)"
TM="$DIR/../target/release/backtrail"
[ -x "$TM" ] || TM="$DIR/../backtrail"
MODEL="${BACKTRAIL_RECAP_MODEL:-sonnet}"
export BACKTRAIL_COMPILE=1
export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
LIMIT=10; THREADS=(); DRY=
while [ $# -gt 0 ]; do
  case "$1" in
    --dry) DRY=1; shift ;;
    --limit) LIMIT="$2"; shift 2 ;;
    *) THREADS+=("$1"); shift ;;
  esac
done
if [ ${#THREADS[@]} -eq 0 ]; then
  while IFS= read -r t; do [ -n "$t" ] && THREADS+=("$t"); done < <("$TM" recap-queue --limit "$LIMIT")
fi
TMP="$(mktemp -d)" || exit 1
trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1
for t in "${THREADS[@]+"${THREADS[@]}"}"; do
  packet="$("$TM" recap-packet "$t")" || { echo "$t: no packet"; continue; }
  raw="$(printf '%s' "$packet" | "$DIR/ask.py" --tier medium --model "$MODEL" --budget 0.40 --system "$DIR/recap-prompt.md")" || { [ $? -eq 75 ] && exit 75; }
  DRY="$DRY" THREAD="$t" TM="$TM" RAW="$raw" python3 - <<'PY'
import json, os, re, subprocess, sys
t, tm, raw = os.environ["THREAD"], os.environ["TM"], os.environ["RAW"]
try:
    d = json.loads(raw)
    v = json.loads(re.sub(r"^```(?:json)?|```$", "", d["result"].strip(), flags=re.M).strip())
    assert isinstance(v, dict)
    v["_cost"] = f"usd={d.get('total_cost_usd', 0):.4f}"
except Exception as e:
    subprocess.run([tm, "recap-apply", t], input="{}", capture_output=True, text=True)
    print(f"{t}: failed ({type(e).__name__})"); sys.exit(0)
if os.environ.get("DRY"):
    print(json.dumps(v, indent=1)); sys.exit(0)
r = subprocess.run([tm, "recap-apply", t], input=json.dumps(v), capture_output=True, text=True)
print(f"{t}: {v['_cost']} · {(r.stdout or r.stderr).strip()}")
PY
done
