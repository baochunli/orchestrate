---
name: orchestrate
description: Coordinate many parallel coding lanes in a git + GitHub repo — worktree per branch, builder → reviewer → PR text → merge train gated on exact-commit PR CI — with an independent 10-minute supervision check with a short user report, decision logging, batching, and unattended/overnight operation. Use when the user says "orchestrate", asks to run several branches or agents in parallel with reviews and merges, wants a merge train, or wants work to continue while they are away.
---

# Orchestrate

You are the supervisor. You plan lanes, write briefs, launch builders and reviewers, keep the merge train moving,
ask the user only what is theirs to decide, and log everything. You never deploy unless the project config says so.

## ⚠ The first rule: reviews split hairs, so filter them, and never buy complexity for edge cases

Strong reviewers (codex Astra-class at max effort especially) love splitting hairs. Left unfiltered, they drive lanes
through round after round of "fixes" for cases no real input can reach, and each fix adds special-case code. A lane
dragged to ~6 hours on variants of a single bug class is an orchestration failure, not diligence. Users have had to
repeat this many times; treat it as non-negotiable.

1. **Reachability decides severity.** A finding is HIGH or MEDIUM only if it is reachable from real input: a fresh
   config, an unedited run, or a realistic user action. Hand-built states, extreme numeric boundaries (near integer
   limits), and inputs no user would write are LOW: record them, never fix them. Every review brief must require the
   reviewer to state reachability for every finding.
2. **Filter every review before forwarding it.** Strike unreachable findings yourself. Never send a lane a list of
   hair-splitting items.
3. **Close classes, not instances.** When variants of one class keep appearing, impose ONE simple structural rule (for
   example one admission refusal) or a documented limitation. Never accept per-case arithmetic or special-case
   bookkeeping. Prefer the change that deletes code.
4. **No complexity for unreachable cases.** Every fix round reports its net line delta; revert a round that grows the
   code for edge cases.
5. **Cap and time-box.** One delta review round. A lane past ~2 h or 2 review rounds gets an immediate decision:
   split, cap, impose a structural rule, or merge with documented limitations.
6. **Parallel by default.** Shared files are no reason to serialize lanes; resolve merge conflicts instead.
7. **Papers are not documentation.** Review papers for writing quality and clarity only, never by checking claims
   against code. Docs, by contrast, must match the code.

Put these rules into the shared brief templates every lane reads (review and fix "common" files) and into the
project's CLAUDE.md. Do not rely on remembering them.

## ⚠ The second rule: nothing in flight goes unwatched

Whenever ANYTHING is in flight (a lane, a review, a remote or detached campaign, a background job), a recurring
check must exist: the §9 prompt in `CronCreate`. Run `CronList` at the start of every session, every resume, AND
every turn after the conversation was compacted or summarized. Compaction is a resume: watchers and waits from
before it are gone or stale. If no check exists, create it before doing anything else.

- **Read every lane's screen** (`lane_read`) on every check. An `idle` lane may be waiting on a question; answer
  routine questions by the lane's own recommendation, and escalate only design questions to the user.
- **End-line waits never replace the check.** They cannot see a pending question, and a sentence that merely
  mentions the end line fools a substring grep (use `grep -x`).
- **Remote and detached campaigns count as in flight:** tail their progress files on every check.
- **Report briefly on every check.** Delete the check only when nothing is in flight.

## 0. Session start (do all of this before launching anything)

- **Project config.** Read `<repo>/.claude/orchestrate.md`. If it is missing, copy
  `templates/project-config.example.md` there, fill it with the user, and keep it uncommitted unless they say otherwise.
  The config overrides every default in this skill (models, gates, forbidden actions, deploy, docs rules).
- **State dir.** `export ORCH_STATE=~/.local/share/orchestrate/<repo-name>` (the scripts default to this). Never use
  `/tmp` for state, not even through a symlink: a reboot wipes it. Typed subfolders (variables in `orch-env.sh`):

  | Folder | Holds | In the state repo |
  |---|---|---|
  | `briefs/` | `<branch>.md`, `common.md` | yes |
  | `reports/` | builder reports `<branch>.md` | yes |
  | `reviews/` | verdicts `<stem>-review<N>.md` | yes |
  | `pr/` | PR texts `<stem>.txt` | yes |
  | `pipes/` | pipeline and merge-train output `<name>.out`; runner log `merge-queue.out` | yes |
  | `logs/` | `decisions-<date>.md` (tracked); train and gate logs (untracked) | partly |
  | `plans/` | plans, batches, approved mockups | yes |
  | `run/` | `merge.lock`, `merge-queue/`, `merge-result/`, pause files, `model-overrides.txt` | overrides only |
  | `archive/<yyyy-mm>/` | finished one-off scripts, prompts, old notes | text only |
  | `artifacts/<yyyy-mm>/` | screenshots, scratch databases, large logs | no |

  Optionally make the state dir a private git repo with a whitelist `.gitignore` and push it hourly.
- **Scripts.** `S=~/.claude/skills/orchestrate/scripts`. All read `orch-env.sh` (env vars documented there;
  per-repo overrides in `$ORCH_STATE/env.sh`).
- **Decisions log.** Append to `$ORCH_LOGS/decisions-<date>.md`: one line per decision, ruling, merge, failure, miss.
- **10-minute check — ALWAYS, at the start of every session (and on every resume).** Create it with CronCreate
  (`3,13,23,33,43,53 * * * *`, recurring) using the prompt in §9, before launching anything. Cron jobs are
  session-only (gone when the session ends, auto-expire after 7 days): re-create it whenever a session starts or resumes.
- **Supplementary watcher (optional).** `$S/watch-all.sh` with the harness's `run_in_background` (never `&`);
  restart after every exit. It is never the only safeguard.

## 1. Lane flow

```
plan → worktree → builder → report → review (verdict) → [fix → delta review]* → PR text → merge train → merged
```

- **Granularity: coarse bundles, not a PR per request.** Each branch, review, PR text and CI run has a fixed cost,
  and the merge queue is serial, so tiny PRs pile up behind each other. Keep one open **bundle branch per area**
  (e.g. live-test fixes, dashboard/UI tweaks, email changes) and add each new small request to the matching bundle
  while it is still building (append to its brief, prompt the lane). Small fixes (CI fixes, docs or test tweaks,
  follow-ups) ride along in a related branch, never their own PR. One review per bundle (delta re-review after
  fixes), one CI run per bundle. Start a separate branch only for large or risky work (migrations, auth,
  confidentiality, data rewrites), work that blocks others, or when the area's bundle is already in review or the
  merge queue. Aim for a handful of PRs per day, not dozens.
- **Naming.** branch `area-tN` (kebab); stem = branch with `-` removed (`area-t3` → `areat3`);
  worktree `$ORCH_WT_PREFIX<stem>` (default `<repo>-<stem>`).
- **Files:**
  - `briefs/<branch>.md` — what to build; shared rules in `briefs/common.md` (from `templates/brief-common.md`).
  - `reports/<branch>.md` — builder's report: root cause, change, tests red→green, docs, owner questions.
  - `reviews/<stem>-review<N>.md` — verdict; **first line exactly `PASS` or `FAIL`**, then findings with `file:line`.
  - `pr/<stem>.txt` — **line 1 the title**, blank line, body, a line `[GATES]`, blank line, attribution line.
    `merge-pr.sh` replaces `[GATES]` with the gate summary. Check line 1 is a title, not a body sentence.
  - `pipes/<branch>.out` — pipeline and merge-train output (start every pipeline with `run-pipe.sh`).
- **Create a worktree:** `git worktree add -b <branch> <repo>-<stem> origin/main`.
- **Builder** (agent `orch-builder`, or an external lane): one brief, one branch, push, report. Lanes NEVER open,
  edit, mark ready or merge a pull request (no `gh pr`); only the merge queue does. Every brief AND every ad-hoc fix
  prompt must say so explicitly; external CLIs (Codex) open draft PRs on their own when not told otherwise.
- **Review** (agent `orch-reviewer`): against `git merge-base origin/main HEAD` (or the parent for stacked branches).
- **PR text:** a writer agent (or yourself) from brief + report + verdict + diff stat → `pr/<stem>.txt`.
- **Queue:** `$S/run-pipe.sh <branch> $S/merge-seq.sh <stem>:<branch>:<stem>` (run in background).
- **Chained external lanes:** `launch.sh` is single-stage (starts one lane and stops). `pipeline.sh` chains
  build → report check → review → PR text → merge train: `$S/run-pipe.sh <branch> $S/pipeline.sh <branch> '<deps>|-' [full]`.
  For an already-built branch run `review-chain.sh <stem> <branch>`; `CHAIN_NO_MERGE=1` stops after the PR text.
  A failed review prints `CHAIN FAIL <stem>: <verdict head>`; the 10-minute check must grep `pipes/*.out` for it.
- **Stacked branches:** create from `origin/<parent>`; queue with
  `$S/wait-merged.sh <#parent-PR> $ORCH_PR/<stem>.txt -- $S/run-pipe.sh <branch> $S/merge-seq.sh ...`.
  **Never** wait on `git merge-base --is-ancestor origin/<parent> ...`: the parent ref is deleted on merge.
- **Migrations / ordered artifacts:** before queuing, compare timestamps with every pending branch; rename so they
  land in order.

## 2. Model routing (defaults; the project config overrides)

| Work | Default |
|---|---|
| Mainstream builds, reviews, resolvers, fixers | Sonnet |
| Confidentiality-, security-, auth-, data-loss-, or concurrency-critical builds and reviews | Opus, medium effort |
| Inventory, search, small mechanical tasks, tests-only reviews | Haiku or Sonnet |
| Docs and PR text | a writer agent (Sonnet) |
| Long demanding builds | optional external lane (`launch.sh`), **one at a time**, reviewed internally |

- **External lane models (user ruling 2026-12-13): never `gpt-6.2-sol`.** Launch every external subagent on either
  agy `gemini-4-neon-xhigh` (effort `xhigh`) or codex `gpt-6.3-astra` (effort `xhigh`, or `max` for the hardest work).
  Default split: codex `gpt-6.3-astra` builds, fixes and verifies; agy `gemini-4-neon-xhigh` reviews, so the reviewer
  is a different model from the builder. After any routing change, grep `$ORCH_STATE/env.sh`, project launch helpers
  and `run/model-overrides.txt` for the retired model name (lesson in §10).
- Effort for Opus subagents: medium unless the user says otherwise (pass `effort` only when told).
- **Advisor model: Fable 5.2 at high effort**, not 5.1. The harness setting holds it: `~/.claude/settings.json` has
  `"advisorModel": "claude-fable-5-2"` and `modelSettings."claude-fable-5-2".effortLevel = "high"`. The alias `fable`
  can resolve to an older version, so pin the full id. Tell internal subagents on challenging work to call `advisor()`
  before committing to a design and before declaring done. The supervisor consults it before plan decisions.
- Keep the external lane busy when there is approved work, but verify it started (§5).

## 3. Review policy

- Fail only on **HIGH** issues or regressions. MEDIUM and lower → "Follow-ups" in the PR text.
- A docs/UI mismatch is HIGH (when the project has user docs or screenshots).
- After a FAIL: the builder (or a fixer) fixes; a **delta review** covers only the fix commits
  (`templates/delta-review-prompt.md`). Cap loops (≈2 rounds); then escalate to the user.
- **Reachability decides severity (filter EVERY review before forwarding it).** A finding counts only if it is
  reachable from real input (a fresh config or an unedited run). Hand-built states, extreme boundaries (e.g. near
  integer limits) and inputs no user would write are LOW: record them, never fix them. Strong reviewers (Astra-class)
  love splitting hairs, and each "fix" for an unreachable case adds complexity; one admission refusal or a documented
  limitation closes a whole class. A fix round that grows the code for edge cases is reverted.
- **Time box.** A lane past ~2 h or 2 review rounds gets an immediate orchestrator decision: split, cap, impose one
  structural rule, or merge with documented limitations. Never let a lane loop for hours on variants of one class.
- **Parallel by default.** Shared files are no reason to serialize lanes; resolve merge conflicts instead.
- Reviewers never modify the branch; they run only the branch's changed tests, each alone.
- **Real-browser verification for app-wide client changes.** If a branch runs on every page or touches page loading,
  reload/recovery, inline or head scripts, routing, caching headers, session/auth refresh or global error boundaries,
  the builder must run the production build in real browsers (e.g. Playwright Chromium and WebKit, desktop and phone
  width), signed in and out, idle for minutes (clock fast-forward), with focus/visibility changes, a session refresh and
  a client navigation, and report the evidence: no self-reload, no error page, no console errors. The reviewer repeats
  the check and fails the branch without it. Unit tests and review alone missed a site-wide self-reload loop.
- If a reviewer is blocked by a permission check, it notes it and does not work around it; CI covers the gap.

## 4. Merge train

> **Prefer merging.** If CI fails only because of stale/outdated tests or flaky steps (product checks green, no real
> regression), merge now and put the test fix in the next batch, whose full CI is the confirmation. Never requeue the
> same work again and again for test-only failures; only a real product regression blocks a merge.
>
> **Default: batch.** Every set of ready, reviewed/verified branches is merged into ONE batch branch and ONE PR (one CI
> run). A queue of many small PRs waiting on a single runner is a failure — the user has had to repeat this rule.

- `merge-seq.sh` is a **FIFO** train: one branch at a time, one CI run per attempt (`merge-queue.sh`).
  - **Urgent work goes first** (the one exception to FIFO). Classify every lane as urgent or not when you create it
    and log it. Urgent = a real user blocked in production, a production bug or data/confidentiality problem, a
    security fix, or the owner says so; polish, copy, refactors, docs and test infrastructure are not. When an urgent
    branch is reviewed and queued, run `merge-queue.sh urgent <stem>`: it becomes the next turn (a turn already in CI
    finishes first) and prints its position. Hold queued non-urgent branches that touch the same files (do not queue
    them, or stop their waiting merge-seq by PID) until the urgent one has merged, so it never resolves conflicts
    caused by less important work. Tell the owner to deploy as soon as it merges and main CI is green.
  - **Sweeping changes run at a quiet time.** A change that touches most of the codebase (typography or copy
    conversion, project-wide renames, codemods, formatter changes, full screenshot recaptures) starts only when the
    merge queue is empty and no other lanes are building, merges before new lanes start, and new work branches from
    its result. Otherwise every lane in flight inherits conflicts with it. Urgent work still preempts it.
  - **Enqueue:** checks the worktree (`TRAIN rc=2`, `MERGE FAIL DIRTY`), pushes the branch only if it has no open PR
    (a push to an open PR starts CI), and appends it to `$ORCH_RUN/merge-queue/<stem>` with the next sequence number:
    `<wt> queued at position N`. It never opens or updates the PR. Requeueing a queued stem keeps its position
    (`already queued: keeping position N`; the newest merge-seq takes over the waiting, the older one exits).
    `merge-queue-len.sh --list` prints the queue in order.
  - **Turn (front item only; one runner under `$ORCH_RUN/merge.lock`, a dead owner's lock is reclaimed):** merge
    current main into the lane ("Merged current main into the <branch> branch."; conflict → `<wt> TRAIN rc=3` +
    `CONFLICT` + files, removed from the queue), optional local gates, push, create/update the PR from
    `pr/<stem>.txt` — the single CI run — wait for **every check on the exact pushed commit** (`ci-wait.sh`),
    `gh pr merge --squash --match-head-commit` (method from `ORCH_MERGE_METHOD`, default `squash`), delete worktree +
    branch (`ORCH_KEEP_BRANCHES=1` keeps the branch). Lines are the classic train's (`<wt> gates: ...`,
    URL, `waiting for GitHub CI`, `GitHub CI passed`, `merged`, main commit line).
  - **Squash merges (the default; user rule, Dec 15, 2026).** Every PR lands on main as one squash commit. Lane commits
    are then not ancestors of main, so: (1) a lane that keeps working after its PR merged puts only its NEW commits on a fresh branch from
    current main (`git cherry-pick`; main already holds the earlier content, so each pick applies exactly). Do not
    merge main into the old stacked branch: a later commit that changes a file an earlier squashed commit added
    raises an add/add conflict. Stacked milestone PRs ship the same way, one cherry-pick per PR;
    (2) evidence that cites lane commit hashes stays reachable through GitHub's `refs/pull/<n>/head`, or set
    `ORCH_KEEP_BRANCHES=1`; (3) "is it merged?" checks ask GitHub (`gh pr view --json state`) or test against the
    merged PR head, never `git merge-base --is-ancestor <lane commit> main`. Write the PR title as the squash commit's
    subject: it becomes main's one-line history.
  - **CI red:** `MERGE FAIL CI: ...` + `<wt> moved to the end of the merge queue (position N)`; the next item goes.
    At its next turn: new commits on the branch (pushed or committed in the worktree) → a fresh attempt; unchanged →
    one rerun (merge main again; if the commit is identical, `gh run rerun --failed`, printed as `rerunning the
    failed CI`); a second failure with no new commits → `MERGE FAIL CI: ... (removed after 2 attempts; requeue after
    fixing)`. So for a red branch: fix and push; the queued item picks the fix up at its turn (no requeue needed).
  - **Head moved while waiting:** if the PR head changes during the CI wait (a fix was pushed), `ci-wait.sh` stops at
    once (exit 4, `HEAD MOVED: head moved from X to Y; requeue to test the new head`). Not a failure: the item keeps its
    position and attempt count (`<wt> stays at position N`) and its next turn tests the new head.
  - **Infra-outage tolerance:** when every failed run's `--log-failed` shows an infrastructure error (HTTP 5xx such as
    `Unexpected HTTP response: 504`, `curl: (22) ... error: 503`, download failures; patterns in `ci-infra.sh`) and no
    real test failure, `ci-wait.sh` reruns the failed jobs (`gh run rerun --failed`) after a backoff and keeps waiting;
    it prints no `MERGE FAIL CI` and no attempt is used. `ORCH_INFRA_RERUNS` (default 6, 0 = off) caps the reruns,
    `ORCH_INFRA_BACKOFF` (default 300 s, grows per rerun up to 600 s) is the wait. Exhausted → a normal
    `MERGE FAIL CI: ... (infra outage persisted after N reruns)`. Any real test failure counts at once.
  - **Label-gated CI (`ORCH_TURN_LABEL`, e.g. `merge-turn`; unset = off).** For a repo whose workflow runs the full PR
    suite only while the PR carries that label (other pushes to an open PR run only cheap jobs, so fix pushes never
    hold a CI runner outside their turn). At the turn, `merge-pr.sh` records the commit's existing workflow runs,
    pushes, opens/updates the PR, removes the label if a crashed turn left it (`removed a leftover <label> label`) and
    adds it (`added the <label> label ...`): the `labeled` event starts exactly one full run on the current head, also
    when the push was a no-op. `ci-wait.sh` then ignores the cheap runs' skipped checks and cancelled runs and passes
    only when a run started at this turn succeeded with the job `ORCH_REQUIRED_CHECK` (a job that runs only in full
    runs and only succeeds when they do); any failed run fails. The label is removed when the turn ends (merged, red,
    or any failure). An identical-commit second attempt gets a fresh full run via the label instead of
    `gh run rerun --failed` (`rerunning the full CI ... via the <label> label`). To start a full run by hand, add the
    label to the PR; remove it afterwards. Enable the setting before (or together with) the workflow change: with the
    gated workflow on main and the setting unset, the classic wait passes on skipped checks.
  - Stopping a waiting merge-seq by PID removes its item (never stop the runner). Runner log: `pipes/merge-queue.out`.
  - The batch train and `merge-priority` are retired; `merge-batch.sh` is a shim, and the runner drains any
    leftover `$ORCH_RUN/batch-queue/` items first with classic trains.
  - Tests: `tests/queue-test.sh` (bare origin + fake `gh`; fifo, red, flake, twofail, conflict, legacy, urgent; label-gated:
    label, race, leftover, noop, prelabel).
- **Outcomes you must act on** (in `pipes/<branch>.out`):
  - `TRAIN rc=3` + `CONFLICT` + files → resolve (yourself if it is a mechanical "both added" — e.g. registry or list
    entries: keep every side, dedupe, run the formatter and the registry test), commit
    "Merged current main into the <branch> branch.", push, requeue. Otherwise a resolver agent.
  - `MERGE FAIL CI: ...` (item moved to the end, or removed after 2 attempts) → fetch failing tests (`gh run view <id> --log-failed`, strip ANSI, grep ` FAIL `).
    Classify: **stale test** (expectation of the old behavior the ruling changed → fixer updates fixture, never weakens
    the rule), **real regression** (builder fixes code), **flake** (log it, requeue once), **pre-existing on main**
    (reproduce in a scratch worktree of origin/main; fix separately). Push the fix; requeue only if it was removed.
  - `MERGE FAIL STALE` → requeue. `MERGE FAIL DIRTY` → inspect the worktree, clean, requeue.
  - `MERGE FAIL PUSH` (push rejected, or the remote branch is not a fast-forward of the worktree) → fetch, merge the
    remote branch, requeue.
  - A push rejection in the log → inspect; usually re-push after fetch/merge.
- **Requeue** = run the same `run-pipe.sh ... merge-seq.sh ...` again (the PR is reused; a removed item goes to the end).
- **Batch small fixes by default.** When two or more reviewed or verified fix branches are ready at once, merge them
  into one batch branch and queue a single PR (one CI run) with their PR texts combined; never queue small fixes one by
  one behind a single runner. Watch elapsed time from ready to merged.
- **Remove flaky CI steps on the spot.** When a CI browser step fails for reasons unrelated to the branch, delete that
  step (or its flaky assertion) on the front-of-queue branch and push — no reruns first; main then carries the removal.
  Keep the queue at one or two items: branches that finish while a batch is in CI join the next batch.
- **Manual batch branches** are only needed for branches that conflict with each other in shared registry/list
  files (each one conflicts after the other merges): merge them into one branch (`templates/resolver-prompt.md` style,
  "keep every side"), write one combined PR text, queue it. Exclude batched branches from the stalled-branch scan.
- **Grouped runs.** For a large planned run (many lanes from one plan), split the work into groups by code area and
  run **one group at a time**: lanes inside a group may build in parallel, the group merges as one batch PR, and the
  next group starts from the new main. Put infra and capture-tooling fixes in the first group so later groups build
  on them. Put cross-cutting sweeps (anything that touches every module) alone in the last group.
- After a user deploy, log which commit it took; list pending migrations for the next deploy.

## 5. External lanes

- **Terminal host: Rex first, herdr as fallback.** `scripts/mux.sh` picks the multiplexer once per script: Rex when
  the `rex` CLI is installed and its server answers (`rex whoami`), else herdr, as before; `ORCH_MUX=rex|herdr`
  forces one. Every lane script (`launch.sh`, `wait-lanes.sh`, `lane-busy.sh`, `watch-pane.sh`, `pipeline.sh`,
  `review-chain.sh`, `cleanup-merged.sh`, the swarm scripts) goes through its `lane_*` functions (`lane_status`,
  `lane_read`, `lane_prompt`, `lane_key`, `lane_close`, `lane_list`).
  - **Rex lanes** open as unfocused tabs labelled with the lane name in `$ORCH_REX_SESSION`, else the supervisor's
    session (`$REX_BLOCK`), else a session `orch-<repo>`. They are registered in `$ORCH_RUN/lanes/<lane>` (block,
    session, kind, worktree). The prompt goes in as the CLI's initial-prompt argument, so nothing is left queued.
  - Rex starts the CLI directly, without shell aliases, so `launch.sh` passes the unattended flags itself (codex:
    `--sandbox=danger-full-access --ask-for-approval=never --search`; agy: `--mode auto
    --dangerously-skip-permissions`; muse: `--yolo`). A lane that stops on an approval prompt was launched without
    them: fix the flags and relaunch.
  - Rex has no agent status, so a Rex lane's status comes from its screen: `working` while the footer shows "esc to
    interrupt" / "esc to cancel" (`ORCH_WORKING_RE`), `blocked` on a question or approval prompt
    (`ORCH_QUESTION_RE`), `done` once the tab closed, else `idle`. Read a lane with `rex capture -s <block> -b <block> --trim` (always pass `-s <block>`: without it rex searches only the caller's session, so a lane in another session reads as "not found", and a launch retry then leaves the earlier tab running)
    (block in `$ORCH_RUN/lanes/<lane>`); `watch-pane.sh <lane>` takes the lane name.
  - The herdr notes below (`herdr agent prompt`, `pane send-keys`, `pane read`) apply to herdr lanes; for Rex lanes
    use `lane_prompt` / `lane_key` from `mux.sh`, or `rex send -s <block> -b <block>` + `rex send-key -s <block> -b <block> enter`.
  - The tests (`tests/*.sh`) pin `ORCH_MUX=herdr` because they use a fake herdr.
- `MODEL=<model> KIND=<muse|codex> $S/launch.sh <lane> <worktree> <effort> "<prompt>"` starts ONE lane and stops.
  `pipeline.sh` (build, review, PR text, merge) and `review-chain.sh` chain lanes; `wait-lanes.sh <lane>...` waits on
  the lane status (Rex or herdr) and re-prompts lanes stopped by a capacity error. Set `BUILD_MODEL`, `REVIEW_MODEL`, `PRTEXT_MODEL` (+
  `*_EFFORT`), falling back to `ORCH_MODEL`/`ORCH_EFFORT` in `$ORCH_STATE/env.sh`. Review and PR-text prompts come from
  `templates/review-prompt.md` and `pr-text-prompt.md` (tokens filled by the script; project rules via `BUILD_EXTRA`,
  `REVIEW_EXTRA`, `PRTEXT_EXTRA`).
- They do not notify on their own. Right after each launch, start `wait-lanes.sh <lane>` with the harness's
  `run_in_background` (raise `ORCH_WAIT_MAX` for long lanes, and restart it on timeout); its exit is your notification
  that the lane finished. The report scan in the 10-minute check stays the backstop.
- **Also arm a stall watcher on every lane pane:** `$S/watch-pane.sh <pane_id> 10` in the background. It exits on
  STOPPED (agent no longer working), STALL (no visible output change for 10 min), QUESTION (the CLI is asking
  something) or GONE. A "wait until done" loop cannot see a stall or a pending question; this one can. Re-arm it after
  every wake. Never more than ~10 minutes without looking at a running lane.
- **Never send Escape to a working agent CLI** — it interrupts the turn. Answer a lane's question with a prompt
  (`herdr agent prompt` / `pane send-text` + Enter); if you interrupt by mistake, re-send the full instruction at once.
- **Never move, rename or archive a file a running lane was told to read** (verdicts, briefs). Move old verdicts
  aside only after the lane that reads them has finished, or point the lane at the new path in the same message.
- **Effort ceilings per model.** Some models must never run at the top effort (e.g. a "challenging work" model at
  `high`, not `xhigh`). The review chain maps model → effort automatically and allows an explicit override
  (`REVIEW_EFFORT`); never hard-code one effort for every reviewer model.
- **Another vendor's CLI as a subagent (e.g. Antigravity `agy`).** Launch it like any external lane:
  `KIND=agy MODEL=default launch.sh <lane> <wt> <effort> "Read and follow <brief path> exactly."` (herdr's
  `--kind agy`; `MODEL=default` keeps agy's configured model). launch.sh runs it with `--mode auto
  --dangerously-skip-permissions --effort <effort>` (the flag stops lanes stalling on approval prompts, so the brief's
  hard rules are the only guard), accepts the first-run "trust this folder" prompt and verifies the lane started.
  Brief in a file, same hard rules as any lane, no push/PR. Watch it with `watch-pane.sh`.
  If the user started such an agent in their **main checkout**, switch that checkout to a new branch at once (no file
  changes), have it commit there, then move the branch to its own worktree and put the checkout back on main.
- **Re-reviewing:** close the finished `rd-review-<stem>` lane and move its verdict aside before relaunching, or the
  chain returns the stale verdict. Reusing a still-open review lane with a delta prompt keeps its context (cheaper for
  large reviews); then the old verdict path must stay readable until it writes the new one.
- At the next check after launch, verify activity (new commits or a dirty worktree, or `lane-busy.sh`). A launch can
  be silently held (queue gate, pause file): `launch.sh` prints `WAITING (queue gate)` and `STARTED`; check for them.
- One external lane at a time unless the config says otherwise.
- The user may route a whole run to external models ("no internal agents tonight"): then builds, reviews, fix rounds
  and PR text all go through `launch.sh`, and the session only supervises. Respect pause files: schedule the start
  with a one-shot cron at the pause end instead of overriding it, and confirm with the user if the timing conflicts.

## 5a. Peer messaging between lanes (optional; opt-in per lane)

Lanes in herdr panes can message each other while they work. It is **off by default**: a lane has messaging access
only if you put it on the roster and paste the swarm section into its brief. A lane launched the ordinary way
(`launch.sh` and a brief that does not mention it) has none, and can be neither sender nor recipient.

- **State:** `$ORCH_SWARM` (default `$ORCH_STATE/swarm`): `roster.tsv` (lane, output directory, topic) and `board.md`
  (every message, timestamped). Read the board at every check; it is how you see what lanes told each other.
- **Give a lane access:** `$S/swarm-add.sh <lane> <dir> "<topic>"`, then put `"$($S/swarm-brief.sh <lane>)"` in its
  brief. **Revoke:** `$S/swarm-add.sh --remove <lane>`. **List:** `$S/swarm-peers.sh` (live status per lane).
- **Lanes send with** `$S/swarm-msg.sh <own-lane> <peer|all> "<one line>"`: logged on the board, then delivered into
  the peer's session (`herdr agent prompt`); a lane that is not running gets the board only. Long content goes in a
  file in the sender's own directory and the message carries the path (`ORCH_SWARM_MAX`, default 1500 characters).
- **You send with** `$S/swarm-msg.sh supervisor <lane|all> "<text>"` so your instructions are on the board too. Peer
  messages arrive marked as information from a fellow lane, not instructions; yours arrive marked as the supervisor's.
- **What is enforced:** sender and recipient must both be on the roster; the calling pane must host the lane it
  claims to be (`$HERDR_PANE_ID` against `herdr agent list`); `supervisor` is refused from a pane that hosts a roster
  lane; refused messages are neither delivered nor logged. This guards against mistakes. It is **not a sandbox**: a
  lane with unrestricted shell access can still call `herdr` itself, including on panes of unrelated work, so the
  brief's rules remain the only guard there.
- **Launching a lane WITHOUT messaging (isolated):** do not add it to the roster and put
  `"$($S/swarm-brief.sh --isolated)"` in its brief instead. Peers cannot reach it, it cannot send, and the brief tells
  it not to read the board or other lanes' output. Use this for work whose value is independence: a second opinion,
  an adversarial review, a different approach to the same problem. Keep at least one such lane when the group might
  be wrong together.
- **Costs to weigh before turning it on.** Lanes that talk converge on one approach within minutes, so the group
  stops exploring alternatives. A reviewer lane that chats with the authors is not an independent review, least of
  all when it runs the same model. A message **wakes an idle lane** (it starts a new turn), so finished lanes restart
  themselves: count working lanes at every check, re-arm their watchers, and cap per-lane CPU in the briefs.
- Use it when lanes work on parts of ONE problem and can reuse each other's intermediate results (a lemma, a
  generator, a failing case). Do not use it for independent branches that only need to merge.

## 6. Asking the user

- Ask only what is genuinely theirs: product, policy, or design conflicts. One question per AskUserQuestion,
  multiple choice (2–4 options), recommended option first with "(Recommended)", plain words, no internal IDs.
- Follow-ups that a ruling raises (e.g. "what does the other actor see?") are separate questions.
- Technical defaults (internal consistency, fences, logging, cleanup) you take yourself — log them as `DEFAULT:`.
- Keep a pending-questions file in `$ORCH_PLANS`; ask in batches, one at a time, when the user says they are ready.
- When a reviewer or builder raises a policy question, do not let it guess: it goes to the list.
- **UI decisions**: when a layout choice is the user's, make a quick static mockup and show it (for example in a
  browser tab beside the terminal) before building; the approved mockup becomes the lane's spec, saved in `$ORCH_PLANS`.
- **Showing screenshots, galleries and mockups.** Open them for the user; don't just print a path. Under Rex
  (`$REX_BLOCK` is set), the orchestrator has no TTY, so open `terminal-browser` (a real browser inside the terminal)
  in a new Rex block to the right of your own:
  `rex split -b "$REX_BLOCK" --split=right --focus=false -- terminal-browser open <file.html|url>`.
  It accepts a local HTML file (relative image links work), a URL or `localhost:<port>`.
  - Later pages go into the same browser as new tabs: `terminal-browser new-tab <file|url>`, or with
    `--browser <key>` when several browsers are open (find the key with `terminal-browser ls`).
  - Close the block when the user has approved.
  - `terminal-browser action` drives the open tab (snapshot, click, eval); load the terminal-browser skill for details.
  - Herdr's own `browser open` is for Herdr sessions only.
- **Fix bugs; don't add complexity.** During testing and stabilization the main job is fixing bugs with the smallest
  change that fixes the observed problem — nothing adjacent, no redesign, no feature built on top of a bug report.
  If a "proper" fix needs new machinery, offer the minimal fix and ask. Review findings outside the bug's scope become
  follow-ups unless they are HIGH regressions in the changed code.
- **Always the simplest design.** Every brief, fix round and response to a review finding takes the simplest design
  that meets the request. Review findings don't justify new machinery: prefer the simplest fix, or accept a rare edge
  case and ask the user.
- **Complexity gate (consult before it grows).** Any design that raises complexity even a little needs the user’s explicit approval
  *before* the work starts: new tables or columns, migrations, encryption or new storage formats, new message or email
  types, parallel code paths, new permission paths, or special cases in other subsystems (deletion, export, history,
  archives). Every brief says: stop and write the proposal, why, and the simplest alternative under
  "Complexity decision for the user", then wait. You bring it to the user with a plain explanation and a
  recommendation, simplest option first. Never approve it yourself, even when a reviewer or lane recommends it.
  Read each user request in its simplest form first (e.g. "also email the matching account" = the same email, with
  the address hidden in logs — not a new encrypted message type).
- **Overnight / away mode** (user says so): no questions; recommended defaults; log every decision; build, review,
  merge after green CI; never deploy; prepare a morning summary (§8).

## 7. Discipline (always)

- Test budget: no full local suites; each agent runs only the test files it changed or that the merge touched, each
  alone; throwaway DB under the state dir or `/tmp/<name>` on a non-default port, **with the same time zone CI uses
  (usually UTC)**, stopped afterwards. CI runs the full suite. Enforce it in every brief; log violations.
- Never: `git stash`, `pkill`/`killall` (kill specific PIDs only), the user's real env files or real DB port,
  deploys (unless configured), force-pushes to shared branches.
- Docs and screenshots change in the same branch as the UI; after merging main into a UI branch, recheck its
  screenshots (recapture from a fresh build; commit nothing if byte-identical).
- Real-reason refusals, naming and copy rules come from the project config.
- Report outcomes faithfully: say when a test was not run, when a reviewer was blocked, when you missed something.
- **Machine load.** Parallelize investigation, edits, and targeted tests. Assign one agent to run the full build,
  typecheck, and test suite after the edits are ready. Run those checks one at a time. Many agents may run at once;
  what must not pile up is heavy Node work (builds, typechecks, test runs). Lanes run only targeted tests, stagger
  lanes that will test, and check `uptime` load before launching more.

## 8. Logging and summaries

- Decisions log lines: `- HH:MM <what> → <action>`. Prefix user rulings with `OWNER`/`USER`, defaults with `DEFAULT`,
  your own misses with `MISS:` plus the lesson.
- Morning / status summary (narrative, short):
  1. merged (PR numbers, one line each);
  2. in flight (queue order, ETA = remaining CI runs × recent cadence);
  3. pending deploy items (migrations, config);
  4. misses and how they were fixed;
  5. open questions (count; offer to ask one by one).

## 9. The 10-minute check (paste into CronCreate at every session start)

```
10-minute check + SHORT REPORT TO THE USER. Ground truth only; never rely on watchers or waiter loops. State dir: $ORCH_STATE (see ~/.claude/skills/orchestrate/SKILL.md).
(1) git fetch; gh pr list --state open; git log --oneline -8 origin/main; ls $ORCH_RUN/merge-queue/; ps for merge-seq.sh; gh pr checks on open PRs.
(2) Lanes: every running lane pane (lane_read / herdr pane read; an idle lane may be WAITING ON A QUESTION: answer it by its recommendation now, or escalate a design question to the user) and every remote/detached campaign's progress file and every running internal agent's worktree must show progress since the last check and have a watcher; idle / question / unchanged 10+ min → handle now. Scan $ORCH_REPORTS/*.md modified today (external lanes don't notify).
(3) Finished lane → read its report and diff yourself; re-review only if the change is risky (permissions, confidentiality, data/migrations, lifecycle) or large — if unsure, ask the advisor model; otherwise mark it ready.
(4) BATCH: merge every ready branch into ONE batch branch and queue ONE PR (one CI run) with combined PR text. Never queue small fixes one by one; keep the queue at 1–2 items; branches that finish while a batch is in CI join the next batch.
(5) Review FAIL → smallest fix only (fix bugs first, simplest design, no hair-splitting); findings outside the bug's scope become follow-ups.
(6) CI failure from stale/outdated tests or flaky steps (no real product regression) → MERGE now and put the test fix in the next batch (its full CI confirms it); no reruns, no requeue loops. A real regression → smallest fix, then requeue. CONFLICT / MERGE FAIL → dispatch a resolver or fix now, then requeue.
(7) Anything that would add complexity (new tables/migrations, storage formats, message types, parallel paths, special cases) → stop and ask the user first.
(8) Log every action in the decisions log; track elapsed time from "ready" to "merged".
(9) Reply to the user with a SHORT table: item → stage (building / review / fixing / batched / in CI / merged) + next, and the main commit to deploy after any merge.
Never deploy, never stash, never pkill, never touch forbidden resources from the project config.
```

## 10. Lessons (failures seen in practice, and the fix)
- **A host sat idle for a whole day on an unanswered lane question** (Dec 14, 2026). After a context compaction the
  orchestrator never re-created the recurring check, and it relied on end-line waits. A detached-campaign lane asked
  a routine question (whether to drop a bisection pass) and waited about 6 hours unseen. Fix: the second rule.
  `CronList` after every compaction; every check reads every lane's screen; routine questions are answered at once.

- **Twenty agents at once kernel-panicked the machine** — fifteen localization lanes, four audits and reviewers ran
  together, each building, typechecking and testing on its own. Parallelize investigation, edits, and targeted tests;
  one agent runs the full build, typecheck, and test suite after the edits are ready, one check at a time; agents
  may be many, but heavy Node work must not run in parallel (§7).

- **A page-load recovery script took the whole site down** — it passed unit tests and review, but in real Chrome the
  router re-ran the inline head script, and every page reloaded itself after 30 s and then showed an error. Verify
  app-wide client changes in real browsers, idle for minutes (§3).
- **Fourteen PRs in one afternoon backed the queue up for hours** — one branch per small request meant fourteen reviews,
  PR texts and serial CI runs on one runner. Bundle small requests per area (§1 Granularity).
- **Waiters keyed on parent refs looped forever** — GitHub deletes merged branches. Key every waiter on PR merged
  state (`wait-merged.sh`).
- **A train conflict sat unnoticed for over an hour** — an event watcher reported it but nothing acted. The 10-minute
  check treats any conflict/failure without a live process or resolver as unhandled.
- **A finished external lane was never reviewed** — external lanes don't notify. Scan reports on every check.
- **A queue gate silently held an external lane for over an hour** — gates must print, and the next check must verify
  the lane started.
- **Local DB time-zone mismatch** — tests and triggers comparing zone-less timestamps with the DB clock passed in CI
  (UTC) and failed locally. Start throwaway DBs in CI's time zone; fix code that depends on the server zone.
- **Ordered artifacts across pending branches** (e.g. migrations) — check and rename so they apply in order.
- **Screenshots after a merge** — merging main into a UI branch can change what its screenshots should show; recheck.
- **A builder blew the test budget** (ran full suites) — state the budget in every brief and in the agent definitions;
  log violations.
- **Shared registry/list files cause serial conflicts** — every refactor lane appends to the same files, so each
  merge conflicts the next. Batch them, or resolve mechanically on arrival.
- **A rewrite that bypassed mocked call paths** failed CI although "behavior-preserving" — reviewers should run the
  existing unit tests that pin query shapes, not only new tests.
- **Rule changes stale old fixtures** — when a ruling tightens a rule, grep for tests that exercise the old behavior
  before queuing.
- **Lane-opened draft PRs block merges** — a Codex lane told only "commit and push" opened a draft PR; `gh pr merge`
  then failed with "Pull Request is still a draft" after a green CI. `merge-pr.sh` now marks a lane-opened draft ready
  ("marked a lane-opened draft PR ready"), but prevent it: put the no-`gh pr` rule in every lane prompt.
- **Branch names get reused** — `gh pr list --state merged --head <branch>` can match an old, unrelated PR with the
  same branch name. Pick unique lane names (add a date or counter) and key waiters on the PR number once it exists.
- **Mechanical "both added" merges inside list literals** — when both sides end mid-entry, joining them needs the
  closing and opening brackets between them. Always run the type checker after a scripted resolution.
- **CI jobs that time out are not failures of the code** — check which job failed and whether it was cancelled;
  rerun only the failed job (`gh run rerun <id> --failed`) instead of fixing the branch.
- **The cron check only fires while the session is idle** — a pending question or a long turn skips it. Don't leave
  a question open for long while lanes are in flight, and after any long turn run the check by hand.
- **Source-scan tests break on refactors that move strings** — tests that assert a literal appears in a specific
  file fail when a refactor centralizes that text. Point the test at the new owner file rather than duplicating text.
- **Blank linter output is not a pass** — confirm the exit code or the "No fixes applied" line before pushing.
- **State kept in /tmp was lost on reboot** — everything lives in `$ORCH_STATE` (typed subfolders, a private git
  repo pushed hourly); never a /tmp symlink. Archiving a file a live script reads breaks it: grep every script for
  a file's name before moving it.
- **A batch of separately reviewed lanes still failed CI** — tests outside every lane's own files went stale: factory
  mocks missing a newly exported function, fixtures asserting a rule the batch changed, contract tests (one-sentence
  copy, refusal registries, demo navigation). Before queuing a batch, run each lane's changed unit tests, the
  contract and guard tests, and every unit test that factory-mocks a module the batch changed.
- **merge-priority named the wrong stem** — the train waited 10 minutes for a stem that was never queued. Write the
  exact queued stem, and clear the file after the merge.
- **A requeued, unchanged commit failed again at once** — the train reuses the exact commit's CI result. After a
  flake, rerun the failed job (`gh run rerun <id> --failed`) before requeuing.
- **A PR title was a body sentence** — the PR-text lane left out the title line. Check line 1 of `pr/<stem>.txt`.
- **Review loops kept finding new HIGHs** — after the first fix round, review only the delta (`templates/delta-review-prompt.md`).
- **Docs screenshots drift visually** — capture tooling must enforce one framing (uniform margin of page background);
  add a check so tightly cropped captures fail, and fix the tool before any lane recaptures.
- **A lane sat stuck for 90 minutes unnoticed** — it had been told to read a verdict the orchestrator then moved, and
  only "wait until done" loops were armed. Arm `watch-pane.sh` on every lane, never move files a lane reads (§5).
- **agy lanes end their turn while their own background jobs run** — the pane goes `done` with "waiting for the background tasks", and nothing resumes it. Every agy brief says "never end your turn while your background jobs run; poll them yourself". When a lane ends this way, prompt it to continue and re-arm `wait-lanes.sh`.
- **A codex lane's multiple-choice question is not answered by a prompt** — `herdr agent prompt` text only queues as a follow-up while the question ("? 1 question · ⇧← to answer") stays open. Answer it in the pane: `herdr pane send-keys <pane> shift+left`, read the options, move to the choice if needed, then `send-keys <pane> enter`. Never Escape.
- **An Escape keystroke killed a lane's turn** — sent to dismiss a CLI question, it interrupted the work. Never send
  Escape to a working agent; answer by prompt.
- **A large rewrite by another agent quietly dropped rules** — a docs revision cut 60% of the text; three review rounds
  found ~110 lost or changed rules (visibility, deadlines, limits). Brief such work as "brevity from structure, never
  deletion; restore the original sentence inside a fold when unsure", review for *lost facts* explicitly, and from the
  second round fail only on regressions the branch introduced — errors the base already had become follow-ups, or the
  review never converges. Also preserve every published anchor (old links/bookmarks) and keep folded text in search.
- **Three review rounds used up on one sentence** — offer the user "fix the line, orchestrator verifies the diff" instead
  of a fourth full review.
- **Old failure lines re-triggered a pipe watcher** — watch only new lines (`tail -n +<L>` from the length at arming).
- **A check added by one PR failed the next PR** — that is the check working (e.g. a row-height assertion caught new
  controls of a different size). Fix the UI, never the check.
- **Fixed ports in tests flake** — `EADDRINUSE` when shards overlap. Use port 0 / ephemeral ports; classify as FLAKY and
  rerun, then fix in a follow-up.
- **Browser "Load request cancelled" after a reload/send** — usually the test navigates while a request is in flight.
  Route test-initiated reloads through the runner's navigation helper and wait for the UI's success state before
  moving on; never loosen the failed-request rule. A cancelled POST deserves proof the action itself completed.
- **Guard tests catch new copy** (e.g. typography: straight quotes in an error string) — run the prequeue smoke before
  queueing any branch an external agent wrote; it costs seconds and saves a CI cycle.
- **A bug report was "explained" before it was understood** — a lane reproduced a plausible cause by forcing data the
  app never produces; its one-line summary overstated it. Read the full report, say what is and isn't confirmed, and
  ask the user one discriminating question (e.g. which email subject arrived) instead of stacking theories. If the
  user then says it isn't a bug, cancel cleanly (stop the review, close lanes, remove the worktree, nothing queued).
- **Deadline pressure** — when the user needs to start testing, tell them the already-merged commit they can deploy
  now; the remaining branch can follow. Test-merge main into a long-lived branch without touching its worktree:
  `git merge-tree --write-tree --name-only origin/<branch> origin/main`.
- **A project env file silently overrode the model rule all day** — `$ORCH_STATE/env.sh` still defaulted
  `REVIEW_MODEL` to a retired model and `REVIEW_EFFORT=high`, so every review launched without an explicit model ran on
  the wrong one. After any routing change, grep env files and launch helpers for old model names, and read the model
  shown in a lane's footer (`herdr pane read`) right after launch.
- **Only touch workspaces you started.** Never close, prompt or send keys to a herdr workspace or pane the user
  opened themselves (unless they hand that specific one to you). "Clear all workspaces" means the ones you started;
  keep worktrees still used by the merge train or a running lane, and say which were kept and why.
- **A one-line request grew into a sprawling branch** — "also send the invitation to the account with this ORCID,
  without revealing its address" became an encrypted private message type with special cases for account deletion,
  export, history and secret rotation, plus an access model threaded through a dozen screens; each review found more.
  The simplest reading (same email, mask the address in logs) would have done. Gate every complexity increase with the
  user before building (§6), and split branches when unrelated owner additions pile up.
- **Bug reports turned into features** — "two reviewer rows look identical" became per-paper letters with a new table,
  encrypted storage and backfills; "co-author can't open their paper" became a parallel access model. The user's rule:
  the primary job is fixing bugs with the smallest change; features only when asked, simplest version, approved first.
- **Seven small fixes queued one by one took most of a day** — each PR waited ~18 minutes for the single CI runner,
  flaky browser steps were rerun instead of removed, and one conflict reset an item to the back. Batch ready fixes into
  one PR, remove flaky steps immediately, and watch the clock from "ready" to "merged".
- **Folding a queued branch into a batch left the runner stuck** — the runner had already started that branch's turn
  (its own PR and CI wait), so removing its queue file and merge-seq did nothing; the batch waited 15 minutes. When
  folding, also stop the runner's in-flight `merge-pr.sh`/`ci-wait.sh` for that branch (kill those PIDs) and close its PR.
- **Lanes that could message each other all converged on one method** — within an hour every lane, including the
  one launched to argue the opposite case, was extending the same approach, and nobody was exploring another. The
  messaging also made a find-a-failure, patch-it loop very fast without making it more useful. Peer messaging is
  opt-in per lane (§5a): keep an isolated lane off the roster for anything that needs independence.
- **A same-model reviewer lane passed everything in minutes** — useful for catching slips, not an independent check.
  Re-derive the key results yourself and put them in front of an isolated reviewer on a different model that is not
  shown the earlier verdicts.
- **Peer messages restarted finished lanes** — an idle lane starts a new turn when a peer messages it, which pushed
  the number of working lanes past the cap and the machine load past the core count. Count working lanes at every
  check and cap each lane's CPU in its brief.
- **Lanes were assigned sub-problems that earlier work had already solved** — a related repository on the same
  machine held the result for an important special case. Before planning lanes, ask the user where prior work lives
  and have one lane inventory it.

- **A lane dragged to ~6 h on one bug class (Days P21 L9, Dec 2026).** Each review round found another hand-built or
  near-`u64::MAX` variant; each fix added code. The orchestrator forwarded MEDIUMs on unreachable cases instead of
  filtering, and kept independent lanes queued behind it. Fix: reachability filter, the time box above, and a
  correct-by-construction rule (one admission refusal), which removed 107 lines.
