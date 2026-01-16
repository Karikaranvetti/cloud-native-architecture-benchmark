#!/bin/bash

# Check all prerequisites for AWS deployment
# Run this before any deployment

set -e

echo "=== Checking Prerequisites for AWS Deployment ==="
echo ""

MISSING=0

# Function to check command
check_cmd() {
    if command -v "$1" &> /dev/null; then
        echo "[OK] $1 found: $(command -v $1)"
        if [ -n "$2" ]; then
            $2 2>/dev/null | head -1 || true
        fi
    else
        echo "[MISSING] $1 is not installed"
        MISSING=$((MISSING + 1))
    fi
}

# Function to check AWS CLI configuration
check_aws_config() {
    echo ""
    echo "--- AWS CLI Configuration ---"
    if aws sts get-caller-identity &> /dev/null; then
        echo "[OK] AWS CLI is configured"
        aws sts get-caller-identity --output table
    else
        echo "[ERROR] AWS CLI is not configured. Run 'aws configure'"
        MISSING=$((MISSING + 1))
    fi
}

echo "--- Required Tools ---"
check_cmd "aws" "aws --version"
check_cmd "docker" "docker --version"
check_cmd "terraform" "terraform version"
check_cmd "kubectl" "kubectl version --client"
check_cmd "k6" "k6 version"
check_cmd "jq" "jq --version"
check_cmd "sam" "sam --version"

echo ""
echo "--- Optional Tools ---"
check_cmd "eksctl" "eksctl version"
check_cmd "istioctl" "istioctl version --remote=false"
check_cmd "helm" "helm version --short"

check_aws_config

echo ""
echo "--- Docker Status ---"
if docker info &> /dev/null; then
    echo "[OK] Docker daemon is running"
else
    echo "[ERROR] Docker daemon is not running"
    MISSING=$((MISSING + 1))
fi

echo ""
if [ $MISSING -eq 0 ]; then
    echo "=== All prerequisites met! ==="
else
    echo "=== $MISSING prerequisite(s) missing ==="
    echo ""
    echo "Installation guides:"
    echo "  AWS CLI: https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html"
    echo "  Terraform: https://developer.hashicorp.com/terraform/tutorials/aws-get-started/install-cli"
    echo "  kubectl: https://kubernetes.io/docs/tasks/tools/"
    echo "  k6: https://k6.io/docs/getting-started/installation/"
    echo "  AWS SAM: https://docs.aws.amazon.com/serverless-application-model/latest/developerguide/install-sam-cli.html"
    echo "  eksctl: https://eksctl.io/installation/"
    echo "  istioctl: https://istio.io/latest/docs/setup/getting-started/#download"
    exit 1
fi
