import { Router, Request, Response } from 'express';
import { checkDbHealth } from '../db/pool';
import { asyncHandler } from '../middleware/errorHandler';

export const healthRouter = Router();

/**
 * GET /healthz — Liveness probe
 * Fast check that the event loop is responsive.
 * Kubernetes uses this to decide whether to RESTART a container.
 * Never call the DB here — if the DB is down we still want the pod
 * to stay alive (and serve /metrics, etc.); only readiness blocks traffic.
 */
healthRouter.get('/healthz', (_req: Request, res: Response): void => {
  res.status(200).json({
    status: 'ok',
    uptime_seconds: Math.floor(process.uptime()),
    timestamp: new Date().toISOString(),
  });
});

/**
 * GET /readyz — Readiness probe
 * Checks DB connectivity. Kubernetes uses this to decide whether to
 * ROUTE TRAFFIC to a pod. Returns 503 when the DB is unreachable,
 * causing the pod to be removed from the load-balancer endpoints.
 */
healthRouter.get(
  '/readyz',
  asyncHandler(async (_req: Request, res: Response): Promise<void> => {
    const dbHealthy = await checkDbHealth();

    if (!dbHealthy) {
      res.status(503).json({
        status: 'unavailable',
        checks: { database: 'unhealthy' },
        timestamp: new Date().toISOString(),
      });
      return;
    }

    res.status(200).json({
      status: 'ready',
      checks: { database: 'healthy' },
      timestamp: new Date().toISOString(),
    });
  }),
);
