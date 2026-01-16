# Performance Analysis of Cloud-Native Architectures

This repository contains the complete experimental setup, source code, and benchmark results for the MSc thesis:

**"Performance Analysis of Monolithic, Microservices, Service Mesh, and Serverless Architectures in Cloud-Native Deployments"**

| | |
|---|---|
| **Author** | Karikaran Vettivel |
| **Registration** | 248234A |
| **University** | University of Moratuwa, Sri Lanka |
| **Department** | Computer Science and Engineering |
| **Year** | 2026 |

---

## Research Summary

This research conducts a systematic performance evaluation of four cloud-native architectural patterns deployed on Amazon Web Services. A total of **84 benchmark executions** were performed (4 architectures × 7 scenarios × 3 repetitions) over a 5-day period (January 11-16, 2026).

### Key Results (Stress Test - 500 Concurrent Users)

| Architecture | P50 Latency | P95 Latency | Throughput | RAM | Efficiency (RPS/GB) |
|--------------|-------------|-------------|------------|-----|---------------------|
| Monolithic | 287 ms | 797 ms | 540 rps | 1 GB | **540** |
| Microservices | **245 ms** | 32,539 ms | 66 rps | 1 GB | 66 |
| Serverless | 309 ms | 717 ms | 544 rps | ~1 GB | ~544 |
| Service Mesh | 319 ms | **428 ms** | **571 rps** | 8 GB | 71 |

### Key Findings

1. **Service Mesh achieves best tail latency (P95: 428ms)** - Istio's traffic management prevents cascading failures
2. **Microservices degrade severely under stress** - P95 latency reaches 32.5 seconds due to cascading timeouts
3. **Monolithic is most resource-efficient** - 540 RPS per GB RAM (7.6x more efficient than Service Mesh)
4. **Serverless matches Monolithic throughput** - Automatic scaling handles 544 rps with zero provisioning
5. **Cold starts add 2.2x latency penalty** - Serverless baseline shows 674ms vs 303ms when warm
6. **mTLS overhead is minimal (~30ms)** - Security without significant performance impact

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
│       └── istio/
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
├── benchmark-scripts/            # k6 Load Test Scripts
│   ├── baseline.js               # 10 VUs, 5 minutes
│   ├── ramp-up.js                # 10→100 VUs, 10 minutes
│   ├── steady-high.js            # 100 VUs, 10 minutes
│   ├── spike.js                  # 50→200→50 VUs, 8 minutes
│   ├── stress.js                 # 100→500 VUs, 30 minutes
│   └── run-full-benchmark.sh     # Orchestration script
│
├── infrastructure/               # Terraform Configurations
│   ├── monolithic/main.tf        # EC2 t3.micro
│   ├── microservices/main.tf     # EC2 + Docker Compose
│   └── service-mesh/main.tf      # EKS + Istio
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
| spike | 8 min | 50 → 200 → 50 | Sudden traffic burst |
| **stress** | 30 min | 100 → 500 | **Identify breaking points** |
| read-heavy | 10 min | 100 (80% reads) | Read-dominated workload |
| write-heavy | 10 min | 100 (80% writes) | Write-dominated workload |

---

## Results Data

All results are stored as JSON files for reproducibility:

- `results/<arch>/FINAL-SUMMARY.json` - Aggregated metrics across all scenarios
- `results/<arch>/cloudwatch-summary.json` - AWS CloudWatch metrics
- `results/<arch>/<scenario>/run-*-summary.json` - Individual run data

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
| Framework | Express.js | 4.18.x |
| Container Orchestration | Kubernetes | 1.30 |
| Service Mesh | Istio | 1.20.0 |
| Serverless | AWS Lambda | Node.js 20.x |
| Load Testing | k6 | Latest |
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
6. **Cascading Failures** - Inter-service HTTP timeouts in microservices
7. **Serverless Health Check** - Lambda doesn't have `/health` endpoint
8. **Cold Start Impact** - Low traffic amplifies cold start frequency
9. **Instance Type Disparity** - Service mesh requires 8x more RAM
10. **Uneven Load Distribution** - K8s scheduler placed all pods on one node
11. **IAM Permissions** - Lambda deployment requires specific IAM policies

See thesis Chapter 6 for detailed solutions.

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
  title   = {Performance Analysis of Monolithic, Microservices, Service Mesh,
             and Serverless Architectures in Cloud-Native Deployments},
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
