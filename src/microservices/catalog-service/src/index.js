const express = require('express');
const { v4: uuidv4 } = require('uuid');
const promClient = require('prom-client');

const app = express();
const PORT = process.env.PORT || 8081;
const SERVICE_NAME = process.env.SERVICE_NAME || 'catalog';

// Prometheus metrics
const collectDefaultMetrics = promClient.collectDefaultMetrics;
collectDefaultMetrics({ prefix: `${SERVICE_NAME}_` });

const httpRequestDuration = new promClient.Histogram({
  name: `${SERVICE_NAME}_http_request_duration_seconds`,
  help: 'Duration of HTTP requests in seconds',
  labelNames: ['method', 'route', 'status_code'],
  buckets: [0.001, 0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1]
});

// In-memory product store
const products = new Map();

// Seed products
const seedProducts = () => {
  const sampleProducts = [
    { id: 'prod_001', name: 'Laptop', description: 'High-performance laptop', price: 999.99, category: 'Electronics', inventory: 50 },
    { id: 'prod_002', name: 'Headphones', description: 'Wireless headphones', price: 149.99, category: 'Electronics', inventory: 100 },
    { id: 'prod_003', name: 'Keyboard', description: 'Mechanical keyboard', price: 89.99, category: 'Electronics', inventory: 75 },
    { id: 'prod_004', name: 'Mouse', description: 'Gaming mouse', price: 59.99, category: 'Electronics', inventory: 120 },
    { id: 'prod_005', name: 'Monitor', description: '27-inch 4K monitor', price: 449.99, category: 'Electronics', inventory: 30 },
    { id: 'prod_006', name: 'Webcam', description: 'HD webcam', price: 79.99, category: 'Electronics', inventory: 60 },
    { id: 'prod_007', name: 'USB Hub', description: '7-port USB hub', price: 29.99, category: 'Accessories', inventory: 200 },
    { id: 'prod_008', name: 'Desk Lamp', description: 'LED desk lamp', price: 39.99, category: 'Office', inventory: 80 },
    { id: 'prod_009', name: 'Chair', description: 'Ergonomic office chair', price: 299.99, category: 'Furniture', inventory: 25 },
    { id: 'prod_010', name: 'Desk Mat', description: 'Large desk mat', price: 24.99, category: 'Accessories', inventory: 150 }
  ];
  sampleProducts.forEach(p => products.set(p.id, p));
};

seedProducts();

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

// GET /products
app.get('/products', (req, res) => {
  res.json({ success: true, count: products.size, data: Array.from(products.values()) });
});

// GET /products/:id
app.get('/products/:id', (req, res) => {
  const product = products.get(req.params.id);
  if (!product) {
    return res.status(404).json({ success: false, error: 'Product not found' });
  }
  res.json({ success: true, data: product });
});

// POST /products
app.post('/products', (req, res) => {
  const { name, description, price, category, inventory } = req.body;
  if (!name || !price) {
    return res.status(400).json({ success: false, error: 'Name and price required' });
  }
  const product = {
    id: `prod_${uuidv4().slice(0, 8)}`,
    name,
    description: description || '',
    price: parseFloat(price),
    category: category || 'General',
    inventory: parseInt(inventory) || 0,
    createdAt: new Date().toISOString()
  };
  products.set(product.id, product);
  res.status(201).json({ success: true, data: product });
});

app.listen(PORT, () => {
  console.log(`Catalog service running on port ${PORT}`);
});
