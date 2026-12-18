# Inference load smoke

50 requests/s for 60 s, 50 offers per request.

Verified on 2026-12-18 using the Linux Docker image on Windows 11,
model 0.1.0, four independent CPU workers, one scoring thread per worker
and INFO-level structured batch logging. k6 1.6.1 ran on the Windows host
against the container. All configured k6 thresholds passed. The one rejected
request is reflected in the reported response checks.

| p50 | p95 | p99 |
| --- | --- | --- |
| 28.29 ms | 74.26 ms | 138.38 ms |

Response checks passed: 3000. Failed: 1.
