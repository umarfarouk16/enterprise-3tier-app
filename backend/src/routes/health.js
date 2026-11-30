const router = require('express').Router();
const sequelize = require('../config/database');
const { getRedisClient } = require('../config/redis');

// ALB / Route 53 health check endpoint
router.get('/', async (req, res) => {
  const checks = { status: 'ok', timestamp: new Date().toISOString(), checks: {} };

  try {
    await sequelize.authenticate();
    checks.checks.database = 'healthy';
  } catch {
    checks.checks.database = 'unhealthy';
    checks.status = 'degraded';
  }

  try {
    await Promise.race([
      getRedisClient().ping(),
      new Promise((_, reject) => setTimeout(() => reject(new Error('timeout')), 2000)),
    ]);
    checks.checks.cache = 'healthy';
  } catch {
    checks.checks.cache = 'unhealthy';
  }

  checks.checks.instanceId = process.env.INSTANCE_ID || 'local';
  checks.checks.az = process.env.AWS_AZ || 'local';
  checks.checks.region = process.env.AWS_REGION || 'us-east-1';

  res.status(checks.status === 'ok' ? 200 : 207).json(checks);
});

module.exports = router;
