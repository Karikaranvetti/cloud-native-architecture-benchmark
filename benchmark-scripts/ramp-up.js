import http from 'k6/http';
import { check, sleep } from 'k6';
import { Rate, Trend } from 'k6/metrics';

const errorRate = new Rate('errors');
const responseTime = new Trend('response_time', true);

const BASE_URL = __ENV.BASE_URL || 'http://localhost:3000';
const ARCHITECTURE = __ENV.ARCHITECTURE || 'monolithic';

export const options = {
  stages: [
    { duration: '2m', target: 10 },   // Warm up
    { duration: '3m', target: 50 },   // Ramp to 50
    { duration: '3m', target: 100 },  // Ramp to 100
    { duration: '2m', target: 100 },  // Hold at 100
  ],
  thresholds: {
    http_req_duration: ['p(95)<500', 'p(99)<1000'],
    errors: ['rate<0.05'],
  },
  tags: {
    architecture: ARCHITECTURE,
    scenario: 'ramp-up'
  }
};

const productIds = ['prod_001', 'prod_002', 'prod_003', 'prod_004', 'prod_005'];

export default function() {
  const userId = `user_${__VU}`;

  // Mixed workload
  const start = Date.now();
  const res = http.get(`${BASE_URL}/products`);
  responseTime.add(Date.now() - start);

  const success = check(res, {
    'status is 200': (r) => r.status === 200
  });
  errorRate.add(!success);

  sleep(Math.random() + 0.5);
}
