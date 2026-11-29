# ⚠️ This serverless run (January 14, 2026) is INVALID — kept for transparency

Do not use these results. Valid serverless results are in [`results-rerun/serverless/`](../../results-rerun/serverless/)
(re-run on November 29, 2026).

Why this run is invalid (found by auditing the raw k6 data and CloudWatch, November 2026):

| Problem | Evidence |
|---|---|
| AWS account limit of **10 concurrent Lambda executions** | CloudWatch: 3,939,164 throttles vs 911,480 executed invocations; 84.5% of API Gateway requests returned 5xx; ~91% of k6 checks failed in the stress scenario |
| **Product-ID mismatch** in the seed data | `deploy.sh` seeded `prod-1`…`prod-10`; the k6 script requested `prod_001`…`prod_005` → product lookups and add-to-cart returned 404, orders hit empty carts (400) |
| Cold-start test measurement bug | the init duration was read from the oldest log line, so the same three values were repeated for every sample and memory size |

The throughput (544 rps) and P95 (717 ms) in `FINAL-SUMMARY.json` mostly measure fast error responses and are not comparable
with the other architectures.
