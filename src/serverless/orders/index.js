const AWS = require('aws-sdk');
const { v4: uuidv4 } = require('uuid');

const dynamodb = new AWS.DynamoDB.DocumentClient();
const lambda = new AWS.Lambda();

const ORDERS_TABLE = process.env.ORDERS_TABLE || 'benchmark-orders';
const CART_FUNCTION = process.env.CART_FUNCTION || 'benchmark-cart';

// In-memory orders for local testing
const localOrders = new Map();

// In-memory carts for local testing
const localCarts = new Map();

const response = (statusCode, body) => ({
  statusCode,
  headers: {
    'Content-Type': 'application/json',
    'Access-Control-Allow-Origin': '*'
  },
  body: JSON.stringify(body)
});

// Get cart from cart service
async function getCart(userId) {
  if (process.env.USE_DYNAMODB === 'true') {
    const result = await lambda.invoke({
      FunctionName: CART_FUNCTION,
      Payload: JSON.stringify({
        httpMethod: 'GET',
        path: `/internal/cart/${userId}`,
        pathParameters: { userId }
      })
    }).promise();

    const payload = JSON.parse(result.Payload);
    return JSON.parse(payload.body);
  }

  // Local testing - return a cart with items
  if (!localCarts.has(userId)) {
    localCarts.set(userId, { userId, items: [], total: 0 });
  }
  return localCarts.get(userId);
}

// Clear cart after order
async function clearCart(userId) {
  if (process.env.USE_DYNAMODB === 'true') {
    await lambda.invoke({
      FunctionName: CART_FUNCTION,
      Payload: JSON.stringify({
        httpMethod: 'POST',
        path: `/internal/cart/${userId}/clear`,
        pathParameters: { userId }
      })
    }).promise();
  } else {
    localCarts.set(userId, { userId, items: [], total: 0 });
  }
}

// POST /orders - Create order
async function createOrder(body) {
  const { userId } = JSON.parse(body);

  if (!userId) {
    return response(400, { success: false, error: 'userId required' });
  }

  const cart = await getCart(userId);

  if (!cart.items || cart.items.length === 0) {
    return response(400, { success: false, error: 'Cart is empty' });
  }

  const order = {
    id: `order_${uuidv4().slice(0, 8)}`,
    userId,
    items: [...cart.items],
    total: cart.total,
    status: 'confirmed',
    createdAt: new Date().toISOString()
  };

  if (process.env.USE_DYNAMODB === 'true') {
    await dynamodb.put({ TableName: ORDERS_TABLE, Item: order }).promise();
  } else {
    localOrders.set(order.id, order);
  }

  await clearCart(userId);

  return response(201, { success: true, data: order });
}

// GET /orders/{orderId}
async function getOrder(orderId) {
  if (process.env.USE_DYNAMODB === 'true') {
    const result = await dynamodb.get({
      TableName: ORDERS_TABLE,
      Key: { id: orderId }
    }).promise();

    if (!result.Item) {
      return response(404, { success: false, error: 'Order not found' });
    }
    return response(200, { success: true, data: result.Item });
  }

  const order = localOrders.get(orderId);
  if (!order) {
    return response(404, { success: false, error: 'Order not found' });
  }
  return response(200, { success: true, data: order });
}

// GET /orders/user/{userId}
async function getUserOrders(userId) {
  if (process.env.USE_DYNAMODB === 'true') {
    const result = await dynamodb.query({
      TableName: ORDERS_TABLE,
      IndexName: 'userId-index',
      KeyConditionExpression: 'userId = :userId',
      ExpressionAttributeValues: { ':userId': userId }
    }).promise();

    return response(200, { success: true, count: result.Items.length, data: result.Items });
  }

  const userOrders = Array.from(localOrders.values()).filter(o => o.userId === userId);
  return response(200, { success: true, count: userOrders.length, data: userOrders });
}

// For local testing - add item to cart
function addToLocalCart(userId, item) {
  if (!localCarts.has(userId)) {
    localCarts.set(userId, { userId, items: [], total: 0 });
  }
  const cart = localCarts.get(userId);
  cart.items.push(item);
  cart.total = cart.items.reduce((sum, i) => sum + (i.price * i.quantity), 0);
}

exports.handler = async (event) => {
  const { httpMethod, pathParameters, body, path } = event;

  try {
    // Health check
    if (path === '/health' || path === '/orders/health') {
      return response(200, { status: 'healthy', service: 'orders-lambda', timestamp: new Date().toISOString() });
    }

    switch (httpMethod) {
      case 'GET':
        if (pathParameters?.orderId) {
          return await getOrder(pathParameters.orderId);
        }
        if (pathParameters?.userId) {
          return await getUserOrders(pathParameters.userId);
        }
        return response(400, { success: false, error: 'Missing orderId or userId' });

      case 'POST':
        // For local testing, add items to cart first if empty
        if (body) {
          const { userId } = JSON.parse(body);
          const cart = await getCart(userId);
          if (cart.items.length === 0) {
            addToLocalCart(userId, { productId: 'prod_001', name: 'Laptop', price: 999.99, quantity: 1 });
          }
        }
        return await createOrder(body);

      default:
        return response(405, { success: false, error: 'Method not allowed' });
    }
  } catch (error) {
    console.error('Error:', error);
    return response(500, { success: false, error: 'Internal server error' });
  }
};
