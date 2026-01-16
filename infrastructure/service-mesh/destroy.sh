#!/bin/bash

# Destroy Service Mesh Architecture from AWS EKS
# CRITICAL: Run this IMMEDIATELY after completing benchmarks!
# EKS costs ~$0.10/hour + EC2 node costs

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/../common/variables.sh"

echo "=============================================="
echo "  DESTROYING Service Mesh Architecture"
echo "  (EKS + Istio)"
echo "=============================================="
echo ""
echo "This will destroy the EKS cluster and all resources."
echo ""

# Record end time
if [ -d "$RESULTS_DIR/service-mesh" ]; then
    echo "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$RESULTS_DIR/service-mesh/deploy-end-time.txt"

    # Collect final metrics
    echo "--- Collecting final metrics ---"
    START_TIME=$(cat "$RESULTS_DIR/service-mesh/deploy-start-time.txt" 2>/dev/null || echo "")
    END_TIME=$(date -u +%Y-%m-%dT%H:%M:%SZ)

    if [ -n "$START_TIME" ]; then
        "$SCRIPT_DIR/../common/collect-metrics.sh" service-mesh "$START_TIME" "$END_TIME" || true
    fi

    # Export Istio metrics before destruction
    echo "--- Exporting Istio metrics ---"
    PROMETHEUS_POD=$(kubectl get pods -n istio-system -l app=prometheus -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
    if [ -n "$PROMETHEUS_POD" ]; then
        echo "Exporting request duration metrics..."
        kubectl exec -n istio-system "$PROMETHEUS_POD" -- \
            wget -qO- 'http://localhost:9090/api/v1/query?query=histogram_quantile(0.95,sum(rate(istio_request_duration_milliseconds_bucket[5m]))by(le,destination_service))' \
            > "$RESULTS_DIR/service-mesh/istio-p95-latency.json" 2>/dev/null || true

        echo "Exporting sidecar resource metrics..."
        kubectl exec -n istio-system "$PROMETHEUS_POD" -- \
            wget -qO- 'http://localhost:9090/api/v1/query?query=container_memory_usage_bytes{container="istio-proxy"}' \
            > "$RESULTS_DIR/service-mesh/istio-sidecar-memory.json" 2>/dev/null || true
    fi
fi

# Delete Kubernetes resources first
echo ""
echo "--- Deleting Kubernetes resources ---"
kubectl delete namespace benchmark --ignore-not-found=true 2>/dev/null || true

# Uninstall Istio
echo ""
echo "--- Uninstalling Istio ---"
istioctl uninstall --purge -y 2>/dev/null || true
kubectl delete namespace istio-system --ignore-not-found=true 2>/dev/null || true

# Delete EKS cluster with Terraform
cd "$SCRIPT_DIR/terraform"

if [ -f "terraform.tfstate" ]; then
    echo ""
    echo "--- Destroying EKS infrastructure ---"
    echo "This may take 10-15 minutes..."

    terraform destroy -auto-approve -var="aws_region=$AWS_REGION"

    echo ""
    echo "[SUCCESS] EKS infrastructure destroyed"
else
    echo ""
    echo "No Terraform state found. Attempting manual cleanup..."

    # Manual cleanup using eksctl if available
    if command -v eksctl &> /dev/null; then
        echo "Deleting EKS cluster using eksctl..."
        eksctl delete cluster --name "$EKS_CLUSTER_NAME" --region "$AWS_REGION" --wait 2>/dev/null || true
    else
        echo ""
        echo "Please manually delete the EKS cluster:"
        echo "  aws eks delete-nodegroup --cluster-name $EKS_CLUSTER_NAME --nodegroup-name ${EKS_CLUSTER_NAME}-nodes --region $AWS_REGION"
        echo "  aws eks delete-cluster --name $EKS_CLUSTER_NAME --region $AWS_REGION"
    fi

    # Delete ECR repositories
    echo ""
    echo "Deleting ECR repositories..."
    aws ecr delete-repository --repository-name benchmark-mesh/catalog-service --force --region "$AWS_REGION" 2>/dev/null || true
    aws ecr delete-repository --repository-name benchmark-mesh/cart-service --force --region "$AWS_REGION" 2>/dev/null || true
    aws ecr delete-repository --repository-name benchmark-mesh/order-service --force --region "$AWS_REGION" 2>/dev/null || true
fi

# Verify cleanup
echo ""
echo "--- Verifying cleanup ---"

EKS_EXISTS=$(aws eks describe-cluster --name "$EKS_CLUSTER_NAME" --region "$AWS_REGION" 2>/dev/null && echo "yes" || echo "no")
if [ "$EKS_EXISTS" = "yes" ]; then
    echo "[WARNING] EKS cluster still exists! Check AWS console."
else
    echo "[OK] EKS cluster deleted"
fi

echo ""
echo "=============================================="
echo "  Cleanup Complete"
echo "=============================================="
echo ""
echo "Verify no resources remain:"
echo "  aws eks list-clusters --region $AWS_REGION"
echo "  aws ec2 describe-instances --filters 'Name=tag:Project,Values=cloud-benchmark' --region $AWS_REGION"
echo ""
echo "Check AWS console for any remaining resources to avoid charges."
