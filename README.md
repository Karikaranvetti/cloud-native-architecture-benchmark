# Performance Analysis of Cloud-Native Architectures

This repository contains the complete experimental setup, source code, and benchmark results for the MSc thesis:

**"Toward an Evidence-Based Framework for Cloud-Native Architecture Selection: A Performance Benchmarking Study"**
(working title until March 2026: "Performance Analysis of Monolithic, Microservices, Service Mesh, and Serverless Architectures in Cloud-Native Deployments")

| | |
|---|---|
| **Author** | Karikaran Vettivel |
| **Registration** | 248234A |
| **University** | University of Moratuwa, Sri Lanka |
| **Department** | Computer Science and Engineering |
| **Year** | 2026 |

---

## Research Summary

This research conducts a systematic performance evaluation of four cloud-native architectural patterns deployed on Amazon Web Services. A total of **84 benchmark executions** were performed (4 architectures × 7 scenarios × 3 repetitions). Monolithic and service mesh were measured in January 2026. **Serverless was repeated on November 29, 2026** (see [Serverless re-run](#serverless-re-run-november-2026)) and **microservices on December 15-16, 2026** (see [Microservices re-run](#microservices-re-run-december-2026)).

### Key Results (Stress Test - load rising from 100 to 500 virtual users)

| Architecture | P50 Latency | P95 Latency | Throughput | Errors | RAM | Efficiency (RPS/GB) |
|--------------|-------------|-------------|------------|--------|-----|---------------------|
| Monolithic | 287 ms | 797 ms | 540 rps | 0% | 1 GB | 540 |
| Microservices (re-run) | **278 ms** | **386 ms** | **616 rps** | 0% | 1 GB | **616** |
| Serverless (re-run) | 353 ms | 613 ms | 512 rps | 0% | ≈10.75 GB avg. allocated | 48 |
| Service Mesh | 319 ms | 428 ms | 571 rps | 0% | 8 GB | 71 |

### Key Findings

1. **Microservices had the best stress results** - 616 rps and P95 386 ms on 1 GB of RAM, but with about four times the CPU of the monolith. Up to 100 users the two had similar throughput
2. **Monolithic was the simplest deployment and used the least CPU** - 540 rps, but the highest P95 under stress (797 ms)
3. **Service Mesh showed no performance benefit in this setup** - 571 rps and P95 428 ms with 8 GB of RAM. The overhead of Istio alone was not isolated
4. **Serverless scaled automatically but had the highest median latency** - 512 rps, no throttling once the concurrency limit was adequate; lowest estimated cost below about 97,000 requests per day
5. **Cold starts were rare but slow** - at most about 3% of baseline requests; init about 650 ms at every memory size; 512 MB cut the cold-request time by about 30%
6. **A default limit can hide the real capacity** - one Linux connection-tracking limit held microservices at 66 rps; after raising only this limit the same deployment reached 616 rps

> These findings replace earlier versions of this page. The January 2026 microservices result (66 rps, P95 32.5 s) was caused by a default
> operating system limit, not by cascading calls, and the January serverless run was invalid. Architectures were measured on different days,
> so small latency differences (about 25 ms or less) are not meaningful.

---

## Repository Structure

```
cloud-native-architecture-benchmark/
│
├── src/                          # Application Source Code
│   ├── monolithic/               # Single Express.js application
│   │   ├── src/server.js
│   │   ├── Dockerfile
│   │   └── package.json
│   │
│   ├── microservices/            # 3 Independent services
│   │   ├── catalog-service/
│   │   ├── cart-service/
│   │   ├── order-service/
│   │   ├── docker-compose.yml
│   │   └── k8s/                  # Kubernetes manifests
│   │
│   ├── serverless/               # AWS Lambda functions
│   │   ├── catalog/
│   │   ├── cart/
│   │   ├── orders/
│   │   └── template.yaml         # AWS SAM template
│   │
│   └── service-mesh/             # Istio configuration
│       └── istio/            # Early draft, NOT used in the benchmark (see its README)
│           ├── gateway.yaml
│           ├── virtual-services.yaml
│           ├── destination-rules.yaml
│           └── peer-authentication.yaml
│
├── results/                      # Benchmark Results (JSON)
│   ├── monolithic/
│   │   ├── FINAL-SUMMARY.json
│   │   ├── cloudwatch-cpu.json
│   │   └── <scenario>/run-*-summary.json
│   ├── microservices/
│   ├── serverless/
│   └── service-mesh/
│
├── results-rerun/                # Valid serverless (Nov 2026) and microservices (Dec 2026) results
│
├── benchmark-scripts/            # k6 Load Test Scripts
│   ├── baseline.js               # 10 VUs, 5 minutes
│   ├── ramp-up.js                # 10→100 VUs, 10 minutes
│   ├── steady-high.js            # 100 VUs, 10 minutes
│   ├── spike.js                  # 50→200→50 VUs, 13 minutes
│   ├── stress.js                 # 100→500 VUs, 30 minutes
│   └── run-full-benchmark.sh     # Orchestration script
│
├── infrastructure/               # Terraform Configurations
│   ├── monolithic/main.tf        # EC2 t3.micro
│   ├── microservices/main.tf     # EC2 + Docker Compose (January, default limit)
│   ├── microservices-rerun-2026-12/main.tf  # December re-run (raised limit)
│   ├── serverless/               # SAM deployment, IAM policy
│   └── service-mesh/             # main.tf (EKS); k8s/ = Kubernetes and Istio files used in the benchmark
│
└── docs/                         # Documentation
    └── ARCHITECTURE-DECISIONS.md
```

---

## Benchmark Application

A simplified e-commerce API implementing three domains:

| Service | Endpoints | Description |
|---------|-----------|-------------|
| **Catalog** | `GET /products`, `GET /products/:id` | Product listing and details |
| **Cart** | `GET /cart/:userId`, `POST /cart` | Shopping cart operations |
| **Orders** | `POST /orders`, `GET /orders/:userId` | Order creation and history |

All architectures implement identical business logic and API endpoints for fair comparison.

---

## Infrastructure Specifications

| Architecture | AWS Service | Instance Type | RAM | Additional |
|--------------|-------------|---------------|-----|------------|
| Monolithic | EC2 | t3.micro | 1 GB | Docker container |
| Microservices | EC2 | t3.micro | 1 GB | Docker Compose + Nginx |
| Service Mesh | EKS | t3.medium × 2 | 8 GB | Kubernetes 1.30, Istio 1.20.0 |
| Serverless | Lambda | N/A | 256 MB/fn | API Gateway, DynamoDB |

---

## Benchmark Scenarios

| Scenario | Duration | Virtual Users | Purpose |
|----------|----------|---------------|---------|
| baseline | 5 min | 10 constant | Establish baseline metrics |
| ramp-up | 10 min | 10 → 100 | Evaluate scaling behavior |
| steady-high | 10 min | 100 constant | Sustained high load |
| spike | 13 min | 50 → 200 → 50 | Sudden traffic burst |
| **stress** | 30 min | 100 → 500 | **Identify breaking points** |
| read-heavy | 5 min | 100 (95% reads) | Read-dominated workload |
| write-heavy | 5 min | 100 (70% writes) | Write-dominated workload |

*(Durations and read/write ratios corrected in November 2026 to match `benchmark-scripts/run-full-benchmark.sh`; k6 stage durations are cumulative per stage, so spike = 1+3+4+5 min and stress = 5+5+5+15 min. Default request mix: 70% reads.)*

---

## Results Data

All results are stored as JSON files for reproducibility:

- `results/<arch>/FINAL-SUMMARY.json` - Aggregated metrics across all scenarios
- `results/<arch>/cloudwatch-summary.json` - AWS CloudWatch metrics
- `results/<arch>/<scenario>/run-*-summary.json` - Individual run data
- `results/serverless/` - **January 2026 serverless run, INVALID** (kept for transparency; see `results/serverless/INVALID-RUN-README.md`)
- `results-rerun/serverless/` - **valid serverless results** (re-run, November 29, 2026), incl. `cold-start/` and CloudWatch metrics
- `results/microservices/` - January 2026 microservices run with the **default connection-tracking limit** (see `results/microservices/DEFAULT-LIMIT-README.md`)
- `results-rerun/microservices/` - **main microservices results** (re-run, December 15-16, 2026)
- `results-rerun/diagnostics/conntrack-2026-12/` - the test that found the cause
- `results-rerun/analysis/` - values computed from the raw k6 logs (latency distributions, P99, all serverless table values)
- Raw per-request k6 logs (`run-*.json`, ~5 GB each, 64 GB in total) are not stored in this repository

## Serverless re-run (November 2026)

The first serverless benchmark (January 14, 2026) turned out to be invalid when the raw data was audited:

1. **Account concurrency limit of 10.** The AWS account allowed only 10 concurrent Lambda executions. CloudWatch recorded
   3.94 million throttled invocations and 84.5% of API Gateway requests returned 5xx; ~91% of k6 checks failed under stress.
2. **Product-ID mismatch.** `deploy.sh` seeded `prod-1`…`prod-10`, but the k6 script requests `prod_001`…`prod_005`
   (the IDs used by the other three architectures). Product lookups and add-to-cart returned 404, so serverless ran a lighter workload.

Fixes: the Lambda concurrency limit was raised to 1,000, `infrastructure/serverless/deploy.sh` now seeds the same 10 products
as the monolithic store, and `cold-start-test.sh` was fixed (it re-read a stale log line, did not force cold starts on repeated
samples, and used Linux-only `grep -P`). The complete benchmark was repeated on November 29, 2026 with the same k6 script and
version (0.47.0), client machine, network, region and function configuration. Result: 21/21 runs with 0.00% failed checks,
0 Lambda throttles, 1 API Gateway 5xx in 3.99 million requests, peak concurrency 224. Step-by-step: `results-rerun/RERUN-SERVERLESS-runbook.md`.

Other script fixes (Nov 2026): `common/collect-metrics.sh` and `common/variables.sh` honour `RESULTS_DIR` (and refuse to overwrite
the original results), `collect-metrics.sh` uses a portable date conversion (macOS + Linux). AWS account IDs in the re-run files are redacted.

## Microservices re-run (December 2026)

In January, microservices stayed at about 65-71 rps in every high-load scenario. A diagnostic test showed the cause in the kernel log:
the Linux connection-tracking table was full (7,680 entries, the default on t3.micro) and new connections were dropped. nginx opened a new
connection for each request, and closed connections stayed in the table for 120 seconds, which allows about 64 new connections per second.

| 100 virtual users | Default limit | Raised limit |
|---|---|---|
| Throughput | 71 rps | 212 rps |
| Failed checks | 0.86% | 0% |

The complete benchmark was then repeated with the limit set to 262,144 as the only intended change: 21/21 runs, 0 failed checks,
616 rps under stress. The other architectures were not tested for similar limits.

### Sample Result Structure

```json
{
  "architecture": "monolithic",
  "scenarios": {
    "stress": {
      "p50_latency_ms": 286.73,
      "p95_latency_ms": 796.71,
      "throughput_rps": 539.73,
      "error_rate_percent": 0
    }
  }
}
```

---

## Technology Stack

| Component | Technology | Version |
|-----------|------------|---------|
| Runtime | Node.js | 20.x |
| Framework | Express.js | 4.22.1 |
| Container Orchestration | Kubernetes | 1.30 |
| Service Mesh | Istio | 1.20.0 |
| Serverless | AWS Lambda | Node.js 20.x |
| Load Testing | k6 | 0.47.0 |
| Infrastructure as Code | Terraform | 1.x |
| Cloud Provider | AWS | us-east-1 |

---

## Challenges Documented

This research encountered and solved 11 practical challenges:

1. **CPU Credit Throttling** - t3.micro burst credits exhausted during extended benchmarks
2. **AMI Volume Size** - Amazon Linux 2023 requires minimum 30GB
3. **EKS AZ Restriction** - us-east-1e not supported by EKS
4. **Kubernetes Version** - AMI for K8s 1.28 unavailable, used 1.30
5. **CloudWatch Log Conflicts** - Existing resources from failed deployments
6. **Connection-Tracking Limit** - a default Linux limit held microservices at about 66 rps (first explained, wrongly, as cascading failures)
7. **Serverless Health Check** - Lambda doesn't have `/health` endpoint
8. **Serverless Baseline Latency** - mainly a network-path delay at low traffic, not cold starts
9. **Resource Disparity** - the service mesh setup had 8x more RAM, but its application containers were limited to half a CPU and 256 MB
10. **Uneven Load Distribution** - K8s scheduler placed all pods on one node
11. **IAM Permissions** - Lambda deployment requires specific IAM policies

See thesis Section 4.7 and Chapter 6.

---

## Running the Experiments

### Prerequisites

- AWS CLI configured with credentials
- Terraform >= 1.0
- Docker and Docker Compose
- k6 load testing tool (`brew install k6` or `apt install k6`)
- Node.js 20.x

### Deploy and Benchmark

```bash
# 1. Deploy infrastructure
cd infrastructure/monolithic
terraform init && terraform apply

# 2. Run benchmark suite
cd ../../benchmark-scripts
./run-full-benchmark.sh monolithic http://<EC2_IP>:3000

# 3. Destroy infrastructure
cd ../infrastructure/monolithic
terraform destroy
```

---

## Citation

```bibtex
@mastersthesis{vettivel2026cloudnative,
  author  = {Karikaran Vettivel},
  title   = {Toward an Evidence-Based Framework for Cloud-Native Architecture
             Selection: A Performance Benchmarking Study},
  school  = {University of Moratuwa},
  year    = {2026},
  address = {Sri Lanka},
  type    = {MSc Thesis}
}
```

---

## License

This project is provided for academic research and educational purposes. All benchmark code, configurations, and results are available for reproducibility and further research.

---

## Contact

- **Author:** Karikaran Vettivel
- **Email:** e16172@eng.pdn.ac.lk
- **Institution:** University of Moratuwa, Sri Lanka
