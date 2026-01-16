const express = require('express');
const router = express.Router();
const store = require('../data/store');

// GET /cart/:userId - Get user's cart
router.get('/:userId', (req, res) => {
  const cart = store.getCart(req.params.userId);
  res.json({
    success: true,
    data: cart
  });
});

// POST /cart/:userId/items - Add item to cart
router.post('/:userId/items', (req, res) => {
  const { productId, quantity } = req.body;
  const userId = req.params.userId;

  if (!productId || !quantity) {
    return res.status(400).json({
      success: false,
      error: 'productId and quantity are required'
    });
  }

  // Get product details
  const product = store.getProduct(productId);

  if (!product) {
    return res.status(404).json({
      success: false,
      error: 'Product not found'
    });
  }

  const cartItem = {
    productId,
    name: product.name,
    price: product.price,
    quantity: parseInt(quantity)
  };

  const cart = store.addToCart(userId, cartItem);

  res.status(201).json({
    success: true,
    data: cart
  });
});

// DELETE /cart/:userId/items/:productId - Remove item from cart
router.delete('/:userId/items/:productId', (req, res) => {
  const { userId, productId } = req.params;
  const cart = store.removeFromCart(userId, productId);

  res.json({
    success: true,
    data: cart
  });
});

// DELETE /cart/:userId - Clear cart
router.delete('/:userId', (req, res) => {
  const cart = store.clearCart(req.params.userId);
  res.json({
    success: true,
    data: cart
  });
});

module.exports = router;
