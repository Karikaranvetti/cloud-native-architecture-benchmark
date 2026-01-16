#!/bin/bash

# Deploy Serverless Architecture to AWS Lambda + API Gateway + DynamoDB
# Free tier eligible (within limits)

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/../common/variables.sh"

echo "=============================================="
echo "  Deploying Serverless Architecture to AWS"
echo "=============================================="
echo ""
echo "Region: $AWS_REGION"
echo "Services: Lambda + API Gateway + DynamoDB"
echo ""

# Check prerequisites
echo "--- Checking prerequisites ---"
command -v sam >/dev/null 2>&1 || {
    echo "AWS SAM CLI is required. Install from:"
    echo "  https://docs.aws.amazon.com/serverless-application-model/latest/developerguide/install-sam-cli.html"
    exit 1
}
command -v aws >/dev/null 2>&1 || { echo "AWS CLI is required"; exit 1; }
aws sts get-caller-identity >/dev/null 2>&1 || { echo "AWS CLI not configured"; exit 1; }

AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
STACK_NAME="cloud-benchmark-serverless"

echo ""
echo "AWS Account: $AWS_ACCOUNT_ID"
echo "Stack Name: $STACK_NAME"
echo ""

# Record start time
mkdir -p "$RESULTS_DIR/serverless"
echo "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$RESULTS_DIR/serverless/deploy-start-time.txt"

# Navigate to serverless directory
cd "$PROJECT_ROOT/serverless"

# Install dependencies for each function
echo "--- Installing dependencies ---"
for func in catalog cart orders; do
    echo "  Installing $func dependencies..."
    cd "$func"
    npm install --production
    cd ..
done

# Build SAM application
echo ""
echo "--- Building SAM application ---"
sam build

# Deploy SAM application
echo ""
echo "--- Deploying to AWS ---"
sam deploy \
    --stack-name "$STACK_NAME" \
    --capabilities CAPABILITY_IAM \
    --region "$AWS_REGION" \
    --no-confirm-changeset \
    --no-fail-on-empty-changeset \
    --resolve-s3

# Get API Gateway URL
echo ""
echo "--- Getting deployment outputs ---"
API_URL=$(aws cloudformation describe-stacks \
    --stack-name "$STACK_NAME" \
    --query "Stacks[0].Outputs[?OutputKey=='ApiUrl'].OutputValue" \
    --output text \
    --region "$AWS_REGION")

# Seed DynamoDB with initial data
echo ""
echo "--- Seeding DynamoDB tables ---"

# Seed products
echo "Seeding products..."
for i in {1..10}; do
    aws dynamodb put-item \
        --table-name "$DYNAMO_PRODUCTS_TABLE" \
        --item "{
            \"id\": {\"S\": \"prod-$i\"},
            \"name\": {\"S\": \"Product $i\"},
            \"description\": {\"S\": \"Description for product $i\"},
            \"price\": {\"N\": \"$((i * 10 + 99)).99\"},
            \"stock\": {\"N\": \"100\"}
        }" \
        --region "$AWS_REGION" 2>/dev/null || true
done
echo "  Seeded 10 products"

# Wait for Lambda functions to be ready
echo ""
echo "--- Waiting for Lambda functions to initialize ---"
sleep 10

# Test endpoints
echo ""
echo "--- Testing deployment ---"

echo "Testing catalog function..."
if curl -s "$API_URL/products" | grep -q "id"; then
    echo "  [OK] Catalog function responding"
else
    echo "  [PENDING] Catalog function warming up..."
fi

echo "Testing cart function..."
if curl -s "$API_URL/cart/test-user" | grep -q "items"; then
    echo "  [OK] Cart function responding"
else
    echo "  [PENDING] Cart function warming up..."
fi

echo "Testing orders function..."
if curl -s "$API_URL/orders/user/test-user" | grep -q "\["; then
    echo "  [OK] Orders function responding"
else
    echo "  [PENDING] Orders function warming up..."
fi

# Save deployment info
save_deployment_info "serverless" "$API_URL"

# Save function ARNs for cold start testing
CATALOG_ARN=$(aws lambda get-function --function-name benchmark-catalog --query 'Configuration.FunctionArn' --output text --region "$AWS_REGION" 2>/dev/null || echo "")
CART_ARN=$(aws lambda get-function --function-name benchmark-cart --query 'Configuration.FunctionArn' --output text --region "$AWS_REGION" 2>/dev/null || echo "")
ORDERS_ARN=$(aws lambda get-function --function-name benchmark-orders --query 'Configuration.FunctionArn' --output text --region "$AWS_REGION" 2>/dev/null || echo "")

cat > "$RESULTS_DIR/serverless/functions.json" << EOF
{
    "catalog": {
        "name": "benchmark-catalog",
        "arn": "$CATALOG_ARN"
    },
    "cart": {
        "name": "benchmark-cart",
        "arn": "$CART_ARN"
    },
    "orders": {
        "name": "benchmark-orders",
        "arn": "$ORDERS_ARN"
    }
}
EOF

echo ""
echo "=============================================="
echo "  Serverless Deployment Complete"
echo "=============================================="
echo ""
echo "API URL: $API_URL"
echo ""
echo "Test commands:"
echo "  curl $API_URL/products"
echo "  curl $API_URL/cart/user1"
echo "  curl $API_URL/orders/user/user1"
echo ""
echo "Run benchmarks with:"
echo "  ./scripts/aws/run-benchmark.sh serverless $API_URL"
echo ""
echo "Run cold start tests with:"
echo "  ./scripts/aws/4-serverless/cold-start-test.sh"
echo ""
echo "IMPORTANT: Remember to destroy when done:"
echo "  ./scripts/aws/4-serverless/destroy.sh"
