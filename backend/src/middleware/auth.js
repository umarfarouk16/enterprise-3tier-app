const jwt = require('jsonwebtoken');
const { cache } = require('../config/redis');
const logger = require('../config/logger');

const auth = async (req, res, next) => {
  const token = req.headers.authorization?.replace('Bearer ', '');
  if (!token) return res.status(401).json({ error: 'No token provided' });

  try {
    // Check token blacklist in Redis
    const blacklisted = await cache.get(`blacklist:${token}`);
    if (blacklisted) return res.status(401).json({ error: 'Token revoked' });

    const decoded = jwt.verify(token, process.env.JWT_SECRET || 'dev-secret-change-in-prod');
    req.user = decoded;
    next();
  } catch (err) {
    logger.warn('Auth failed', { err: err.message });
    return res.status(401).json({ error: 'Invalid token' });
  }
};

const requireRole = (...roles) =>
  (req, res, next) => {
    if (!roles.includes(req.user?.role)) {
      return res.status(403).json({ error: 'Insufficient permissions' });
    }
    next();
  };

module.exports = { auth, requireRole };
