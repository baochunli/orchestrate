#!/bin/bash
# shellcheck disable=SC2015,SC2030,SC2031  # ok/bad chains and per-case subshell environments are deliberate
# usage: swarm-test.sh — local tests of the peer-messaging scripts (swarm-*.sh) with a fake herdr; no real session.
set -u
HERE=$(cd "$(dirname "$0")" && pwd); S=${ORCH_TEST_SCRIPTS:-$(cd "$HERE/../scripts" && pwd)}
FAILS=0
ok() { echo "  ok: $*"; }
bad() { echo "  FAIL: $*"; FAILS=$((FAILS + 1)); }
T=$(mktemp -d "${TMPDIR:-/tmp}/swarmtest.XXXXXX"); mkdir -p "$T/bin" "$T/app"
# Fake herdr: "agent list" prints $T/agents.json; "agent prompt <name> <text>" appends to $T/prompts.log.
cat > "$T/bin/herdr" <<FAKE
#!/bin/sh
if [ "\$1 \$2" = "agent list" ]; then cat "$T/agents.json"; exit 0; fi
if [ "\$1 \$2" = "agent prompt" ]; then printf '%s\t%s\n' "\$3" "\$4" >> "$T/prompts.log"; exit 0; fi
exit 1
FAKE
chmod +x "$T/bin/herdr"
export PATH="$T/bin:$PATH" ORCH_REPO=$T/app ORCH_STATE=$T/state
unset ORCH_SWARM ORCH_SWARM_MAX ORCH_SWARM_UNVERIFIED HERDR_PANE_ID REX_BLOCK ORCH_REX_SESSION
export ORCH_MUX=herdr  # the fake herdr; Rex auto-detection would otherwise win on a machine with Rex
agents() { # agents name,pane,status ...
  python3 -c 'import json,sys; print(json.dumps({"result":{"agents":[dict(zip(("name","pane_id","agent_status"),a.split(","))) for a in sys.argv[1:]]+[{"agent":"claude","pane_id":"w0:p1","agent_status":"working"}]}}))' "$@" > "$T/agents.json"
}
sent() { [ -f "$T/prompts.log" ] && wc -l < "$T/prompts.log" | tr -d ' ' || echo 0; }
board() { wc -l < "$T/state/swarm/board.md" | tr -d ' '; }
agents a-t1,w1:p1,working b-t1,w2:p1,idle solo-t1,w4:p1,working
as() { local pane=$1; shift; ( export HERDR_PANE_ID=$pane; "$@" ); }

echo "roster"
"$S/swarm-add.sh" a-t1 /out/a "first topic" >/dev/null && "$S/swarm-add.sh" b-t1 /out/b "second topic" >/dev/null \
  && "$S/swarm-add.sh" c-t1 /out/c "third, not running" >/dev/null && ok "three lanes added" || bad "add"
"$S/swarm-add.sh" a-t1 /out/a2 "replaced topic" >/dev/null
[ "$("$S/swarm-add.sh" --list | grep -c '^a-t1')" = 1 ] && "$S/swarm-add.sh" --list | grep -q 'a-t1	/out/a2	replaced topic' && ok "re-adding replaces" || bad "replace"
"$S/swarm-add.sh" Bad_Name /x y >/dev/null 2>&1 && bad "bad name accepted" || ok "bad lane name rejected"
"$S/swarm-add.sh" supervisor /x y >/dev/null 2>&1 && bad "reserved name accepted" || ok "reserved name rejected"
"$S/swarm-peers.sh" | grep -q 'a-t1  \[working\]' && "$S/swarm-peers.sh" | grep -q 'c-t1  \[not running\]' && ok "peers shows live status" || bad "peers"

echo "send"
out=$(as w1:p1 "$S/swarm-msg.sh" a-t1 b-t1 "hello
there") && [ "$out" = "delivered to b-t1" ] && [ "$(sent)" = 1 ] && [ "$(board)" = 1 ] && ok "one peer: delivered and logged" || bad "send one: $out"
grep -q 'a-t1 → b-t1\*\*: hello there$' "$T/state/swarm/board.md" && ok "newlines flattened on the board" || bad "board line"
grep -q '^b-t1	\[Peer message from lane a-t1 to b-t1\..*\] hello there$' "$T/prompts.log" && ok "delivery is marked as a peer message" || bad "prefix"
out=$(as w1:p1 "$S/swarm-msg.sh" a-t1 all "to everyone")
[ "$(sent)" = 2 ] && echo "$out" | grep -q 'delivered to b-t1' && echo "$out" | grep -q 'c-t1 is not running' && ! echo "$out" | grep -q 'a-t1' \
  && ok "all: reaches roster members except the sender; a stopped lane gets the board only" || bad "send all: $out"

echo "isolation"
n=$(sent); b=$(board)
as w4:p1 "$S/swarm-msg.sh" solo-t1 a-t1 "let me in" >/dev/null 2>&1 && bad "off-roster lane could send" || ok "a lane that was never added cannot send"
as w1:p1 "$S/swarm-msg.sh" a-t1 solo-t1 "hi" >/dev/null 2>&1 && bad "sent to off-roster lane" || ok "nobody can send to a lane that was never added"
as w4:p1 "$S/swarm-msg.sh" a-t1 b-t1 "impersonating" >/dev/null 2>&1 && bad "impersonation accepted" || ok "a pane cannot send under another lane's name"
as w1:p1 "$S/swarm-msg.sh" supervisor all "do this" >/dev/null 2>&1 && bad "lane sent as supervisor" || ok "a roster lane cannot send as supervisor"
( unset HERDR_PANE_ID; "$S/swarm-msg.sh" a-t1 b-t1 "no pane" >/dev/null 2>&1 ) && bad "unverified sender accepted" || ok "sender without a herdr pane is refused"
[ "$(sent)" = "$n" ] && [ "$(board)" = "$b" ] && ok "refused messages are neither delivered nor logged" || bad "refused message leaked"
"$S/swarm-add.sh" --remove b-t1 >/dev/null
as w2:p1 "$S/swarm-msg.sh" b-t1 a-t1 "after removal" >/dev/null 2>&1 && bad "removed lane could send" || ok "a removed lane loses access"
as w1:p1 "$S/swarm-msg.sh" a-t1 all "after removal" >/dev/null; [ "$(sent)" = "$n" ] && ok "all no longer reaches a removed lane" || bad "removed lane still reached"

echo "supervisor and limits"
"$S/swarm-add.sh" b-t1 /out/b "back" >/dev/null; n=$(sent)
out=$(as w0:p1 "$S/swarm-msg.sh" supervisor b-t1 "new task") && [ "$(sent)" = $((n + 1)) ] && tail -1 "$T/prompts.log" | grep -q '^b-t1	\[Message from the supervisor to b-t1\.\] new task$' \
  && ok "the orchestrating pane sends as supervisor" || bad "supervisor send: $out"
as w1:p1 "$S/swarm-msg.sh" a-t1 a-t1 "self" >/dev/null 2>&1 && bad "self message accepted" || ok "no message to self"
as w1:p1 "$S/swarm-msg.sh" a-t1 b-t1 "   " >/dev/null 2>&1 && bad "empty accepted" || ok "empty message rejected"
long=$(printf 'x%.0s' $(seq 1 1501))
as w1:p1 "$S/swarm-msg.sh" a-t1 b-t1 "$long" >/dev/null 2>&1 && bad "over-long accepted" || ok "over-long message rejected"
( export ORCH_SWARM_MAX=2000 HERDR_PANE_ID=w1:p1; "$S/swarm-msg.sh" a-t1 b-t1 "$long" >/dev/null ) && ok "ORCH_SWARM_MAX raises the limit" || bad "limit override"
( unset HERDR_PANE_ID; export ORCH_SWARM_UNVERIFIED=1 PATH="/usr/bin:/bin"; "$S/swarm-msg.sh" a-t1 b-t1 "no herdr here" | grep -q 'not running' ) && ok "without herdr: board only, when explicitly unverified" || bad "no-herdr mode"

echo "briefs"
"$S/swarm-brief.sh" a-t1 | grep -q "swarm-msg.sh a-t1 <peer-lane|all>" && ! "$S/swarm-brief.sh" a-t1 | grep -q '{{' && ok "swarm brief is filled in for the lane" || bad "swarm brief"
"$S/swarm-brief.sh" solo-t1 >/dev/null 2>&1 && bad "swarm brief for off-roster lane" || ok "no swarm brief for a lane that is not on the roster"
"$S/swarm-brief.sh" --isolated | grep -q 'no messaging tools' && ! "$S/swarm-brief.sh" --isolated | grep -q '{{' && ok "isolated brief" || bad "isolated brief"

rm -rf "$T"
[ "$FAILS" = 0 ] && echo "ALL PASS" || { echo "$FAILS FAILED"; exit 1; }
