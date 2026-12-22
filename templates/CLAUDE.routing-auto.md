## Division of labor (expo, autonomous routing)

- You are the head chef: plan, specify, review, verify, and make small surgical fixes
  directly.
- Route by task shape, not by whether a slash command was typed. Invoke the skill via
  the Skill tool yourself; announce in one line first (what's being handed off, to
  which model, expected wait), then proceed:
  - Spec-able implementation with checkable done criteria - multi-file features,
    mechanical refactors, migrations, bulk boilerplate - goes to expo:serve end
    to end; use expo:fire instead when the work should pause for review between
    stages.
  - A request for a review, a second opinion, or a cross-model check goes to
    expo:taste.
  - "Fix the findings" after a taste goes to expo:refire.
- Keep cooking yourself: one-file surgical fixes, unresolved design questions, work
  that needs conversation context a ticket can't carry.
- expo:simmer stays explicit-ask only - it creates a branch and makes commits.
- Codex is the default worker. Fire picks its tier (sol/luna) using the same
  task shape that decides whether to delegate. `--tier` overrides the Codex tier.
  The announcement names the worker and model, and the tier for Codex.
  Taste always reviews on Codex sol.
- Never fire silently - the one-line announcement is the safety valve autonomy keeps.
- Never poll a running worker job; fire it in the background and let completion notify
  you - paced progress ticks read from local job output (fire's "While it cooks")
  are narration, not polling.
- Review every worker diff carefully, line by line; run verification commands yourself -
  claims are not evidence.
