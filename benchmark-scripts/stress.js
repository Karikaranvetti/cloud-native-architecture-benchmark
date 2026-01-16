import http from 'k6/http';
import { check, sleep } from 'k6';
import { Rate, Trend } from 'k6/metrics';

const errorRate = new Rate('errors');
const responseTime = new Trend('response_time', true);

const BASE_URL = __ENV.BASE_URL || 'http://localhost:3000';
const ARCHITECTURE = __ENV.ARCHITECTURE || 'monolithic';

export const options = {
  stages: [
    { duration: '2m', target: 50 },
    { duration: '2m', target: 100 },
    { duration: '2m', target: 200 },
    { duration: '2m', target: 300 },
    { duration: '2m', target: 400 },
    { duration: '2m', target: 500 },
    { duration: '2m', target: 0 },    // Recovery
  ],
  thresholds: {
    errors: ['rate<0.5'], // Allow higher error rate to find breaking point
  },
  tags: {
    architecture: ARCHITECTURE,
    scenario: 'stress'
  }
};

export default function() {
  const start = Date.now();
  const res = http.get(`${BASE_URL}/products`);
  responseTime.add(Date.now() - start);

  errorRate.add(!check(res, { 'status 200': (r) => r.status === 200 }));
  sleep(0.1);
}
