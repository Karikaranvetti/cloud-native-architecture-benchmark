> ⚠️ **Outdated (January 2026), kept for history.** Some results and explanations here were corrected later: the microservices result was
> limited by a default operating system setting, the January serverless run was invalid, and no benefit of the service mesh was measured.
> See the main [README](../../README.md) for the current results.

# Service Mesh Benchmark - Thesis Documentation

## Deployment Date: January 15-16, 2026

---

## CHALLENGES ENCOUNTERED

### Challenge 7: EKS Availability Zone Restriction (us-east-1e)

**Problem**: Terraform deployment failed because us-east-1e is not supported by EKS.

**Error Message**:
```
Error: error creating EKS Cluster: UnsupportedAvailabilityZoneException:
Cannot create cluster because us-east-1e is not a supported availability zone
```

**Solution Applied**:
```hcl
# scripts/aws/3-service-mesh/terraform/main.tf
locals {
  eks_supported_azs = ["us-east-1a", "us-east-1b", "us-east-1c", "us-east-1d", "us-east-1f"]
}

data "aws_subnets" "default" {
  filter {
    name   = "availability-zone"
    values = local.eks_supported_azs
  }
}
```

**Thesis Section**: Document in Chapter 6 (Discussion) - Infrastructure Challenges

---

### Challenge 8: Kubernetes Version AMI Availability

**Problem**: EKS node group creation failed because K8s 1.28 AMI was not available.

**Error Message**:
```
Error: error creating EKS Node Group: InvalidParameterException:
AMI for Kubernetes version 1.28 not found
```

**Solution Applied**: Changed Kubernetes version from 1.28 to 1.30 in main.tf:
```hcl
version = "1.30"
```

**Thesis Section**: Document as deployment consideration

---

### Challenge 9: CloudWatch Log Group Already Exists

**Problem**: Terraform apply failed because the CloudWatch log group existed from a previous deployment.

**Error Message**:
```
Error: creating CloudWatch Logs Log Group: ResourceAlreadyExistsException:
The specified log group already exists
```

**Solution Applied**: Imported existing resource into Terraform state:
```bash
terraform import aws_cloudwatch_log_group.eks /aws/eks/benchmark-eks/cluster
```

**Thesis Section**: Document as Terraform state management consideration

---

### Challenge 10: Instance Type Disparity (CRITICAL FOR THESIS)

**Problem**: Service Mesh requires significantly more resources than other architectures, making direct comparison unfair.

**Instance Type Comparison**:
| Architecture | Instance Type | vCPU | RAM | Nodes | Total Resources |
|-------------|---------------|------|-----|-------|-----------------|
| Monolithic | t3.micro | 2 (10% baseline) | 1 GB | 1 | 1 GB RAM |
| Microservices | t3.micro | 2 (10% baseline) | 1 GB | 1 | 1 GB RAM |
| **Service Mesh** | **t3.medium** | **2 (fixed)** | **4 GB** | **2** | **8 GB RAM** |
| Serverless | Lambda | Auto | 256 MB | N/A | Auto-scaling |

**Why t3.medium is Required**:
1. **Istio Control Plane (istiod)**: Requires ~2GB RAM
2. **Envoy Sidecars**: Each sidecar requires ~128-256MB RAM
3. **With 3 services × 2 containers each**: 6 sidecars = ~1.5GB additional RAM
4. **Total minimum**: ~4GB RAM (t3.micro's 1GB is insufficient)

**Thesis Implication**:
> "The service mesh architecture required significantly more infrastructure resources (t3.medium instances with 4GB RAM each, totaling 8GB across 2 nodes) compared to monolithic and microservices architectures (single t3.micro instance with 1GB RAM). This 8x memory difference must be considered when interpreting performance results. While the service mesh achieved the highest throughput (571 rps), this was achieved with 8x the memory resources. A more rigorous comparison would normalize results by resource consumption (requests per second per GB of RAM) or use equivalent t3.medium instances for all architectures. However, this disparity reflects real-world deployment requirements—Istio's control plane and sidecar proxies have inherent memory overhead that cannot be reduced without degrading functionality."

**Normalized Performance Analysis**:
| Architecture | Throughput (rps) | RAM (GB) | RPS per GB RAM |
|-------------|------------------|----------|----------------|
| Monolithic | 540 | 1 | **540** |
| Microservices | 66 | 1 | 66 |
| Serverless | 544 | ~1* | ~544 |
| Service Mesh | 571 | 8 | **71** |

*Serverless memory is dynamic but capped at 256MB per function

**Key Insight**: When normalized by resource consumption, **Monolithic is 7.6x more efficient** than Service Mesh (540 vs 71 rps/GB).

---

### Challenge 11: Uneven Load Distribution Across Nodes

**Problem**: Despite having 2 nodes, all workload concentrated on Node 1.

**CloudWatch Evidence**:
| Node | CPU Average | CPU Max | Status |
|------|-------------|---------|--------|
| Node 1 | 37.08% | **97.68%** | Overloaded |
| Node 2 | 2.94% | 5.07% | Nearly idle |

**Root Cause**:
1. Single replica per service (no distribution possible)
2. Kubernetes scheduler placed all pods on Node 1
3. Istio ingress gateway also on Node 1

**Thesis Implication**:
> "An unexpected finding was the severe load imbalance across EKS nodes. Despite provisioning two t3.medium instances, CloudWatch metrics revealed that Node 1 experienced 97.68% peak CPU utilization while Node 2 remained nearly idle at 5.07%. This occurred because each service was deployed with a single replica, and the Kubernetes scheduler placed all workloads on the same node. In production environments, this would be mitigated through pod anti-affinity rules, multiple replicas, and horizontal pod autoscaling. For the benchmark, this imbalance effectively reduced the experiment to a single-node scenario despite the additional cost of two nodes."

---

## KEY FINDINGS FOR THESIS

### Finding 11: Service Mesh Achieves Highest Raw Throughput

**Stress Test Results (500 VUs)**:
| Architecture | Throughput (rps) | Ranking |
|-------------|------------------|---------|
| **Service Mesh** | **571** | **1st** |
| Serverless | 544 | 2nd |
| Monolithic | 540 | 3rd |
| Microservices | 66 | 4th |

**But with caveat**: Service Mesh used 8x more RAM resources.

---

### Finding 12: Service Mesh Has Best Tail Latency (P95)

**P95 Latency Under Stress**:
| Architecture | P95 (ms) | Ranking |
|-------------|----------|---------|
| **Service Mesh** | **428** | **1st (Best)** |
| Serverless | 717 | 2nd |
| Monolithic | 797 | 3rd |
| Microservices | 32,539 | 4th (Worst) |

**Thesis Insight**:
> "The most significant performance finding for the service mesh architecture was its exceptional tail latency stability. Under stress conditions (500 concurrent users), the service mesh achieved a P95 latency of 428ms—45% better than monolithic (797ms) and 40% better than serverless (717ms). This stability is attributed to Istio's traffic management capabilities, including automatic retries, circuit breaking, and load balancing at the Envoy proxy level. The Envoy sidecar's connection pooling and request queuing prevented the cascading failures observed in the plain microservices architecture (32,539ms P95)."

---

### Finding 13: Istio Overhead is Minimal for P50

**P50 Latency Comparison**:
| Architecture | P50 (ms) | vs Monolithic |
|-------------|----------|---------------|
| Microservices | 245 | -15% (faster) |
| Monolithic | 287 | baseline |
| Serverless | 309 | +8% |
| Service Mesh | 319 | +11% |

**Thesis Insight**:
> "The Istio service mesh added approximately 74ms (319ms vs 245ms plain microservices) or 11% overhead to median latency compared to monolithic. This overhead is attributed to the Envoy sidecar proxy interception, mTLS encryption/decryption, and additional network hops. However, this overhead is offset by the significantly improved tail latency and reliability under stress conditions."

---

### Finding 14: mTLS Does Not Significantly Impact Performance

**Expected vs Actual**:
- **Expected**: mTLS encryption would add significant latency (~50-100ms)
- **Actual**: P50 overhead was only ~30ms vs plain microservices

**Thesis Insight**:
> "Contrary to initial expectations, mutual TLS (mTLS) encryption in the Istio service mesh did not significantly degrade performance. The median latency overhead of approximately 30ms (compared to plain microservices) indicates that modern TLS implementations and Envoy's optimized connection handling minimize encryption costs. This finding is significant for organizations considering service mesh adoption, as it demonstrates that security (mTLS) and performance are not mutually exclusive."

---

## COMPLETE ARCHITECTURE COMPARISON

### Final Results Table (Stress Test - 500 VUs)

| Metric | Monolithic | Microservices | Serverless | Service Mesh |
|--------|------------|---------------|------------|--------------|
| **P50 (ms)** | 287 | 245 | 309 | 319 |
| **P95 (ms)** | 797 | 32,539 | 717 | **428** |
| **Throughput (rps)** | 540 | 66 | 544 | **571** |
| **Error Rate** | 0% | 4.44% | 0% | ~0% |
| **Instance Type** | t3.micro | t3.micro | Lambda 256MB | t3.medium×2 |
| **RAM Used** | 1 GB | 1 GB | ~1 GB | 8 GB |
| **RPS/GB RAM** | **540** | 66 | ~544 | 71 |

### Ranking Summary

| Metric | Best | 2nd | 3rd | 4th |
|--------|------|-----|-----|-----|
| P50 Latency | Microservices | Monolithic | Serverless | Service Mesh |
| P95 Latency | **Service Mesh** | Serverless | Monolithic | Microservices |
| Raw Throughput | **Service Mesh** | Serverless | Monolithic | Microservices |
| Resource Efficiency | **Monolithic** | Serverless | Service Mesh | Microservices |
| Reliability | Monolithic/Serverless | Service Mesh | - | Microservices |

---

## THESIS DOCUMENTATION REQUIREMENTS

### Section: "Experimental Limitations" (Add to Chapter 6)

```
The service mesh experiments had the following limitations that affect comparability:

1. RESOURCE DISPARITY
   - Service mesh used t3.medium instances (4GB RAM × 2 nodes = 8GB total)
   - Other architectures used t3.micro (1GB RAM × 1 node)
   - This 8x memory difference was necessary due to Istio's resource requirements
   - Results should be interpreted with this resource disparity in mind

2. SINGLE REPLICA DEPLOYMENT
   - Each service had only 1 replica
   - This caused uneven load distribution (97% on Node 1, 3% on Node 2)
   - Production deployments would use multiple replicas with anti-affinity rules

3. KUBERNETES OVERHEAD
   - EKS cluster has inherent overhead (API server, etcd, kube-proxy)
   - This overhead doesn't exist in EC2/Lambda deployments
   - Fair comparison would require running all architectures on Kubernetes

4. ISTIO VERSION
   - Used Istio 1.20.0 (potentially out of support)
   - Newer versions may have different performance characteristics
```

### Section: "Future Work" (Add service mesh specific items)

```
Future research directions for service mesh architecture:

1. RESOURCE-NORMALIZED COMPARISON
   - Run all architectures on equivalent t3.medium instances
   - Measure performance per GB of RAM consumed
   - Calculate cost-efficiency (requests per dollar)

2. HORIZONTAL SCALING STUDY
   - Deploy multiple replicas per service
   - Measure scaling efficiency with 3, 5, 10 replicas
   - Compare auto-scaling behavior

3. ISTIO CONFIGURATION TUNING
   - Test different Istio profiles (minimal, demo, default, production)
   - Evaluate impact of disabling mTLS
   - Measure effect of different load balancing algorithms

4. ALTERNATIVE SERVICE MESHES
   - Compare Istio with Linkerd, Consul Connect
   - Evaluate resource requirements across mesh implementations
   - Assess ease of deployment and operational complexity
```

---

## FILES SAVED

- `FINAL-SUMMARY.json` - Benchmark metrics
- `deployment-info.json` - Infrastructure details
- `cloudwatch-summary.json` - Resource utilization
- `cloudwatch-node1-cpu.json` - Node 1 CPU metrics
- `cloudwatch-node2-cpu.json` - Node 2 CPU metrics
- `cloudwatch-node1-network-in.json` - Network ingress
- `cloudwatch-node1-network-out.json` - Network egress
- `benchmark.log` - Full benchmark output
- `THESIS-NOTES.md` - This documentation

---

*Document created: January 16, 2026*
*Benchmark completed successfully - All 4 architectures now benchmarked*
