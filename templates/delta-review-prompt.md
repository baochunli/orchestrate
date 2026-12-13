Delta review of branch <branch> in <worktree>: review `git diff <old-sha> <new-sha>` only.
Previous verdict (FAIL): $ORCH_REVIEWS/<stem>-review<N-1>.md. Fixer's notes: <report section>.

Verify each previous HIGH is fixed:
- <H1: expected fix>
- <H2: expected fix>
Check the fixes introduce no regression and no new leak; formatting-only changes are formatting only; new tests
would fail without the fixes.
Fail only on HIGH issues or regressions. Run only the files changed in the delta, each alone (DB rules as in the
project config). Never stash or pkill; do not modify the branch.
Write $ORCH_REVIEWS/<stem>-review<N>.md (first line PASS or FAIL). Reply in 2 lines.
Reachability decides severity: state for every finding how real input reaches it; unreachable cases are LOW and are
not fixed. Do not raise new hair-splitting variants of an already-closed class. One delta round only.
