# Jira backlog import

`remaining-work.csv` contains the remaining WasteLess work as one Jira-importable file: 7 epics and 41 tasks (166 story points).

## Structure

| Epic | Component | Tasks | Story points |
| --- | --- | --- | --- |
| Backend A - Platform auth and accounts | `backend-a` | 6 | 17 |
| Backend B - Catalog offers and media | `backend-b` | 4 | 12 |
| Backend C - Orders payments (mock) and dashboard | `backend-c` | 6 | 24 |
| AI - Prediction model and serving | `ai` | 4 | 18 |
| Platform testing and database | `platform` | 7 | 32 |
| Frontend - Business app | `frontend-business` | 6 | 22 |
| Frontend - Customer app | `frontend-client` | 8 | 41 |

Priority is `Highest` on delivery-critical tasks, `High`/`Medium` on hardening, `Low` on post-MVP work. Labels are `mvp`, `hardening` and `post-mvp`. Payment is mock-only by design; no real gateway is in scope. Assignee is intentionally empty so the team can assign during grooming.

## Import steps (Jira Cloud, company-managed project)

1. Check the project has the `Task` and `Epic` issue types plus the `Story Points` field. Add the `Component` values from the table above first.
2. **Settings → System → Import and export → External system import → CSV**.
3. Upload `remaining-work.csv`, delimiter `,`, encoding `UTF-8`.
4. Map the columns:

| CSV column | Jira field |
| --- | --- |
| Summary | Summary |
| Description | Description |
| Issue Type | Issue type |
| Priority | Priority |
| Labels | Labels |
| Story Points | Story Points |
| Epic Name | Epic Name (epics only) |
| Epic Link | Epic Link (tasks only) |
| Component | Components |
| Assignee | Assignee (leave empty) |

5. Import epics and tasks in the same run: Jira links tasks to epics through `Epic Link` matching `Epic Name`.

Team-managed projects use **Parent** instead of `Epic Link`; map `Epic Link` to Parent in that case and drop `Epic Name`.

## After import

- Groom the `post-mvp` tasks separately; they are not part of MVP delivery.
- `FE-B5` is a spike and may produce new tasks once the payout, AI preference and notification contracts are agreed.
- `BE-C1` keeps the existing stub as the deliverable; ticket it as done only after the mock contract is documented.
