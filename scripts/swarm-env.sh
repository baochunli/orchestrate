#!/bin/bash
# Sourced by the swarm-*.sh scripts (peer messaging between lanes). See SKILL.md §5a.
#   ORCH_SWARM       swarm dir (default: $ORCH_STATE/swarm): roster.tsv (lane<TAB>dir<TAB>topic) and board.md (every message)
#   ORCH_SWARM_MAX   longest message in characters (default 1500); longer content goes in a file, the message carries the path
#   ORCH_SWARM_UNVERIFIED=1  skip the sender-pane check (only for setups without Rex or herdr, and for the tests)
. "$(dirname "${BASH_SOURCE[0]}")/orch-env.sh"
ORCH_SWARM=${ORCH_SWARM:-$ORCH_STATE/swarm}
ORCH_SWARM_MAX=${ORCH_SWARM_MAX:-1500}
SWARM_ROSTER=$ORCH_SWARM/roster.tsv; SWARM_BOARD=$ORCH_SWARM/board.md
mkdir -p "$ORCH_SWARM"; touch "$SWARM_ROSTER" "$SWARM_BOARD"
swarm_member() { cut -f1 "$SWARM_ROSTER" | grep -qxF -- "$1"; }
# swarm_agents: one "name<TAB>pane_or_block_id<TAB>status" line per live lane (Rex tabs or herdr agents, see mux.sh;
# nothing if neither is available).
. "$(dirname "${BASH_SOURCE[0]}")/mux.sh"
swarm_agents() { lane_list 2>/dev/null | awk -F'\t' -v OFS='\t' '$3 != "done" && $3 != "" {print $1, $2, $3}'; }
# swarm_self_id: the calling terminal's ID in the active multiplexer.
swarm_self_id() { if [ "$(orch_mux)" = rex ]; then echo "${REX_BLOCK:-}"; else echo "${HERDR_PANE_ID:-}"; fi; }
