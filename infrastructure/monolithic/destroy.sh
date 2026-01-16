#!/bin/bash

# Destroy Monolithic Architecture from AWS
# IMPORTANT: Run this after completing benchmarks to avoid charges

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/../common/variables.sh"

echo "=============================================="
echo "  Destroying Monolithic Architecture"
echo "=============================================="
echo ""

# Record end time
if [ -d "$RESULTS_DIR/monolithic" ]; then
    echo "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$RESULTS_DIR/monolithic/destroy-time.txt"
    echo "[OK] Recorded destroy timestamp"
fi

# Destroy with Terraform
cd "$SCRIPT_DIR/terraform"

if [ -f "terraform.tfstate" ] || [ -d ".terraform" ]; then
    echo ""
    echo "--- Destroying infrastructure ---"

    # Initialize if needed
    terraform init -upgrade >/dev/null 2>&1 || true

    # Destroy
    terraform destroy -auto-approve -var="aws_region=$AWS_REGION"

    echo ""
    echo "[OK] Monolithic infrastructure destroyed"

    # Clean up Terraform files
    rm -f tfplan
    rm -f terraform.tfstate.backup
else
    echo ""
    echo "No Terraform state found. Infrastructure may already be destroyed."
fi

# Verify no resources remain
echo ""
echo "--- Verifying cleanup ---"
REMAINING=$(aws ec2 describe-instances \
    --filters "Name=tag:Name,Values=benchmark-monolithic" "Name=instance-state-name,Values=running,pending" \
    --query "Reservations[*].Instances[*].InstanceId" \
    --output text \
    --region "$AWS_REGION" 2>/dev/null || echo "")

if [ -z "$REMAINING" ]; then
    echo "[OK] No running instances found"
else
    echo "[WARNING] Found running instances: $REMAINING"
    echo "You may need to terminate manually via AWS Console"
fi

echo ""
echo "=============================================="
echo "  MONOLITHIC CLEANUP COMPLETE"
echo "=============================================="
echo ""
