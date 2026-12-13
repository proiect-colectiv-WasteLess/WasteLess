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

## Troubleshooting: unlinked tasks

Jira Cloud resolves `Epic Link` by epic name, and its lookup can silently miss epics created in the same import. It is not a CSV problem: in the reference import the same value linked `AI-2` but not `AI-1`, and 11 tasks ended up unlinked while all 48 items were created.

If the import reports warnings like `Cannot add value ... to CustomField Epic Link`, use one of these repairs:

- **Bulk edit (no re-import):** filter the affected tasks in Jira (for example `summary ~ "BE-B"`), select them, **Bulk change → Edit issues → Epic Link**, and pick the epic.
- **CSV update:** import `epic-link-fix.csv` with **Update existing issues** matched on **Summary** and map `Epic Link` as above. It contains exactly the 11 rows (`BE-B1`–`BE-B4`, `BE-C1`–`BE-C6`, `AI-1`).
- **If names still fail:** replace each `Epic Link` value with the epic **key** (`PROJ-123`) from the imported epic. Keys are unambiguous and the reliable fallback.

To avoid the issue on a fresh import of a large file, import the epics first, then import the tasks in a second pass with epic keys in `Epic Link`.

## After import

- Groom the `post-mvp` tasks separately; they are not part of MVP delivery.
- `FE-B5` is a spike and may produce new tasks once the payout, AI preference and notification contracts are agreed.
- `BE-C1` keeps the existing stub as the deliverable; ticket it as done only after the mock contract is documented.
