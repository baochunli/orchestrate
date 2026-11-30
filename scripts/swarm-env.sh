#!/bin/bash
# Sourced by the swarm-*.sh scripts (peer messaging between lanes). See SKILL.md §5a.
#   ORCH_SWARM       swarm dir (default: $ORCH_STATE/swarm): roster.tsv (lane<TAB>dir<TAB>topic) and board.md (every message)
#   ORCH_SWARM_MAX   longest message in characters (default 1500); longer content goes in a file, the message carries the path
#   ORCH_SWARM_UNVERIFIED=1  skip the sender-pane check (only for setups without herdr, and for the tests)
. "$(dirname "${BASH_SOURCE[0]}")/orch-env.sh"
ORCH_SWARM=${ORCH_SWARM:-$ORCH_STATE/swarm}
ORCH_SWARM_MAX=${ORCH_SWARM_MAX:-1500}
SWARM_ROSTER=$ORCH_SWARM/roster.tsv; SWARM_BOARD=$ORCH_SWARM/board.md
mkdir -p "$ORCH_SWARM"; touch "$SWARM_ROSTER" "$SWARM_BOARD"
swarm_member() { cut -f1 "$SWARM_ROSTER" | grep -qxF -- "$1"; }
# swarm_agents: one "name<TAB>pane_id<TAB>status" line per named live herdr agent (nothing if herdr is unavailable).
swarm_agents() {
  command -v herdr >/dev/null || return 0
  herdr agent list 2>/dev/null | python3 -c '
import json, sys
try: agents = json.load(sys.stdin)["result"]["agents"]
except Exception: sys.exit(0)
for a in agents:
    if a.get("name"): print(a["name"], a.get("pane_id", ""), a.get("agent_status", ""), sep="\t")' 2>/dev/null
}
