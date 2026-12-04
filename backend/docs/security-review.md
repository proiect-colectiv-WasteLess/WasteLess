# Security release evidence

Use this review with the release checklist on the integrated test deployment.

| Area | Foundation evidence | Release evidence still required |
| --- | --- | --- |
| Authentication | Protected routes have a 401 boundary. | Auth owner verifies token expiry, signature enforcement, rotation and rate limits. |
| Authorization | Common ownership guard and role contract. | Catalog and orders owners verify two unrelated client and business accounts cannot read or modify each other's resources. |
| Input and errors | Stable ProblemDetail codes, bounded request ID and no stack trace in prod. | Feature owners verify representative malformed inputs using the public API and confirm logs omit sensitive values. |
| CORS | Origin allowlist from deployment configuration. | Platform checks the deployed web origins and denied cross-origin requests. |
| Payment data | Orders and payments migrations store currency, amounts, method and provider references. | Payments owner reviews provider integration, payload and application logs for card-data handling. |
| Health and documentation | Public health/info, Swagger disabled by the production configuration. | Platform checks this against the exact release image. |
| Dependencies and image | Backend CI uses Trivy to gate high and critical runtime findings and scan for secrets. | Attach the scan of the actual release digest to the release. |

A successful scan is one release input. The integrated API review and owner
sign-offs remain outstanding. Record findings with severity, affected
component, owner and the issue that tracks remediation.
