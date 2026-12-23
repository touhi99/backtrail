#!/bin/bash
set -u
DIR="$(cd "$(dirname "$0")" && pwd)"
TM="$DIR/../target/release/backtrail"
[ -x "$TM" ] || TM="$DIR/../backtrail"
extra_path="$HOME/.local/bin:$HOME/.bun/bin:$HOME/.volta/bin:$HOME/.asdf/shims:$HOME/.mise/shims:$HOME/.local/share/mise/shims:$HOME/.npm-global/bin:/opt/homebrew/bin:/usr/local/bin"
if [ -d "$HOME/.nvm/versions/node" ]; then
  nvm_bin="$(ls -1d "$HOME"/.nvm/versions/node/*/bin 2>/dev/null | sort -V | tail -n 1)"
  [ -n "$nvm_bin" ] && extra_path="$extra_path:$nvm_bin"
fi
export PATH="$extra_path:$PATH"
[ "${BACKTRAIL_COMPILE_ON_END:-1}" = "0" ] && exit 0
HOME_DIR="$("$TM" home)" || exit 1
LOCK="$HOME_DIR/sweep.lock"
if ! mkdir "$LOCK" 2>/dev/null; then
  stale=0
  if [ -f "$LOCK/pid" ]; then
    pid="$(cat "$LOCK/pid" 2>/dev/null || true)"
    case "$pid" in
      ''|*[!0-9]*) [ -n "$(find "$LOCK" -maxdepth 0 -mmin +180 2>/dev/null)" ] && stale=1 ;;
      *) kill -0 "$pid" 2>/dev/null || stale=1 ;;
    esac
  elif [ -n "$(find "$LOCK" -maxdepth 0 -mmin +180 2>/dev/null)" ]; then
    stale=1
  fi
  if [ "$stale" -eq 1 ]; then
    rm -rf "$LOCK" 2>/dev/null
    mkdir "$LOCK" 2>/dev/null || exit 0
  else
    exit 0
  fi
fi
printf '%s\n' "$$" > "$LOCK/pid"
trap 'rm -rf "$LOCK" 2>/dev/null' EXIT
LOG="$HOME_DIR/logs/sweep.log"
model_step() {
  local rc=0
  "$@" || rc=$?
  [ "$rc" -ne 75 ] && return "$rc"
  echo "model quota reached, stopping the sweep"
  "$TM" status | head -1
  exit 0
}
mkdir -p "$HOME_DIR/logs"
{
  echo "== sweep $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  for conv in "$HOME_DIR"/converters/*; do
    [ -x "$conv" ] || continue
    "$conv" "$HOME_DIR/inbox" || echo "converter failed: $conv"
  done
  "$TM" ingest >/dev/null 2>&1
  "$TM" embed 2>&1
  tried="|"
  for _ in 1 2 3; do
    refs=()
    while IFS= read -r r; do
      [ -z "$r" ] && continue
      case "$tried" in *"|$r|"*) continue ;; esac
      refs+=("$r")
      tried="${tried}${r}|"
    done < <("$TM" extract-queue --no-cap --limit 1000)
    [ ${#refs[@]} -eq 0 ] && break
    model_step "$DIR/extract.sh" "${refs[@]}"
  done
  for _ in 1 2 3; do
    [ -z "$("$TM" resolve-queue --limit 1)" ] && break
    model_step "$DIR/resolve.sh" --limit 1000
  done
  tried="|"
  for _ in 1 2 3; do
    ids=()
    while IFS= read -r i; do
      [ -z "$i" ] && continue
      case "$tried" in *"|$i|"*) continue ;; esac
      ids+=("$i")
      tried="${tried}${i}|"
    done < <("$TM" resolve-queue --reverses --limit 1000)
    [ ${#ids[@]} -eq 0 ] && break
    model_step "$DIR/resolve.sh" --reverses "${ids[@]}"
  done
  "$TM" prs >/dev/null 2>&1
  model_step "$DIR/finish.sh" --limit 15
  model_step "$DIR/howto.sh" --limit 15
  model_step "$DIR/recap.sh" --limit 5
  model_step "$DIR/corrections.sh" --batches 3
  today="$(date +%F)"
  if [ "$(cat "$HOME_DIR/stale.day" 2>/dev/null)" != "$today" ]; then
    model_step "$DIR/stale.sh" --limit 15 && printf '%s\n' "$today" > "$HOME_DIR/stale.day"
  fi
  "$TM" ingest >/dev/null 2>&1
  "$TM" status | head -1
} >> "$LOG" 2>&1
