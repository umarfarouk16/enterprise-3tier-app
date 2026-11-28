require('dotenv').config();
const express = require('express');
const cors = require('cors');
const helmet = require('helmet');
const compression = require('compression');
const morgan = require('morgan');
const rateLimit = require('express-rate-limit');

const logger = require('./config/logger');
const { sequelize } = require('./models');

const app = express();
const PORT = process.env.PORT || 3001;

// Security & middleware
app.use(helmet());
app.use(cors({ origin: process.env.CORS_ORIGIN || '*', credentials: true }));
app.use(compression());
app.use(express.json({ limit: '10mb' }));
app.use(morgan('combined', { stream: { write: (msg) => logger.info(msg.trim()) } }));

// Trust proxy (behind ALB)
app.set('trust proxy', 1);

// Rate limiting
const limiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  max: parseInt(process.env.RATE_LIMIT || '500'),
  standardHeaders: true,
  legacyHeaders: false,
  skip: (req) => req.path === '/health',
});
app.use(limiter);

// Routes
app.use('/health', require('./routes/health'));
app.use('/api/auth', require('./routes/auth'));
app.use('/api/products', require('./routes/products'));
app.use('/api/orders', require('./routes/orders'));
app.use('/api/metrics', require('./routes/metrics'));
app.use('/api/users', require('./routes/users'));

// 404
app.use((req, res) => res.status(404).json({ error: 'Route not found' }));

// Error handler
app.use((err, req, res, _next) => {
  logger.error('Unhandled error', { err: err.message, stack: err.stack });
  res.status(500).json({ error: 'Internal server error' });
});

// Graceful shutdown
const shutdown = async (signal) => {
  logger.info(`${signal} received — shutting down gracefully`);
  await sequelize.close();
  process.exit(0);
};
process.on('SIGTERM', () => shutdown('SIGTERM'));
process.on('SIGINT', () => shutdown('SIGINT'));

// Boot
(async () => {
  try {
    await sequelize.authenticate();
    logger.info('Database connected');

    if (process.env.DB_SYNC === 'true') {
      await sequelize.sync({ alter: true });
      logger.info('Models synced');

      // Seed demo data
      const { User, Product } = require('./models');
      const count = await User.count();
      if (count === 0) await seedDemoData({ User, Product });
    }

    app.listen(PORT, () => logger.info(`API running on port ${PORT}`));
  } catch (err) {
    logger.error('Startup failed', { err: err.message });
    process.exit(1);
  }
})();

async function seedDemoData({ User, Product }) {
  const departments = ['Engineering', 'Sales', 'Marketing', 'Operations', 'Finance'];
  await User.bulkCreate([
    { name: 'Alice Chen', email: 'alice@enterprise.com', role: 'admin', department: 'Engineering', isActive: true },
    { name: 'Bob Martinez', email: 'bob@enterprise.com', role: 'manager', department: 'Sales', isActive: true },
    { name: 'Carol White', email: 'carol@enterprise.com', role: 'viewer', department: 'Marketing', isActive: true },
    { name: 'David Kim', email: 'david@enterprise.com', role: 'manager', department: 'Operations', isActive: true },
    { name: 'Eva Johnson', email: 'eva@enterprise.com', role: 'viewer', department: 'Finance', isActive: true },
  ]);

  const categories = ['Electronics', 'Software', 'Hardware', 'Services', 'Networking'];
  const products = Array.from({ length: 30 }, (_, i) => ({
    name: `Enterprise Product ${i + 1}`,
    sku: `SKU-${String(i + 1).padStart(4, '0')}`,
    category: categories[i % categories.length],
    price: (Math.random() * 9000 + 100).toFixed(2),
    stock: Math.floor(Math.random() * 500),
    status: 'active',
    description: `High-quality enterprise-grade product for mission-critical workloads.`,
    reorderPoint: 20,
  }));
  await Product.bulkCreate(products);
  logger.info('Demo data seeded');
}
