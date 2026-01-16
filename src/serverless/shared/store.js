// Shared in-memory store for Lambda functions (for local testing)
// In production, use DynamoDB

const products = new Map([
  ['prod_001', { id: 'prod_001', name: 'Laptop', description: 'High-performance laptop', price: 999.99, category: 'Electronics', inventory: 50 }],
  ['prod_002', { id: 'prod_002', name: 'Headphones', description: 'Wireless headphones', price: 149.99, category: 'Electronics', inventory: 100 }],
  ['prod_003', { id: 'prod_003', name: 'Keyboard', description: 'Mechanical keyboard', price: 89.99, category: 'Electronics', inventory: 75 }],
  ['prod_004', { id: 'prod_004', name: 'Mouse', description: 'Gaming mouse', price: 59.99, category: 'Electronics', inventory: 120 }],
  ['prod_005', { id: 'prod_005', name: 'Monitor', description: '27-inch 4K monitor', price: 449.99, category: 'Electronics', inventory: 30 }],
  ['prod_006', { id: 'prod_006', name: 'Webcam', description: 'HD webcam', price: 79.99, category: 'Electronics', inventory: 60 }],
  ['prod_007', { id: 'prod_007', name: 'USB Hub', description: '7-port USB hub', price: 29.99, category: 'Accessories', inventory: 200 }],
  ['prod_008', { id: 'prod_008', name: 'Desk Lamp', description: 'LED desk lamp', price: 39.99, category: 'Office', inventory: 80 }],
  ['prod_009', { id: 'prod_009', name: 'Chair', description: 'Ergonomic office chair', price: 299.99, category: 'Furniture', inventory: 25 }],
  ['prod_010', { id: 'prod_010', name: 'Desk Mat', description: 'Large desk mat', price: 24.99, category: 'Accessories', inventory: 150 }]
]);

module.exports = { products };
