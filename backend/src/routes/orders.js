const router = require('express').Router();
const { Op } = require('sequelize');
const { Order, OrderItem, Product, User } = require('../models');
const { cache } = require('../config/redis');
const { auth, requireRole } = require('../middleware/auth');
const logger = require('../config/logger');

// GET /api/orders
router.get('/', auth, async (req, res) => {
  try {
    const { page = 1, limit = 20, status, userId } = req.query;
    const where = {};
    if (status) where.status = status;
    if (userId && req.user.role !== 'viewer') where.userId = userId;
    if (req.user.role === 'viewer') where.userId = req.user.id;

    const offset = (parseInt(page) - 1) * parseInt(limit);
    const { count, rows } = await Order.findAndCountAll({
      where,
      include: [
        { model: User, attributes: ['id', 'name', 'email'] },
        {
          model: OrderItem,
          as: 'items',
          include: [{ model: Product, attributes: ['id', 'name', 'sku', 'imageUrl'] }],
        },
      ],
      limit: parseInt(limit),
      offset,
      order: [['createdAt', 'DESC']],
    });

    res.json({
      data: rows,
      pagination: { total: count, page: parseInt(page), limit: parseInt(limit), pages: Math.ceil(count / limit) },
    });
  } catch (err) {
    logger.error('Get orders error', { err: err.message });
    res.status(500).json({ error: 'Internal server error' });
  }
});

// POST /api/orders
router.post('/', auth, async (req, res) => {
  const { items, shippingAddress, notes } = req.body;
  if (!items?.length) return res.status(400).json({ error: 'Order must have items' });

  try {
    let totalAmount = 0;
    const orderItems = [];

    for (const item of items) {
      const product = await Product.findByPk(item.productId);
      if (!product || product.status !== 'active')
        return res.status(400).json({ error: `Product ${item.productId} unavailable` });
      if (product.stock < item.quantity)
        return res.status(400).json({ error: `Insufficient stock for ${product.name}` });

      const lineTotal = parseFloat(product.price) * item.quantity;
      totalAmount += lineTotal;
      orderItems.push({ productId: product.id, quantity: item.quantity, unitPrice: product.price, totalPrice: lineTotal });

      await product.update({ stock: product.stock - item.quantity });
    }

    const orderNumber = `ORD-${Date.now()}-${Math.random().toString(36).slice(2, 6).toUpperCase()}`;
    const order = await Order.create({ orderNumber, totalAmount, shippingAddress, notes, userId: req.user.id });
    await OrderItem.bulkCreate(orderItems.map((i) => ({ ...i, orderId: order.id })));

    await cache.flush('metrics:*');
    logger.info('Order created', { orderId: order.id, userId: req.user.id, totalAmount });
    res.status(201).json(order);
  } catch (err) {
    logger.error('Create order error', { err: err.message });
    res.status(500).json({ error: 'Internal server error' });
  }
});

// PATCH /api/orders/:id/status
router.patch('/:id/status', auth, requireRole('admin', 'manager'), async (req, res) => {
  try {
    const order = await Order.findByPk(req.params.id);
    if (!order) return res.status(404).json({ error: 'Order not found' });
    await order.update({ status: req.body.status });
    res.json(order);
  } catch (err) {
    res.status(500).json({ error: 'Internal server error' });
  }
});

module.exports = router;
