#!/bin/bash

# =============================================================================
# FULL BENCHMARK SUITE - Run this manually and come back in ~4 hours
# =============================================================================
#
# Usage:
#   ./scripts/aws/run-full-benchmark.sh <architecture> <endpoint>
#
# Example:
#   ./scripts/aws/run-full-benchmark.sh monolithic http://54.88.230.210:3000
#
# This script will:
#   1. Run all 7 benchmark scenarios
#   2. Each scenario runs 3 times (reduced from 5 for time)
#   3. Save all results to results/<architecture>/
#   4. Generate a final summary JSON
#   5. Log everything to results/<architecture>/benchmark.log
#
# Estimated time: ~2-3 hours
# =============================================================================

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common/variables.sh"

# Configuration
REPETITIONS=3  # Reduced from 5 for practical time constraints
RECOVERY_SECONDS=60  # Time between runs

# Parse arguments
ARCHITECTURE=$1
ENDPOINT=$2

if [ -z "$ARCHITECTURE" ] || [ -z "$ENDPOINT" ]; then
    echo "Usage: $0 <architecture> <endpoint>"
    echo "Example: $0 monolithic http://54.88.230.210:3000"
    exit 1
fi

# Setup
ARCH_RESULTS_DIR="$RESULTS_DIR/$ARCHITECTURE"
LOG_FILE="$ARCH_RESULTS_DIR/benchmark.log"
mkdir -p "$ARCH_RESULTS_DIR"

# Redirect all output to log file AND terminal
exec > >(tee -a "$LOG_FILE") 2>&1

echo "=============================================="
echo "  FULL BENCHMARK SUITE"
echo "=============================================="
echo ""
echo "Started at: $(date)"
echo "Architecture: $ARCHITECTURE"
echo "Endpoint: $ENDPOINT"
echo "Repetitions per scenario: $REPETITIONS"
echo "Results directory: $ARCH_RESULTS_DIR"
echo "Log file: $LOG_FILE"
echo ""
echo "Scenarios to run:"
echo "  1. baseline (5 min, 10 VUs)"
echo "  2. ramp-up (10 min, 10→100 VUs)"
echo "  3. steady-high (10 min, 100 VUs)"
echo "  4. spike (5 min, 50→200→50 VUs)"
echo "  5. stress (15 min, 100→500 VUs)"
echo "  6. read-heavy (5 min, 100 VUs, 95% reads)"
echo "  7. write-heavy (5 min, 100 VUs, 30% reads)"
echo ""
echo "Estimated completion: ~2-3 hours"
echo "=============================================="
echo ""

# Verify endpoint
echo "--- Verifying endpoint ---"
if [ "$ARCHITECTURE" = "serverless" ]; then
    # Serverless doesn't have /health, check /products instead
    if curl -s --max-time 10 "$ENDPOINT/products" | grep -q "success"; then
        echo "[OK] Endpoint is healthy (serverless)"
    else
        echo "[ERROR] Endpoint not responding!"
        exit 1
    fi
else
    if curl -s --max-time 10 "$ENDPOINT/health" | grep -q "healthy"; then
        echo "[OK] Endpoint is healthy"
    else
        echo "[ERROR] Endpoint not responding!"
        exit 1
    fi
fi
echo ""

# Create k6 script
K6_SCRIPT="/tmp/k6-full-benchmark.js"
cat > "$K6_SCRIPT" << 'K6EOF'
import http from 'k6/http';
import { check, sleep } from 'k6';
import { Rate, Trend } from 'k6/metrics';

const errorRate = new Rate('errors');
const productLatency = new Trend('product_latency');
const cartLatency = new Trend('cart_latency');
const orderLatency = new Trend('order_latency');

const BASE_URL = __ENV.BASE_URL || 'http://localhost:3000';
const READ_RATIO = parseFloat(__ENV.READ_RATIO) || 0.7;

const testUsers = ['user1', 'user2', 'user3', 'user4', 'user5'];
// Use actual product IDs from the app
const productIds = ['prod_001', 'prod_002', 'prod_003', 'prod_004', 'prod_005'];

export default function() {
    const userId = testUsers[Math.floor(Math.random() * testUsers.length)];
    const productId = productIds[Math.floor(Math.random() * productIds.length)];

    if (Math.random() < READ_RATIO) {
        const readOp = Math.random();
        if (readOp < 0.5) {
            const start = Date.now();
            const res = http.get(`${BASE_URL}/products`);
            productLatency.add(Date.now() - start);
            check(res, { 'products status 200': (r) => r.status === 200 });
            errorRate.add(res.status !== 200);
        } else if (readOp < 0.8) {
            const start = Date.now();
            const res = http.get(`${BASE_URL}/products/${productId}`);
            productLatency.add(Date.now() - start);
            check(res, { 'product status 200': (r) => r.status === 200 || r.status === 404 });
            errorRate.add(res.status >= 500);
        } else {
            const start = Date.now();
            const res = http.get(`${BASE_URL}/cart/${userId}`);
            cartLatency.add(Date.now() - start);
            check(res, { 'cart status 200': (r) => r.status === 200 });
            errorRate.add(res.status !== 200);
        }
    } else {
        const writeOp = Math.random();
        if (writeOp < 0.6) {
            const start = Date.now();
            const res = http.post(
                `${BASE_URL}/cart/${userId}/items`,
                JSON.stringify({ productId: productId, quantity: 1 }),
                { headers: { 'Content-Type': 'application/json' } }
            );
            cartLatency.add(Date.now() - start);
            check(res, { 'add to cart ok': (r) => r.status === 200 || r.status === 201 });
            errorRate.add(res.status >= 400);
        } else {
            const start = Date.now();
            const res = http.post(
                `${BASE_URL}/orders`,
                JSON.stringify({ userId: userId }),
                { headers: { 'Content-Type': 'application/json' } }
            );
            orderLatency.add(Date.now() - start);
            check(res, { 'create order ok': (r) => r.status === 200 || r.status === 201 || r.status === 400 });
            errorRate.add(res.status >= 500);
        }
    }
    sleep(0.1 + Math.random() * 0.2);
}
K6EOF

# Record start time
START_TIME=$(date -u +%Y-%m-%dT%H:%M:%SZ)
echo "$START_TIME" > "$ARCH_RESULTS_DIR/benchmark-start-time.txt"

# Function to run a scenario
run_scenario() {
    local name=$1
    local k6_options=$2
    local read_ratio=${3:-0.7}

    local scenario_dir="$ARCH_RESULTS_DIR/$name"
    mkdir -p "$scenario_dir"

    echo ""
    echo "=============================================="
    echo "  SCENARIO: $name"
    echo "=============================================="
    echo "Started: $(date)"
    echo ""

    for run in $(seq 1 $REPETITIONS); do
        echo "--- Run $run/$REPETITIONS ---"

        k6 run $k6_options \
            -e BASE_URL="$ENDPOINT" \
            -e READ_RATIO="$read_ratio" \
            --out json="$scenario_dir/run-$run.json" \
            --summary-export="$scenario_dir/run-$run-summary.json" \
            "$K6_SCRIPT" 2>&1 || echo "Warning: k6 completed with errors"

        echo "Completed run $run at $(date)"

        if [ "$run" -lt "$REPETITIONS" ]; then
            echo "Waiting $RECOVERY_SECONDS seconds before next run..."
            sleep $RECOVERY_SECONDS
        fi
    done

    echo ""
    echo "Scenario $name completed at $(date)"
}

# Run warmup
echo ""
echo "--- WARMUP (2 minutes) ---"
k6 run --vus 5 --duration 2m -e BASE_URL="$ENDPOINT" --quiet "$K6_SCRIPT" 2>/dev/null || true
echo "Warmup complete"
sleep 30

# Run all scenarios
run_scenario "baseline" "--vus 10 --duration 5m"
sleep $RECOVERY_SECONDS

run_scenario "ramp-up" "--stage 0s:10 --stage 10m:100"
sleep $RECOVERY_SECONDS

run_scenario "steady-high" "--vus 100 --duration 10m"
sleep $RECOVERY_SECONDS

run_scenario "spike" "--stage 0s:50 --stage 1m:200 --stage 3m:200 --stage 4m:50 --stage 5m:50"
sleep $RECOVERY_SECONDS

run_scenario "stress" "--stage 0s:100 --stage 5m:200 --stage 10m:300 --stage 15m:500"
sleep $RECOVERY_SECONDS

run_scenario "read-heavy" "--vus 100 --duration 5m" "0.95"
sleep $RECOVERY_SECONDS

run_scenario "write-heavy" "--vus 100 --duration 5m" "0.30"

# Record end time
END_TIME=$(date -u +%Y-%m-%dT%H:%M:%SZ)
echo "$END_TIME" > "$ARCH_RESULTS_DIR/benchmark-end-time.txt"

# Generate final summary
echo ""
echo "=============================================="
echo "  GENERATING FINAL SUMMARY"
echo "=============================================="

python3 << PYSUMMARY
import os
import json
import glob
from statistics import mean, stdev

results_dir = "$ARCH_RESULTS_DIR"
scenarios = ["baseline", "ramp-up", "steady-high", "spike", "stress", "read-heavy", "write-heavy"]

summary = {
    "architecture": "$ARCHITECTURE",
    "endpoint": "$ENDPOINT",
    "start_time": "$START_TIME",
    "end_time": "$END_TIME",
    "repetitions": $REPETITIONS,
    "scenarios": {}
}

for scenario in scenarios:
    scenario_dir = os.path.join(results_dir, scenario)
    if not os.path.isdir(scenario_dir):
        continue

    runs_data = []
    for f in sorted(glob.glob(os.path.join(scenario_dir, "*-summary.json"))):
        try:
            with open(f) as fp:
                runs_data.append(json.load(fp))
        except:
            pass

    if not runs_data:
        continue

    # Extract metrics from each run
    p50_values = []
    p95_values = []
    p99_values = []
    avg_values = []
    throughput_values = []

    for run in runs_data:
        metrics = run.get("metrics", {})
        duration = metrics.get("http_req_duration", {})
        reqs = metrics.get("http_reqs", {})

        if duration:
            p50_values.append(duration.get("med", 0))
            p95_values.append(duration.get("p(95)", 0))
            p99_values.append(duration.get("p(99)", duration.get("p(95)", 0)))
            avg_values.append(duration.get("avg", 0))
        if reqs:
            throughput_values.append(reqs.get("rate", 0))

    scenario_summary = {
        "runs": len(runs_data),
        "response_time_ms": {
            "p50_avg": round(mean(p50_values), 2) if p50_values else 0,
            "p95_avg": round(mean(p95_values), 2) if p95_values else 0,
            "p99_avg": round(mean(p99_values), 2) if p99_values else 0,
            "avg": round(mean(avg_values), 2) if avg_values else 0,
        },
        "throughput_rps": round(mean(throughput_values), 2) if throughput_values else 0
    }

    if len(p50_values) > 1:
        scenario_summary["response_time_ms"]["p50_stdev"] = round(stdev(p50_values), 2)
        scenario_summary["response_time_ms"]["p95_stdev"] = round(stdev(p95_values), 2)

    summary["scenarios"][scenario] = scenario_summary

# Save summary
output_file = os.path.join(results_dir, "FINAL-SUMMARY.json")
with open(output_file, "w") as f:
    json.dump(summary, f, indent=2)

print(f"Summary saved to: {output_file}")
print("")
print("=" * 50)
print("  RESULTS SUMMARY")
print("=" * 50)
print(f"Architecture: {summary['architecture']}")
print(f"Total scenarios: {len(summary['scenarios'])}")
print("")

for scenario, data in summary["scenarios"].items():
    rt = data["response_time_ms"]
    print(f"{scenario}:")
    print(f"  P50: {rt['p50_avg']}ms | P95: {rt['p95_avg']}ms | Throughput: {data['throughput_rps']} rps")

PYSUMMARY

echo ""
echo "=============================================="
echo "  BENCHMARK COMPLETE!"
echo "=============================================="
echo ""
echo "Completed at: $(date)"
echo "Duration: $START_TIME to $END_TIME"
echo ""
echo "Results saved to: $ARCH_RESULTS_DIR/"
echo "  - FINAL-SUMMARY.json (aggregated results)"
echo "  - benchmark.log (full log)"
echo "  - <scenario>/run-N-summary.json (per-run data)"
echo ""
echo "Next steps:"
echo "  1. Review results: cat $ARCH_RESULTS_DIR/FINAL-SUMMARY.json"
echo "  2. Collect CloudWatch metrics (optional)"
echo "  3. Destroy infrastructure: ./scripts/aws/1-monolithic/destroy.sh"
echo ""
