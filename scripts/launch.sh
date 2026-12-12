#!/bin/bash
# usage: [MODEL=<model>] [KIND=muse|codex|agy] launch.sh <lane-name> <dir> <effort> <prompt>
# agy (Antigravity CLI): MODEL may be "default" (or "agy") to keep agy's configured model; it runs with
# --mode auto --dangerously-skip-permissions --effort <effort>, and the first-run "trust this folder" prompt is accepted.
# Starts an EXTERNAL long-running agent lane and verifies it really started on the prompt (not left queued); retries
# twice. Host (mux.sh): a Rex tab (unfocused, labelled <lane-name>) when Rex is installed and its server answers, else
# a herdr workspace; ORCH_MUX=rex|herdr forces one. Rex lanes get the prompt as the CLI's initial-prompt argument. KIND picks the CLI (default from $ORCH_EXTERNAL_KIND, else muse).
#
# WARNING (lesson): external lanes do NOT notify the supervisor when they finish. The supervisor must scan
# $ORCH_REPORTS/*.md on every check, and must verify the lane actually started (worktree activity) at the next check.
#
# Queue gate: lanes whose prompt starts with "Read <brief>" wait while the merge queue has >= ORCH_QUEUE_MAX branches
# (default 99 = effectively off). The wait prints a visible WAITING line every 5 min, so a held lane is never silent.
# Pause: "$ORCH_RUN/pause-<kind>-until" holding an epoch time refuses launches of that kind until then (exit 3).
# Overrides: "$ORCH_RUN/model-overrides.txt" lines "<lane-name> <model> [effort]" win over MODEL/effort.
. "$(dirname "$0")/orch-env.sh"
. "$(dirname "$0")/mux.sh"
name=$1; dir=$2; effort=$3; msg=$4
ov=$(awk -v n="$name" '$1==n {print $2}' "$ORCH_RUN/model-overrides.txt" 2>/dev/null | tail -1); [ -n "$ov" ] && MODEL=$ov
oe=$(awk -v n="$name" '$1==n {print $3}' "$ORCH_RUN/model-overrides.txt" 2>/dev/null | tail -1); [ -n "$oe" ] && effort=$oe
[ -n "${MODEL:-}" ] || { echo "launch.sh: set MODEL" >&2; exit 2; }
# KIND: explicit, else the first ORCH_KIND_MAP glob matching MODEL, else ORCH_EXTERNAL_KIND, else muse.
if [ -z "${KIND:-}" ]; then for kv in ${ORCH_KIND_MAP:-}; do case "$MODEL" in ${kv%%=*}) KIND=${kv#*=}; break ;; esac; done; fi
KIND=${KIND:-${ORCH_EXTERNAL_KIND:-muse}}
MUX=$(orch_mux)
[ "$MUX" != none ] || { echo "launch.sh: neither rex nor herdr found; start the external lane by hand" >&2; exit 2; }
pu=$(cat "$ORCH_RUN/pause-$KIND-until" 2>/dev/null || echo 0)
if [ "$(date +%s)" -lt "$pu" ]; then echo "$KIND LANES PAUSED until $(date -r "$pu" '+%Y-%m-%d %H:%M'); not launching $name" >&2; exit 3; fi
if echo "$msg" | grep -q "^Read .*brief" && [ "$ORCH_QUEUE_MAX" -lt 99 ]; then
  while [ "$("$ORCH_SKILL_DIR/merge-queue-len.sh")" -ge "$ORCH_QUEUE_MAX" ]; do
    echo "WAITING (queue gate): $name held, merge queue >= $ORCH_QUEUE_MAX at $(date +%H:%M)" | tee -a "$ORCH_PIPES/launch-waits.out"
    sleep 300
  done
fi
if [ "$MUX" = rex ]; then
  am=(); case "$MODEL" in default|agy) ;; *) am=(--model "$MODEL") ;; esac
  case "$KIND" in
    muse) cmd=(muse --model "$MODEL" --reasoning-effort "$effort" --yolo "$msg") ;;
    # Rex starts the program directly (no shell aliases), so pass the unattended flags herdr lanes get from the
    # usual `codex` alias: no approval prompts, full access, web search.
    codex) cmd=(codex --search --sandbox=danger-full-access --ask-for-approval=never \
             -c sandbox_workspace_write.network_access=true --model "$MODEL" -c "model_reasoning_effort=\"$effort\"" -c features.multi_agent=false \
             -c check_for_update_on_startup=false --cd "$dir" "$msg") ;;
    agy) cmd=(agy --mode auto --dangerously-skip-permissions --effort "$effort" "${am[@]}" -i "$msg") ;;
    *) echo "launch.sh: unknown KIND $KIND" >&2; exit 2 ;;
  esac
  for attempt in 1 2 3; do
    lane_exists "$name" && [ -n "$(lane_status "$name")" ] && [ "$(lane_status "$name")" != done ] && {
      echo "launch.sh: lane $name is already running" >&2; exit 2; }
    blk=$(lane_spawn "$name" "$dir" "$KIND" "${cmd[@]}") || { echo "launch $name attempt $attempt: rex failed" >&2; sleep 5; continue; }
    for _ in $(seq 1 24); do  # up to 2 min: accept a first-run trust prompt, wait for the working indicator
      sleep 5; scr=$(lane_read "$name" 30)
      if printf '%s\n' "$scr" | grep -qiE "$ORCH_TRUST_RE"; then lane_key "$name" enter; continue; fi
      printf '%s\n' "$scr" | grep -qE "$ORCH_WORKING_RE" && { echo "STARTED $name ($KIND $MODEL $effort, rex $blk)"; exit 0; }
      [ "$(lane_status "$name")" = done ] && break
    done
    echo "launch $name attempt $attempt did not start; retrying" >&2
    lane_close "$name"; sleep 5
    # Never retry while the earlier tab still runs: a failed close plus a retry leaves duplicate agents on one worktree.
    _rex_alive "$blk" && { echo "LAUNCH FAIL $name: could not close the unstarted tab $blk (still running); not retrying" >&2
      echo "LAUNCH FAIL $name (tab $blk left running)" >> "$ORCH_PIPES/launch-failures.out"; exit 1; }
  done
  echo "LAUNCH FAIL $name" >&2; echo "LAUNCH FAIL $name" >> "$ORCH_PIPES/launch-failures.out"; exit 1
fi
for attempt in 1 2 3; do
  ws=$(herdr workspace create --cwd "$dir" --label "$name" --no-focus)
  pane=$(echo "$ws" | python3 -c 'import json,sys; print(json.load(sys.stdin)["result"]["root_pane"]["pane_id"])'); sleep 2
  case "$KIND" in
    muse) herdr agent start "$name" --kind muse --pane "$pane" --timeout 90000 -- --model "$MODEL" --reasoning-effort "$effort" --yolo 2>&1 | head -c 25; echo ;;
    codex) herdr agent start "$name" --kind codex --pane "$pane" --timeout 90000 -- --model "$MODEL" -c "model_reasoning_effort=\"$effort\"" \
             -c features.multi_agent=false -c check_for_update_on_startup=false --no-daemon --cd "$dir" 2>&1 | head -c 25; echo ;;
    agy) am=(); case "$MODEL" in default|agy) ;; *) am=(--model "$MODEL") ;; esac
         herdr agent start "$name" --kind agy --pane "$pane" --timeout 90000 -- --mode auto --dangerously-skip-permissions \
           --effort "$effort" "${am[@]}" 2>&1 | head -c 25; echo
         # First run in a folder asks to trust it: accept (the lane only ever runs in its own worktree).
         for _ in 1 2 3 4 5 6; do
           herdr pane read "$pane" --source visible 2>/dev/null | grep -qi "trust this folder\|trust the contents" && { herdr pane send-keys "$pane" Enter >/dev/null 2>&1; break; }
           sleep 3; done ;;
    *) echo "launch.sh: unknown KIND $KIND" >&2; exit 2 ;;
  esac
  sleep 5
  herdr agent prompt "$name" "$msg" 2>&1 | head -c 25; echo
  sleep 25
  if herdr agent get "$name" 2>/dev/null | grep -q agent_status && ! herdr agent read "$name" 2>/dev/null | grep -q "Queued follow-up"; then
    echo "STARTED $name ($KIND $MODEL $effort)"; exit 0; fi
  echo "launch $name attempt $attempt did not start; retrying" >&2
  pid=${pane%%:*}; herdr workspace close "$pid" >/dev/null 2>&1; sleep 5
done
echo "LAUNCH FAIL $name" >&2; echo "LAUNCH FAIL $name" >> "$ORCH_PIPES/launch-failures.out"; exit 1
