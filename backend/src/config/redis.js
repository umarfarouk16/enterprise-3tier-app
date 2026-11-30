const Redis = require('ioredis');
const logger = require('./logger');

let client;

const getRedisClient = () => {
  if (client) return client;

  const redisConfig =
    process.env.REDIS_CLUSTER_MODE === 'true'
      ? new Redis.Cluster(
          [
            {
              host: process.env.REDIS_HOST || 'localhost',
              port: parseInt(process.env.REDIS_PORT || '6379'),
            },
          ],
          {
            redisOptions: {
              password: process.env.REDIS_PASSWORD,
              tls: process.env.NODE_ENV === 'production' ? { rejectUnauthorized: false } : undefined,
            },
            enableReadyCheck: true,
            clusterRetryStrategy: (times) => Math.min(times * 100, 3000),
          }
        )
      : new Redis({
          host: process.env.REDIS_HOST || 'localhost',
          port: parseInt(process.env.REDIS_PORT || '6379'),
          password: process.env.REDIS_PASSWORD,
          tls: process.env.NODE_ENV === 'production' ? {} : undefined,
          retryStrategy: (times) => Math.min(times * 50, 2000),
          enableReadyCheck: true,
          maxRetriesPerRequest: 3,
        });

  redisConfig.on('connect', () => logger.info('Redis connected'));
  redisConfig.on('error', (err) => logger.error('Redis error', { err: err.message }));
  redisConfig.on('ready', () => logger.info('Redis ready'));

  client = redisConfig;
  return client;
};

const cache = {
  get: async (key) => {
    try {
      const val = await getRedisClient().get(key);
      return val ? JSON.parse(val) : null;
    } catch (err) {
      logger.warn('Cache GET failed', { key, err: err.message });
      return null;
    }
  },
  set: async (key, value, ttlSeconds = 300) => {
    try {
      await getRedisClient().setex(key, ttlSeconds, JSON.stringify(value));
    } catch (err) {
      logger.warn('Cache SET failed', { key, err: err.message });
    }
  },
  del: async (key) => {
    try {
      await getRedisClient().del(key);
    } catch (err) {
      logger.warn('Cache DEL failed', { key, err: err.message });
    }
  },
  flush: async (pattern) => {
    try {
      const keys = await getRedisClient().keys(pattern);
      if (keys.length) await getRedisClient().del(...keys);
    } catch (err) {
      logger.warn('Cache FLUSH failed', { pattern, err: err.message });
    }
  },
};

module.exports = { getRedisClient, cache };
