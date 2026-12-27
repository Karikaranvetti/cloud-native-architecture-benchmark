# Early draft, NOT used in the benchmark

The files in this folder (including `circuit-breaker.yaml`) were an early design. The benchmark used the files in
[`infrastructure/service-mesh/k8s/`](../../../infrastructure/service-mesh/k8s/): strict mutual TLS and routing, without
circuit breakers, connection-pool limits or retry rules.

Note: `infrastructure/service-mesh/deploy.sh` still points to this early draft. To repeat the reported benchmark, apply the two files in
`infrastructure/service-mesh/k8s/` after the cluster and Istio 1.20.0 are installed.
