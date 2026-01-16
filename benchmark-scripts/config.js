export const CONFIG = {
  // Base URLs for different architectures
  urls: {
    monolithic: __ENV.MONOLITH_URL || 'http://localhost:3000',
    microservices: __ENV.MICROSERVICES_URL || 'http://localhost:8080',
    serviceMesh: __ENV.SERVICE_MESH_URL || 'http://localhost:8080',
    serverless: __ENV.SERVERLESS_URL || 'https://your-api-gateway.amazonaws.com/prod'
  },

  // Test thresholds
  thresholds: {
    http_req_duration: ['p(95)<500', 'p(99)<1000'],
    http_req_failed: ['rate<0.01'],
    errors: ['rate<0.01']
  }
};
