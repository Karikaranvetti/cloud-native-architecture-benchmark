#!/bin/bash

# Collect CloudWatch metrics for a given architecture
# Usage: ./collect-metrics.sh <architecture> <start_time> <end_time>

set -e
to_epoch() { python3 -c 'import sys,datetime; print(int(datetime.datetime.fromisoformat(sys.argv[1].replace("Z","+00:00")).timestamp()))' "$1"; }  # portable (macOS + Linux) replacement for GNU date -d


ARCHITECTURE=$1
START_TIME=$2
END_TIME=$3
REGION=${AWS_REGION:-us-east-1}

PROJECT_ROOT="$(cd "$(dirname "$0")/../../../" && pwd)"
# Nov 2026 fix: this line used to hard-code results/<arch>, ignoring RESULTS_DIR, which overwrote the
# January CloudWatch files on 29 Nov (restored from backup). Now honours RESULTS_DIR and refuses the January folder.
RESULTS_DIR="${RESULTS_DIR:-$PROJECT_ROOT/results}/$ARCHITECTURE"
if [ "$RESULTS_DIR" = "$PROJECT_ROOT/results/$ARCHITECTURE" ] && [ "${ALLOW_ORIGINAL_RESULTS:-0}" != "1" ]; then
    echo "[ABORT] Refusing to write into the original results folder $RESULTS_DIR"
    echo "        Set RESULTS_DIR (e.g. RESULTS_DIR=\$PWD/results-rerun) or ALLOW_ORIGINAL_RESULTS=1 deliberately."
    exit 1
fi

if [ -z "$ARCHITECTURE" ] || [ -z "$START_TIME" ] || [ -z "$END_TIME" ]; then
    echo "Usage: $0 <architecture> <start_time> <end_time>"
    echo "  architecture: monolithic | microservices | service-mesh | serverless"
    echo "  start_time: ISO8601 format (e.g., 2024-01-09T10:00:00Z)"
    echo "  end_time: ISO8601 format (e.g., 2024-01-09T12:00:00Z)"
    exit 1
fi

mkdir -p "$RESULTS_DIR"

echo "=== Collecting CloudWatch Metrics for $ARCHITECTURE ==="
echo "Region: $REGION"
echo "Time Range: $START_TIME to $END_TIME"
echo ""

# Function to get metric statistics
get_metric() {
    local namespace=$1
    local metric_name=$2
    local dimensions=$3
    local output_file=$4

    echo "  Fetching $metric_name..."

    aws cloudwatch get-metric-statistics \
        --namespace "$namespace" \
        --metric-name "$metric_name" \
        --dimensions $dimensions \
        --start-time "$START_TIME" \
        --end-time "$END_TIME" \
        --period 60 \
        --statistics Average Minimum Maximum Sum \
        --region "$REGION" \
        --output json > "$output_file" 2>/dev/null || echo "    (no data)"
}

case $ARCHITECTURE in
    "monolithic")
        echo "--- EC2 Metrics ---"

        # Get EC2 instance ID (assumes tag Name=benchmark-monolithic)
        INSTANCE_ID=$(aws ec2 describe-instances \
            --filters "Name=tag:Name,Values=benchmark-monolithic" "Name=instance-state-name,Values=running" \
            --query "Reservations[0].Instances[0].InstanceId" \
            --output text --region "$REGION" 2>/dev/null)

        if [ "$INSTANCE_ID" != "None" ] && [ -n "$INSTANCE_ID" ]; then
            echo "  Instance ID: $INSTANCE_ID"

            get_metric "AWS/EC2" "CPUUtilization" "Name=InstanceId,Value=$INSTANCE_ID" \
                "$RESULTS_DIR/cloudwatch-cpu.json"

            get_metric "AWS/EC2" "NetworkIn" "Name=InstanceId,Value=$INSTANCE_ID" \
                "$RESULTS_DIR/cloudwatch-network-in.json"

            get_metric "AWS/EC2" "NetworkOut" "Name=InstanceId,Value=$INSTANCE_ID" \
                "$RESULTS_DIR/cloudwatch-network-out.json"
        else
            echo "  No running EC2 instance found with tag benchmark-monolithic"
        fi
        ;;

    "microservices")
        echo "--- ECS Metrics ---"

        CLUSTER_NAME="benchmark-cluster"
        SERVICES=("catalog-service" "cart-service" "order-service")

        for SERVICE in "${SERVICES[@]}"; do
            echo "  Service: $SERVICE"

            get_metric "AWS/ECS" "CPUUtilization" \
                "Name=ClusterName,Value=$CLUSTER_NAME Name=ServiceName,Value=$SERVICE" \
                "$RESULTS_DIR/cloudwatch-$SERVICE-cpu.json"

            get_metric "AWS/ECS" "MemoryUtilization" \
                "Name=ClusterName,Value=$CLUSTER_NAME Name=ServiceName,Value=$SERVICE" \
                "$RESULTS_DIR/cloudwatch-$SERVICE-memory.json"
        done
        ;;

    "service-mesh")
        echo "--- EKS Metrics ---"
        echo "  Note: For detailed Istio metrics, use Prometheus export"

        # EKS cluster metrics are limited in CloudWatch
        # Most metrics come from Prometheus/Istio telemetry

        CLUSTER_NAME="benchmark-eks"

        # Get node group metrics
        NODE_GROUP=$(aws eks list-nodegroups --cluster-name "$CLUSTER_NAME" \
            --query "nodegroups[0]" --output text --region "$REGION" 2>/dev/null || echo "")

        if [ -n "$NODE_GROUP" ]; then
            echo "  Node Group: $NODE_GROUP"
            echo "  CloudWatch Container Insights metrics (if enabled)"
        fi

        # Export Istio metrics from Prometheus if available
        PROMETHEUS_POD=$(kubectl get pods -n istio-system -l app=prometheus \
            -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")

        if [ -n "$PROMETHEUS_POD" ]; then
            echo "  Exporting Istio/Prometheus metrics..."

            # Query key Istio metrics
            kubectl exec -n istio-system "$PROMETHEUS_POD" -- \
                wget -qO- 'http://localhost:9090/api/v1/query?query=istio_request_duration_milliseconds_bucket' \
                > "$RESULTS_DIR/istio-request-duration.json" 2>/dev/null || true

            kubectl exec -n istio-system "$PROMETHEUS_POD" -- \
                wget -qO- 'http://localhost:9090/api/v1/query?query=container_cpu_usage_seconds_total{container=~"istio-proxy.*"}' \
                > "$RESULTS_DIR/istio-sidecar-cpu.json" 2>/dev/null || true

            kubectl exec -n istio-system "$PROMETHEUS_POD" -- \
                wget -qO- 'http://localhost:9090/api/v1/query?query=container_memory_usage_bytes{container=~"istio-proxy.*"}' \
                > "$RESULTS_DIR/istio-sidecar-memory.json" 2>/dev/null || true
        fi
        ;;

    "serverless")
        echo "--- Lambda Metrics ---"

        FUNCTIONS=("benchmark-catalog" "benchmark-cart" "benchmark-orders")

        for FUNC in "${FUNCTIONS[@]}"; do
            echo "  Function: $FUNC"

            get_metric "AWS/Lambda" "Duration" "Name=FunctionName,Value=$FUNC" \
                "$RESULTS_DIR/cloudwatch-$FUNC-duration.json"

            get_metric "AWS/Lambda" "Invocations" "Name=FunctionName,Value=$FUNC" \
                "$RESULTS_DIR/cloudwatch-$FUNC-invocations.json"

            get_metric "AWS/Lambda" "Errors" "Name=FunctionName,Value=$FUNC" \
                "$RESULTS_DIR/cloudwatch-$FUNC-errors.json"

            get_metric "AWS/Lambda" "ConcurrentExecutions" "Name=FunctionName,Value=$FUNC" \
                "$RESULTS_DIR/cloudwatch-$FUNC-concurrent.json"

            get_metric "AWS/Lambda" "Throttles" "Name=FunctionName,Value=$FUNC" \
                "$RESULTS_DIR/cloudwatch-$FUNC-throttles.json"
        done

        echo ""
        echo "--- API Gateway Metrics ---"

        # Get API Gateway ID
        API_ID=$(aws apigateway get-rest-apis \
            --query "items[?name=='benchmark-api'].id" \
            --output text --region "$REGION" 2>/dev/null)

        if [ -n "$API_ID" ]; then
            echo "  API ID: $API_ID"

            get_metric "AWS/ApiGateway" "Latency" "Name=ApiName,Value=benchmark-api Name=Stage,Value=prod" \
                "$RESULTS_DIR/cloudwatch-api-latency.json"

            get_metric "AWS/ApiGateway" "Count" "Name=ApiName,Value=benchmark-api Name=Stage,Value=prod" \
                "$RESULTS_DIR/cloudwatch-api-count.json"

            get_metric "AWS/ApiGateway" "4XXError" "Name=ApiName,Value=benchmark-api Name=Stage,Value=prod" \
                "$RESULTS_DIR/cloudwatch-api-4xx.json"

            get_metric "AWS/ApiGateway" "5XXError" "Name=ApiName,Value=benchmark-api Name=Stage,Value=prod" \
                "$RESULTS_DIR/cloudwatch-api-5xx.json"
        fi

        echo ""
        echo "--- Cold Start Analysis ---"

        # Query CloudWatch Logs Insights for cold start data
        for FUNC in "${FUNCTIONS[@]}"; do
            echo "  Analyzing cold starts for $FUNC..."

            LOG_GROUP="/aws/lambda/$FUNC"

            aws logs start-query \
                --log-group-name "$LOG_GROUP" \
                --start-time $(to_epoch "$START_TIME") \
                --end-time $(to_epoch "$END_TIME") \
                --query-string 'filter @type = "REPORT" | fields @timestamp, @duration, @billedDuration, @memorySize, @maxMemoryUsed | filter ispresent(@initDuration) | stats count() as coldStarts, avg(@initDuration) as avgColdStart, min(@initDuration) as minColdStart, max(@initDuration) as maxColdStart, pct(@initDuration, 50) as p50ColdStart, pct(@initDuration, 95) as p95ColdStart, pct(@initDuration, 99) as p99ColdStart' \
                --region "$REGION" \
                > "$RESULTS_DIR/coldstart-query-$FUNC.json" 2>/dev/null || echo "    (no cold start data)"
        done
        ;;

    *)
        echo "Unknown architecture: $ARCHITECTURE"
        exit 1
        ;;
esac

echo ""
echo "=== Metrics Collection Complete ==="
echo "Results saved to: $RESULTS_DIR/"
ls -la "$RESULTS_DIR"/*.json 2>/dev/null || echo "No JSON files generated"
