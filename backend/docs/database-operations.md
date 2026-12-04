# Database operations

Run a nightly managed snapshot or encrypted custom-format logical backup. Set the retention with the team based on recovery requirements. A starting policy is 14 daily copies and four weekly copies in access-controlled off-host storage. Monitor backup age and failures. Capture global roles separately if your recovery plan restores to a fresh cluster. Record the database version, extension versions, image digest, and last applied Flyway migration with each recovery point.

## Restore drill

On an isolated PostGIS 16 instance, create the approved database roles before restoring. Use a disposable database name and verify the host and database with psql before writing to it.

```sh
pg_dump --format=custom --file=wasteless.dump "$BACKUP_SOURCE"
createdb --maintenance-db="$SCRATCH_ADMIN" wasteless_restore
time pg_restore --exit-on-error --single-transaction --dbname="$SCRATCH_DATABASE" wasteless.dump
psql "$SCRATCH_DATABASE" -c 'SELECT version, success FROM flyway_schema_history ORDER BY installed_rank'
```

Record dump size, wall-clock restore time, backup timestamp, row counts for users/orders/payments, Flyway status and the application readiness result. Use the same version of PostGIS and the matching application image to verify the restore. Keep these records with the release checklist. Use encrypted scratch storage and dispose of the copy under the team's data handling policy.

## Failed migration

The platform owner approves migration changes. Rehearse on restored scratch data before production. Stop the release on failure, preserve logs and inspect Flyway history and schema state. PostgreSQL rolls back most transactional DDL on failure. For operations outside the transaction inspect remaining objects before retrying. Keep applied migrations immutable. Rehearse a failing statement and verify that the previous app remains ready, then rehearse the corrected forward path. Use Flyway repair only after review and remediation of the actual database state. Restore a backup only by the approved recovery procedure, accounting for writes after the backup.

## Connection pool and slow queries

Set Hikari maximum pool size per replica so the sum of pool maxima remains below PostgreSQL's available connections, reserving slots for maintenance, tasks and incident response. Start with a conservative pool and compare wait time, active connections and database CPU under load. Keep local/test pools small and size production from measured concurrency across all replicas.

Enable pg_stat_statements through database configuration and use an approved monitoring role. Sort normalized statements by total execution time and inspect counts and mean execution time. Obtain representative EXPLAIN plans on scratch data. Keep parameter values and sensitive query output out of shared tickets.
