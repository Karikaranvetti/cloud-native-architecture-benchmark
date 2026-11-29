# Runbook — re-running the serverless benchmark (Mac)

Purpose: replace the January 2026 serverless results, which were throttled by an AWS limit of
10 concurrent Lambda executions. Everything else (code, k6 version, scenarios, region, client location)
stays the same as January so the result is comparable with the other three architectures.

Tested end-to-end on 29 Nov 2026 (deploy → 10-VU baseline → destroy): works.
Total time: ~15 min setup + **~4.5 h unattended** benchmark + ~15 min wrap-up. Cost: ~$20–30, paid from AWS credits.

---

## 0. Before you start (checklist)
- [ ] **Quota approved.** Lambda "Concurrent executions" in **US East (N. Virginia)** shows **1,000** (applied value), not 10.
      Console: Service Quotas → AWS Lambda → Concurrent executions. Or step 2 below prints it.
      ⚠️ If it is still 10 (or below ~600), STOP — the run will be throttled again.
- [ ] **Same place as January:** your laptop, at home, on your home network (all four architectures were measured from there).
- [ ] Laptop **plugged in**, other heavy apps closed (Word, Spotify, big downloads). No VPN.
- [ ] A free ~4.5 h window. The laptop must stay awake and online the whole time (lid open).
- [ ] Optional but recommended: a **$10 budget alert** (Billing → Budgets) so you see costs.

## 1. Log in to AWS (≈1 min)
⚠️ (learned 29 Nov 2026) `aws login` gives 15-minute keys that renew automatically **only while the browser's
"Switch role" session is alive (1 hour)**. Before any long AWS step, do a **fresh Switch role** first, then `aws login`.
If a job stops with `ExpiredTokenException`, switch role again, log in, and resume.
1. Browser: AWS console → **Switch role → AdminRole**.
2. Terminal:
   ```bash
   aws login --profile saa-study --region ap-south-1
   ```
The login lasts about 1 hour. That's fine: only deploy (step 3) and wrap-up (steps 6–8) need it;
the 4.5 h load test does not use AWS credentials.

## 2. Set up the terminal (copy-paste as one block)
```bash
cd ~/Desktop/Study/MSC/6th_semi/cloud-benchmark
export AWS_PROFILE=saa-study AWS_REGION=us-east-1
export PATH="$HOME/.local/k6-047:$HOME/.local/bin:$PATH"   # k6 v0.47.0 + SAM first
export RESULTS_DIR="$PWD/results-rerun"                     # NEVER the January results/ folder
# (run-full-benchmark.sh — the script January used — has REPETITIONS=3 built in)

aws sts get-caller-identity --query Arn --output text       # expect ...<ACCOUNT_ID>:assumed-role/AdminRole/...
k6 version                                                  # expect k6 v0.47.0
aws lambda get-account-settings --query AccountLimit.ConcurrentExecutions   # expect 1000
```
If any of the three checks is wrong, stop and fix it first.

## 3. Deploy (≈5–10 min)
```bash
bash scripts/aws/4-serverless/deploy.sh
```
At the end it prints `API URL: https://xxxx.execute-api.us-east-1.amazonaws.com/prod` and three `[OK]` lines.
Save the URL:
```bash
export API_URL="https://xxxx.execute-api.us-east-1.amazonaws.com/prod"   # paste yours
```
Quick check (should print HTTP 201 — uses the same product ID as the k6 test):
```bash
curl -s -o /dev/null -w "%{http_code}\n" -X POST -H 'Content-Type: application/json' \
  -d '{"productId":"prod_001","quantity":1}' "$API_URL/cart/check-user/items"
```
If it prints 404, the products were not seeded with the `prod_001…` IDs — stop and tell Claude.

## 4. Run the benchmark (~4.5 h, unattended)
Use **`run-full-benchmark.sh`** — the exact script used for all four architectures in January
(2-min warm-up, 7 scenarios incl. the 15-min stress test, 3 repetitions, `FINAL-SUMMARY.json`).
Do NOT use `run-benchmark.sh`: it has a 20-min stress test and different product IDs.
```bash
caffeinate -i bash scripts/aws/run-full-benchmark.sh serverless "$API_URL"
```
It writes its own log to `results-rerun/serverless/benchmark.log`.
- `caffeinate -i` stops the Mac sleeping while it runs. Keep the lid open.
- It runs 7 scenarios × 3 repetitions with warm-ups and 1-minute cooldowns.
- Don't close the Terminal window. You can use the laptop lightly (browsing is fine; no big downloads/updates).

**Throttling spot-check** (optional, in a second Terminal tab, ~1 h into the run, after `aws login` again):
```bash
export AWS_PROFILE=saa-study
aws cloudwatch get-metric-statistics --region us-east-1 --namespace AWS/Lambda --metric-name Throttles \
  --start-time $(date -u -v-1H +%Y-%m-%dT%H:%M:%SZ) --end-time $(date -u +%Y-%m-%dT%H:%M:%SZ) \
  --period 3600 --statistics Sum --query 'Datapoints[0].Sum'
```
`None` or `0.0` = good. A large number = the limit is still too low → stop (Ctrl+C), go to step 8, and tell Claude.

## 5. When it finishes
The console shows a summary and `results-rerun/serverless/` contains `baseline/ ramp-up/ … write-heavy/`
with `run-1/2/3-summary.json` each, plus `FINAL-SUMMARY.json`, `benchmark-start-time.txt` and `benchmark-end-time.txt`.

## 6. Log in again, collect CloudWatch metrics (≈5 min)
```bash
# browser: Switch role → AdminRole, then:
aws login --profile saa-study --region ap-south-1
cd ~/Desktop/Study/MSC/6th_semi/cloud-benchmark
export AWS_PROFILE=saa-study AWS_REGION=us-east-1 RESULTS_DIR="$PWD/results-rerun"
bash scripts/aws/common/collect-metrics.sh serverless \
  "$(cat results-rerun/serverless/benchmark-start-time.txt)" "$(cat results-rerun/serverless/benchmark-end-time.txt)"
```
This saves Lambda invocations, errors, **throttles**, duration and cold-start data into `results-rerun/serverless/`.

## 7. Optional: cold-start test (≈15–20 min)
January also ran a dedicated cold-start test (thesis §5.4). To repeat it:
```bash
bash scripts/aws/4-serverless/cold-start-test.sh
```

## 8. Destroy everything (≈3 min) — do not skip
⚠️ **Log in fresh first** (`aws login …`, step 6). If the login has expired, `destroy.sh` wrongly prints
"Stack not found … [OK]" while the stack is still running (this happened on 29 Nov 2026).
**Trust only the independent check below** — all four lines must print nothing, with no `ExpiredToken` errors.
```bash
bash scripts/aws/4-serverless/destroy.sh
# independent check — all four should print nothing:
aws lambda list-functions --region us-east-1 --query 'Functions[].FunctionName' --output text
aws dynamodb list-tables --region us-east-1 --output text
aws apigateway get-rest-apis --region us-east-1 --query 'items[].name' --output text
aws cloudformation list-stacks --region us-east-1 --stack-status-filter CREATE_COMPLETE UPDATE_COMPLETE --query 'StackSummaries[?StackName==`cloud-benchmark-serverless`].StackName' --output text
```
Final tidy-up (only after you're sure you won't redeploy): delete SAM's artifact bucket/stack
`aws-sam-cli-managed-default` (S3 → empty the `aws-sam-cli-managed-default-samclisourcebucket-…` bucket →
CloudFormation → delete stack `aws-sam-cli-managed-default`). It costs ~$0 while it exists.

## 9. Hand over to Claude
Tell Claude: "serverless re-run finished, results in `cloud-benchmark/results-rerun/serverless/`".
Claude will check the data (checks passed, throttles ≈ 0), compare with January, regenerate the
Chapter 5 tables/figures and update Chapters 5–7 and the changelog. Nothing in `results/` (January) is changed.

---

## Troubleshooting
| Problem | Fix |
|---|---|
| `Your session has expired` | Switch role → AdminRole in the browser, `aws login --profile saa-study --region ap-south-1`, re-export the variables in step 2, repeat the step. Deploy can simply be re-run. |
| `The config profile (default) could not be found` | You forgot `export AWS_PROFILE=saa-study`. |
| `k6 version` shows 2.x | PATH not set — re-run the `export PATH=...` line in step 2. |
| Laptop went to sleep / network dropped mid-run | Stop (Ctrl+C). Results of completed scenarios are kept. Tell Claude which scenario was running; don't improvise a partial re-run — Claude will check which runs are complete and valid. |
| Many failed checks / big Throttles number | Quota not effective. Stop, destroy (step 8), check the quota page, tell Claude. |
| Anything else | Stop, **destroy (step 8)** so nothing keeps billing, then ask Claude. |

## What was changed in the scripts (Nov 2026)
- `scripts/aws/4-serverless/deploy.sh`: seeds the **same 10 products as the monolithic store** (`prod_001`…`prod_010`).
  January seeded `prod-1`…`prod-10`, so every product lookup/add-to-cart in the January serverless run returned 404
  and serverless ran a lighter workload than the other three architectures.
- `scripts/aws/common/variables.sh`: `RESULTS_DIR` can be overridden (protects the January `results/` folder).
- `scripts/aws/run-benchmark.sh` line 316: bash 3.2-compatible last-element syntax.
- `scripts/aws/common/collect-metrics.sh`: `to_epoch` helper replaces GNU-only `date -d`.
