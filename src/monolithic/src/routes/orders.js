const express = require('express');
const router = express.Router();
const { v4: uuidv4 } = require('uuid');
const store = require('../data/store');

// POST /orders - Create order from cart
router.post('/', (req, res) => {
  const { userId } = req.body;

  if (!userId) {
    return res.status(400).json({
      success: false,
      error: 'userId is required'
    });
  }

  const cart = store.getCart(userId);

  if (cart.items.length === 0) {
    return res.status(400).json({
      success: false,
      error: 'Cart is empty'
    });
  }

  const order = {
    id: `order_${uuidv4().slice(0, 8)}`,
    userId,
    items: [...cart.items],
    total: cart.total,
    status: 'confirmed',
    createdAt: new Date().toISOString()
  };

  store.createOrder(order);
  store.clearCart(userId);

  res.status(201).json({
    success: true,
    data: order
  });
});

// GET /orders/:orderId - Get order details
router.get('/:orderId', (req, res) => {
  const order = store.getOrder(req.params.orderId);

  if (!order) {
    return res.status(404).json({
      success: false,
      error: 'Order not found'
    });
  }

  res.json({
    success: true,
    data: order
  });
});

// GET /orders/user/:userId - Get user's orders
router.get('/user/:userId', (req, res) => {
  const orders = store.getOrdersByUser(req.params.userId);
  res.json({
    success: true,
    count: orders.length,
    data: orders
  });
});

module.exports = router;
