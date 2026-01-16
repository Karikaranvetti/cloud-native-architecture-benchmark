#!/bin/bash

# Destroy Microservices Architecture from AWS
# IMPORTANT: Run this after completing benchmarks to avoid charges

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/../common/variables.sh"

echo "=============================================="
echo "  Destroying Microservices Architecture"
echo "=============================================="
echo ""

# Record end time for metrics collection
if [ -d "$RESULTS_DIR/microservices" ]; then
    echo "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$RESULTS_DIR/microservices/deploy-end-time.txt"

    # Collect CloudWatch metrics before destroying
    echo "--- Collecting final CloudWatch metrics ---"
    START_TIME=$(cat "$RESULTS_DIR/microservices/deploy-start-time.txt" 2>/dev/null || echo "")
    END_TIME=$(date -u +%Y-%m-%dT%H:%M:%SZ)

    if [ -n "$START_TIME" ] && [ -f "$SCRIPT_DIR/../common/collect-metrics.sh" ]; then
        "$SCRIPT_DIR/../common/collect-metrics.sh" microservices "$START_TIME" "$END_TIME" || {
            echo "Warning: Failed to collect CloudWatch metrics"
        }
    fi
fi

# Destroy with Terraform
cd "$SCRIPT_DIR/terraform"

if [ -f "terraform.tfstate" ]; then
    echo ""
    echo "--- Destroying infrastructure ---"

    # Get instance ID before destroying (for logging)
    INSTANCE_ID=$(terraform output -raw instance_id 2>/dev/null || echo "unknown")
    echo "Instance to destroy: $INSTANCE_ID"

    terraform destroy -auto-approve \
        -var="aws_region=$AWS_REGION" \
        -var="instance_type=$EC2_INSTANCE_TYPE" \
        -var="docker_hub_user=karikaranmsc"

    echo ""
    echo "[SUCCESS] Microservices infrastructure destroyed"
else
    echo ""
    echo "No Terraform state found. Attempting manual cleanup..."

    # Manual cleanup if terraform state is missing
    echo "Searching for benchmark instances..."

    INSTANCE_IDS=$(aws ec2 describe-instances \
        --filters "Name=tag:Name,Values=benchmark-microservices" "Name=instance-state-name,Values=running,pending,stopping,stopped" \
        --query "Reservations[].Instances[].InstanceId" \
        --output text \
        --region "$AWS_REGION" 2>/dev/null || echo "")

    if [ -n "$INSTANCE_IDS" ]; then
        echo "Found instances: $INSTANCE_IDS"
        echo "Terminating..."
        aws ec2 terminate-instances --instance-ids $INSTANCE_IDS --region "$AWS_REGION"
        echo "Waiting for termination..."
        aws ec2 wait instance-terminated --instance-ids $INSTANCE_IDS --region "$AWS_REGION"
        echo "[OK] Instances terminated"
    else
        echo "No running benchmark instances found"
    fi

    # Clean up security group
    echo "Cleaning up security groups..."
    SG_ID=$(aws ec2 describe-security-groups \
        --filters "Name=group-name,Values=benchmark-microservices-sg" \
        --query "SecurityGroups[].GroupId" \
        --output text \
        --region "$AWS_REGION" 2>/dev/null || echo "")

    if [ -n "$SG_ID" ]; then
        # Wait a bit for instances to fully terminate
        sleep 10
        aws ec2 delete-security-group --group-id "$SG_ID" --region "$AWS_REGION" 2>/dev/null || {
            echo "Warning: Could not delete security group (may be in use)"
        }
    fi

    # Clean up IAM resources
    echo "Cleaning up IAM resources..."
    aws iam remove-role-from-instance-profile \
        --instance-profile-name benchmark-microservices-profile \
        --role-name benchmark-microservices-ec2-role \
        --region "$AWS_REGION" 2>/dev/null || true

    aws iam delete-instance-profile \
        --instance-profile-name benchmark-microservices-profile \
        --region "$AWS_REGION" 2>/dev/null || true

    aws iam detach-role-policy \
        --role-name benchmark-microservices-ec2-role \
        --policy-arn arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy \
        --region "$AWS_REGION" 2>/dev/null || true

    aws iam delete-role \
        --role-name benchmark-microservices-ec2-role \
        --region "$AWS_REGION" 2>/dev/null || true
fi

echo ""
echo "=============================================="
echo "  Cleanup Complete"
echo "=============================================="
echo ""
echo "Verify no resources remain:"
echo "  aws ec2 describe-instances --filters 'Name=tag:Project,Values=cloud-benchmark' --region $AWS_REGION"
echo ""
echo "Results saved in: $RESULTS_DIR/microservices/"
echo ""
