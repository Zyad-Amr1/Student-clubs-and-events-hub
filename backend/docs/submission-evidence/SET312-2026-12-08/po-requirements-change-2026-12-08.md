# Authorized Product Owner Requirements Change

**Date:** 2026-12-08
**Authorization source:** Product Owner decision included in the user's final interview slot-booking specification.
**Local traceability only:** Jira and GitHub were not accessed or modified.

## Decision

Replace the multi-step interview day selection, generated appointment schedule, draft review, and appointment publication workflow with direct student booking from published availability.

Club Admins publish one or more dated availability windows with start/end time, interview duration, and break duration. The server generates in-boundary, non-overlapping slots and computes capacity; the client previews those slots before publishing. Students select a published future date and available slot, confirm, and immediately receive a committed booking. Competing requests for one slot are serialized and database uniqueness permits at most one active booking. A conflict returns a clear response so the client can refresh availability.

The direct-booking flow must persist the confirmed appointment, student notification, and calendar-visible appointment. Existing cancellation, attendance, confirmed appointment times, historical records, and unrelated account/application/event/reservation/image data remain preserved.

## CAMP-28 through CAMP-36 traceability

| Story | Original acceptance criterion disposition |
|---|---|
| CAMP-28 | Retained and clarified: date plus one availability window; server-computed slot count/capacity and generated-slot preview. |
| CAMP-29 | Revised: the student books a future published day's specific available slot immediately. The former day-only selection that awaited admin scheduling is superseded. Past, expired and occupied slots reject. |
| CAMP-30 | Revised: period-based configuration is superseded by a single start/end window. Duration and inter-slot break remain configurable. Legacy period data stays readable for compatibility. |
| CAMP-31 | Revised: first-come, first-served is enforced atomically when students request the same slot. It no longer depends on an admin-published appointment schedule. |
| CAMP-32 | **Superseded in full:** review of generated draft appointments, publishing all appointments, and publishing a permitted subset are removed. Direct booking does not satisfy these removed criteria, and this Story is not marked PASS for them. |
| CAMP-33 | Revised: unscheduled-applicant and later schedule-extension selection flow is superseded by immediate booking and selecting another currently available day/slot. Past/expired rejection remains. Admin can publish multiple days. |
| CAMP-34 | Retained: cancellation scope/reason rules and appointment history remain. |
| CAMP-35 | Retained: attendance eligibility and recorded outcomes remain. |
| CAMP-36 | Retained and extended: committed notice, appointment detail and calendar visibility; confirmation is immediate and persistent. |

The current Story acceptance matrix is [acceptance-matrix.md](acceptance-matrix.md). It keeps CAMP-32 explicitly **SUPERSEDED**, maps new requirements to the retained/revised Stories, and leaves all Jira changes to the Product Owner's manual academic workflow.

## Scope limits and rollout status

- Private database details omitted from this publication.

No unrelated redesign or feature is included. Feature work returns to **FROZEN** after implementation, regression evidence, and handoff are recorded. Release remains **HOLD** until migration disposition, Android runtime acceptance/screenshots, and Product Owner release approval are complete.

## Subsequent Product Owner database authorization

- Private database details omitted from this publication.
