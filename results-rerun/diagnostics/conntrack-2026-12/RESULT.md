# Connection-table test, 15 Dec 2026 (UTC 19:50-20:05), account saa-study, us-east-1. Resources deleted.
Setup: t3.micro, January's AMI (ami-070cad4857311cf1a, an ECS variant that also runs ecs-agent), same images, nginx pinned to 1.29.4 (assumed January version).
Load: the January k6 script, 100 VUs, 5 min, 1 run per setting. Only `nf_conntrack_max` changed between tests (sysctl -w).

| | Test 1: default limit 7,680 | Test 2: limit 65,536 | January microservices steady-high (3 runs) | January monolithic steady-high |
|---|---|---|---|---|
| Throughput (rps) | 71 | 212 | 65 | 211 |
| P50 / P95 (ms) | 274 / 324 | 268 / 293 | 242 / 636 | 267 / 291 |
| Failed checks | 0.86% | 0% | - | 0% |
| Max latency | 60 s | 0.8 s | 60 s | - |
| Peak tracked connections | 7,680 (full) | 20,115 | - | - |
| "table full, dropping packet" in kernel log | 376 lines | 0 new | - | - |
| Lowest free memory seen | ~330 MB | 324 MB | - | - |

Conclusion: the stalls and the ~65 rps plateau at 100 VUs come from the connection-tracking limit, not from memory, CPU or cascading calls.
nginx opens a new connection to the service for every request; closed ones stay 120 s; 7,680 / 120 = 64 rps.
NOT tested: the stress scenario (500 VUs) with the raised limit, and nginx upstream keepalive.
Files: test1/test2 summaries + raw json, ct-full-*.txt (time, connections, limit, free MB, load), dmesg-test1.txt.
