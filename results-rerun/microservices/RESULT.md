# Microservices re-run, 15-16 Dec 2026 (UTC 20:17-00:34): 21/21 runs, 0 failed checks, 0 dropped packets
Only intended change from January: nf_conntrack_max 7,680 -> 262,144 (peak used 37,762). Same AMI, t3.micro, images built 4 Jan 2026
(image-dates-dockerhub.txt; January image IDs were not recorded), nginx pinned to 1.29.4 (assumed January version), same k6 script/version/client.

| Average of 3 runs | Now: rps / P50 / P95 | January: rps / P50 / P95 / failed |
|---|---|---|
| baseline | 21 / 266 / 313 | 22 / 240 / 275 / 0% |
| ramp-up | 112 / 272 / 304 | 58 / 240 / 1,298 / 0.13% |
| steady-high | 203 / 270 / 379 | 65 / 242 / 636 / 0.96% |
| spike | 235 / 268 / 308 | 68 / 240 / 2,686 / 0.95% |
| stress | 616 / 278 / 386 | 66 / 245 / 32,539 / 4.89% |
| read-heavy | 210 / 266 / 328 | 71 / 239 / 597 / 0.88% |
| write-heavy | 206 / 269 / 341 | 70 / 241 / 268 / 1.16% |

Notes
- Spike run 3: laptop slept ~1 s at 03:53:52 local. P95 323.2 with / 320.3 without those seconds; P50 identical. Kept (rule set beforehand).
- P50 is ~26-33 ms HIGHER than in January at every load, with the same software. Cause unknown (different day, route or host). So differences of
  this size between architectures measured on different days are NOT meaningful.
- Steady-high run 1 slower (P95 490 ms), cause unknown. Lowest free server memory 125 MB.
- CloudWatch over the whole run (5-min points): CPU average 35.7%, maximum 87.9%; data out 4.30 GB; no surplus CPU credits charged.
  January microservices table value was 8.94% average / 20.5% maximum (monolithic 8.45 / 20.9). Check the January averaging window before comparing.
- Server self-terminated; leftovers destroyed and account verified empty 16 Dec ~10:10.
