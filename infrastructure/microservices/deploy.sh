#!/bin/bash

# Deploy Microservices Architecture to AWS
# Uses Docker Compose on a single EC2 instance (free tier eligible)
#
# Architecture:
#   EC2 (t3.micro) → Docker Compose → 3 Services + Nginx
#   - catalog-service:8081
#   - cart-service:8082
#   - order-service:8083
#   - nginx:80 (reverse proxy)

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/../common/variables.sh"

# Docker Hub configuration
DOCKER_HUB_USER="karikaranmsc"
CATALOG_IMAGE="$DOCKER_HUB_USER/benchmark-catalog:latest"
CART_IMAGE="$DOCKER_HUB_USER/benchmark-cart:latest"
ORDER_IMAGE="$DOCKER_HUB_USER/benchmark-order:latest"

echo "=============================================="
echo "  Deploying Microservices Architecture"
echo "=============================================="
echo ""
echo "Architecture: Docker Compose on EC2"
echo "Instance Type: $EC2_INSTANCE_TYPE (free tier)"
echo "Region: $AWS_REGION"
echo "Docker Hub: $DOCKER_HUB_USER"
echo ""

# Check prerequisites
echo "--- Checking prerequisites ---"
command -v terraform >/dev/null 2>&1 || { echo "ERROR: Terraform is required"; exit 1; }
command -v aws >/dev/null 2>&1 || { echo "ERROR: AWS CLI is required"; exit 1; }
command -v docker >/dev/null 2>&1 || { echo "ERROR: Docker is required"; exit 1; }
aws sts get-caller-identity >/dev/null 2>&1 || { echo "ERROR: AWS CLI not configured"; exit 1; }
echo "[OK] All prerequisites met"
echo ""

# Check Docker login
echo "--- Checking Docker Hub login ---"
if ! docker info 2>/dev/null | grep -q "Username"; then
    echo "Not logged into Docker Hub. Attempting login..."
    docker login -u "$DOCKER_HUB_USER" || {
        echo "ERROR: Docker login failed. Please run: docker login -u $DOCKER_HUB_USER"
        exit 1
    }
fi
echo "[OK] Docker Hub authenticated"
echo ""

# Step 1: Build Docker images
echo "--- Step 1: Building Docker images ---"
echo ""

echo "Building catalog-service..."
docker build -t "$CATALOG_IMAGE" "$PROJECT_ROOT/microservices/catalog-service"
echo "[OK] Catalog image built"

echo "Building cart-service..."
docker build -t "$CART_IMAGE" "$PROJECT_ROOT/microservices/cart-service"
echo "[OK] Cart image built"

echo "Building order-service..."
docker build -t "$ORDER_IMAGE" "$PROJECT_ROOT/microservices/order-service"
echo "[OK] Order image built"
echo ""

# Step 2: Push to Docker Hub
echo "--- Step 2: Pushing images to Docker Hub ---"
echo ""

docker push "$CATALOG_IMAGE"
echo "[OK] Catalog image pushed"

docker push "$CART_IMAGE"
echo "[OK] Cart image pushed"

docker push "$ORDER_IMAGE"
echo "[OK] Order image pushed"
echo ""

# Step 3: Deploy infrastructure with Terraform
echo "--- Step 3: Deploying EC2 instance ---"
cd "$SCRIPT_DIR/terraform"

terraform init -upgrade

terraform plan \
    -var="aws_region=$AWS_REGION" \
    -var="instance_type=$EC2_INSTANCE_TYPE" \
    -var="docker_hub_user=$DOCKER_HUB_USER" \
    -out=tfplan

terraform apply tfplan

# Get outputs
INSTANCE_ID=$(terraform output -raw instance_id)
PUBLIC_IP=$(terraform output -raw public_ip)
ENDPOINT=$(terraform output -raw endpoint)

echo ""
echo "[OK] EC2 instance deployed: $INSTANCE_ID"
echo ""

# Step 4: Wait for instance and services
echo "--- Step 4: Waiting for services to start ---"
echo "(This typically takes 2-3 minutes)"
echo ""

# Wait for instance to be running
echo "Waiting for EC2 instance to be running..."
aws ec2 wait instance-running --instance-ids "$INSTANCE_ID" --region "$AWS_REGION"
echo "[OK] Instance is running"

# Wait for services to be healthy
echo "Waiting for Docker services to start..."
MAX_ATTEMPTS=30
ATTEMPT=0

while [ $ATTEMPT -lt $MAX_ATTEMPTS ]; do
    ATTEMPT=$((ATTEMPT + 1))

    # Try the nginx proxy endpoint
    if curl -s --max-time 5 "$ENDPOINT/health" 2>/dev/null | grep -q "healthy"; then
        echo ""
        echo "[OK] Nginx proxy is healthy!"
        break
    fi

    echo "  Attempt $ATTEMPT/$MAX_ATTEMPTS - waiting for services..."
    sleep 10
done

if [ $ATTEMPT -eq $MAX_ATTEMPTS ]; then
    echo ""
    echo "WARNING: Services may not be fully ready yet."
    echo "Check manually: curl $ENDPOINT/health"
fi

# Step 5: Verify all services
echo ""
echo "--- Step 5: Verifying services ---"
echo ""

echo "Testing Nginx proxy (port 80)..."
if curl -s "$ENDPOINT/health" | grep -q "healthy"; then
    echo "  [OK] Nginx responding"
else
    echo "  [PENDING] Nginx not ready"
fi

echo "Testing catalog service..."
if curl -s "$ENDPOINT/products" | grep -q "prod_"; then
    echo "  [OK] Catalog service responding"
else
    echo "  [PENDING] Catalog not ready"
fi

echo "Testing cart service..."
if curl -s "$ENDPOINT/cart/test-user" | grep -q "items"; then
    echo "  [OK] Cart service responding"
else
    echo "  [PENDING] Cart not ready"
fi

echo "Testing order service..."
if curl -s "$ENDPOINT/orders/user/test-user" 2>/dev/null | grep -q "\["; then
    echo "  [OK] Order service responding"
else
    echo "  [PENDING] Order not ready"
fi

# Step 6: Save deployment info
echo ""
echo "--- Step 6: Saving deployment info ---"
mkdir -p "$RESULTS_DIR/microservices"

# Record deployment time
echo "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$RESULTS_DIR/microservices/deploy-start-time.txt"

cat > "$RESULTS_DIR/microservices/deployment-info.json" << EOF
{
    "architecture": "microservices",
    "deployment_type": "docker-compose",
    "instance_id": "$INSTANCE_ID",
    "instance_type": "$EC2_INSTANCE_TYPE",
    "public_ip": "$PUBLIC_IP",
    "endpoint": "$ENDPOINT",
    "services": {
        "catalog": "$ENDPOINT/products (via nginx)",
        "cart": "$ENDPOINT/cart (via nginx)",
        "order": "$ENDPOINT/orders (via nginx)",
        "catalog_direct": "http://$PUBLIC_IP:8081",
        "cart_direct": "http://$PUBLIC_IP:8082",
        "order_direct": "http://$PUBLIC_IP:8083"
    },
    "docker_images": {
        "catalog": "$CATALOG_IMAGE",
        "cart": "$CART_IMAGE",
        "order": "$ORDER_IMAGE"
    },
    "region": "$AWS_REGION",
    "deployed_at": "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
}
EOF

echo "[OK] Deployment info saved"
echo ""

# Print summary
echo "=============================================="
echo "  MICROSERVICES DEPLOYMENT COMPLETE"
echo "=============================================="
echo ""
echo "Instance ID: $INSTANCE_ID"
echo "Public IP:   $PUBLIC_IP"
echo ""
echo "Endpoint (via Nginx): $ENDPOINT"
echo ""
echo "Direct Service URLs (for debugging):"
echo "  Catalog: http://$PUBLIC_IP:8081"
echo "  Cart:    http://$PUBLIC_IP:8082"
echo "  Order:   http://$PUBLIC_IP:8083"
echo ""
echo "Test commands:"
echo "  curl $ENDPOINT/products"
echo "  curl $ENDPOINT/cart/user1"
echo "  curl $ENDPOINT/orders/user/user1"
echo ""
echo "Run benchmarks:"
echo "  ./scripts/aws/run-full-benchmark.sh microservices $ENDPOINT"
echo ""
echo "IMPORTANT - Destroy when done:"
echo "  ./scripts/aws/2-microservices/destroy.sh"
echo ""
