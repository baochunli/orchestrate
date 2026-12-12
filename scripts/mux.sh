#!/bin/bash
# Sourced by the lane scripts: the terminal multiplexer that hosts external agent lanes.
# Rex is preferred when its CLI is installed and its server answers; otherwise herdr, as before.
#   ORCH_MUX          force "rex" or "herdr" (default: auto-detect, Rex first)
#   ORCH_REX_SESSION  Rex session (or any block ID in it) that gets the lane tabs. Default: the supervisor's session
#                     ($REX_BLOCK), else a session labelled "orch-<repo>" (created on first use).
# Rex has no agent-status API, so a Rex lane's status comes from its terminal:
#   gone    no such lane, or its tab closed (the agent CLI exited; lane_status prints "done" for a registered lane)
#   blocked the last lines show a question or an approval prompt
#   working the footer shows the CLI's working indicator ("esc to interrupt" / "esc to cancel")
#   idle    otherwise (the agent finished its turn and waits for input)
# Rex lanes are registered in $ORCH_RUN/lanes/<name>: "<block_id><TAB><session_id><TAB><kind><TAB><dir>".
# Lane functions take a lane name; in Rex mode a raw "block:..." ID also works, in herdr mode a pane ID works where
# herdr accepts one.
ORCH_WORKING_RE=${ORCH_WORKING_RE:-"esc to interrupt|esc to cancel"}
ORCH_QUESTION_RE=${ORCH_QUESTION_RE:-"\? .*\?$|Do you want|\[y/n\]|Yes, I trust|trust this folder|trust the contents|Allow this|Approve\?|approve this|question · ⇧← to answer|Press enter to confirm|Yes, proceed"}
ORCH_TRUST_RE=${ORCH_TRUST_RE:-"trust this folder|trust the contents|Do you trust"}

orch_mux() {
  if [ -z "${ORCH_MUX:-}" ]; then
    if command -v rex >/dev/null 2>&1 && rex --timeout 5s --autostart=false whoami --json >/dev/null 2>&1; then ORCH_MUX=rex
    elif command -v herdr >/dev/null 2>&1; then ORCH_MUX=herdr
    else ORCH_MUX=none; fi
  fi
  echo "$ORCH_MUX"
}

# --- Rex helpers -------------------------------------------------------------------------------------------------
# Every block-scoped rex command passes -s <block>: a full block ID names its session, and without -s rex looks only in
# the caller's own session, so a lane tab in ORCH_REX_SESSION (or any other session) reads as "not found".
_rex_reg() { echo "$ORCH_RUN/lanes/$1"; }
_rex_field() { [ -f "$(_rex_reg "$1")" ] && cut -f"$2" "$(_rex_reg "$1")"; }
_rex_block() { case "$1" in block:*) echo "$1" ;; *) _rex_field "$1" 1 ;; esac; }
_rex_alive() { [ -n "$1" ] && rex block call -s "$1" -b "$1" process >/dev/null 2>&1; }
_rex_session() {
  if [ -n "${ORCH_REX_SESSION:-}" ]; then echo "$ORCH_REX_SESSION"; return; fi
  if [ -n "${REX_BLOCK:-}" ] && _rex_alive "$REX_BLOCK"; then echo "$REX_BLOCK"; return; fi
  local label="orch-$(basename "$ORCH_REPO")" sid
  sid=$(rex session ls --json 2>/dev/null | python3 -c '
import json,sys
d=json.load(sys.stdin); d=d.get("sessions",d) if isinstance(d,dict) else d
for s in d:
    if s.get("label")==sys.argv[1]: print(s.get("session_id") or s.get("id")); break' "$label" 2>/dev/null)
  [ -n "$sid" ] || sid=$(rex new "$label" --json 2>/dev/null | python3 -c 'import json,sys; print(json.load(sys.stdin)["session_id"])')
  echo "$sid"
}
_rex_tail() { rex capture -s "$1" -b "$1" --trim 2>/dev/null | tail -n "${2:-25}"; }

# --- Lane API ----------------------------------------------------------------------------------------------------
# lane_spawn <name> <dir> <kind> <cmd...>: open the lane's terminal running <cmd> (Rex only; herdr uses agent start).
lane_spawn() {
  local name=$1 dir=$2 kind=$3; shift 3
  local out blk sid
  out=$(rex window new -s "$(_rex_session)" "$name" -c "$dir" --focus=false --json -- "$@") || return 1
  blk=$(printf '%s' "$out" | python3 -c 'import json,sys; print(json.load(sys.stdin)["block_ids"][0])') || return 1
  sid=$(rex block inspect -s "$blk" "$blk" --json 2>/dev/null | python3 -c 'import json,sys; print(json.load(sys.stdin)["session_id"])')
  mkdir -p "$ORCH_RUN/lanes"; printf '%s\t%s\t%s\t%s\n' "$blk" "$sid" "$kind" "$dir" > "$(_rex_reg "$name")"
  echo "$blk"
}

# lane_exists <name>: the lane was started (it may have finished since).
lane_exists() {
  case "$(orch_mux)" in
    rex) [ -f "$(_rex_reg "$1")" ] || { case "$1" in block:*) _rex_alive "$1" ;; *) false ;; esac; } ;;
    *) herdr agent get "$1" 2>/dev/null | grep -q agent_status ;;
  esac
}

# lane_read <name> [lines]: the last lines of the lane's screen.
lane_read() {
  case "$(orch_mux)" in
    rex) local b; b=$(_rex_block "$1"); _rex_alive "$b" && _rex_tail "$b" "${2:-40}" ;;
    *) herdr agent read "$1" 2>/dev/null | tail -n "${2:-40}" ;;
  esac
}

# lane_status <name>: working | idle | blocked | done | unknown (herdr's raw status) | "" when there is no such lane.
lane_status() {
  case "$(orch_mux)" in
    rex)
      local b scr; b=$(_rex_block "$1"); [ -n "$b" ] || return 0
      _rex_alive "$b" || { lane_exists "$1" && echo done; return 0; }
      scr=$(_rex_tail "$b" 25)
      if printf '%s\n' "$scr" | tail -n 10 | grep -v "auto-approved" | grep -qE "$ORCH_QUESTION_RE"; then echo blocked
      elif printf '%s\n' "$scr" | grep -qE "$ORCH_WORKING_RE"; then echo working
      else echo idle; fi ;;
    *) herdr agent get "$1" 2>/dev/null | python3 -c 'import json,sys; print(json.load(sys.stdin)["result"]["agent"]["agent_status"])' 2>/dev/null ;;
  esac
}

# lane_working <name>: the screen shows the CLI's working indicator (herdr can call a lane done mid-turn).
lane_working() { lane_read "$1" 20 | grep -qE "$ORCH_WORKING_RE"; }

# lane_prompt <name> <text>: type a message into the lane and press Enter (pasted, so newlines stay in the message).
lane_prompt() {
  case "$(orch_mux)" in
    rex)
      local b s; b=$(_rex_block "$1"); _rex_alive "$b" || return 1
      s=$(_rex_field "$1" 2); [ -n "$s" ] || s=$(rex block inspect -s "$b" "$b" --json | python3 -c 'import json,sys; print(json.load(sys.stdin)["session_id"])')
      python3 -c 'import json,sys; print(json.dumps({"block_id":sys.argv[1],"event":{"type":"paste","payload":{"text":sys.argv[2]}}}))' "$b" "$2" \
        | rex api call -s "$s" block.event - >/dev/null && sleep 1 && rex send-key -s "$b" -b "$b" enter ;;
    *) herdr agent prompt "$1" "$2" ;;
  esac
}

# lane_key <name> <key>: press one key (e.g. enter, shift+left). Never Escape a working agent.
lane_key() {
  case "$(orch_mux)" in
    rex) local b; b=$(_rex_block "$1"); rex send-key -s "$b" -b "$b" "$2" ;;
    *) herdr pane send-keys "$1" "$2" ;;
  esac
}

# lane_close <name>: close the lane's terminal (only for lanes you started).
lane_close() {
  case "$(orch_mux)" in
    rex) local b s; b=$(_rex_block "$1"); s=$(_rex_field "$1" 2)
         if _rex_alive "$b"; then [ -n "$s" ] || s=$(rex block inspect -s "$b" "$b" --json | python3 -c 'import json,sys; print(json.load(sys.stdin)["session_id"])')
           rex api call -s "$s" block.close "{\"block_id\":\"$b\"}" >/dev/null 2>&1; fi
         rm -f "$(_rex_reg "$1")" ;;
    *) herdr workspace close "${1%%:*}" >/dev/null 2>&1 ;;
  esac
}

# lane_list: one "name<TAB>id<TAB>status<TAB>dir" line per known lane (Rex: registered lanes; herdr: named agents).
lane_list() {
  case "$(orch_mux)" in
    rex) local f n; for f in "$ORCH_RUN"/lanes/*; do [ -f "$f" ] || continue; n=${f##*/}
           printf '%s\t%s\t%s\t%s\n' "$n" "$(cut -f1 "$f")" "$(lane_status "$n")" "$(cut -f4 "$f")"; done ;;
    herdr) herdr agent list 2>/dev/null | python3 -c '
import json, sys
try: agents = json.load(sys.stdin)["result"]["agents"]
except Exception: sys.exit(0)
for a in agents:
    if a.get("name"): print(a["name"], a.get("pane_id", ""), a.get("agent_status", ""), a.get("cwd", ""), sep="\t")' 2>/dev/null ;;
  esac
}

# lane_self: the lane name hosting the calling terminal ($REX_BLOCK or $HERDR_PANE_ID), if any.
lane_self() {
  case "$(orch_mux)" in
    rex) [ -n "${REX_BLOCK:-}" ] && grep -l "^$REX_BLOCK	" "$ORCH_RUN"/lanes/* 2>/dev/null | head -1 | xargs -I{} basename {} ;;
    herdr) [ -n "${HERDR_PANE_ID:-}" ] && lane_list | awk -F'\t' -v p="$HERDR_PANE_ID" '$2==p {print $1; exit}' ;;
  esac
}
