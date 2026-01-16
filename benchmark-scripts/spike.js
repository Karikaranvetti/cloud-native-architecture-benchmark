import http from 'k6/http';
import { check, sleep } from 'k6';
import { Rate, Trend } from 'k6/metrics';

const errorRate = new Rate('errors');
const responseTime = new Trend('response_time', true);

const BASE_URL = __ENV.BASE_URL || 'http://localhost:3000';
const ARCHITECTURE = __ENV.ARCHITECTURE || 'monolithic';

export const options = {
  stages: [
    { duration: '1m', target: 50 },   // Normal load
    { duration: '30s', target: 200 }, // Spike!
    { duration: '2m', target: 200 },  // Stay at spike
    { duration: '30s', target: 50 },  // Scale down
    { duration: '1m', target: 50 },   // Recovery
  ],
  thresholds: {
    http_req_duration: ['p(95)<1000'],
    errors: ['rate<0.1'],
  },
  tags: {
    architecture: ARCHITECTURE,
    scenario: 'spike'
  }
};

export default function() {
  const start = Date.now();
  const res = http.get(`${BASE_URL}/products`);
  responseTime.add(Date.now() - start);

  errorRate.add(!check(res, { 'status 200': (r) => r.status === 200 }));
  sleep(Math.random() * 0.5 + 0.2);
}
