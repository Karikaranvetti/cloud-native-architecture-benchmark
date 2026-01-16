const AWS = require('aws-sdk');
const https = require('https');

const dynamodb = new AWS.DynamoDB.DocumentClient();
const lambda = new AWS.Lambda();

const CART_TABLE = process.env.CART_TABLE || 'benchmark-carts';
const CATALOG_FUNCTION = process.env.CATALOG_FUNCTION || 'benchmark-catalog';

// In-memory cart for local testing
const localCarts = new Map();

// In-memory products for local testing
const localProducts = new Map([
  ['prod_001', { id: 'prod_001', name: 'Laptop', price: 999.99 }],
  ['prod_002', { id: 'prod_002', name: 'Headphones', price: 149.99 }],
  ['prod_003', { id: 'prod_003', name: 'Keyboard', price: 89.99 }],
  ['prod_004', { id: 'prod_004', name: 'Mouse', price: 59.99 }],
  ['prod_005', { id: 'prod_005', name: 'Monitor', price: 449.99 }]
]);

const response = (statusCode, body) => ({
  statusCode,
  headers: {
    'Content-Type': 'application/json',
    'Access-Control-Allow-Origin': '*'
  },
  body: JSON.stringify(body)
});

// Get product from catalog service
async function getProduct(productId) {
  if (process.env.USE_DYNAMODB === 'true') {
    const result = await lambda.invoke({
      FunctionName: CATALOG_FUNCTION,
      Payload: JSON.stringify({
        httpMethod: 'GET',
        pathParameters: { id: productId }
      })
    }).promise();

    const payload = JSON.parse(result.Payload);
    const body = JSON.parse(payload.body);
    return body.success ? body.data : null;
  }

  return localProducts.get(productId);
}

// Get cart
async function getCart(userId) {
  if (process.env.USE_DYNAMODB === 'true') {
    const result = await dynamodb.get({
      TableName: CART_TABLE,
      Key: { userId }
    }).promise();

    return result.Item || { userId, items: [], total: 0 };
  }

  if (!localCarts.has(userId)) {
    localCarts.set(userId, { userId, items: [], total: 0 });
  }
  return localCarts.get(userId);
}

// Save cart
async function saveCart(cart) {
  if (process.env.USE_DYNAMODB === 'true') {
    await dynamodb.put({ TableName: CART_TABLE, Item: cart }).promise();
  } else {
    localCarts.set(cart.userId, cart);
  }
}

// GET /cart/{userId}
async function handleGetCart(userId) {
  const cart = await getCart(userId);
  return response(200, { success: true, data: cart });
}

// POST /cart/{userId}/items
async function handleAddItem(userId, body) {
  const { productId, quantity } = JSON.parse(body);

  if (!productId || !quantity) {
    return response(400, { success: false, error: 'productId and quantity required' });
  }

  const product = await getProduct(productId);
  if (!product) {
    return response(404, { success: false, error: 'Product not found' });
  }

  const cart = await getCart(userId);
  const existingItem = cart.items.find(i => i.productId === productId);

  if (existingItem) {
    existingItem.quantity += parseInt(quantity);
  } else {
    cart.items.push({
      productId,
      name: product.name,
      price: product.price,
      quantity: parseInt(quantity)
    });
  }

  cart.total = cart.items.reduce((sum, i) => sum + (i.price * i.quantity), 0);
  await saveCart(cart);

  return response(201, { success: true, data: cart });
}

// DELETE /cart/{userId}/items/{productId}
async function handleRemoveItem(userId, productId) {
  const cart = await getCart(userId);
  cart.items = cart.items.filter(i => i.productId !== productId);
  cart.total = cart.items.reduce((sum, i) => sum + (i.price * i.quantity), 0);
  await saveCart(cart);

  return response(200, { success: true, data: cart });
}

// DELETE /cart/{userId} - Clear cart
async function handleClearCart(userId) {
  const cart = { userId, items: [], total: 0 };
  await saveCart(cart);
  return response(200, { success: true, data: cart });
}

// Internal endpoint for order service
async function handleInternalGetCart(userId) {
  const cart = await getCart(userId);
  return response(200, cart); // Return raw cart without wrapper
}

exports.handler = async (event) => {
  const { httpMethod, pathParameters, body, path, resource } = event;

  try {
    // Health check
    if (path === '/health' || path === '/cart/health') {
      return response(200, { status: 'healthy', service: 'cart-lambda', timestamp: new Date().toISOString() });
    }

    const userId = pathParameters?.userId;

    // Internal endpoints
    if (path?.includes('/internal/')) {
      if (path.includes('/clear')) {
        return await handleClearCart(userId);
      }
      return await handleInternalGetCart(userId);
    }

    switch (httpMethod) {
      case 'GET':
        return await handleGetCart(userId);

      case 'POST':
        return await handleAddItem(userId, body);

      case 'DELETE':
        if (pathParameters?.productId) {
          return await handleRemoveItem(userId, pathParameters.productId);
        }
        return await handleClearCart(userId);

      default:
        return response(405, { success: false, error: 'Method not allowed' });
    }
  } catch (error) {
    console.error('Error:', error);
    return response(500, { success: false, error: 'Internal server error' });
  }
};
