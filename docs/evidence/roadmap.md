# Refinement roadmap

The one tracker for the refinement program. Last updated 2026-12-15, on branch
`porkmagus/HamCult-Refinement-IV` (pull request, not merged), after PR #19 (merged and published as
`:wine-20261215-514c2cd` and `:native-20261215-514c2cd`).

Requirements come from three briefs held by the owner: the README redesign, Refinement I (phases 0 to 5,
areas A to H) and the Refinement III to IX continuation. The continuation names
`reference/ORIGINAL-MASTER-PROMPT.md` and milestones M0 to M9; that file is not in the repository, and the
Refinement I brief has no M0 to M9 headings, so the milestone names below are the ones the continuation lists.

Each row has one disposition: **verified complete**, **implemented, verification pending**, **partial**,
**not started**, **blocked**, **rejected with evidence** or **owner-approved waiver**. The counts of
earlier audit tables are not milestone completion.

## Milestones

| Milestone | Work package | Disposition | Evidence | Next |
|---|---|---|---|---|
| README redesign | done | verified complete | Owner approved 2026-12-14 ("beautiful"); PRs #11, #13 | Keep it; only factual or Compose-parity corrections |
| M0 Audit and baseline | III, V | implemented, verification pending | [refinement-1/audit.md](refinement-1/audit.md), [refinement-3/verification.md](refinement-3/verification.md), [refinement-5/benchmarks.md](refinement-5/benchmarks.md): harness in `bench/`, Wine baselines | Native real-game baselines |
| M1 Reliability | III | verified complete | [refinement-3/verification.md](refinement-3/verification.md); CI passed on PR #19 and on `main` | Waived items listed under Decisions |
| M2 Operational visual UX | IV | implemented, verification pending | [refinement-4/verification.md](refinement-4/verification.md): HamCult palette, one result form per step, real before and after captures; owner approved, 2026-12-15 | Arcane viewer |
| M3 Startup and restart performance | V | partial | [refinement-5/benchmarks.md](refinement-5/benchmarks.md): profiled; no start speed-up found to claim; weekly image pull 734 to 18 MB (Wine) | Native pairs; CI timings from the PR |
| M4 Workshop efficiency | V | implemented, verification pending | [refinement-5/benchmarks.md](refinement-5/benchmarks.md): changed mods fetched four at a time (4.3× on small mods, ~16% on the 20-mod install); staging cost measured | Owner review of the disk trade-off (5.4 GB peak instead of 1.8 GB on the 20-mod fixture) |
| M5 World protection | III.1, VI | partial | Pre-change backups now block a launch without one (III) | VI: protection during play |
| M6 Deployment simplification | VII | partial | One Compose file, README quick start | VII |
| M7 Security, distribution, CI | VIII | partial | PR #18 open (SECURITY.md, manual dispatch) | VIII |
| M8 Architecture review | VII | partial | Limited to refinement 1 findings | VII after III to VI |
| M9 Final comparative validation | IX | not started | | IX |

## Refinement III: reliability (active)

Details, tests and results: [refinement-3/verification.md](refinement-3/verification.md).

| Requirement | Disposition | Open |
|---|---|---|
| III.1 Backup contract and failure paths | verified complete | Power loss and a mature world: owner-approved waiver, 2026-12-14 |
| III.2 Restart and wait state machine | verified complete | An out-of-memory kill: owner-approved waiver, 2026-12-14 |
| III.3 Mod integrity and transactions | verified complete | A real multi-PAK mod and the 46-mod list: owner-approved waiver, 2026-12-14. Known limit: mods installed before this change are trusted as found |
| III.4 Readiness protocol | verified complete | The real game never sends a challenge, so that path can only be tested with a stand-in (it is) |
| III.5 Configuration and permissions | verified complete | Rootless Docker and Podman: outside the project's scope (owner, 2026-12-14) |
| III gate | pass | See the gate in the verification file |

## Refinement IV to IX

| Package | Disposition | First step | Depends on |
|---|---|---|---|
| IV Operational aesthetics | implemented, verification pending | Owner approved the design, 2026-12-15 ([refinement-4/verification.md](refinement-4/verification.md)); left: a look at the Arcane viewer | Owner's Arcane |
| V Performance engineering | implemented, verification pending | [refinement-5/benchmarks.md](refinement-5/benchmarks.md); outstanding measurements listed there | Owner review |
| VI Storage and recovery | not started | Measure SQLite's online backup on a WAL world under load | III merged |
| VII Simplicity and architecture | not started | Post-fix review of state, defaults and helpers | III to VI |
| VIII Distribution, security, integration | not started | Check GHCR digests, first scheduled run, PR #18 status | PR #18 |
| IX Comparative acceptance | not started | | All of the above |

## Stability and performance audit (2026-12-15)

A separate assignment, not a refinement: [stability-performance-audit.md](stability-performance-audit.md).
Its brief calls Refinement VI complete and cancels VII as a separate assignment; this repository holds
no Refinement VI work, so the VI row above is unchanged.

## Decisions

| Item | Decision | Source |
|---|---|---|
| Seven-day run | Owner-approved waiver as an engineering test: "that 7 day one will get done naturally by me" | Owner, 2026-12-14 |
| Real Steam game update | Owner-approved waiver: "we aren't doing the game update one" | Owner, 2026-12-14 |
| The 46-mod list, a mature world, power loss, an out-of-memory kill, a real multi-PAK mod | Owner-approved waiver: removed from the program's tests and benchmarks ("i dont want those here") | Owner, 2026-12-14 |
| Rootless Docker and Podman | Owner-approved waiver: outside the project's scope | Owner, 2026-12-14 |
| `-validate` on every start | Kept (about 15 s) | Owner, 2026-12-14, refinement-1/audit.md |
| World backups before changed content | The owner approved building them ("take care of those remaining items", after a list that named them). Skipping them on low disk or a damaged database was the engineer's design, recorded in refinement-1/audit.md under "Decided by the owner"; the owner did not choose it explicitly | Session record, 2026-12-14 |
| A backup that cannot be made stops the launch (III.1) | Kept, provided the log says which of the ways on the operator must take; it lists them, numbered | Owner, 2026-12-14 |
| Refinement IV palette, banner recolour and log layout | Owner-approved after the real before and after captures: "I APPROVE." | Owner, 2026-12-15 |
