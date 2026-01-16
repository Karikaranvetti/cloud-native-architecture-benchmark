import http from 'k6/http';
import { check, sleep } from 'k6';
import { Rate, Trend, Counter } from 'k6/metrics';

const errorRate = new Rate('errors');
const catalogLatency = new Trend('catalog_latency', true);
const cartLatency = new Trend('cart_latency', true);
const orderLatency = new Trend('order_latency', true);

const BASE_URL = __ENV.BASE_URL || 'http://localhost:3000';
const ARCHITECTURE = __ENV.ARCHITECTURE || 'monolithic';

export const options = {
  scenarios: {
    steady_high: {
      executor: 'constant-vus',
      vus: 100,
      duration: '10m',
    }
  },
  thresholds: {
    http_req_duration: ['p(95)<500', 'p(99)<1000'],
    errors: ['rate<0.01'],
  },
  tags: {
    architecture: ARCHITECTURE,
    scenario: 'steady-high'
  }
};

const productIds = ['prod_001', 'prod_002', 'prod_003', 'prod_004', 'prod_005'];

export default function() {
  const userId = `user_${__VU}_${__ITER % 100}`;
  const operation = Math.random();

  if (operation < 0.6) {
    const start = Date.now();
    const res = http.get(`${BASE_URL}/products`);
    catalogLatency.add(Date.now() - start);
    errorRate.add(!check(res, { 'status 200': (r) => r.status === 200 }));
  } else if (operation < 0.8) {
    const productId = productIds[Math.floor(Math.random() * productIds.length)];
    const start = Date.now();
    const res = http.post(`${BASE_URL}/cart/${userId}/items`,
      JSON.stringify({ productId, quantity: 1 }),
      { headers: { 'Content-Type': 'application/json' } }
    );
    cartLatency.add(Date.now() - start);
    errorRate.add(!check(res, { 'status 201': (r) => r.status === 201 }));
  } else {
    // Setup cart then order
    const productId = productIds[Math.floor(Math.random() * productIds.length)];
    http.post(`${BASE_URL}/cart/${userId}/items`,
      JSON.stringify({ productId, quantity: 1 }),
      { headers: { 'Content-Type': 'application/json' } }
    );

    const start = Date.now();
    const res = http.post(`${BASE_URL}/orders`,
      JSON.stringify({ userId }),
      { headers: { 'Content-Type': 'application/json' } }
    );
    orderLatency.add(Date.now() - start);
    errorRate.add(!check(res, { 'status 201': (r) => r.status === 201 }));
  }

  sleep(Math.random() + 0.3);
}
