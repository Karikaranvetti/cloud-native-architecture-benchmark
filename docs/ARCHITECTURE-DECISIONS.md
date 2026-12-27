> ⚠️ **Outdated (January 2026), kept for history.** Some results and explanations here were corrected later: the microservices result was
> limited by a default operating system setting, the January serverless run was invalid, and no benefit of the service mesh was measured.
> See the main [README](../README.md) for the current results.

# Architecture Decisions and Justifications

## Document Purpose
This document records the architectural decisions made during the benchmark experiment design. These justifications should be referenced when writing the thesis methodology chapter.

---

## Decision 1: Docker Compose for Microservices Architecture

### Decision
Use Docker Compose on a single EC2 instance (t3.micro) instead of ECS or Kubernetes for the Microservices benchmark.

### Alternatives Considered
| Option | Description | Rejected Because |
|--------|-------------|------------------|
| ECS on EC2 (multi-instance) | AWS managed container orchestration with multiple hosts | Inter-service communication complexity, services on different hosts add network latency not inherent to microservices pattern |
| ECS Fargate | Serverless containers | Blurs line with Serverless architecture, harder to compare |
| EKS (Kubernetes) | Managed Kubernetes | Overkill for pure microservices, adds K8s overhead to measurement |
| Docker Swarm | Multi-host Docker orchestration | Unnecessary complexity for 3 services |

### Justification

#### 1. Fair Comparison with Monolithic
```
Monolithic:     1 EC2 (t3.micro) → 1 Docker container → 1 process
Microservices:  1 EC2 (t3.micro) → 3 Docker containers → 3 processes
                ↑
                Same hardware baseline
```
By using the same instance type, we isolate the **architectural pattern** as the only variable. Any performance difference is due to:
- Container overhead (3 containers vs 1)
- Inter-service HTTP communication
- Process isolation overhead

#### 2. Docker Network Provides Realistic Service Communication
```
Docker Compose Network:
┌─────────────────────────────────────────────────┐
│  benchmark-network (bridge)                     │
│                                                 │
│  ┌──────────┐    HTTP    ┌──────────┐          │
│  │ Catalog  │◄──────────►│   Cart   │          │
│  │  :8081   │            │  :8082   │          │
│  └──────────┘            └────┬─────┘          │
│                               │ HTTP           │
│                          ┌────▼─────┐          │
│                          │  Order   │          │
│                          │  :8083   │          │
│                          └──────────┘          │
└─────────────────────────────────────────────────┘
```
- Services communicate via Docker's bridge network
- DNS resolution by service name (e.g., `http://catalog:8081`)
- Low-latency, same-host communication (sub-millisecond)
- **This represents the ideal microservices scenario** where services are co-located

#### 3. Eliminates Infrastructure Variables
| Variable | ECS Multi-Host | Docker Compose |
|----------|----------------|----------------|
| Network latency between hosts | Variable | None (same host) |
| Load balancer overhead | Yes (ALB) | No |
| Service discovery complexity | ECS Service Discovery | Docker DNS |
| Instance placement randomness | Yes | No |

#### 4. Industry Relevance
Docker Compose is widely used for:
- Local development of microservices
- Small-scale production deployments
- CI/CD testing environments

Many organizations run microservices on single powerful instances before scaling out.

### Thesis Text (Sample)
> "For the Microservices architecture benchmark, Docker Compose was selected over distributed container orchestration platforms (ECS, Kubernetes) to ensure a fair comparison with the Monolithic baseline. Both architectures were deployed on identical t3.micro instances, isolating the architectural pattern as the primary variable. Docker Compose provides a realistic inter-service communication model through its bridge network while eliminating infrastructure variables such as cross-host network latency and load balancer overhead. This approach measures the inherent overhead of the microservices pattern—container isolation, process separation, and HTTP-based inter-service communication—without conflating results with distributed systems complexity."

---

## Decision 2: EKS + Istio for Service Mesh Architecture

### Decision
Use Amazon EKS (managed Kubernetes) with Istio service mesh on t3.medium instances.

### Why Kubernetes is Required

#### Istio Architecture Requires K8s
```
Istio Service Mesh Components:
┌─────────────────────────────────────────────────────────┐
│  Kubernetes Cluster                                     │
│  ┌────────────────────────────────────────────────────┐ │
│  │  Istio Control Plane (istiod)                      │ │
│  │  - Pilot: Service discovery, traffic management    │ │
│  │  - Citadel: Certificate management, mTLS           │ │
│  │  - Galley: Configuration validation                │ │
│  └────────────────────────────────────────────────────┘ │
│                         │                               │
│            Injects sidecar proxies                      │
│                         ▼                               │
│  ┌─────────────────┐  ┌─────────────────┐              │
│  │ Pod: Catalog    │  │ Pod: Cart       │              │
│  │ ┌─────────────┐ │  │ ┌─────────────┐ │              │
│  │ │   App       │ │  │ │   App       │ │              │
│  │ └──────┬──────┘ │  │ └──────┬──────┘ │              │
│  │        │        │  │        │        │              │
│  │ ┌──────▼──────┐ │  │ ┌──────▼──────┐ │              │
│  │ │Envoy Proxy  │◄┼──┼►│Envoy Proxy  │ │  ← mTLS     │
│  │ │  (Sidecar)  │ │  │ │  (Sidecar)  │ │              │
│  │ └─────────────┘ │  │ └─────────────┘ │              │
│  └─────────────────┘  └─────────────────┘              │
└─────────────────────────────────────────────────────────┘
```

Istio relies on Kubernetes primitives:
- **Pod injection**: Sidecar containers added via K8s admission webhooks
- **Service discovery**: Uses K8s Service objects
- **Configuration**: CustomResourceDefinitions (CRDs) like VirtualService, DestinationRule
- **Certificate distribution**: Mounted via K8s Secrets

**There is no way to run Istio without Kubernetes.**

### Why Not Docker Compose + Envoy Manually?

| Approach | Feasibility | Problem |
|----------|-------------|---------|
| Docker Compose + manual Envoy | Possible | Not a "Service Mesh" - no control plane, no automatic mTLS, no traffic management |
| Consul Connect | Possible | Different service mesh, not comparable to Istio research |
| Linkerd | Possible | Also requires K8s |

A service mesh is defined by its **control plane** that manages proxies automatically. Manual Envoy configuration is just "proxies" not a "mesh."

### Why t3.medium (Not t3.micro)

#### Resource Requirements Analysis
```
Component                    Memory Required
─────────────────────────────────────────────
Istio Control Plane (istiod)     512 MB
Envoy Sidecar × 3 services       150 MB (50MB each)
Application Containers × 3        300 MB (100MB each)
Kubernetes System Pods           200 MB
─────────────────────────────────────────────
TOTAL                          1,162 MB

t3.micro:  1,024 MB available  ❌ INSUFFICIENT
t3.medium: 4,096 MB available  ✅ SUFFICIENT
```

### Cost Justification

| Component | Cost | Duration | Total |
|-----------|------|----------|-------|
| EKS Control Plane | $0.10/hr | 4 hours | $0.40 |
| t3.medium (2 nodes) | $0.0416/hr × 2 | 4 hours | $0.33 |
| Data Transfer | ~$0.01 | - | $0.01 |
| **TOTAL** | | | **~$0.75-0.85** |

This is acceptable for academic research comparing a fundamentally different architecture.

### Thesis Text (Sample)
> "The Service Mesh architecture requires Kubernetes as Istio operates through Kubernetes-native mechanisms including sidecar injection via admission webhooks, service discovery through Kubernetes Service objects, and configuration via CustomResourceDefinitions. Unlike Microservices which can operate with simple container orchestration, Service Mesh represents a fundamentally more complex infrastructure tier. The increased resource requirements (t3.medium vs t3.micro) and managed Kubernetes costs reflect real-world trade-offs organizations face when adopting service mesh technology. This overhead is itself a significant finding—service mesh capabilities (mTLS, observability, traffic management) come at measurable infrastructure cost."

---

## Decision 3: Serverless with Lambda + API Gateway + DynamoDB

### Decision
Use AWS Lambda with API Gateway and DynamoDB (not in-memory storage).

### Why DynamoDB Instead of In-Memory

Unlike other architectures, Lambda functions are **stateless by design**:
- Each invocation may run on a different container
- No shared memory between invocations
- In-memory storage would be lost between cold starts

```
Lambda Execution Model:

Request 1 → [Lambda Container A] → Responds → Container may terminate
Request 2 → [Lambda Container B] → Different container, no shared state!
Request 3 → [Lambda Container A] → Warm start, but still isolated

Solution: DynamoDB as external state store
```

### Controlled Variable Consideration

| Aspect | Impact | Mitigation |
|--------|--------|------------|
| DynamoDB adds latency | ~5-10ms per operation | Document as serverless characteristic |
| Different storage model | Not identical to in-memory | Inherent to serverless pattern |
| Cost | Free tier: 25GB storage, 25 RCU/WCU | Within free tier |

### Thesis Text (Sample)
> "The Serverless architecture necessarily employs DynamoDB for data persistence, unlike other architectures which use in-memory storage. This reflects the fundamental characteristic of serverless computing—stateless, ephemeral function execution. Each Lambda invocation potentially runs on a different container with no shared memory space. While this introduces database I/O latency (~5-10ms), this is intrinsic to the serverless paradigm and represents a realistic production configuration. The comparison thus measures not just compute overhead but the complete architectural pattern including its storage model constraints."

---

## Decision 4: Same Application Logic Across All Architectures

### Controlled Variables

| Variable | Value | Rationale |
|----------|-------|-----------|
| Business Logic | Identical CRUD operations | Isolate architecture as variable |
| API Endpoints | Same paths and methods | Fair workload comparison |
| Data Model | Same products, carts, orders | Consistent data operations |
| Initial Data | 10 seeded products | Same starting state |

### Code Reuse Strategy

```
Shared Logic:
├── Products: GET /products, GET /products/:id, POST /products
├── Cart: GET /cart/:userId, POST /cart/:userId/items, DELETE
└── Orders: POST /orders, GET /orders/:id, GET /orders/user/:userId

Architecture-Specific:
├── Monolithic: Single Express app, shared memory
├── Microservices: 3 Express apps, HTTP inter-service calls
├── Service Mesh: Same as Microservices + Envoy sidecars
└── Serverless: Lambda handlers, DynamoDB calls
```

---

## Decision 5: Instance Type Standardization

### Rationale for t3.micro (Monolithic, Microservices)

| Factor | Justification |
|--------|---------------|
| Free Tier | 750 hours/month at no cost |
| Sufficient Resources | 2 vCPU, 1GB RAM handles test workload |
| Burstable Performance | CPU credits for benchmark spikes |
| Reproducibility | Common instance type, easy to reproduce |

### Rationale for t3.medium (Service Mesh)

| Factor | Justification |
|--------|---------------|
| Minimum Viable | Smallest instance supporting Istio |
| Cost Efficient | Balance between cost and stability |
| Fair Comparison | Using larger instance doesn't favor Service Mesh—it handles same workload |

### Unlimited CPU Credits

All t3 instances configured with `cpu_credits = "unlimited"` to prevent throttling during benchmarks:
```hcl
credit_specification {
  cpu_credits = "unlimited"
}
```
This ensures consistent performance regardless of credit balance.

---

## Summary Table

| Architecture | Compute | Storage | Network | Justification |
|-------------|---------|---------|---------|---------------|
| Monolithic | EC2 t3.micro | In-memory | Single process | Baseline |
| Microservices | EC2 t3.micro | In-memory | Docker bridge | Same hardware, isolates container overhead |
| Service Mesh | EKS t3.medium | In-memory | K8s + Istio | Required for Istio, documents overhead |
| Serverless | Lambda | DynamoDB | API Gateway | Inherent to serverless model |

---

## References for Thesis

1. Docker Compose networking: https://docs.docker.com/compose/networking/
2. Istio architecture: https://istio.io/latest/docs/ops/deployment/architecture/
3. AWS Lambda execution environment: https://docs.aws.amazon.com/lambda/latest/dg/lambda-runtime-environment.html
4. EKS pricing: https://aws.amazon.com/eks/pricing/

---

## Decision 6: Serverless Benchmark Findings (Added Jan 14, 2026)

### Key Observations

#### Performance Parity with Monolithic Under Stress
- **Serverless throughput**: 544 rps (stress test)
- **Monolithic throughput**: 540 rps (stress test)
- Lambda auto-scaling effectively handles 500 concurrent users

#### Best Tail Latency Under Stress
- **Serverless P95**: 717ms
- **Monolithic P95**: 797ms
- **Microservices P95**: 32,539ms
- Each Lambda invocation runs independently, preventing cascading delays

#### Cold Start Characteristics
| Function | Init Duration | Notes |
|----------|--------------|-------|
| Cart | 560.75ms | Fewer dependencies |
| Catalog | 698.18ms | Medium complexity |
| Orders | 720.41ms | Most dependencies |

#### Memory vs Performance Trade-off
| Memory | Total Response (Cold) | Cost Multiplier |
|--------|----------------------|-----------------|
| 128 MB | ~2.7s | 1x |
| 256 MB | ~2.4s | 2x |
| 512 MB | ~2.2s | 4x |
| 1024 MB | ~1.9s | 8x |

### CloudWatch Metrics Summary

| Function | Invocations | Avg Duration | Errors |
|----------|-------------|--------------|--------|
| Catalog | 500,527 | 30.83ms | 0 |
| Cart | 327,112 | 123.25ms | 0 |
| Orders | 83,841 | 372.94ms | 0 |
| **Total** | **911,480** | - | **0** |

**Key Insight**: 100% success rate (zero errors) across 911K Lambda invocations during benchmark.

### Thesis Text (Sample)
> "The serverless architecture achieved performance parity with the monolithic approach under high load (544 rps vs 540 rps), while exhibiting superior tail latency (717ms P95 vs 797ms). This is attributed to Lambda's execution model where each invocation runs in an isolated container, preventing the cascading delay patterns observed in microservices. However, serverless introduces cold start latency (560-720ms) that significantly impacts low-traffic scenarios. The trade-off between memory allocation and execution speed presents a cost-optimization opportunity—doubling memory reduces response time by approximately 15% while doubling cost.
>
> CloudWatch metrics revealed a 100% success rate across 911,480 Lambda invocations during the benchmark period, with zero errors recorded. The average execution duration varied by function complexity: the Catalog function (simple reads) averaged 31ms, Cart (reads and writes) averaged 123ms, and Orders (inter-service calls plus DynamoDB operations) averaged 373ms. This demonstrates serverless reliability under sustained high load without the cascading failures observed in the microservices architecture."

---

*Document Created: January 12, 2026*
*Last Updated: January 14, 2026*
*Author: Karikaran Vettivel (248234A)*
