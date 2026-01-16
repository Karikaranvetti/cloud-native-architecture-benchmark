#!/bin/bash

# Destroy Serverless Architecture from AWS
# IMPORTANT: Run this after completing benchmarks

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/../common/variables.sh"

STACK_NAME="cloud-benchmark-serverless"

echo "=============================================="
echo "  Destroying Serverless Architecture"
echo "=============================================="
echo ""

# Record end time for metrics collection
if [ -d "$RESULTS_DIR/serverless" ]; then
    echo "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$RESULTS_DIR/serverless/deploy-end-time.txt"

    # Collect metrics before destroying
    echo "--- Collecting final metrics ---"
    START_TIME=$(cat "$RESULTS_DIR/serverless/deploy-start-time.txt" 2>/dev/null || echo "")
    END_TIME=$(date -u +%Y-%m-%dT%H:%M:%SZ)

    if [ -n "$START_TIME" ]; then
        "$SCRIPT_DIR/../common/collect-metrics.sh" serverless "$START_TIME" "$END_TIME" || true
    fi
fi

# Delete DynamoDB items first (optional, tables will be deleted with stack)
echo "--- Cleaning up DynamoDB data ---"
echo "  (Tables will be deleted with CloudFormation stack)"

# Delete CloudFormation stack
echo ""
echo "--- Deleting CloudFormation stack ---"

if aws cloudformation describe-stacks --stack-name "$STACK_NAME" --region "$AWS_REGION" >/dev/null 2>&1; then
    aws cloudformation delete-stack --stack-name "$STACK_NAME" --region "$AWS_REGION"

    echo "Waiting for stack deletion..."
    aws cloudformation wait stack-delete-complete --stack-name "$STACK_NAME" --region "$AWS_REGION"

    echo ""
    echo "[SUCCESS] Serverless stack deleted"
else
    echo "Stack $STACK_NAME not found. May already be deleted."
fi

# Clean up SAM artifacts
echo ""
echo "--- Cleaning up SAM build artifacts ---"
cd "$PROJECT_ROOT/serverless"
rm -rf .aws-sam 2>/dev/null || true

# Verify cleanup
echo ""
echo "--- Verifying cleanup ---"

# Check for remaining Lambda functions
REMAINING_LAMBDAS=$(aws lambda list-functions --query "Functions[?contains(FunctionName, 'benchmark')].FunctionName" --output text --region "$AWS_REGION" 2>/dev/null || echo "")
if [ -n "$REMAINING_LAMBDAS" ]; then
    echo "[WARNING] Some Lambda functions may remain: $REMAINING_LAMBDAS"
else
    echo "[OK] Lambda functions deleted"
fi

# Check for remaining DynamoDB tables
REMAINING_TABLES=$(aws dynamodb list-tables --query "TableNames[?contains(@, 'benchmark')]" --output text --region "$AWS_REGION" 2>/dev/null || echo "")
if [ -n "$REMAINING_TABLES" ]; then
    echo "[WARNING] Some DynamoDB tables may remain: $REMAINING_TABLES"
else
    echo "[OK] DynamoDB tables deleted"
fi

echo ""
echo "=============================================="
echo "  Cleanup Complete"
echo "=============================================="
echo ""
echo "Verify no resources remain:"
echo "  aws lambda list-functions --query \"Functions[?contains(FunctionName, 'benchmark')]\" --region $AWS_REGION"
echo "  aws dynamodb list-tables --region $AWS_REGION"
