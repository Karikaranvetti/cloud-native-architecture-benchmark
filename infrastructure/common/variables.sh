#!/bin/bash

# Common variables for AWS deployment scripts
# Source this file in other scripts: source "$(dirname "$0")/../common/variables.sh"

# AWS Configuration
export AWS_REGION="${AWS_REGION:-us-east-1}"
export AWS_PROFILE="${AWS_PROFILE:-default}"

# Docker Hub Configuration
export DOCKER_HUB_USER="karikaranmsc"

# Project paths
export PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../" && pwd)"
export RESULTS_DIR="${RESULTS_DIR:-$PROJECT_ROOT/results}"   # override with RESULTS_DIR=... to keep original results untouched

# Resource naming
export PROJECT_PREFIX="benchmark"
export STACK_NAME="cloud-benchmark"

# Instance types (free tier compatible where possible)
export EC2_INSTANCE_TYPE="t3.micro"           # Free tier for monolithic
export ECS_INSTANCE_TYPE="t3.micro"           # Free tier for microservices
export EKS_NODE_INSTANCE_TYPE="t3.medium"     # Required for EKS (not free tier)

# Container ports
export MONOLITHIC_PORT=3000
export CATALOG_PORT=8081
export CART_PORT=8082
export ORDER_PORT=8083

# Docker image names
export MONOLITHIC_IMAGE="$PROJECT_PREFIX-monolithic"
export CATALOG_IMAGE="$PROJECT_PREFIX-catalog"
export CART_IMAGE="$PROJECT_PREFIX-cart"
export ORDER_IMAGE="$PROJECT_PREFIX-order"

# ECR repository names
export ECR_MONOLITHIC="$PROJECT_PREFIX/monolithic"
export ECR_CATALOG="$PROJECT_PREFIX/catalog-service"
export ECR_CART="$PROJECT_PREFIX/cart-service"
export ECR_ORDER="$PROJECT_PREFIX/order-service"

# EKS/Kubernetes config
export EKS_CLUSTER_NAME="$PROJECT_PREFIX-eks"
export EKS_NAMESPACE="benchmark"
export ISTIO_VERSION="1.20.0"

# DynamoDB tables (for serverless)
export DYNAMO_PRODUCTS_TABLE="$PROJECT_PREFIX-products"
export DYNAMO_CARTS_TABLE="$PROJECT_PREFIX-carts"
export DYNAMO_ORDERS_TABLE="$PROJECT_PREFIX-orders"

# Function to get AWS account ID
get_aws_account_id() {
    aws sts get-caller-identity --query Account --output text
}

# Function to get ECR registry URL
get_ecr_registry() {
    echo "$(get_aws_account_id).dkr.ecr.$AWS_REGION.amazonaws.com"
}

# Function to log with timestamp
log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*"
}

# Function to save deployment info for benchmark scripts
save_deployment_info() {
    local architecture=$1
    local endpoint=$2
    local info_file="$RESULTS_DIR/$architecture/deployment-info.json"

    mkdir -p "$(dirname "$info_file")"

    cat > "$info_file" << EOF
{
    "architecture": "$architecture",
    "endpoint": "$endpoint",
    "region": "$AWS_REGION",
    "deployed_at": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
    "aws_account": "$(get_aws_account_id 2>/dev/null || echo 'unknown')"
}
EOF
    echo "Deployment info saved to: $info_file"
}
