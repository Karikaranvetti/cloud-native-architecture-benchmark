#!/bin/bash

# Universal Benchmark Runner for all architectures
# Runs k6 test scenarios as defined in EXPERIMENT_PLAN.md

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/common/variables.sh"

# Configuration
REPETITIONS=${REPETITIONS:-5}
WARMUP_DURATION="2m"
COOLDOWN_DURATION="1m"
RECOVERY_PERIOD=300  # 5 minutes between scenarios

usage() {
    echo "Usage: $0 <architecture> <endpoint> [scenario]"
    echo ""
    echo "Arguments:"
    echo "  architecture   One of: monolithic, microservices, service-mesh, serverless"
    echo "  endpoint       Base URL of the deployed service (e.g., http://localhost:3000)"
    echo "  scenario       Optional: Run specific scenario only"
    echo ""
    echo "Scenarios:"
    echo "  baseline       5 min, 10 VUs constant"
    echo "  ramp-up        10 min, 10 → 100 VUs"
    echo "  steady-high    10 min, 100 VUs constant"
    echo "  spike          5 min, 50 → 200 → 50 VUs"
    echo "  stress         Until failure, 100 → 500 VUs"
    echo "  read-heavy     5 min, 100 VUs, 95% read"
    echo "  write-heavy    5 min, 100 VUs, 30% read"
    echo "  all            Run all scenarios (default)"
    echo ""
    echo "Environment Variables:"
    echo "  REPETITIONS    Number of test repetitions (default: 5)"
    echo ""
    echo "Examples:"
    echo "  $0 monolithic http://ec2-ip:3000"
    echo "  $0 microservices http://alb-url baseline"
    echo "  $0 serverless https://api-gw-url all"
    exit 1
}

# Parse arguments
ARCHITECTURE=$1
ENDPOINT=$2
SCENARIO=${3:-all}

if [ -z "$ARCHITECTURE" ] || [ -z "$ENDPOINT" ]; then
    usage
fi

# Validate architecture
case $ARCHITECTURE in
    monolithic|microservices|service-mesh|service-mesh-baseline|serverless) ;;
    *) echo "Error: Invalid architecture '$ARCHITECTURE'"; usage ;;
esac

# Create results directory
ARCH_RESULTS_DIR="$RESULTS_DIR/$ARCHITECTURE"
mkdir -p "$ARCH_RESULTS_DIR"

echo "=============================================="
echo "  Cloud Benchmark Runner"
echo "=============================================="
echo ""
echo "Architecture: $ARCHITECTURE"
echo "Endpoint:     $ENDPOINT"
echo "Scenario:     $SCENARIO"
echo "Repetitions:  $REPETITIONS"
echo "Results Dir:  $ARCH_RESULTS_DIR"
echo ""

# Verify endpoint is accessible
echo "--- Verifying endpoint ---"
if ! curl -s --max-time 10 "$ENDPOINT/products" >/dev/null 2>&1; then
    echo "Warning: Endpoint not responding. Waiting 30 seconds..."
    sleep 30
    if ! curl -s --max-time 10 "$ENDPOINT/products" >/dev/null 2>&1; then
        echo "Error: Endpoint $ENDPOINT is not accessible"
        exit 1
    fi
fi
echo "Endpoint is accessible"
echo ""

# K6 test script directory
K6_DIR="$PROJECT_ROOT/load-tests/k6"

# Function to run a single test
run_test() {
    local scenario=$1
    local run_number=$2
    local output_dir="$ARCH_RESULTS_DIR/$scenario"

    mkdir -p "$output_dir"

    echo ""
    echo "--- Running $scenario (Run $run_number/$REPETITIONS) ---"
    echo "Start time: $(date)"

    local output_file="$output_dir/run-$run_number.json"
    local summary_file="$output_dir/run-$run_number-summary.json"

    # Select k6 script based on scenario
    local k6_script=""
    local k6_options=""

    case $scenario in
        baseline)
            k6_options="--vus 10 --duration 5m"
            ;;
        ramp-up)
            k6_options="--stage 0s:10 --stage 10m:100"
            ;;
        steady-high)
            k6_options="--vus 100 --duration 10m"
            ;;
        spike)
            k6_options="--stage 0s:50 --stage 1m:200 --stage 3m:200 --stage 4m:50 --stage 5m:50"
            ;;
        stress)
            k6_options="--stage 0s:100 --stage 5m:200 --stage 10m:300 --stage 15m:400 --stage 20m:500"
            ;;
        read-heavy)
            k6_options="--vus 100 --duration 5m -e READ_RATIO=0.95"
            ;;
        write-heavy)
            k6_options="--vus 100 --duration 5m -e READ_RATIO=0.30"
            ;;
    esac

    # Check if we have the k6 test script
    if [ -f "$K6_DIR/scenarios/$scenario.js" ]; then
        k6_script="$K6_DIR/scenarios/$scenario.js"
    elif [ -f "$K6_DIR/benchmark.js" ]; then
        k6_script="$K6_DIR/benchmark.js"
    else
        # Create inline k6 script
        k6_script="/tmp/k6-benchmark.js"
        create_k6_script "$k6_script"
    fi

    # Run k6
    k6 run \
        $k6_options \
        -e BASE_URL="$ENDPOINT" \
        -e ARCHITECTURE="$ARCHITECTURE" \
        -e SCENARIO="$scenario" \
        --out json="$output_file" \
        --summary-export="$summary_file" \
        "$k6_script" || {
            echo "Warning: k6 test completed with errors"
        }

    echo "End time: $(date)"
    echo "Results: $output_file"
}

# Function to create k6 script if not exists
create_k6_script() {
    local script_path=$1

    cat > "$script_path" << 'K6SCRIPT'
import http from 'k6/http';
import { check, sleep } from 'k6';
import { Rate, Trend } from 'k6/metrics';

// Custom metrics
const errorRate = new Rate('errors');
const productLatency = new Trend('product_latency');
const cartLatency = new Trend('cart_latency');
const orderLatency = new Trend('order_latency');

// Configuration from environment
const BASE_URL = __ENV.BASE_URL || 'http://localhost:3000';
const READ_RATIO = parseFloat(__ENV.READ_RATIO) || 0.7;

// Test data
const testUsers = ['user1', 'user2', 'user3', 'user4', 'user5'];
const productIds = ['prod-1', 'prod-2', 'prod-3', 'prod-4', 'prod-5'];

export default function() {
    const userId = testUsers[Math.floor(Math.random() * testUsers.length)];
    const productId = productIds[Math.floor(Math.random() * productIds.length)];

    // Decide read or write based on ratio
    if (Math.random() < READ_RATIO) {
        // Read operations
        const readOp = Math.random();

        if (readOp < 0.5) {
            // Get products
            const start = Date.now();
            const res = http.get(`${BASE_URL}/products`);
            productLatency.add(Date.now() - start);
            check(res, { 'products status 200': (r) => r.status === 200 });
            errorRate.add(res.status !== 200);
        } else if (readOp < 0.8) {
            // Get single product
            const start = Date.now();
            const res = http.get(`${BASE_URL}/products/${productId}`);
            productLatency.add(Date.now() - start);
            check(res, { 'product status 200': (r) => r.status === 200 || r.status === 404 });
            errorRate.add(res.status >= 500);
        } else {
            // Get cart
            const start = Date.now();
            const res = http.get(`${BASE_URL}/cart/${userId}`);
            cartLatency.add(Date.now() - start);
            check(res, { 'cart status 200': (r) => r.status === 200 });
            errorRate.add(res.status !== 200);
        }
    } else {
        // Write operations
        const writeOp = Math.random();

        if (writeOp < 0.6) {
            // Add item to cart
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
            // Create order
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
K6SCRIPT
}

# Function to run warmup
run_warmup() {
    echo ""
    echo "--- Running warmup ($WARMUP_DURATION) ---"

    k6 run \
        --vus 5 \
        --duration "$WARMUP_DURATION" \
        -e BASE_URL="$ENDPOINT" \
        --quiet \
        "/tmp/k6-benchmark.js" 2>/dev/null || true

    echo "Warmup complete"
}

# Function to wait for cooldown
wait_cooldown() {
    echo ""
    echo "--- Cooldown period ($COOLDOWN_DURATION) ---"
    sleep 60
}

# Function to wait for recovery
wait_recovery() {
    echo ""
    echo "--- Recovery period ($RECOVERY_PERIOD seconds) ---"
    sleep $RECOVERY_PERIOD
}

# Create k6 script
create_k6_script "/tmp/k6-benchmark.js"

# Define scenarios to run
if [ "$SCENARIO" = "all" ]; then
    SCENARIOS=("baseline" "ramp-up" "steady-high" "spike" "stress" "read-heavy" "write-heavy")
else
    SCENARIOS=("$SCENARIO")
fi

# Record test start time
TEST_START_TIME=$(date -u +%Y-%m-%dT%H:%M:%SZ)
echo "$TEST_START_TIME" > "$ARCH_RESULTS_DIR/test-start-time.txt"

# Run warmup before first test
run_warmup

# Main test loop
for scenario in "${SCENARIOS[@]}"; do
    echo ""
    echo "=============================================="
    echo "  Scenario: $scenario"
    echo "=============================================="

    for run in $(seq 1 $REPETITIONS); do
        run_test "$scenario" "$run"

        # Cooldown after each run
        wait_cooldown

        # Recovery period between runs (except after last run)
        if [ "$run" -lt "$REPETITIONS" ]; then
            echo "Waiting 60 seconds before next run..."
            sleep 60
        fi
    done

    # Recovery period between scenarios
    if [ "$scenario" != "${SCENARIOS[-1]}" ]; then
        wait_recovery
    fi
done

# Record test end time
TEST_END_TIME=$(date -u +%Y-%m-%dT%H:%M:%SZ)
echo "$TEST_END_TIME" > "$ARCH_RESULTS_DIR/test-end-time.txt"

# Generate summary
echo ""
echo "=============================================="
echo "  Generating Summary"
echo "=============================================="

python3 << PYSUMMARY
import os
import json
import glob

results_dir = "$ARCH_RESULTS_DIR"
summary = {
    "architecture": "$ARCHITECTURE",
    "endpoint": "$ENDPOINT",
    "test_start": "$TEST_START_TIME",
    "test_end": "$TEST_END_TIME",
    "scenarios": {}
}

for scenario in ${SCENARIOS[@]+"${SCENARIOS[@]}"}.split():
    scenario_dir = os.path.join(results_dir, scenario.strip('"'))
    if not os.path.isdir(scenario_dir):
        continue

    scenario_data = {"runs": []}

    for summary_file in sorted(glob.glob(os.path.join(scenario_dir, "*-summary.json"))):
        try:
            with open(summary_file) as f:
                run_data = json.load(f)
                scenario_data["runs"].append(run_data)
        except Exception as e:
            print(f"Error reading {summary_file}: {e}")

    if scenario_data["runs"]:
        # Calculate aggregate statistics
        http_req_durations = []
        for run in scenario_data["runs"]:
            if "metrics" in run and "http_req_duration" in run["metrics"]:
                http_req_durations.append(run["metrics"]["http_req_duration"])

        if http_req_durations:
            scenario_data["aggregate"] = {
                "avg_p50": sum(d.get("med", 0) for d in http_req_durations) / len(http_req_durations),
                "avg_p95": sum(d.get("p(95)", 0) for d in http_req_durations) / len(http_req_durations),
                "avg_p99": sum(d.get("p(99)", 0) for d in http_req_durations) / len(http_req_durations),
            }

    summary["scenarios"][scenario.strip('"')] = scenario_data

# Save summary
with open(os.path.join(results_dir, "benchmark-summary.json"), "w") as f:
    json.dump(summary, f, indent=2)

print(f"Summary saved to {results_dir}/benchmark-summary.json")
PYSUMMARY

echo ""
echo "=============================================="
echo "  Benchmark Complete"
echo "=============================================="
echo ""
echo "Architecture: $ARCHITECTURE"
echo "Results:      $ARCH_RESULTS_DIR/"
echo ""
echo "Files generated:"
ls -la "$ARCH_RESULTS_DIR/"
echo ""
echo "Next steps:"
echo "  1. Review results in $ARCH_RESULTS_DIR/"
echo "  2. Collect CloudWatch metrics:"
echo "     ./scripts/aws/common/collect-metrics.sh $ARCHITECTURE $TEST_START_TIME $TEST_END_TIME"
echo "  3. Destroy infrastructure when done"
