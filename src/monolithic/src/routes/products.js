const express = require('express');
const router = express.Router();
const { v4: uuidv4 } = require('uuid');
const store = require('../data/store');

// GET /products - List all products
router.get('/', (req, res) => {
  const products = store.getAllProducts();
  res.json({
    success: true,
    count: products.length,
    data: products
  });
});

// GET /products/:id - Get single product
router.get('/:id', (req, res) => {
  const product = store.getProduct(req.params.id);

  if (!product) {
    return res.status(404).json({
      success: false,
      error: 'Product not found'
    });
  }

  res.json({
    success: true,
    data: product
  });
});

// POST /products - Create product
router.post('/', (req, res) => {
  const { name, description, price, category, inventory } = req.body;

  if (!name || !price) {
    return res.status(400).json({
      success: false,
      error: 'Name and price are required'
    });
  }

  const product = {
    id: `prod_${uuidv4().slice(0, 8)}`,
    name,
    description: description || '',
    price: parseFloat(price),
    category: category || 'General',
    inventory: parseInt(inventory) || 0,
    createdAt: new Date().toISOString()
  };

  store.createProduct(product);

  res.status(201).json({
    success: true,
    data: product
  });
});

module.exports = router;
