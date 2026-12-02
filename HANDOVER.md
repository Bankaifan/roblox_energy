# HANDOVER

Written 2026-12-02 for issue #453 (first version of this file). Measured on main at beed96e.

## Version
- VERSION on main: 0.21 (changes only when the owner merges the release PR).

## Open PRs (gh pr list --state open)
- #444 Release 0.22 (release/next): the one PR the owner reviews; he merges it to release.
- #443 Template sync 1.122 (template-sync/1.122): open, not yet merged.

## Open issues (gh issue list --state open)
- #453 V0-HANDOVER-FILE: this file. Dev PR on agent/453-handover-file.
- #432 Failing workflow: unblocker.yml / unblock. Cause: open.

## CI on main (gh run list --branch main)
- beed96e: "watch dispatch" runs succeeded (3 of 3).
- beed96e: "watch status after agent-dev" and "watch status after PR #454" were cancelled.
- Cause of the cancellations: open (not measured).

## Open
- #432: unblocker workflow failure, cause not measured yet.
- Cancelled "watch status" runs on beed96e: cause open.
- PR #454 (earlier attempt for #453) is stuck; #453 restarts on a new branch.
- check_pr_form.py rejects PRs that touch HANDOVER.md unless the branch is
  agent/orchestrator-handover-*; the first version of this file therefore needs
  an owner or CI decision. Open.

## Next
- Owner merges #444 (Release 0.22) when he is ready.
- Merge #453 once make check and CI are green.
- The orchestrator rewrites this file when the open PR set, the trusted issue
  list, main CI state or an Open/Next item changes materially.
- Scout reads this file at the start of each run (AGENTS.md line 2).
