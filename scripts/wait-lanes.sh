#!/bin/bash
# usage: wait-lanes.sh <lane> [<lane>...]
# Returns when any lane finishes for real (done/idle/blocked, after a settle) or after ORCH_WAIT_MAX seconds
# (default 1760). Prints "first: <lane> (<status>)" or "timeout", then every lane's status. Rex or herdr (mux.sh).
# Lanes that stopped on a model-capacity error (screen matches $ORCH_CAPACITY_RE) are re-prompted to continue.
# herdr can report a lane done mid-turn, so a lane whose screen still shows "esc to interrupt" counts as working.
. "$(dirname "$0")/orch-env.sh"
. "$(dirname "$0")/mux.sh"
RE=${ORCH_CAPACITY_RE:-"at capacity|stream disconnected|overloaded|rate limit"}
MAX=${ORCH_WAIT_MAX:-1760}
status() { lane_status "$1"; }
working() { lane_working "$1"; }
report() { for m in "$@"; do echo "$m $(status "$m")"; done; }
[ $# -gt 0 ] || { echo "usage: wait-lanes.sh <lane>..." >&2; exit 2; }
sleep "${ORCH_SETTLE:-20}"
start=$SECONDS
while [ $((SECONDS-start)) -lt "$MAX" ]; do
  for n in "$@"; do
    st=$(status "$n")
    case "$st" in done|idle|blocked) ;; "") st=gone ;; *) continue ;; esac
    [ "$st" != blocked ] && working "$n" && continue
    if [ "$st" != blocked ] && lane_read "$n" 25 | grep -qE "$RE"; then
      lane_prompt "$n" "Continue where you left off (the previous turn was interrupted by a model-capacity error) and finish your task." >/dev/null 2>&1
      echo "auto-resumed $n at $(date +%H:%M)"; sleep 30; continue
    fi
    echo "first: $n ($st)"; report "$@"; exit 0
  done
  sleep 20
done
for n in "$@"; do  # a lane reported finished whose screen still shows work: keep waiting
  case "$(status "$n")" in done|idle) working "$n" && exec "$0" "$@" ;; esac
done
echo timeout; report "$@"
