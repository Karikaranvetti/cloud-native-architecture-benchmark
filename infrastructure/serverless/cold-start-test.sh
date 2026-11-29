#!/bin/bash

# Cold Start Testing for Serverless Architecture
# Tests Lambda cold start latency across different memory configurations

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/../common/variables.sh"

STACK_NAME="cloud-benchmark-serverless"

echo "=============================================="
echo "  Serverless Cold Start Analysis"
echo "=============================================="
echo ""

# Memory configurations to test (MB)
# Nov 2026: overridable, e.g. COLD_START_MEMORY="256 512 1024" to resume after an interruption
MEMORY_CONFIGS=(${COLD_START_MEMORY:-128 256 512 1024})

# Number of cold start samples per configuration
SAMPLES=10

# Get current API URL
API_URL=$(aws cloudformation describe-stacks \
    --stack-name "$STACK_NAME" \
    --query "Stacks[0].Outputs[?OutputKey=='ApiUrl'].OutputValue" \
    --output text \
    --region "$AWS_REGION" 2>/dev/null)

if [ -z "$API_URL" ]; then
    echo "Error: Could not find serverless deployment. Run deploy.sh first."
    exit 1
fi

echo "API URL: $API_URL"
echo "Memory configs: ${MEMORY_CONFIGS[*]} MB"
echo "Samples per config: $SAMPLES"
echo ""

# Create results directory
# Nov 2026 fix: export so the summary step below writes HERE (it previously fell back to the
# January folder results/serverless/cold-start and would have overwritten it).
export COLD_START_DIR="$RESULTS_DIR/serverless/cold-start"
if [ -f "$COLD_START_DIR/summary.json" ]; then
    echo "[ABORT] $COLD_START_DIR already contains results (summary.json). Refusing to overwrite."
    echo "        Set RESULTS_DIR to a new folder, e.g. RESULTS_DIR=\$PWD/results-rerun"
    exit 1
fi
mkdir -p "$COLD_START_DIR"

# Function to force cold start by updating function configuration
# Nov 2026 fix: setting the SAME memory size again does not create a new function version, so
# samples 2..N at one memory size were warm. We now also change a harmless env var (COLD_START_NONCE)
# on every sample, merged with the function's existing env vars, which always forces a new container.
force_cold_start() {
    local func_name=$1
    local memory=$2

    local env_json
    env_json=$(aws lambda get-function-configuration \
        --function-name "$func_name" --region "$AWS_REGION" \
        --query 'Environment.Variables' --output json | python3 -c '
import json, sys, time
v = json.load(sys.stdin) or {}
v["COLD_START_NONCE"] = str(time.time_ns())
print(json.dumps({"Variables": v}))')

    # Update memory configuration + nonce (this invalidates existing containers)
    aws lambda update-function-configuration \
        --function-name "$func_name" \
        --memory-size "$memory" \
        --environment "$env_json" \
        --region "$AWS_REGION" \
        --output text >/dev/null

    # Wait for update to complete
    aws lambda wait function-updated \
        --function-name "$func_name" \
        --region "$AWS_REGION"

    # Wait additional time to ensure containers are terminated
    sleep 5
}

# Function to invoke and measure cold start
measure_cold_start() {
    local func_name=$1
    local endpoint=$2

    # Invoke via API Gateway and measure total time
    # Nov 2026 fix: remember the request time (epoch ms) so we read THIS request's log line.
    local start_ms=$(python3 -c 'import time; print(int(time.time()*1000) - 1000)')
    local response=$(curl -s -w "\n%{time_total}" "$endpoint" 2>/dev/null)

    # Extract timing from curl
    local total_time=$(echo "$response" | tail -1)

    # Query CloudWatch Logs for init duration
    local log_group="/aws/lambda/$func_name"
    local init_duration=""

    # Nov 2026 fix: the old query had no --start-time and returned the OLDEST REPORT line, so every
    # sample got the same stale value; it also used `grep -P` (not available on macOS).
    # Now: only REPORT lines at/after this request, parsed with Python; retry while logs arrive.
    for attempt in 1 2 3 4 5 6; do
        sleep 3
        init_duration=$(aws logs filter-log-events \
            --log-group-name "$log_group" \
            --start-time "$start_ms" \
            --filter-pattern '"REPORT RequestId"' \
            --region "$AWS_REGION" \
            --query 'events[].message' \
            --output json 2>/dev/null | python3 -c '
import json, re, sys
try:
    msgs = json.load(sys.stdin) or []
except Exception:
    msgs = []
vals = [m.group(1) for m in (re.search(r"Init Duration: ([0-9.]+)", x) for x in msgs) if m]
# "" = log not delivered yet (retry); "warm" = request was served by a warm container (no init)
print(vals[0] if vals else ("warm" if msgs else ""))')
        [ -n "$init_duration" ] && break
    done

    echo "$total_time,$init_duration"
}

# Main test loop
for MEMORY in "${MEMORY_CONFIGS[@]}"; do
    echo ""
    echo "=============================================="
    echo "  Testing with $MEMORY MB memory"
    echo "=============================================="

    RESULTS_FILE="$COLD_START_DIR/${MEMORY}mb.csv"
    echo "sample,function,total_time_s,init_duration_ms" > "$RESULTS_FILE"

    for FUNC in catalog cart orders; do
        FUNC_NAME="benchmark-$FUNC"

        case $FUNC in
            catalog) ENDPOINT="$API_URL/products" ;;
            cart) ENDPOINT="$API_URL/cart/test-user" ;;
            orders) ENDPOINT="$API_URL/orders/user/test-user" ;;
        esac

        echo ""
        echo "Testing $FUNC_NAME ($SAMPLES samples)..."

        for i in $(seq 1 $SAMPLES); do
            # Force cold start
            echo "  Sample $i/$SAMPLES - forcing cold start..."
            force_cold_start "$FUNC_NAME" "$MEMORY"

            # Measure cold start
            RESULT=$(measure_cold_start "$FUNC_NAME" "$ENDPOINT")
            TOTAL_TIME=$(echo "$RESULT" | cut -d',' -f1)
            INIT_DURATION=$(echo "$RESULT" | cut -d',' -f2)

            echo "    Total: ${TOTAL_TIME}s, Init: ${INIT_DURATION}ms"
            echo "$i,$FUNC,$TOTAL_TIME,$INIT_DURATION" >> "$RESULTS_FILE"

            # Small delay between samples
            sleep 2
        done
    done

    # Calculate statistics for this memory config
    echo ""
    echo "--- Statistics for $MEMORY MB ---"
    python3 << PYSTATS
import csv
import statistics

data = []
with open('$RESULTS_FILE', 'r') as f:
    reader = csv.DictReader(f)
    for row in reader:
        if row['init_duration_ms']:
            try:
                data.append(float(row['init_duration_ms']))
            except:
                pass

if data:
    print(f"  Count: {len(data)}")
    print(f"  Min: {min(data):.2f} ms")
    print(f"  Mean: {statistics.mean(data):.2f} ms")
    print(f"  Median: {statistics.median(data):.2f} ms")
    if len(data) > 1:
        print(f"  Stdev: {statistics.stdev(data):.2f} ms")
    print(f"  Max: {max(data):.2f} ms")

    # P50, P95, P99
    sorted_data = sorted(data)
    p50 = sorted_data[int(len(sorted_data) * 0.50)]
    p95 = sorted_data[int(len(sorted_data) * 0.95)] if len(sorted_data) >= 20 else sorted_data[-1]
    p99 = sorted_data[int(len(sorted_data) * 0.99)] if len(sorted_data) >= 100 else sorted_data[-1]
    print(f"  P50: {p50:.2f} ms")
    print(f"  P95: {p95:.2f} ms")
    print(f"  P99: {p99:.2f} ms")
else:
    print("  No init duration data collected")
PYSTATS
done

# Reset functions to default memory (256 MB)
echo ""
echo "--- Resetting functions to default memory (256 MB) ---"
for FUNC in catalog cart orders; do
    force_cold_start "benchmark-$FUNC" 256
done

# Generate summary report
echo ""
echo "--- Generating summary report ---"

python3 << 'PYSUMMARY'
import csv
import json
import os
import statistics

results_dir = os.environ.get('COLD_START_DIR', 'results/serverless/cold-start')
memory_configs = [128, 256, 512, 1024]

summary = {}

for mem in memory_configs:
    filepath = f"{results_dir}/{mem}mb.csv"
    if not os.path.exists(filepath):
        continue

    data = []
    with open(filepath, 'r') as f:
        reader = csv.DictReader(f)
        for row in reader:
            if row['init_duration_ms']:
                try:
                    data.append(float(row['init_duration_ms']))
                except:
                    pass

    if data:
        sorted_data = sorted(data)
        summary[f"{mem}mb"] = {
            "count": len(data),
            "min": round(min(data), 2),
            "mean": round(statistics.mean(data), 2),
            "p50": round(sorted_data[int(len(sorted_data) * 0.50)], 2),
            "p95": round(sorted_data[int(len(sorted_data) * 0.95)] if len(sorted_data) >= 20 else sorted_data[-1], 2),
            "p99": round(sorted_data[int(len(sorted_data) * 0.99)] if len(sorted_data) >= 100 else sorted_data[-1], 2),
            "max": round(max(data), 2)
        }

# Save summary
with open(f"{results_dir}/summary.json", 'w') as f:
    json.dump(summary, f, indent=2)

print(json.dumps(summary, indent=2))
PYSUMMARY

echo ""
echo "=============================================="
echo "  Cold Start Analysis Complete"
echo "=============================================="
echo ""
echo "Results saved to: $COLD_START_DIR/"
ls -la "$COLD_START_DIR/"
echo ""
echo "Summary saved to: $COLD_START_DIR/summary.json"
