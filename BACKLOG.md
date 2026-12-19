# Backlog: Agents Usage

Method: backlog v1. Last number: B-08. Last grooming: 19.12.2026.

## Batches

| Batch | What it is (one go) |
|---|---|
| tests | Test coverage: parser branches and the Review chain logic, one PR |

## P2

**B-01. Tests for uncovered parser branches.** M · batch: tests
From the audit of 20.11.2026. Done when tests cover: `Parsers.agy` skipping `disabled`; `Parsers.openRouter`
without `limit_remaining` (falling back to `usage_<reset>`/`usage`) and with usage above the credits;
`Parsers.kimi` with `TIME_UNIT_HOUR`/`TIME_UNIT_DAY` and with `remaining` but no `used`; `CloudBillingSource`
failures (401, 404, a BigQuery `error.message`, a body that is not JSON); `Format.resetIn` on round boundaries
(`1d 0h`, `2h 0m`).

**B-02. Review chain logic into UsageCore.** M · batch: tests
From the audit of 20.11.2026. `Sources/UsageWidget` has no tests, and `ReviewChain` holds pure logic there.
Done when `describe`, `name(_:among:)`, `note` and `limitedReviewers` live in `UsageCore`, covered by tests, and
the tab looks the same in the demo (`--demo-review`, en and ru).

**B-03. Check Google Cloud spending against Billing Reports.** S · checked: 19.12.2026
The billing export now has rows (4469 on 19.12.2026) and the app's `agents_usage_*` tables exist, so the source
runs on real data, but the sum was never compared. Done when the `liveCloudBilling` test (`CLOUD_BILLING_LIVE=…`)
passes and its month total matches Billing → Reports (Actual, not Live costs) for the same project and service.

**B-04. API key field: Enter saves, the section shows a key is saved.** S
From the audit of 20.11.2026. Done when Enter in the key field saves it like the Save button, and the section
says whether a key is saved (never the key itself), in en and ru.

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
