// Shared in-memory data store

class DataStore {
  constructor() {
    this.products = new Map();
    this.carts = new Map();
    this.orders = new Map();

    // Seed with sample products
    this.seedProducts();
  }

  seedProducts() {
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

    sampleProducts.forEach(p => this.products.set(p.id, p));
  }

  // Product operations
  getAllProducts() {
    return Array.from(this.products.values());
  }

  getProduct(id) {
    return this.products.get(id);
  }

  createProduct(product) {
    this.products.set(product.id, product);
    return product;
  }

  // Cart operations
  getCart(userId) {
    if (!this.carts.has(userId)) {
      this.carts.set(userId, { userId, items: [], total: 0 });
    }
    return this.carts.get(userId);
  }

  addToCart(userId, item) {
    const cart = this.getCart(userId);
    const existingItem = cart.items.find(i => i.productId === item.productId);

    if (existingItem) {
      existingItem.quantity += item.quantity;
    } else {
      cart.items.push(item);
    }

    cart.total = cart.items.reduce((sum, i) => sum + (i.price * i.quantity), 0);
    return cart;
  }

  removeFromCart(userId, productId) {
    const cart = this.getCart(userId);
    cart.items = cart.items.filter(i => i.productId !== productId);
    cart.total = cart.items.reduce((sum, i) => sum + (i.price * i.quantity), 0);
    return cart;
  }

  clearCart(userId) {
    this.carts.set(userId, { userId, items: [], total: 0 });
    return this.carts.get(userId);
  }

  // Order operations
  createOrder(order) {
    this.orders.set(order.id, order);
    return order;
  }

  getOrder(id) {
    return this.orders.get(id);
  }

  getOrdersByUser(userId) {
    return Array.from(this.orders.values()).filter(o => o.userId === userId);
  }
}

// Singleton instance
const store = new DataStore();
module.exports = store;
