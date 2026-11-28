const router = require('express').Router();
const { Op, fn, col, literal } = require('sequelize');
const { Order, Product, User } = require('../models');
const { cache } = require('../config/redis');
const { auth } = require('../middleware/auth');

// GET /api/metrics/dashboard — cached KPIs
router.get('/dashboard', auth, async (req, res) => {
  const cacheKey = 'metrics:dashboard';
  const cached = await cache.get(cacheKey);
  if (cached) return res.json({ ...cached, cached: true });

  const now = new Date();
  const thirtyDaysAgo = new Date(now - 30 * 24 * 60 * 60 * 1000);
  const sevenDaysAgo = new Date(now - 7 * 24 * 60 * 60 * 1000);

  const [
    totalRevenue,
    revenueThisMonth,
    totalOrders,
    ordersThisWeek,
    totalProducts,
    lowStockProducts,
    totalUsers,
    activeUsers,
    ordersByStatus,
    revenueByDay,
    topProducts,
  ] = await Promise.all([
    Order.sum('totalAmount', { where: { status: { [Op.ne]: 'cancelled' } } }),
    Order.sum('totalAmount', {
      where: { status: { [Op.ne]: 'cancelled' }, createdAt: { [Op.gte]: thirtyDaysAgo } },
    }),
    Order.count(),
    Order.count({ where: { createdAt: { [Op.gte]: sevenDaysAgo } } }),
    Product.count({ where: { status: 'active' } }),
    Product.count({ where: { stock: { [Op.lte]: literal('"reorderPoint"') }, status: 'active' } }),
    User.count(),
    User.count({ where: { lastLogin: { [Op.gte]: sevenDaysAgo } } }),
    Order.findAll({
      attributes: ['status', [fn('COUNT', col('id')), 'count']],
      group: ['status'],
      raw: true,
    }),
    Order.findAll({
      attributes: [
        [fn('DATE', col('createdAt')), 'date'],
        [fn('SUM', col('totalAmount')), 'revenue'],
        [fn('COUNT', col('id')), 'orders'],
      ],
      where: { createdAt: { [Op.gte]: thirtyDaysAgo }, status: { [Op.ne]: 'cancelled' } },
      group: [fn('DATE', col('createdAt'))],
      order: [[fn('DATE', col('createdAt')), 'ASC']],
      raw: true,
    }),
    Product.findAll({
      attributes: ['id', 'name', 'sku', 'price', 'stock', 'category'],
      order: [['stock', 'ASC']],
      limit: 5,
      where: { status: 'active' },
    }),
  ]);

  const result = {
    kpis: {
      totalRevenue: parseFloat(totalRevenue || 0).toFixed(2),
      revenueThisMonth: parseFloat(revenueThisMonth || 0).toFixed(2),
      totalOrders,
      ordersThisWeek,
      totalProducts,
      lowStockProducts,
      totalUsers,
      activeUsers,
    },
    ordersByStatus,
    revenueByDay,
    topProducts,
    generatedAt: now.toISOString(),
  };

  await cache.set(cacheKey, result, 120); // 2min cache
  res.json(result);
});

// GET /api/metrics/system — instance info
router.get('/system', auth, async (req, res) => {
  res.json({
    instanceId: process.env.INSTANCE_ID || 'local',
    az: process.env.AWS_AZ || 'local',
    region: process.env.AWS_REGION || 'us-east-1',
    tier: process.env.TIER || 'app',
    uptime: process.uptime(),
    memory: process.memoryUsage(),
    nodeVersion: process.version,
    timestamp: new Date().toISOString(),
  });
});

module.exports = router;
