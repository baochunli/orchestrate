#!/bin/bash
# usage: swarm-peers.sh — list the lanes on the roster: live status, output directory, topic, and where the board is.
. "$(dirname "$0")/swarm-env.sh"
agents=$(swarm_agents)
while IFS=$'\t' read -r name dir topic; do
  [ -n "$name" ] || continue
  st=$(printf '%s\n' "$agents" | awk -F'\t' -v n="$name" '$1 == n {print $3; exit}')
  printf '%s  [%s]\n    dir: %s\n    topic: %s\n' "$name" "${st:-not running}" "$dir" "$topic"
done < "$SWARM_ROSTER"
echo "Board (every peer message): $SWARM_BOARD"
