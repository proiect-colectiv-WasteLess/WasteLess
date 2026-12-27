# Release checklist (WAS-13, WAS-122)

## Release checklist

Copy this checklist to the release record and attach the commit, CI runs and
smoke results. Use the [first release record](releases/v0.1.0.md) as the example.

- [ ] Backend verification, AI inference verification and relevant Flutter checks passed for the chosen artifacts.
- [ ] Platform reviewed the new consecutive migrations and confirmed they preserve applied migrations and rollback compatibility.
- [ ] API contract tests, the [Postman smoke collection](wasteless.postman_collection.json) and the [Flutter acceptance checks](frontend-integration.md#manual-acceptance) passed.
- [ ] The runtime images passed the security scan and Platform resolved or triaged high findings according to the policy below.
- [ ] Backend and prediction image SHA tags, the promoted model version and the previous compatible versions are recorded.
- [ ] Platform verified a backup and rehearsed restoring it to an isolated database.
- [ ] The candidate passed the deployment smoke for auth, discovery, order placement, cancellation and refund, pickup and prediction. Use disposable accounts and offers for write operations.
- [ ] A clean database started with the `prod` profile has only versioned migrations and zero demo rows. Verify monitoring and receipt by the on-call owner.
- [ ] Platform rehearsed the application rollback and recorded readiness, API smoke and Flyway checks after the image switch.
- [ ] The release record contains the changelog, API version, all bundled migration versions and the frontend actions. Include it with the GitHub release.

Run the Postman collection against a separate, seeded development database.
Set the environment's `baseUrl` and `password` using the local development
account configuration. Run the clean-production seed check separately.

## Tags, API and migrations

Use annotated SemVer tags on the verified release commit, starting with
`v0.1.0` for the first project release. Record the commit and the immutable
source SHA of each image. An existing image can be reused when its build
inputs match the release commit and its verification still applies. Track the
Flutter app version separately in `frontend/pubspec.yaml`.

The current API base path is `/api/v1`. Existing clients must keep working
through v1. Add optional fields or resources there while preserving existing
request and response semantics. Put breaking changes under `/api/v2` and keep
v1 available during the client migration. Record the API base path and any
Flutter configuration, workflow or data changes in the release notes.

Platform authors and reviews Flyway migrations. Add the next consecutive
`V<n>__description.sql` without modifying applied files. Use expand/contract
across releases for destructive changes. Deploy a correction as a new
migration when a committed migration needs a fix. List every bundled Flyway
version and identify the new versions relative to the prior release. Use only
`classpath:db/migration` in prod and provision any smoke fixtures separately.

## Application rollback

Keep the previous backend image, prediction image and pinned model version in
the release record. Confirm the previous application supports the **current
database schema** before switching. Recreate only the application services
with the previous image and model settings. Keep the database and volumes in
place. For the reference deployment, the prior release environment file
supplies the previous image and model references and the deployment's
approved runtime configuration.

```sh
docker compose --project-name "$COMPOSE_PROJECT_NAME" \
  --env-file "$PREVIOUS_RELEASE_ENV" -f deploy/compose.production.example.yml \
  up -d --no-deps --wait --wait-timeout 120 backend prediction
```

Verify backend readiness, the pinned prediction version, a v1 read and an
authenticated smoke request. Compare the Flyway version and checksum inventory
and check that existing data is still available. If the previous application
cannot work with the current schema, use the [database forward-fix or recovery
procedure](operations.md#migration-and-database-health). Rehearse this with
isolated data before the release.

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
release image. Artifacts have bounded retention.
