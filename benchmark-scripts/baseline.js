import http from 'k6/http';
import { check, group, sleep } from 'k6';
import { Rate, Trend, Counter } from 'k6/metrics';
import { textSummary } from 'https://jslib.k6.io/k6-summary/0.0.2/index.js';

// Custom metrics
const errorRate = new Rate('errors');
const catalogLatency = new Trend('catalog_latency', true);
const cartLatency = new Trend('cart_latency', true);
const orderLatency = new Trend('order_latency', true);
const requestCount = new Counter('total_requests');

// Configuration
const BASE_URL = __ENV.BASE_URL || 'http://localhost:3000';
const ARCHITECTURE = __ENV.ARCHITECTURE || 'monolithic';

export const options = {
  scenarios: {
    baseline: {
      executor: 'constant-vus',
      vus: 10,
      duration: '5m',
    }
  },
  thresholds: {
    http_req_duration: ['p(95)<500'],
    errors: ['rate<0.01'],
  },
  tags: {
    architecture: ARCHITECTURE,
    scenario: 'baseline'
  }
};

// Test data
const productIds = ['prod_001', 'prod_002', 'prod_003', 'prod_004', 'prod_005'];

export default function() {
  const userId = `user_${__VU}_${__ITER}`;

  // 70% read operations, 30% write operations
  const operationType = Math.random();

  if (operationType < 0.5) {
    // GET products (50%)
    group('Catalog - List Products', () => {
      const start = Date.now();
      const res = http.get(`${BASE_URL}/products`);
      catalogLatency.add(Date.now() - start);
      requestCount.add(1);

      const success = check(res, {
        'status is 200': (r) => r.status === 200,
        'has products': (r) => JSON.parse(r.body).data?.length > 0
      });
      errorRate.add(!success);
    });

  } else if (operationType < 0.7) {
    // GET single product (20%)
    group('Catalog - Get Product', () => {
      const productId = productIds[Math.floor(Math.random() * productIds.length)];
      const start = Date.now();
      const res = http.get(`${BASE_URL}/products/${productId}`);
      catalogLatency.add(Date.now() - start);
      requestCount.add(1);

      const success = check(res, {
        'status is 200': (r) => r.status === 200,
        'has product data': (r) => JSON.parse(r.body).data?.id === productId
      });
      errorRate.add(!success);
    });

  } else if (operationType < 0.85) {
    // Cart operations (15%)
    group('Cart - Add Item', () => {
      const productId = productIds[Math.floor(Math.random() * productIds.length)];
      const payload = JSON.stringify({
        productId: productId,
        quantity: Math.floor(Math.random() * 3) + 1
      });

      const start = Date.now();
      const res = http.post(`${BASE_URL}/cart/${userId}/items`, payload, {
        headers: { 'Content-Type': 'application/json' }
      });
      cartLatency.add(Date.now() - start);
      requestCount.add(1);

      const success = check(res, {
        'status is 201': (r) => r.status === 201,
        'cart updated': (r) => JSON.parse(r.body).success === true
      });
      errorRate.add(!success);
    });

  } else if (operationType < 0.95) {
    // Get cart (10%)
    group('Cart - Get Cart', () => {
      const start = Date.now();
      const res = http.get(`${BASE_URL}/cart/${userId}`);
      cartLatency.add(Date.now() - start);
      requestCount.add(1);

      const success = check(res, {
        'status is 200': (r) => r.status === 200
      });
      errorRate.add(!success);
    });

  } else {
    // Create order (5%)
    group('Orders - Create Order', () => {
      // First add item to cart
      const productId = productIds[Math.floor(Math.random() * productIds.length)];
      http.post(`${BASE_URL}/cart/${userId}/items`, JSON.stringify({
        productId: productId,
        quantity: 1
      }), { headers: { 'Content-Type': 'application/json' } });

      // Then create order
      const start = Date.now();
      const res = http.post(`${BASE_URL}/orders`, JSON.stringify({
        userId: userId
      }), { headers: { 'Content-Type': 'application/json' } });
      orderLatency.add(Date.now() - start);
      requestCount.add(1);

      const success = check(res, {
        'status is 201': (r) => r.status === 201,
        'order created': (r) => JSON.parse(r.body).data?.id !== undefined
      });
      errorRate.add(!success);
    });
  }

  sleep(Math.random() * 2 + 0.5); // 0.5-2.5 second think time
}

export function handleSummary(data) {
  return {
    [`results/baseline_${ARCHITECTURE}_${Date.now()}.json`]: JSON.stringify(data, null, 2),
    stdout: textSummary(data, { indent: '  ', enableColors: true })
  };
}
