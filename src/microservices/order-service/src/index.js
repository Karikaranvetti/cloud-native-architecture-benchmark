const express = require('express');
const axios = require('axios');
const { v4: uuidv4 } = require('uuid');
const promClient = require('prom-client');

const app = express();
const PORT = process.env.PORT || 8083;
const SERVICE_NAME = process.env.SERVICE_NAME || 'orders';
const CART_URL = process.env.CART_URL || 'http://localhost:8082';

// Prometheus metrics
const collectDefaultMetrics = promClient.collectDefaultMetrics;
collectDefaultMetrics({ prefix: `${SERVICE_NAME}_` });

const httpRequestDuration = new promClient.Histogram({
  name: `${SERVICE_NAME}_http_request_duration_seconds`,
  help: 'Duration of HTTP requests in seconds',
  labelNames: ['method', 'route', 'status_code'],
  buckets: [0.001, 0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1]
});

const externalCallDuration = new promClient.Histogram({
  name: `${SERVICE_NAME}_external_call_duration_seconds`,
  help: 'Duration of external service calls',
  labelNames: ['service', 'endpoint'],
  buckets: [0.01, 0.05, 0.1, 0.25, 0.5, 1, 2.5]
});

// In-memory order store
const orders = new Map();

// Middleware
app.use(express.json());

app.use((req, res, next) => {
  const start = Date.now();
  res.on('finish', () => {
    const duration = (Date.now() - start) / 1000;
    httpRequestDuration.labels(req.method, req.route?.path || req.path, res.statusCode).observe(duration);
  });
  next();
});

// Routes
app.get('/health', (req, res) => {
  res.json({ status: 'healthy', service: SERVICE_NAME, timestamp: new Date().toISOString() });
});

app.get('/metrics', async (req, res) => {
  res.set('Content-Type', promClient.register.contentType);
  res.end(await promClient.register.metrics());
});

// POST /orders - Create order
app.post('/orders', async (req, res) => {
  try {
    const { userId } = req.body;

    if (!userId) {
      return res.status(400).json({ success: false, error: 'userId required' });
    }

    // Get cart from cart service
    const cartStart = Date.now();
    const cartResponse = await axios.get(`${CART_URL}/internal/cart/${userId}`, { timeout: 5000 });
    externalCallDuration.labels('cart', 'getCart').observe((Date.now() - cartStart) / 1000);

    const cart = cartResponse.data;

    if (!cart.items || cart.items.length === 0) {
      return res.status(400).json({ success: false, error: 'Cart is empty' });
    }

    // Create order
    const order = {
      id: `order_${uuidv4().slice(0, 8)}`,
      userId,
      items: [...cart.items],
      total: cart.total,
      status: 'confirmed',
      createdAt: new Date().toISOString()
    };

    orders.set(order.id, order);

    // Clear cart
    const clearStart = Date.now();
    await axios.post(`${CART_URL}/internal/cart/${userId}/clear`, {}, { timeout: 5000 });
    externalCallDuration.labels('cart', 'clearCart').observe((Date.now() - clearStart) / 1000);

    res.status(201).json({ success: true, data: order });

  } catch (error) {
    console.error('Order creation error:', error.message);
    res.status(500).json({ success: false, error: 'Internal server error' });
  }
});

// GET /orders/:orderId
app.get('/orders/:orderId', (req, res) => {
  const order = orders.get(req.params.orderId);
  if (!order) {
    return res.status(404).json({ success: false, error: 'Order not found' });
  }
  res.json({ success: true, data: order });
});

// GET /orders/user/:userId
app.get('/orders/user/:userId', (req, res) => {
  const userOrders = Array.from(orders.values()).filter(o => o.userId === req.params.userId);
  res.json({ success: true, count: userOrders.length, data: userOrders });
});

app.listen(PORT, () => {
  console.log(`Order service running on port ${PORT}`);
  console.log(`Cart URL: ${CART_URL}`);
});
