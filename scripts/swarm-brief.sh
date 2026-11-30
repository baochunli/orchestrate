#!/bin/bash
# usage: swarm-brief.sh <lane>         print the brief section that gives <lane> the peer-messaging tools (the lane
#                                      must already be on the roster: swarm-add.sh)
#        swarm-brief.sh --isolated     print the brief section for a lane that must work WITHOUT peer messaging
# Paste the output into the lane's brief file, e.g.  "$(swarm-brief.sh area-t3)"  inside a heredoc.
. "$(dirname "$0")/swarm-env.sh"
T=$(cd "$(dirname "$0")/../templates" && pwd); S=$(cd "$(dirname "$0")" && pwd)
fill() { sed -e "s|{{LANE}}|$1|g" -e "s|{{SCRIPTS}}|$S|g" -e "s|{{BOARD}}|$SWARM_BOARD|g" -e "s|{{SWARM}}|$ORCH_SWARM|g" -e "s|{{MAX}}|$ORCH_SWARM_MAX|g" "$2"; }
case "${1:-}" in
  --isolated) fill "" "$T/brief-isolated.md" ;;
  "") echo "usage: swarm-brief.sh <lane> | --isolated" >&2; exit 2 ;;
  *) swarm_member "$1" || { echo "swarm-brief: $1 is not on the roster; run swarm-add.sh first" >&2; exit 1; }
     fill "$1" "$T/brief-swarm.md" ;;
esac
