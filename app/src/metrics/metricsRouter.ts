import { Router, Request, Response, NextFunction } from 'express';
import { register, collectDefaultMetrics, Counter, Histogram } from 'prom-client';
import { asyncHandler } from '../middleware/errorHandler';

// Collect default Node.js runtime metrics (event loop lag, GC, heap, etc.)
collectDefaultMetrics({ register, prefix: 'saas_node_' });

// ─── RED Metrics ─────────────────────────────────────────────────────────────
// Rate, Errors, Duration — the three golden signals for HTTP services

export const httpRequestsTotal = new Counter({
  name: 'http_requests_total',
  help: 'Total number of HTTP requests',
  labelNames: ['method', 'route', 'status_code'],
  registers: [register],
});

export const httpRequestDuration = new Histogram({
  name: 'http_request_duration_seconds',
  help: 'HTTP request duration in seconds (p50, p95, p99)',
  labelNames: ['method', 'route', 'status_code'],
  // Buckets tuned for a typical API — 10ms to 10s
  buckets: [0.01, 0.05, 0.1, 0.25, 0.5, 1, 2.5, 5, 10],
  registers: [register],
});

export const dbPoolConnectionsActive = new Counter({
  name: 'db_pool_connections_acquired_total',
  help: 'Total number of DB pool connections acquired',
  registers: [register],
});

// ─── Metrics middleware ───────────────────────────────────────────────────────
export function metricsMiddleware(req: Request, res: Response, next: NextFunction): void {
  if (req.path === '/metrics') {
    next();
    return;
  }

  const end = httpRequestDuration.startTimer();
  res.on('finish', () => {
    const matchedRoute = (req.route as { path?: string } | undefined)?.path;
    const route = matchedRoute ? `${req.baseUrl}${matchedRoute}` : req.path;
    const labels = {
      method: req.method,
      route,
      status_code: String(res.statusCode),
    };
    httpRequestsTotal.inc(labels);
    end(labels);
  });

  next();
}

// ─── Metrics endpoint ─────────────────────────────────────────────────────────
export const metricsRouter = Router();

metricsRouter.get(
  '/',
  asyncHandler(async (_req: Request, res: Response): Promise<void> => {
    res.set('Content-Type', register.contentType);
    res.end(await register.metrics());
  }),
);
