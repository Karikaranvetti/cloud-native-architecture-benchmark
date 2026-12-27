import http from 'k6/http';
import { check, sleep } from 'k6';
import { Rate, Trend } from 'k6/metrics';

const errorRate = new Rate('errors');
const productLatency = new Trend('product_latency');
const cartLatency = new Trend('cart_latency');
const orderLatency = new Trend('order_latency');

const BASE_URL = __ENV.BASE_URL || 'http://localhost:3000';
const READ_RATIO = parseFloat(__ENV.READ_RATIO) || 0.7;

const testUsers = ['user1', 'user2', 'user3', 'user4', 'user5'];
// Use actual product IDs from the app
const productIds = ['prod_001', 'prod_002', 'prod_003', 'prod_004', 'prod_005'];

export default function() {
    const userId = testUsers[Math.floor(Math.random() * testUsers.length)];
    const productId = productIds[Math.floor(Math.random() * productIds.length)];

    if (Math.random() < READ_RATIO) {
        const readOp = Math.random();
        if (readOp < 0.5) {
            const start = Date.now();
            const res = http.get(`${BASE_URL}/products`);
            productLatency.add(Date.now() - start);
            check(res, { 'products status 200': (r) => r.status === 200 });
            errorRate.add(res.status !== 200);
        } else if (readOp < 0.8) {
            const start = Date.now();
            const res = http.get(`${BASE_URL}/products/${productId}`);
            productLatency.add(Date.now() - start);
            check(res, { 'product status 200': (r) => r.status === 200 || r.status === 404 });
            errorRate.add(res.status >= 500);
        } else {
            const start = Date.now();
            const res = http.get(`${BASE_URL}/cart/${userId}`);
            cartLatency.add(Date.now() - start);
            check(res, { 'cart status 200': (r) => r.status === 200 });
            errorRate.add(res.status !== 200);
        }
    } else {
        const writeOp = Math.random();
        if (writeOp < 0.6) {
            const start = Date.now();
            const res = http.post(
                `${BASE_URL}/cart/${userId}/items`,
                JSON.stringify({ productId: productId, quantity: 1 }),
                { headers: { 'Content-Type': 'application/json' } }
            );
            cartLatency.add(Date.now() - start);
            check(res, { 'add to cart ok': (r) => r.status === 200 || r.status === 201 });
            errorRate.add(res.status >= 400);
        } else {
            const start = Date.now();
            const res = http.post(
                `${BASE_URL}/orders`,
                JSON.stringify({ userId: userId }),
                { headers: { 'Content-Type': 'application/json' } }
            );
            orderLatency.add(Date.now() - start);
            check(res, { 'create order ok': (r) => r.status === 200 || r.status === 201 || r.status === 400 });
            errorRate.add(res.status >= 500);
        }
    }
    sleep(0.1 + Math.random() * 0.2);
}
