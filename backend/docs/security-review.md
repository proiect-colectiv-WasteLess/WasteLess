# Security review (WAS-71)

Review scope follows the OWASP ASVS categories for authentication, access
control, validation, logging and data protection.

| Control | Repository evidence | Remaining verification |
| --- | --- | --- |
| JWT tampering, expiry, refresh replay | AccountIT and AuthPolicyTest | Run full verification on release SHA |
| IDOR business/customer endpoints | AuthenticatedCatalogIT, AuthenticatedOrdersIT, PredictionEndpointsIT | External staging smoke |
| CORS, rate limits, validation | SecurityConfiguration, AuthRateFilter, CatalogHttpTest | Verify exact deployment origins and real proxy IP handling |
| SQL injection | Named parameters in discovery/JDBC, repository queries | Adversarial staging input smoke |
| Financial data | Payment model stores provider references and amounts, request only paymentMethod | Real payment provider integration remains unavailable |
| Personal data | Existing soft deletion, location consent and token revocation | WAS-65 retention/anonymization implementation requires approval |
| Secrets/logs | Environment inputs, response redaction, no body logging | Secret scan and deployment log sampling |
| Dependency/image vulnerabilities | Trivy CI scans release image | Review current release report; resolve all high/critical findings |

The backend does not implement a real payment provider; the deterministic mock
must not be treated as production payment processing. The read-only ML role
exposes only curated analytics views and must be granted to a separate login by
Platform. Do not copy DB credentials or raw logs into issue reports.
CI scans only tracked source for secrets and does not upload raw secret matches. See [release checklist](release.md) and [operations](operations.md).
