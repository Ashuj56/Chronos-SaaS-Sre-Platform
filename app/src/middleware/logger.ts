import { IncomingMessage, ServerResponse } from 'http';
import pino from 'pino';
import pinoHttp from 'pino-http';
import { v4 as uuidv4 } from 'uuid';

// ─── Root logger ──────────────────────────────────────────────────────────────
export const logger = pino({
  level: process.env.LOG_LEVEL ?? 'info',
  // Pretty-print in development; pure JSON in production / containers
  transport:
    process.env.NODE_ENV === 'development'
      ? { target: 'pino-pretty', options: { colorize: true, translateTime: 'SYS:standard' } }
      : undefined,
  base: {
    service: 'saas-time-tracker',
    env: process.env.NODE_ENV,
  },
});

// ─── HTTP request logger middleware ───────────────────────────────────────────
// Logs every request with: request_id, method, path, status, duration_ms
export const httpLogger = pinoHttp({
  logger,
  genReqId: (req) => (req.headers['x-request-id'] as string) ?? uuidv4(),
  customLogLevel: (_req, res, err) => {
    if (err || res.statusCode >= 500) return 'error';
    if (res.statusCode >= 400) return 'warn';
    return 'info';
  },
  serializers: {
    req: (req: IncomingMessage): Record<string, unknown> => ({
      id: req.id,
      method: req.method,
      url: req.url,
      tenant_id: (req.headers['x-tenant-id'] as string | undefined) ?? 'unknown',
    }),
    res: (res: ServerResponse): Record<string, unknown> => ({
      statusCode: res.statusCode,
    }),
  },
});
