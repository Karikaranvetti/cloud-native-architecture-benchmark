const AWS = require('aws-sdk');

// Initialize DynamoDB (for production)
const dynamodb = new AWS.DynamoDB.DocumentClient();
const TABLE_NAME = process.env.PRODUCTS_TABLE || 'benchmark-products';

// In-memory products for local/SAM testing
const localProducts = new Map([
  ['prod_001', { id: 'prod_001', name: 'Laptop', description: 'High-performance laptop', price: 999.99, category: 'Electronics', inventory: 50 }],
  ['prod_002', { id: 'prod_002', name: 'Headphones', description: 'Wireless headphones', price: 149.99, category: 'Electronics', inventory: 100 }],
  ['prod_003', { id: 'prod_003', name: 'Keyboard', description: 'Mechanical keyboard', price: 89.99, category: 'Electronics', inventory: 75 }],
  ['prod_004', { id: 'prod_004', name: 'Mouse', description: 'Gaming mouse', price: 59.99, category: 'Electronics', inventory: 120 }],
  ['prod_005', { id: 'prod_005', name: 'Monitor', description: '27-inch 4K monitor', price: 449.99, category: 'Electronics', inventory: 30 }],
  ['prod_006', { id: 'prod_006', name: 'Webcam', description: 'HD webcam', price: 79.99, category: 'Electronics', inventory: 60 }],
  ['prod_007', { id: 'prod_007', name: 'USB Hub', description: '7-port USB hub', price: 29.99, category: 'Accessories', inventory: 200 }],
  ['prod_008', { id: 'prod_008', name: 'Desk Lamp', description: 'LED desk lamp', price: 39.99, category: 'Office', inventory: 80 }],
  ['prod_009', { id: 'prod_009', name: 'Chair', description: 'Ergonomic office chair', price: 299.99, category: 'Furniture', inventory: 25 }],
  ['prod_010', { id: 'prod_010', name: 'Desk Mat', description: 'Large desk mat', price: 24.99, category: 'Accessories', inventory: 150 }]
]);

const response = (statusCode, body) => ({
  statusCode,
  headers: {
    'Content-Type': 'application/json',
    'Access-Control-Allow-Origin': '*'
  },
  body: JSON.stringify(body)
});

// GET /products - List all products
async function listProducts() {
  if (process.env.USE_DYNAMODB === 'true') {
    const result = await dynamodb.scan({ TableName: TABLE_NAME }).promise();
    return response(200, { success: true, count: result.Items.length, data: result.Items });
  }

  const products = Array.from(localProducts.values());
  return response(200, { success: true, count: products.length, data: products });
}

// GET /products/{id} - Get single product
async function getProduct(productId) {
  if (process.env.USE_DYNAMODB === 'true') {
    const result = await dynamodb.get({
      TableName: TABLE_NAME,
      Key: { id: productId }
    }).promise();

    if (!result.Item) {
      return response(404, { success: false, error: 'Product not found' });
    }
    return response(200, { success: true, data: result.Item });
  }

  const product = localProducts.get(productId);
  if (!product) {
    return response(404, { success: false, error: 'Product not found' });
  }
  return response(200, { success: true, data: product });
}

// POST /products - Create product
async function createProduct(body) {
  const { name, description, price, category, inventory } = JSON.parse(body);

  if (!name || !price) {
    return response(400, { success: false, error: 'Name and price required' });
  }

  const product = {
    id: `prod_${Date.now().toString(36)}`,
    name,
    description: description || '',
    price: parseFloat(price),
    category: category || 'General',
    inventory: parseInt(inventory) || 0,
    createdAt: new Date().toISOString()
  };

  if (process.env.USE_DYNAMODB === 'true') {
    await dynamodb.put({ TableName: TABLE_NAME, Item: product }).promise();
  } else {
    localProducts.set(product.id, product);
  }

  return response(201, { success: true, data: product });
}

exports.handler = async (event) => {
  const { httpMethod, pathParameters, body, path } = event;

  try {
    // Health check
    if (path === '/health' || path === '/products/health') {
      return response(200, { status: 'healthy', service: 'catalog-lambda', timestamp: new Date().toISOString() });
    }

    switch (httpMethod) {
      case 'GET':
        if (pathParameters?.id) {
          return await getProduct(pathParameters.id);
        }
        return await listProducts();

      case 'POST':
        return await createProduct(body);

      default:
        return response(405, { success: false, error: 'Method not allowed' });
    }
  } catch (error) {
    console.error('Error:', error);
    return response(500, { success: false, error: 'Internal server error' });
  }
};
