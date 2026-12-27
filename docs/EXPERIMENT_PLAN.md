> ⚠️ **Outdated (January 2026), kept for history.** Some results and explanations here were corrected later: the microservices result was
> limited by a default operating system setting, the January serverless run was invalid, and no benefit of the service mesh was measured.
> See the main [README](../README.md) for the current results.

# Cloud Architecture Benchmark - Master Experiment Plan

## Document Purpose
This document serves as the **single source of truth** for the benchmark experiment across all Claude sessions. Read this file at the start of every new session.

---

## Project Overview

| Field | Value |
|-------|-------|
| **Student** | Karikaran Vettivel |
| **Registration** | 248234A |
| **University** | University of Moratuwa, Sri Lanka |
| **Thesis Title** | Performance Analysis of Monolithic, Microservices, Service Mesh, and Serverless Architectures in Cloud-Native Deployments |
| **Project Path** | `/home/karikaran/Desktop/Study/MSC/6th_semi/cloud-benchmark/` |

---

## Deployment Strategy (Hybrid Approach)

### Decision Rationale
- **EKS + Istio costs ~$72/month** - too expensive for personal free tier
- **Company sandbox available** - can use for EKS + Istio only
- **Hybrid approach** - minimizes company resource usage while getting real Istio metrics

### Final Architecture Deployment Plan

| Architecture | AWS Account | AWS Service | Estimated Cost |
|-------------|-------------|-------------|----------------|
| **Monolithic** | Personal (Free Tier) | EC2 t2.micro | Free |
| **Microservices** | Personal (Free Tier) | ECS on EC2 | Free |
| **Service Mesh** | **Company Sandbox** | **EKS + Istio** | Company pays |
| **Serverless** | Personal (Free Tier) | Lambda + API Gateway + DynamoDB | Free |

### Why This Approach?
1. **Cost-effective**: Only EKS (the expensive part) uses company account
2. **Thesis validity**: Real Istio metrics (industry standard service mesh)
3. **Fair comparison**: Same instance types across both accounts
4. **Minimal company usage**: ~1-2 hours of EKS time

---

## Metrics to Collect (Per Thesis Requirements)

### Primary Performance Metrics (from k6)

| Metric | Description | Unit | Source |
|--------|-------------|------|--------|
| `http_req_duration` | Response time | ms | k6 |
| `http_req_duration (p50)` | Median latency | ms | k6 |
| `http_req_duration (p95)` | 95th percentile latency | ms | k6 |
| `http_req_duration (p99)` | 99th percentile latency | ms | k6 |
| `http_reqs` | Throughput | req/sec | k6 |
| `http_req_failed` | Error rate | % | k6 |

### Resource Metrics (from CloudWatch/Prometheus)

| Metric | Description | Unit | Source |
|--------|-------------|------|--------|
| CPU Utilization | Average CPU usage | % | CloudWatch / Prometheus |
| Memory Utilization | RAM consumption | MB | CloudWatch / Prometheus |
| Network I/O | Data transfer | bytes | CloudWatch |

### Architecture-Specific Metrics

| Architecture | Special Metrics | How to Collect |
|--------------|-----------------|----------------|
| **Monolithic** | Single instance metrics | CloudWatch EC2 metrics |
| **Microservices** | Per-service latency, inter-service call time | k6 custom metrics |
| **Service Mesh** | mTLS overhead, sidecar CPU/memory, Envoy stats | Istio telemetry, Prometheus |
| **Serverless** | Cold start time, concurrent executions, throttles | CloudWatch Lambda metrics, X-Ray |

### Cold Start Analysis (Serverless Only)

| Memory Config | Metrics to Collect |
|---------------|-------------------|
| 128 MB | Cold start latency (min, mean, p50, p95, p99, max) |
| 256 MB | Cold start latency (min, mean, p50, p95, p99, max) |
| 512 MB | Cold start latency (min, mean, p50, p95, p99, max) |
| 1024 MB | Cold start latency (min, mean, p50, p95, p99, max) |

### Service Mesh Overhead Analysis

| Metric | Without Istio | With Istio | Overhead |
|--------|---------------|------------|----------|
| P50 Latency | ? ms | ? ms | ? ms (? %) |
| P95 Latency | ? ms | ? ms | ? ms (? %) |
| P99 Latency | ? ms | ? ms | ? ms (? %) |
| CPU per pod | ? cores | ? cores | ? cores |
| Memory per pod | ? MB | ? MB | ? MB |

---

## Test Scenarios (Per Thesis Table 3.5)

| # | Scenario | Duration | Virtual Users | Request Mix | Purpose |
|---|----------|----------|---------------|-------------|---------|
| 1 | **Baseline** | 5 min | 10 constant | 70% read, 30% write | Normal operation baseline |
| 2 | **Ramp-up** | 10 min | 10 → 100 | 70% read, 30% write | Scaling behavior |
| 3 | **Steady High** | 10 min | 100 constant | 70% read, 30% write | Sustained load performance |
| 4 | **Spike** | 5 min | 50 → 200 → 50 | 70% read, 30% write | Traffic burst handling |
| 5 | **Stress** | Until failure | 100 → 500 | 70% read, 30% write | Find breaking point |
| 6 | **Read-Heavy** | 5 min | 100 | 95% read, 5% write | Catalog browsing pattern |
| 7 | **Write-Heavy** | 5 min | 100 | 30% read, 70% write | Order processing pattern |

### Concurrent User Levels for Scalability Analysis
- 10 VUs
- 50 VUs
- 100 VUs
- 200 VUs
- 500 VUs

---

## Test Execution Protocol

### Per-Test Protocol
```
1. Warm-up Phase     : 2 minutes (gradual load increase)
2. Measurement Phase : As per scenario duration
3. Cool-down Phase   : 1 minute (gradual load decrease)
4. Recovery Period   : 5 minutes (system idle before next test)
```

### Repetitions
- **Each scenario repeated**: 5 times minimum (for statistical validity)
- **Total test runs per architecture**: 7 scenarios × 5 repetitions = 35 runs
- **Total across all architectures**: 35 × 4 = 140 test runs

---

## Experiment Timeline

### Phase 1: Personal Free Tier Account (Day 1)

| Time | Activity | Duration |
|------|----------|----------|
| 0:00 | Deploy Monolithic to EC2 | 10 min |
| 0:10 | Warm-up + Run all 7 scenarios (5 reps each) | 45 min |
| 0:55 | Collect metrics, destroy EC2 | 5 min |
| 1:00 | **Break** | 10 min |
| 1:10 | Deploy Microservices to ECS | 15 min |
| 1:25 | Warm-up + Run all 7 scenarios (5 reps each) | 45 min |
| 2:10 | Collect metrics, destroy ECS | 5 min |
| 2:15 | **Break** | 10 min |
| 2:25 | Deploy Serverless (Lambda + API GW + DynamoDB) | 10 min |
| 2:35 | Warm-up + Run all 7 scenarios (5 reps each) | 45 min |
| 3:20 | Cold start testing (4 memory configs) | 20 min |
| 3:40 | Collect metrics, destroy serverless | 5 min |
| **3:45** | **Phase 1 Complete** | |

### Phase 2: Company Sandbox Account (Day 1 or 2)

| Time | Activity | Duration |
|------|----------|----------|
| 0:00 | Deploy EKS cluster + Istio | 20 min |
| 0:20 | Deploy microservices to EKS (WITHOUT Istio first) | 10 min |
| 0:30 | Run baseline tests WITHOUT Istio | 15 min |
| 0:45 | Enable Istio sidecar injection | 5 min |
| 0:50 | Warm-up + Run all 7 scenarios (5 reps each) | 45 min |
| 1:35 | Service mesh overhead comparison tests | 15 min |
| 1:50 | Collect all metrics | 5 min |
| 1:55 | **DESTROY EKS CLUSTER IMMEDIATELY** | 5 min |
| **2:00** | **Phase 2 Complete** | |

### Total Experiment Time
- **Phase 1**: ~4 hours
- **Phase 2**: ~2 hours
- **Total**: ~6 hours (can be split across days)

---

## Results Output Structure

```
results/
├── monolithic/
│   ├── baseline/
│   │   ├── run-1.json
│   │   ├── run-2.json
│   │   ├── run-3.json
│   │   ├── run-4.json
│   │   └── run-5.json
│   ├── ramp-up/
│   ├── steady-high/
│   ├── spike/
│   ├── stress/
│   ├── read-heavy/
│   ├── write-heavy/
│   └── cloudwatch-metrics.json
├── microservices/
│   └── ... (same structure)
├── service-mesh/
│   ├── without-istio/          # Baseline for overhead calculation
│   ├── with-istio/             # Full service mesh tests
│   ├── istio-metrics.json      # Sidecar CPU/memory
│   └── ... (same structure)
├── serverless/
│   ├── cold-start/
│   │   ├── 128mb.json
│   │   ├── 256mb.json
│   │   ├── 512mb.json
│   │   └── 1024mb.json
│   └── ... (same structure)
└── analysis/
    ├── comparison.csv          # All architectures side-by-side
    ├── statistical-tests.json  # ANOVA, t-tests results
    └── charts/                 # Generated visualizations
```

---

## Expected Thesis Tables (Data to Fill)

### Table 5.1: Baseline Performance Results (10 Concurrent Users)

| Architecture | Min (ms) | Mean (ms) | P50 (ms) | P95 (ms) | P99 (ms) |
|--------------|----------|-----------|----------|----------|----------|
| Monolithic | ? | ? | ? | ? | ? |
| Microservices | ? | ? | ? | ? | ? |
| Service Mesh | ? | ? | ? | ? | ? |
| Serverless (Warm) | ? | ? | ? | ? | ? |

### Table 5.2: P95 Latency Across Concurrent User Levels (ms)

| Concurrent Users | Monolithic | Microservices | Service Mesh | Serverless |
|------------------|------------|---------------|--------------|------------|
| 10 | ? | ? | ? | ? |
| 50 | ? | ? | ? | ? |
| 100 | ? | ? | ? | ? |
| 200 | ? | ? | ? | ? |
| 500 | ? | ? | ? | ? |

### Table 5.3: Maximum Throughput (RPS) at Each Load Level

| Concurrent Users | Monolithic | Microservices | Service Mesh | Serverless |
|------------------|------------|---------------|--------------|------------|
| 10 | ? | ? | ? | ? |
| 50 | ? | ? | ? | ? |
| 100 | ? | ? | ? | ? |
| 200 | ? | ? | ? | ? |
| 500 | ? | ? | ? | ? |

### Table 5.6: Maximum Throughput Before Degradation

| Architecture | Max RPS | Degradation Point (Users) | Error Rate at Max |
|--------------|---------|---------------------------|-------------------|
| Monolithic | ? | ? | ?% |
| Microservices | ? | ? | ?% |
| Service Mesh | ? | ? | ?% |
| Serverless | ? | ? | ?% |

### Table 5.7: Fault Recovery Metrics

| Architecture | Detection Time (s) | Recovery Time (s) | Requests Lost |
|--------------|-------------------|-------------------|---------------|
| Monolithic | ? | ? | ? |
| Microservices | ? | ? | ? |
| Service Mesh | ? | ? | ? |
| Serverless | ? | ? | ? |

### Table 5.10: Estimated Monthly Cost by Workload Pattern (USD)

| Workload Type | Requests/Month | Monolithic | Microservices | Service Mesh | Serverless |
|---------------|----------------|------------|---------------|--------------|------------|
| Low (sporadic) | 100,000 | ? | ? | ? | ? |
| Medium (steady) | 1,000,000 | ? | ? | ? | ? |
| High (continuous) | 10,000,000 | ? | ? | ? | ? |
| Variable (bursty) | 5,000,000 | ? | ? | ? | ? |

---

## Scripts to Create (Architecture-wise Deployment)

```
scripts/aws/
├── common/
│   ├── check-prerequisites.sh    # Check AWS CLI, Docker, etc.
│   └── collect-metrics.sh        # Export CloudWatch metrics
├── 1-monolithic/
│   ├── deploy.sh                 # Deploy to EC2
│   ├── destroy.sh                # Cleanup
│   └── terraform/                # Infrastructure as Code
├── 2-microservices/
│   ├── deploy.sh                 # Deploy to ECS
│   ├── destroy.sh                # Cleanup
│   └── terraform/
├── 3-service-mesh/
│   ├── deploy.sh                 # Deploy to EKS + Istio
│   ├── destroy.sh                # CRITICAL: Cleanup EKS to save cost
│   └── terraform/
├── 4-serverless/
│   ├── deploy.sh                 # Deploy Lambda + API GW + DynamoDB
│   ├── destroy.sh                # Cleanup
│   └── sam/                      # AWS SAM templates
└── run-benchmark.sh              # Universal benchmark runner
```

---

## AWS IAM Permissions Required

### Personal Account (Free Tier)
```
- AmazonEC2FullAccess
- AmazonECS_FullAccess
- AWSLambda_FullAccess
- AmazonDynamoDBFullAccess
- AmazonAPIGatewayAdministrator
- CloudWatchFullAccess
- IAMFullAccess (for service roles)
```

### Company Sandbox Account (EKS + Istio)
```
- AmazonEKSClusterPolicy
- AmazonEKSWorkerNodePolicy
- AmazonEC2ContainerRegistryFullAccess
- AmazonEKS_CNI_Policy
- AmazonEC2FullAccess
- AmazonVPCFullAccess
- CloudWatchFullAccess
```

---

## Pre-Experiment Checklist

### Before Starting Experiments
- [ ] AWS CLI configured for personal account (`aws configure`)
- [ ] Docker installed and running
- [ ] k6 installed (`k6 version`)
- [ ] Node.js 20.x installed
- [ ] All Docker images built and tested locally
- [ ] Terraform installed (for infrastructure)
- [ ] Company sandbox credentials ready (for Phase 2)

### Before Each Architecture Test
- [ ] Previous architecture completely destroyed
- [ ] Wait 5 minutes for cleanup
- [ ] Verify no lingering resources (check AWS console)
- [ ] Reset any local state

### After Each Test
- [ ] Save raw k6 output JSON
- [ ] Export CloudWatch metrics
- [ ] Take screenshots of Grafana dashboards (if applicable)
- [ ] Document any anomalies or issues

---

## Quick Commands Reference

### Deploy and Test Monolithic
```bash
cd /home/karikaran/Desktop/Study/MSC/6th_semi/cloud-benchmark
./scripts/aws/1-monolithic/deploy.sh
./scripts/aws/run-benchmark.sh monolithic http://<EC2_IP>:3000
./scripts/aws/1-monolithic/destroy.sh
```

### Deploy and Test Microservices
```bash
./scripts/aws/2-microservices/deploy.sh
./scripts/aws/run-benchmark.sh microservices http://<ALB_URL>
./scripts/aws/2-microservices/destroy.sh
```

### Deploy and Test Service Mesh (Company Account)
```bash
export AWS_PROFILE=company-sandbox
./scripts/aws/3-service-mesh/deploy.sh
./scripts/aws/run-benchmark.sh service-mesh http://<ISTIO_INGRESS>
./scripts/aws/3-service-mesh/destroy.sh  # CRITICAL: Do immediately!
```

### Deploy and Test Serverless
```bash
./scripts/aws/4-serverless/deploy.sh
./scripts/aws/run-benchmark.sh serverless https://<API_GW_URL>
./scripts/aws/4-serverless/destroy.sh
```

---

## Session Handoff Notes

### For Future Claude Sessions
1. **Always read this file first**: `cat cloud-benchmark/EXPERIMENT_PLAN.md`
2. **Check current status**: Look at `results/` directory for completed tests
3. **Check CLAUDE.md**: For project-level context
4. **Resume from last completed task**

### Current Status
- [x] Phase 0: Project structure created
- [x] Phase 0: Application code written (monolithic, microservices, serverless)
- [x] Phase 0: Local K3d scripts created (for local testing)
- [x] Phase 0: k6 test scripts created
- [x] Phase 1: AWS deployment scripts (COMPLETE)
- [x] Phase 2: Terraform/CloudFormation templates (COMPLETE)
- [ ] Phase 3: Run experiments
- [ ] Phase 4: Analyze results
- [ ] Phase 5: Fill thesis tables with actual data

---

## Important Reminders

1. **DESTROY EKS IMMEDIATELY** after service mesh tests - it costs $0.10/hour
2. **Use same region** for all tests (us-east-1 recommended for free tier)
3. **Use same instance types** for fair comparison (t3.medium for EKS nodes)
4. **Run tests 5 times minimum** for statistical validity
5. **Document everything** - screenshots, anomalies, exact timestamps
6. **Save raw data** - don't rely on summaries alone

---

## Contact & Resources

- **Thesis Document**: `/home/karikaran/Desktop/Study/MSC/6th_semi/MSc Thesis_ Performance Analysis of Cloud-Native Architectures.pdf`
- **Project Code**: `/home/karikaran/Desktop/Study/MSC/6th_semi/cloud-benchmark/`
- **AWS Free Tier Limits**: https://aws.amazon.com/free/

---

*Last Updated: Session with Claude - AWS deployment scripts COMPLETE (Jan 9, 2026)*
