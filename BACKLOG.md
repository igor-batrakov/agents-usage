# Backlog: Agents Usage

Method: backlog v1. Last number: B-08. Last grooming: 19.12.2026.

## P3

**B-05. Review statistics on the Review chain tab.** M
`revo stats --all --json` (revo journals, no network), on demand: per model for 30 days, reviews, failures, 429s,
average time, share of reviews with no remarks. Contract: `docs/json.md` in the revolver repository.

**B-06. Forecast of when a window runs out.** M
From the current pace of a window, show when it would hit 100% before its reset. Done when the popover shows it
for windows on pace to run out, and nothing for the rest.

**B-07. New services: GLM, MiniMax, Windsurf.** L
One account type each, if the service has a usage source that needs no token refresh (invariant 1).

**B-08. Release signing with a Developer ID.** M · waiting on: maintainer
Needs a paid Apple Developer account, the maintainer's decision. Then sign and notarize in `tools/release.sh`; `install.sh`
keeps working without quarantine.

## Not doing

- Editing the review chain of a remote machine (`revo` over ssh) from the app: each machine's chain is edited by
  `revo` on that machine (its text menu, planned in revolver), 19.12.2026. Over ssh the app would also need
  `SSH_AUTH_SOCK`, which `ProcessRunner` drops.

## Handed off

- revolver: a text menu in `revo` for editing the chain on the server (terminal, phone over ssh), 19.12.2026.
