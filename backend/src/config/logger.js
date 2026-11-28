const { createLogger, format, transports } = require('winston');

const logger = createLogger({
  level: process.env.LOG_LEVEL || 'info',
  format: format.combine(
    format.timestamp(),
    format.errors({ stack: true }),
    process.env.NODE_ENV === 'production'
      ? format.json()
      : format.combine(format.colorize(), format.simple())
  ),
  defaultMeta: {
    service: 'enterprise-api',
    instanceId: process.env.INSTANCE_ID || 'local',
  },
  transports: [new transports.Console()],
});

module.exports = logger;
