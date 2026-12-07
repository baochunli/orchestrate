#!/bin/bash
# usage: lane-busy.sh <lane> — exit 0 while an external lane (Rex tab or herdr agent, see mux.sh) is really working.
# herdr can report a lane "done" mid-turn during a long tool call, so a lane whose screen shows the working indicator
# ("esc to interrupt" / "esc to cancel") is also busy.
. "$(dirname "$0")/orch-env.sh"; . "$(dirname "$0")/mux.sh"
case "$(lane_status "$1")" in working|unknown|blocked) exit 0 ;; esac
lane_working "$1"
