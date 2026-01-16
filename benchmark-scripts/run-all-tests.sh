#!/bin/bash

# Run all benchmark tests for a specific architecture
# Usage: ./run-all-tests.sh <architecture> <base_url>

ARCHITECTURE=$1
BASE_URL=$2
RUNS=${3:-5}

if [ -z "$ARCHITECTURE" ] || [ -z "$BASE_URL" ]; then
    echo "Usage: ./run-all-tests.sh <architecture> <base_url> [runs]"
    echo "  architecture: monolithic, microservices, service-mesh, serverless"
    echo "  runs: number of test repetitions (default: 5)"
    exit 1
fi

mkdir -p results/${ARCHITECTURE}

SCENARIOS=("baseline" "ramp-up" "steady-high" "spike" "stress")

for scenario in "${SCENARIOS[@]}"; do
    echo "=========================================="
    echo "Running ${scenario} test for ${ARCHITECTURE}"
    echo "=========================================="

    for run in $(seq 1 $RUNS); do
        echo "--- Run ${run}/${RUNS} ---"

        k6 run \
            -e BASE_URL=${BASE_URL} \
            -e ARCHITECTURE=${ARCHITECTURE} \
            --out json=results/${ARCHITECTURE}/${scenario}_run${run}.json \
            ${scenario}.js

        echo "Cooling down for 60 seconds..."
        sleep 60
    done
done

echo "All tests completed! Results in results/${ARCHITECTURE}/"
