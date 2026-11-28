const router = require('express').Router();
const { Op } = require('sequelize');
const { Product } = require('../models');
const { cache } = require('../config/redis');
const { auth, requireRole } = require('../middleware/auth');
const logger = require('../config/logger');

// GET /api/products
router.get('/', auth, async (req, res) => {
  try {
    const { page = 1, limit = 20, search, category, status } = req.query;
    const cacheKey = `products:${JSON.stringify(req.query)}`;

    const cached = await cache.get(cacheKey);
    if (cached) return res.json({ ...cached, cached: true });

    const where = {};
    if (search) where.name = { [Op.iLike]: `%${search}%` };
    if (category) where.category = category;
    if (status) where.status = status;

    const offset = (parseInt(page) - 1) * parseInt(limit);
    const { count, rows } = await Product.findAndCountAll({
      where,
      limit: parseInt(limit),
      offset,
      order: [['createdAt', 'DESC']],
    });

    const result = {
      data: rows,
      pagination: { total: count, page: parseInt(page), limit: parseInt(limit), pages: Math.ceil(count / limit) },
    };

    await cache.set(cacheKey, result, 60); // 60s cache
    res.json(result);
  } catch (err) {
    logger.error('Get products error', { err: err.message });
    res.status(500).json({ error: 'Internal server error' });
  }
});

// GET /api/products/:id
router.get('/:id', auth, async (req, res) => {
  try {
    const cached = await cache.get(`product:${req.params.id}`);
    if (cached) return res.json({ ...cached, cached: true });

    const product = await Product.findByPk(req.params.id);
    if (!product) return res.status(404).json({ error: 'Product not found' });

    await cache.set(`product:${req.params.id}`, product, 120);
    res.json(product);
  } catch (err) {
    res.status(500).json({ error: 'Internal server error' });
  }
});

// POST /api/products
router.post('/', auth, requireRole('admin', 'manager'), async (req, res) => {
  try {
    const product = await Product.create(req.body);
    await cache.flush('products:*');
    logger.info('Product created', { productId: product.id, userId: req.user.id });
    res.status(201).json(product);
  } catch (err) {
    if (err.name === 'SequelizeUniqueConstraintError')
      return res.status(409).json({ error: 'SKU already exists' });
    res.status(500).json({ error: 'Internal server error' });
  }
});

// PUT /api/products/:id
router.put('/:id', auth, requireRole('admin', 'manager'), async (req, res) => {
  try {
    const product = await Product.findByPk(req.params.id);
    if (!product) return res.status(404).json({ error: 'Product not found' });

    await product.update(req.body);
    await cache.del(`product:${req.params.id}`);
    await cache.flush('products:*');
    res.json(product);
  } catch (err) {
    res.status(500).json({ error: 'Internal server error' });
  }
});

// DELETE /api/products/:id
router.delete('/:id', auth, requireRole('admin'), async (req, res) => {
  try {
    const product = await Product.findByPk(req.params.id);
    if (!product) return res.status(404).json({ error: 'Product not found' });

    await product.update({ status: 'discontinued' });
    await cache.del(`product:${req.params.id}`);
    await cache.flush('products:*');
    res.json({ message: 'Product discontinued' });
  } catch (err) {
    res.status(500).json({ error: 'Internal server error' });
  }
});

module.exports = router;
