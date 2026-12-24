# Release checklist (WAS-13, WAS-122)

- [ ] Backend / verify, AI inference / verify and relevant Flutter checks passed.
- [ ] Platform reviewed every new consecutive migration; no applied migration was edited.
- [ ] API contract and Postman smoke passed; frontend owner reviewed wire compatibility.
- [ ] Critical and high security findings triaged and resolved before production release.
- [ ] Release image SHA tags and exact model version recorded.
- [ ] Backup verified and scratch restore/forward-fix drill performed.
- [ ] Deployment smoke for auth, discovery, order, cancel/refund, pickup and prediction passed.
- [ ] Production profile excludes demo data; monitoring and on-call receiver verified.
- [ ] Changelog, migration numbers, API version and known frontend updates published.
- [ ] Prior compatible application/model images retained and rollback rehearsed.

The current base path is /api/v1. Additive fields may be introduced in v1;
breaking changes require a versioned v2 route and migration plan for callers.
Keep Flyway forward-only, use expand/contract for destructive changes, and
publish release notes containing all migration versions included. Release tags
follow semantic versioning according to team convention. See
[database operations](operations.md) for rollback/forward-fix instructions.

## CI governance

Required checks and required Platform review of migration changes are configured by the repository administrator. CI must
not silently skip integration or architecture checks. A flaky test should
be reproduced and fixed; temporary quarantine requires a Jira issue, owner,
reason, expiry date and explicit reviewer approval. Keep the quarantined
test running in a separate visible job until it is repaired. Never suppress
a failing business/security check to get a green release. JaCoCo reports
are published from verification, and coverage regressions are reviewed
alongside the changed behavior.

Trivy CRITICAL findings fail CI. Review HIGH findings for release and fix them
or document a time-limited, owner-approved exception identifying the specific
CVE, image/dependency, compensating control and expiry. Never blanket-ignore
unfixed vulnerabilities. Keep the database updated and rerun scans on the exact
release image. Artifacts have bounded retention. The first release is still
pending team approval; this checklist is the release template.
