#!/bin/bash

# Deploy Monolithic Architecture to AWS EC2
# Fully automated: Build Docker image -> Push to Docker Hub -> Deploy EC2
# Uses t3.micro (free tier eligible)

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/../common/variables.sh"

# Docker Hub configuration
DOCKER_HUB_USER="karikaranmsc"
DOCKER_IMAGE="$DOCKER_HUB_USER/benchmark-monolithic:latest"

echo "=============================================="
echo "  Deploying Monolithic Architecture to AWS"
echo "=============================================="
echo ""
echo "Region: $AWS_REGION"
echo "Instance Type: $EC2_INSTANCE_TYPE"
echo "Docker Image: $DOCKER_IMAGE"
echo ""

# Check prerequisites
echo "--- Checking prerequisites ---"
command -v terraform >/dev/null 2>&1 || { echo "ERROR: Terraform is required"; exit 1; }
command -v aws >/dev/null 2>&1 || { echo "ERROR: AWS CLI is required"; exit 1; }
command -v docker >/dev/null 2>&1 || { echo "ERROR: Docker is required"; exit 1; }
aws sts get-caller-identity >/dev/null 2>&1 || { echo "ERROR: AWS CLI not configured"; exit 1; }

# Check Docker login
if ! docker info 2>/dev/null | grep -q "Username"; then
    echo "WARNING: Not logged into Docker Hub"
    echo "Please run: docker login -u $DOCKER_HUB_USER"
    echo ""
fi

echo "[OK] All prerequisites met"
echo ""

# Step 1: Build Docker image
echo "--- Step 1: Building Docker image ---"
cd "$PROJECT_ROOT/monolithic"
docker build -t "$DOCKER_IMAGE" .
echo "[OK] Docker image built: $DOCKER_IMAGE"
echo ""

# Step 2: Push to Docker Hub
echo "--- Step 2: Pushing to Docker Hub ---"
docker push "$DOCKER_IMAGE"
echo "[OK] Docker image pushed to Docker Hub"
echo ""

# Step 3: Deploy EC2 with Terraform
echo "--- Step 3: Deploying EC2 infrastructure ---"
cd "$SCRIPT_DIR/terraform"

# Initialize Terraform
terraform init -upgrade

# Plan deployment
terraform plan \
    -var="aws_region=$AWS_REGION" \
    -var="instance_type=$EC2_INSTANCE_TYPE" \
    -out=tfplan

# Apply deployment
terraform apply tfplan

# Get outputs
INSTANCE_ID=$(terraform output -raw instance_id)
PUBLIC_IP=$(terraform output -raw public_ip)
ENDPOINT=$(terraform output -raw endpoint)

echo ""
echo "[OK] EC2 instance deployed: $INSTANCE_ID"
echo ""

# Step 4: Wait for instance and application
echo "--- Step 4: Waiting for application to be ready ---"
echo "Instance is pulling Docker image and starting container..."
echo "(This typically takes 2-3 minutes)"
echo ""

# Wait for instance status
aws ec2 wait instance-status-ok --instance-ids "$INSTANCE_ID" --region "$AWS_REGION" 2>/dev/null || true

# Wait for application to respond
MAX_ATTEMPTS=30
for i in $(seq 1 $MAX_ATTEMPTS); do
    if curl -s --max-time 5 "$ENDPOINT/health" 2>/dev/null | grep -q "healthy"; then
        echo ""
        echo "[OK] Application is healthy!"
        break
    fi
    echo "  Attempt $i/$MAX_ATTEMPTS - waiting for app to start..."
    sleep 10
done

# Step 5: Verify deployment
echo ""
echo "--- Step 5: Verifying deployment ---"
HEALTH_RESPONSE=$(curl -s --max-time 10 "$ENDPOINT/health" 2>/dev/null || echo "failed")

if echo "$HEALTH_RESPONSE" | grep -q "healthy"; then
    echo "[OK] Health check: PASSED"

    # Test products endpoint
    PRODUCTS_COUNT=$(curl -s --max-time 10 "$ENDPOINT/products" 2>/dev/null | grep -o '"count":[0-9]*' | grep -o '[0-9]*' || echo "0")
    echo "[OK] Products endpoint: $PRODUCTS_COUNT products found"
else
    echo "[WARNING] Health check not responding"
    echo "Response: $HEALTH_RESPONSE"
    echo ""
    echo "The instance may still be initializing. Check manually:"
    echo "  curl $ENDPOINT/health"
fi

# Step 6: Save deployment info
echo ""
echo "--- Step 6: Saving deployment info ---"
mkdir -p "$RESULTS_DIR/monolithic"
save_deployment_info "monolithic" "$ENDPOINT"

# Record deployment timestamp
cat > "$RESULTS_DIR/monolithic/deployment-details.json" << DETAILS_EOF
{
    "architecture": "monolithic",
    "instance_id": "$INSTANCE_ID",
    "instance_type": "$EC2_INSTANCE_TYPE",
    "public_ip": "$PUBLIC_IP",
    "endpoint": "$ENDPOINT",
    "docker_image": "$DOCKER_IMAGE",
    "region": "$AWS_REGION",
    "deployed_at": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
    "aws_account": "$(aws sts get-caller-identity --query Account --output text 2>/dev/null || echo 'unknown')"
}
DETAILS_EOF

echo "[OK] Deployment info saved to: $RESULTS_DIR/monolithic/"
echo ""

# Print summary
echo "=============================================="
echo "  MONOLITHIC DEPLOYMENT COMPLETE"
echo "=============================================="
echo ""
echo "Instance Details:"
echo "  Instance ID:   $INSTANCE_ID"
echo "  Instance Type: $EC2_INSTANCE_TYPE"
echo "  Public IP:     $PUBLIC_IP"
echo "  Docker Image:  $DOCKER_IMAGE"
echo ""
echo "Endpoint: $ENDPOINT"
echo ""
echo "Test commands:"
echo "  curl $ENDPOINT/health"
echo "  curl $ENDPOINT/products"
echo ""
echo "Run benchmarks:"
echo "  ./scripts/aws/run-benchmark.sh monolithic $ENDPOINT"
echo ""
echo "IMPORTANT - Destroy when done:"
echo "  ./scripts/aws/1-monolithic/destroy.sh"
echo ""
