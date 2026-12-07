#!/bin/bash
# usage: swarm-add.sh <lane> <dir> <topic...>   put a lane on the roster (add or replace): it may now message its peers
#        swarm-add.sh --remove <lane>           take it off: it can no longer send, and nobody can send to it
#        swarm-add.sh --list                    print the roster
# SUPERVISOR ONLY. Peer messaging is opt-in: a lane that is not on the roster has no messaging access, so a lane
# launched without this call (and without the swarm brief) stays isolated. <dir> is the lane's own output directory,
# shown to its peers; <topic> is one line on what it works on. Lane names are launch.sh lane names (Rex tab labels or herdr agent names).
. "$(dirname "$0")/swarm-env.sh"
drop() { awk -F'\t' -v n="$1" '$1 != n' "$SWARM_ROSTER" > "$SWARM_ROSTER.tmp" && mv "$SWARM_ROSTER.tmp" "$SWARM_ROSTER"; }
case "${1:-}" in
  --list) cat "$SWARM_ROSTER"; exit 0 ;;
  --remove) [ -n "${2:-}" ] || { echo "usage: swarm-add.sh --remove <lane>" >&2; exit 2; }
            swarm_member "$2" || { echo "swarm-add: $2 is not on the roster" >&2; exit 1; }
            drop "$2"; echo "removed $2"; exit 0 ;;
esac
name=${1:-}; dir=${2:-}; [ $# -ge 3 ] || { echo "usage: swarm-add.sh <lane> <dir> <topic...>" >&2; exit 2; }
shift 2; topic=$(printf '%s' "$*" | tr '\t\n' '  ')
[[ $name =~ ^[a-z][a-z0-9_-]{0,31}$ ]] || { echo "swarm-add: lane name must match [a-z][a-z0-9_-]{0,31}" >&2; exit 2; }
[ "$name" != supervisor ] && [ "$name" != all ] || { echo "swarm-add: '$name' is reserved" >&2; exit 2; }
drop "$name"; printf '%s\t%s\t%s\n' "$name" "$dir" "$topic" >> "$SWARM_ROSTER"; echo "added $name"
