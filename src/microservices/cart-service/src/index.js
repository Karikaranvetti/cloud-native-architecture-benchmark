const express = require('express');
const axios = require('axios');
const promClient = require('prom-client');

const app = express();
const PORT = process.env.PORT || 8082;
const SERVICE_NAME = process.env.SERVICE_NAME || 'cart';
const CATALOG_URL = process.env.CATALOG_URL || 'http://localhost:8081';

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

// In-memory cart store
const carts = new Map();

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

// Helper: Get product from catalog service
async function getProductFromCatalog(productId) {
  const start = Date.now();
  try {
    const response = await axios.get(`${CATALOG_URL}/products/${productId}`, { timeout: 5000 });
    externalCallDuration.labels('catalog', 'getProduct').observe((Date.now() - start) / 1000);
    return response.data.data;
  } catch (error) {
    externalCallDuration.labels('catalog', 'getProduct').observe((Date.now() - start) / 1000);
    throw error;
  }
}

// Helper: Get or create cart
function getCart(userId) {
  if (!carts.has(userId)) {
    carts.set(userId, { userId, items: [], total: 0 });
  }
  return carts.get(userId);
}

// Routes
app.get('/health', (req, res) => {
  res.json({ status: 'healthy', service: SERVICE_NAME, timestamp: new Date().toISOString() });
});

app.get('/metrics', async (req, res) => {
  res.set('Content-Type', promClient.register.contentType);
  res.end(await promClient.register.metrics());
});

// GET /cart/:userId
app.get('/cart/:userId', (req, res) => {
  const cart = getCart(req.params.userId);
  res.json({ success: true, data: cart });
});

// POST /cart/:userId/items
app.post('/cart/:userId/items', async (req, res) => {
  try {
    const { productId, quantity } = req.body;
    const userId = req.params.userId;

    if (!productId || !quantity) {
      return res.status(400).json({ success: false, error: 'productId and quantity required' });
    }

    // Call catalog service to get product details
    const product = await getProductFromCatalog(productId);

    const cart = getCart(userId);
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
    res.status(201).json({ success: true, data: cart });

  } catch (error) {
    if (error.response?.status === 404) {
      return res.status(404).json({ success: false, error: 'Product not found' });
    }
    res.status(500).json({ success: false, error: 'Internal server error' });
  }
});

// DELETE /cart/:userId/items/:productId
app.delete('/cart/:userId/items/:productId', (req, res) => {
  const cart = getCart(req.params.userId);
  cart.items = cart.items.filter(i => i.productId !== req.params.productId);
  cart.total = cart.items.reduce((sum, i) => sum + (i.price * i.quantity), 0);
  res.json({ success: true, data: cart });
});

// DELETE /cart/:userId (clear cart)
app.delete('/cart/:userId', (req, res) => {
  carts.set(req.params.userId, { userId: req.params.userId, items: [], total: 0 });
  res.json({ success: true, data: carts.get(req.params.userId) });
});

// Internal: Get cart for order service
app.get('/internal/cart/:userId', (req, res) => {
  const cart = getCart(req.params.userId);
  res.json(cart);
});

// Internal: Clear cart after order
app.post('/internal/cart/:userId/clear', (req, res) => {
  carts.set(req.params.userId, { userId: req.params.userId, items: [], total: 0 });
  res.json({ success: true });
});

app.listen(PORT, () => {
  console.log(`Cart service running on port ${PORT}`);
  console.log(`Catalog URL: ${CATALOG_URL}`);
});
