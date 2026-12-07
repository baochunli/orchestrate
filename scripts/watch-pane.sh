#!/bin/bash
# watch-pane.sh <lane | pane_id | block_id> [stall_minutes=10]
# Exits (so the orchestrator is notified) when the lane's agent stops working, waits for input, or its visible output
# hasn't changed for <stall_minutes> while "working". Rex lanes: pass the lane name (or its block ID); herdr: the
# pane ID (a lane name also works). Prints STOPPED / QUESTION / STALL / GONE.
. "$(dirname "$0")/orch-env.sh"; . "$(dirname "$0")/mux.sh"
p=$1; lim=${2:-10}; last=""; same=0; idle=0; MUX=$(orch_mux)
st_of() {
  if [ "$MUX" = herdr ] && ! lane_exists "$p"; then
    herdr pane list 2>/dev/null | python3 -c "
import json,sys
for x in json.load(sys.stdin)['result'].get('panes',[]):
  if x.get('pane_id')=='$p': print(x.get('agent_status'))"
  else lane_status "$p"; fi
}
screen() {
  if [ "$MUX" = herdr ] && ! lane_exists "$p"; then herdr pane read "$p" --lines "$1" 2>/dev/null; else lane_read "$p" "$1"; fi
}
while true; do
  st=$(st_of)
  out=$(screen 40 | grep -v -E "^\s*$|esc to cancel|esc to interrupt|Thought for|⣻|⣽|⣾|⣷|⣯|⣟|⡿|⢿" | md5)
  if [ -z "$st" ] || { [ "$st" = done ] && [ "$MUX" = rex ]; }; then echo "GONE $p $(date +%H:%M)"; exit 0; fi
  if [ "$st" = blocked ]; then echo "QUESTION $p $(date +%H:%M)"; exit 0; fi
  if [ "$st" != "working" ]; then idle=$((idle+1)); [ $idle -ge 2 ] && { echo "STOPPED $p status=$st $(date +%H:%M)"; exit 0; }; else idle=0; fi
  if [ "$out" = "$last" ]; then same=$((same+1)); else same=0; last=$out; fi
  [ $same -ge $lim ] && { echo "STALL $p no output change for ${lim} min $(date +%H:%M)"; exit 0; }
  screen 8 | grep -v "auto-approved" | grep -qE "$ORCH_QUESTION_RE" && { echo "QUESTION $p $(date +%H:%M)"; exit 0; }
  sleep 60
done
