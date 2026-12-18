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

## Import steps (Jira Cloud)

1. Check the project has the `Task` and `Epic` work types plus the `Story Points` field. Add the `Component` values from the table above first.
2. **Settings → System → Import and export → External system import → CSV**.
3. Upload `remaining-work.csv`, delimiter `,`, encoding `UTF-8`.
4. Map the columns:

| CSV column | Jira field |
| --- | --- |
| Summary | Summary |
| Description | Description |
| Issue Type | Work type |
| Priority | Priority |
| Labels | Labels |
| Story Points | Story Points |
| Epic Name | Epic name (only on instances that still have the legacy field) |
| Epic Link | Parent (current Jira) or Epic Link (legacy) |
| Component | Components |
| Assignee | Assignee (leave empty) |

5. Keep the epics above their tasks in the file. On current Jira, `Parent` is the field that places a task under an epic; `Epic Link`/`Epic Name` are deprecated and only exist on instances that have not finished the migration.

Because `Parent` expects the epic key (or issue ID), the reliable pattern is a two-pass import on current Jira: import the seven epics first, then re-import the tasks with a `Parent` column holding the new epic keys. The single-file import works because Jira resolves the legacy `Epic Link` by name, which is exactly where the warnings below come from.

## Troubleshooting: unlinked tasks

If the import reports `Cannot add value ... to CustomField Epic Link`, nothing was lost — all 48 items exist, only the epic membership is missing. In the reference import 11 tasks were unlinked even though `AI-1` and `AI-2` had identical values, so this is Jira's name lookup, not the CSV.

**Use the Parent field, not Epic Link.** Epic Link is deprecated in Jira Cloud and is replaced by Parent in both project types. Bulk edit will never show "Epic Link" on a current team-managed project.

### Bulk edit

1. Open the project and go to its **Issues** or **Backlog** view. Start bulk change from inside the project; global search can hide the Parent field on team-managed projects.
2. Filter to base-level items with no parent yet, for example `project = <KEY> AND parent is empty AND summary ~ "BE-B"`.
3. Select the items, then **Bulk change → Edit work items**.
4. Look for **Change parent** / **Parent**. If it is not listed, expand the **unavailable options** section at the bottom of the dialog — Parent is parked there when the selection mixes hierarchy levels or includes items that already have a parent.
5. Pick the epic and confirm.

Repeat for the groups below.

### Backlog drag and drop

Open the **Backlog**, show the **Epics** panel, select the tasks, and drag them onto the target epic. This works in both project types and needs no CSV.

### One-by-one

Open a task and use **Add parent** (or the parent breadcrumb under the title) to pick the epic.

### "Add linked work item" is not parent

That action creates a generic link such as *relates to* or *blocks*. The task will not appear inside the epic, so do not use it for this repair.

### CSV update

- **Team-managed projects:** setting Parent through CSV import is not supported (JRACLOUD-93760), and updating an issue through import can wipe an existing parent (JRACLOUD-81919). Do not re-import to fix links here — use bulk edit or drag and drop.
- **Company-managed projects:** import a CSV with `Issue Type`, `Issue Key`, `Summary`, `Parent`, parents listed first, `Parent` holding the epic key, and **Update existing issues** matched on **Issue Key**.
- `epic-link-fix.csv` in this folder is the legacy counterpart: 11 rows with `Summary` + `Epic Link`, matching the failed items below. It only helps on instances that still expose Epic Link.

### Automation alternative

If the UI is locked down, an Automation rule can set Parent for the 11 tasks from a JQL/label trigger, then remove the label.

## Unlinked items in the reference import

| Epic | Tasks |
| --- | --- |
| Backend B - Catalog offers and media | BE-B1, BE-B2, BE-B3, BE-B4 |
| Backend C - Orders payments (mock) and dashboard | BE-C1, BE-C2, BE-C3, BE-C4, BE-C5, BE-C6 |
| AI - Prediction model and serving | AI-1 |

## After import

- Groom the `post-mvp` tasks separately; they are not part of MVP delivery.
- `FE-B5` is a spike and may produce new tasks once the payout, AI preference and notification contracts are agreed.
- `BE-C1` keeps the existing stub as the deliverable; ticket it as done only after the mock contract is documented.
