import express from 'express';
import { createServer } from 'http';
import { logger } from './middleware/logger';
import { requestId } from './middleware/requestId';
import { httpLogger } from './middleware/logger';
import { errorHandler } from './middleware/errorHandler';
import { healthRouter } from './health/healthRouter';
import { projectsRouter } from './routes/projects';
import { timeEntriesRouter } from './routes/timeEntries';
import { metricsRouter, metricsMiddleware } from './metrics/metricsRouter';
import { closePool, initDb } from './db/pool';

const PORT = parseInt(process.env.PORT ?? '3000', 10);

// ─── Application bootstrap ───────────────────────────────────────────────────
const app = express();

// Middleware
app.use(express.json());
app.use(requestId);       // Attach x-request-id to every request
app.use(httpLogger);      // Structured pino-http logging
app.use(metricsMiddleware); // Record Prometheus RED metrics

// Routes
app.use('/', healthRouter);            // /healthz & /readyz
app.use('/metrics', metricsRouter);    // Prometheus metrics
app.use('/api/v1/projects', projectsRouter);
app.use('/api/v1/time-entries', timeEntriesRouter);

// Global error handler (must be last)
app.use(errorHandler);

const server = createServer(app);

// ─── Graceful shutdown ────────────────────────────────────────────────────────
let isShuttingDown = false;

function shutdown(signal: string): void {
  if (isShuttingDown) return;
  isShuttingDown = true;

  logger.info({ signal }, 'Received shutdown signal — starting graceful shutdown');

  // Stop accepting new connections
  server.close(() => {
    logger.info('HTTP server closed — no new connections accepted');

    closePool()
      .then(() => {
        logger.info('PostgreSQL pool closed');
        process.exit(0);
      })
      .catch((err: unknown) => {
        logger.error({ err }, 'Error closing pool during shutdown');
        process.exit(1);
      });
  });

  // Force exit after 15 seconds if drain takes too long
  setTimeout(() => {
    logger.error('Graceful shutdown timeout — forcing exit');
    process.exit(1);
  }, 15_000).unref();
}

process.on('SIGTERM', () => void shutdown('SIGTERM'));
process.on('SIGINT', () => void shutdown('SIGINT'));

// ─── Start server ─────────────────────────────────────────────────────────────
if (process.env.NODE_ENV !== 'test') {
  void initDb()
    .then(() => {
      server.listen(PORT, () => {
        logger.info(
          {
            port: PORT,
            env: process.env.NODE_ENV,
            node_version: process.version,
          },
          'SaaS API server started',
        );
      });
    })
    .catch((err: unknown) => {
      logger.error({ err }, 'Failed to initialise database — exiting');
      process.exit(1);
    });
}

export { app }; // exported for integration tests
