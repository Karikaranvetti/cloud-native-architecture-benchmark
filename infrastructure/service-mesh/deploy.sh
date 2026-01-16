#!/bin/bash

# Deploy Service Mesh Architecture to AWS EKS + Istio
# COMPANY SANDBOX ACCOUNT - NOT FREE TIER
# EKS costs ~$0.10/hour - DESTROY IMMEDIATELY after benchmarks!

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/../common/variables.sh"

# Docker Hub configuration (same images as microservices)
DOCKER_HUB_USER="karikaranmsc"
CATALOG_IMAGE="$DOCKER_HUB_USER/benchmark-catalog:latest"
CART_IMAGE="$DOCKER_HUB_USER/benchmark-cart:latest"
ORDER_IMAGE="$DOCKER_HUB_USER/benchmark-order:latest"

echo "=============================================="
echo "  COMPANY SANDBOX DEPLOYMENT"
echo "  Service Mesh Architecture (EKS + Istio)"
echo "=============================================="
echo ""
echo "WARNING: EKS costs ~\$0.10/hour + EC2 node costs"
echo "DESTROY IMMEDIATELY after completing benchmarks!"
echo ""
echo "Region: $AWS_REGION"
echo "Cluster: $EKS_CLUSTER_NAME"
echo "Node Type: $EKS_NODE_INSTANCE_TYPE"
echo "Docker Hub User: $DOCKER_HUB_USER"
echo ""

# Confirm with user
read -p "Continue with deployment? (y/N): " confirm
if [ "$confirm" != "y" ] && [ "$confirm" != "Y" ]; then
    echo "Deployment cancelled."
    exit 0
fi

# Check prerequisites
echo "--- Checking prerequisites ---"
command -v terraform >/dev/null 2>&1 || { echo "ERROR: Terraform is required"; exit 1; }
command -v aws >/dev/null 2>&1 || { echo "ERROR: AWS CLI is required"; exit 1; }
command -v kubectl >/dev/null 2>&1 || { echo "ERROR: kubectl is required"; exit 1; }
command -v docker >/dev/null 2>&1 || { echo "ERROR: Docker is required"; exit 1; }
command -v istioctl >/dev/null 2>&1 || {
    echo "ERROR: istioctl is required. Install with:"
    echo "  curl -L https://istio.io/downloadIstio | ISTIO_VERSION=$ISTIO_VERSION sh -"
    echo "  export PATH=\$PATH:\$PWD/istio-$ISTIO_VERSION/bin"
    exit 1
}
aws sts get-caller-identity >/dev/null 2>&1 || { echo "ERROR: AWS CLI not configured"; exit 1; }

# Check Docker login
if ! docker info 2>/dev/null | grep -q "Username"; then
    echo "WARNING: Not logged into Docker Hub"
    echo "Please run: docker login -u $DOCKER_HUB_USER"
    echo ""
fi

echo "[OK] All prerequisites met"
echo ""

# Record start time
mkdir -p "$RESULTS_DIR/service-mesh"
echo "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$RESULTS_DIR/service-mesh/deploy-start-time.txt"

# Step 1: Build and push Docker images (if not already done)
echo "--- Step 1: Building Docker images ---"

echo "Building catalog-service..."
cd "$PROJECT_ROOT/microservices/catalog-service"
docker build -t "$CATALOG_IMAGE" .
echo "[OK] Catalog image built"

echo "Building cart-service..."
cd "$PROJECT_ROOT/microservices/cart-service"
docker build -t "$CART_IMAGE" .
echo "[OK] Cart image built"

echo "Building order-service..."
cd "$PROJECT_ROOT/microservices/order-service"
docker build -t "$ORDER_IMAGE" .
echo "[OK] Order image built"

echo ""
echo "--- Step 2: Pushing images to Docker Hub ---"
docker push "$CATALOG_IMAGE"
echo "[OK] Catalog image pushed"
docker push "$CART_IMAGE"
echo "[OK] Cart image pushed"
docker push "$ORDER_IMAGE"
echo "[OK] Order image pushed"

# Step 3: Deploy EKS cluster
echo ""
echo "--- Step 3: Deploying EKS Cluster (this takes 10-15 minutes) ---"
cd "$SCRIPT_DIR/terraform"
terraform init -upgrade

terraform plan \
    -var="aws_region=$AWS_REGION" \
    -var="cluster_name=$EKS_CLUSTER_NAME" \
    -var="node_instance_type=$EKS_NODE_INSTANCE_TYPE" \
    -var="docker_hub_user=$DOCKER_HUB_USER" \
    -out=tfplan

terraform apply tfplan

# Get outputs
CLUSTER_NAME=$(terraform output -raw cluster_name)

# Configure kubectl
echo ""
echo "--- Step 4: Configuring kubectl ---"
aws eks update-kubeconfig --name "$CLUSTER_NAME" --region "$AWS_REGION"

# Wait for nodes to be ready
echo ""
echo "--- Waiting for nodes to be ready ---"
kubectl wait --for=condition=Ready nodes --all --timeout=300s

# Create namespace
echo ""
echo "--- Creating benchmark namespace ---"
kubectl create namespace benchmark --dry-run=client -o yaml | kubectl apply -f -

# === PHASE 1: Deploy WITHOUT Istio (baseline) ===
echo ""
echo "=============================================="
echo "  PHASE 1: Deploying WITHOUT Istio (baseline)"
echo "=============================================="

# Deploy services without Istio sidecar
kubectl label namespace benchmark istio-injection=disabled --overwrite

# Generate Kubernetes manifests with Docker Hub images
cat > /tmp/k8s-services.yaml << EOF
apiVersion: apps/v1
kind: Deployment
metadata:
  name: catalog-service
  namespace: benchmark
spec:
  replicas: 1
  selector:
    matchLabels:
      app: catalog-service
  template:
    metadata:
      labels:
        app: catalog-service
        version: v1
    spec:
      containers:
      - name: catalog
        image: ${CATALOG_IMAGE}
        ports:
        - containerPort: 8081
        env:
        - name: PORT
          value: "8081"
        resources:
          requests:
            cpu: "100m"
            memory: "128Mi"
          limits:
            cpu: "500m"
            memory: "256Mi"
        livenessProbe:
          httpGet:
            path: /health
            port: 8081
          initialDelaySeconds: 10
          periodSeconds: 10
        readinessProbe:
          httpGet:
            path: /health
            port: 8081
          initialDelaySeconds: 5
          periodSeconds: 5
---
apiVersion: v1
kind: Service
metadata:
  name: catalog-service
  namespace: benchmark
spec:
  selector:
    app: catalog-service
  ports:
  - port: 8081
    targetPort: 8081
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: cart-service
  namespace: benchmark
spec:
  replicas: 1
  selector:
    matchLabels:
      app: cart-service
  template:
    metadata:
      labels:
        app: cart-service
        version: v1
    spec:
      containers:
      - name: cart
        image: ${CART_IMAGE}
        ports:
        - containerPort: 8082
        env:
        - name: PORT
          value: "8082"
        - name: CATALOG_SERVICE_URL
          value: "http://catalog-service:8081"
        resources:
          requests:
            cpu: "100m"
            memory: "128Mi"
          limits:
            cpu: "500m"
            memory: "256Mi"
        livenessProbe:
          httpGet:
            path: /health
            port: 8082
          initialDelaySeconds: 10
          periodSeconds: 10
        readinessProbe:
          httpGet:
            path: /health
            port: 8082
          initialDelaySeconds: 5
          periodSeconds: 5
---
apiVersion: v1
kind: Service
metadata:
  name: cart-service
  namespace: benchmark
spec:
  selector:
    app: cart-service
  ports:
  - port: 8082
    targetPort: 8082
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: order-service
  namespace: benchmark
spec:
  replicas: 1
  selector:
    matchLabels:
      app: order-service
  template:
    metadata:
      labels:
        app: order-service
        version: v1
    spec:
      containers:
      - name: order
        image: ${ORDER_IMAGE}
        ports:
        - containerPort: 8083
        env:
        - name: PORT
          value: "8083"
        - name: CART_SERVICE_URL
          value: "http://cart-service:8082"
        resources:
          requests:
            cpu: "100m"
            memory: "128Mi"
          limits:
            cpu: "500m"
            memory: "256Mi"
        livenessProbe:
          httpGet:
            path: /health
            port: 8083
          initialDelaySeconds: 10
          periodSeconds: 10
        readinessProbe:
          httpGet:
            path: /health
            port: 8083
          initialDelaySeconds: 5
          periodSeconds: 5
---
apiVersion: v1
kind: Service
metadata:
  name: order-service
  namespace: benchmark
spec:
  selector:
    app: order-service
  ports:
  - port: 8083
    targetPort: 8083
EOF

kubectl apply -f /tmp/k8s-services.yaml

# Create LoadBalancer service for external access (without Istio)
cat > /tmp/k8s-lb.yaml << EOF
apiVersion: v1
kind: Service
metadata:
  name: benchmark-lb
  namespace: benchmark
spec:
  type: LoadBalancer
  selector:
    app: catalog-service
  ports:
  - name: catalog
    port: 80
    targetPort: 8081
EOF

kubectl apply -f /tmp/k8s-lb.yaml

echo ""
echo "Waiting for deployments to be ready..."
kubectl wait --for=condition=available deployment --all -n benchmark --timeout=300s

echo ""
echo "Waiting for LoadBalancer..."
for i in {1..30}; do
    LB_HOSTNAME=$(kubectl get svc benchmark-lb -n benchmark -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || echo "")
    if [ -n "$LB_HOSTNAME" ]; then
        break
    fi
    echo "  Waiting for LoadBalancer IP... ($i/30)"
    sleep 10
done

WITHOUT_ISTIO_ENDPOINT="http://$LB_HOSTNAME"
echo ""
echo "WITHOUT ISTIO Endpoint: $WITHOUT_ISTIO_ENDPOINT"
echo ""
echo "Run baseline tests now (without Istio) with:"
echo "  ./scripts/aws/run-benchmark.sh service-mesh-baseline $WITHOUT_ISTIO_ENDPOINT"
echo ""
read -p "Press Enter after completing baseline tests to install Istio..."

# === PHASE 2: Install Istio ===
echo ""
echo "=============================================="
echo "  PHASE 2: Installing Istio Service Mesh"
echo "=============================================="

# Install Istio
echo "Installing Istio..."
istioctl install --set profile=default -y

# Wait for Istio to be ready
echo "Waiting for Istio components..."
kubectl wait --for=condition=available deployment --all -n istio-system --timeout=300s

# Enable sidecar injection
echo ""
echo "Enabling Istio sidecar injection..."
kubectl label namespace benchmark istio-injection=enabled --overwrite

# Delete and recreate pods to inject sidecars
echo "Restarting pods with Istio sidecars..."
kubectl delete pods --all -n benchmark
kubectl wait --for=condition=available deployment --all -n benchmark --timeout=300s

# Apply Istio configuration
echo ""
echo "Applying Istio configuration..."
kubectl apply -f "$PROJECT_ROOT/service-mesh/istio/"

# Create Istio Gateway for external access
cat > /tmp/istio-gateway.yaml << EOF
apiVersion: networking.istio.io/v1beta1
kind: Gateway
metadata:
  name: benchmark-gateway
  namespace: benchmark
spec:
  selector:
    istio: ingressgateway
  servers:
  - port:
      number: 80
      name: http
      protocol: HTTP
    hosts:
    - "*"
---
apiVersion: networking.istio.io/v1beta1
kind: VirtualService
metadata:
  name: benchmark-vs
  namespace: benchmark
spec:
  hosts:
  - "*"
  gateways:
  - benchmark-gateway
  http:
  - match:
    - uri:
        prefix: /products
    route:
    - destination:
        host: catalog-service
        port:
          number: 8081
  - match:
    - uri:
        prefix: /cart
    route:
    - destination:
        host: cart-service
        port:
          number: 8082
  - match:
    - uri:
        prefix: /orders
    route:
    - destination:
        host: order-service
        port:
          number: 8083
EOF

kubectl apply -f /tmp/istio-gateway.yaml

# Get Istio Ingress Gateway endpoint
echo ""
echo "Waiting for Istio Ingress Gateway..."
for i in {1..30}; do
    ISTIO_INGRESS=$(kubectl get svc istio-ingressgateway -n istio-system -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || echo "")
    if [ -n "$ISTIO_INGRESS" ]; then
        break
    fi
    echo "  Waiting for Istio Ingress... ($i/30)"
    sleep 10
done

WITH_ISTIO_ENDPOINT="http://$ISTIO_INGRESS"

# Verify deployment
echo ""
echo "--- Verifying deployment ---"
echo "Testing catalog service..."
curl -s "$WITH_ISTIO_ENDPOINT/products" | head -c 100 && echo "..."

# Save deployment info
save_deployment_info "service-mesh" "$WITH_ISTIO_ENDPOINT"

# Save both endpoints for comparison
cat > "$RESULTS_DIR/service-mesh/endpoints.json" << EOF
{
    "without_istio": "$WITHOUT_ISTIO_ENDPOINT",
    "with_istio": "$WITH_ISTIO_ENDPOINT",
    "docker_images": {
        "catalog": "$CATALOG_IMAGE",
        "cart": "$CART_IMAGE",
        "order": "$ORDER_IMAGE"
    }
}
EOF

echo ""
echo "=============================================="
echo "  SERVICE MESH DEPLOYMENT COMPLETE"
echo "=============================================="
echo ""
echo "Cluster:              $CLUSTER_NAME"
echo "Without Istio:        $WITHOUT_ISTIO_ENDPOINT"
echo "With Istio:           $WITH_ISTIO_ENDPOINT"
echo ""
echo "Docker Images:"
echo "  Catalog: $CATALOG_IMAGE"
echo "  Cart:    $CART_IMAGE"
echo "  Order:   $ORDER_IMAGE"
echo ""
echo "Run benchmarks with:"
echo "  ./scripts/aws/run-benchmark.sh service-mesh $WITH_ISTIO_ENDPOINT"
echo ""
echo "Collect Istio metrics with:"
echo "  kubectl exec -n istio-system \$(kubectl get pods -n istio-system -l app=prometheus -o jsonpath='{.items[0].metadata.name}') -- wget -qO- 'http://localhost:9090/api/v1/query?query=istio_requests_total'"
echo ""
echo "=============================================="
echo "  CRITICAL: DESTROY WHEN DONE!"
echo "  ./scripts/aws/3-service-mesh/destroy.sh"
echo "=============================================="
