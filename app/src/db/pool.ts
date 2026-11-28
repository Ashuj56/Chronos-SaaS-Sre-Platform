import { Pool } from 'pg';
import { logger } from '../middleware/logger';
import { withRetry } from './retry';

// ─── Connection pool ──────────────────────────────────────────────────────────
// Pool settings are intentionally explicit — tuning these is a key SRE lever.
// In load testing (Phase 5) we'll deliberately exhaust this pool to observe and
// fix the bottleneck, then document it in the post-mortem.
export const pool = new Pool({
  connectionString: process.env.DATABASE_URL,
  max: parseInt(process.env.DB_POOL_MAX ?? '10', 10),
  idleTimeoutMillis: parseInt(process.env.DB_IDLE_TIMEOUT_MS ?? '30000', 10),
  connectionTimeoutMillis: parseInt(process.env.DB_CONNECTION_TIMEOUT_MS ?? '5000', 10),
  // Statement timeout prevents runaway queries from holding connections
  statement_timeout: 30_000,
});

pool.on('error', (err) => {
  logger.error({ err }, 'Unexpected error on idle PostgreSQL client');
});

pool.on('connect', () => {
  logger.debug('New PostgreSQL client connected to pool');
});

// ─── Initialise / migrate schema ──────────────────────────────────────────────
export async function initDb(): Promise<void> {
  await withRetry(
    async () => {
      const client = await pool.connect();
      try {
        await client.query(`
          CREATE TABLE IF NOT EXISTS tenants (
            id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
            name TEXT NOT NULL,
            created_at TIMESTAMPTZ DEFAULT NOW()
          );

          CREATE TABLE IF NOT EXISTS projects (
            id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
            tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
            name TEXT NOT NULL,
            description TEXT,
            created_at TIMESTAMPTZ DEFAULT NOW(),
            updated_at TIMESTAMPTZ DEFAULT NOW()
          );

          CREATE INDEX IF NOT EXISTS idx_projects_tenant_id ON projects(tenant_id);

          CREATE TABLE IF NOT EXISTS time_entries (
            id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
            tenant_id UUID NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
            project_id UUID NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
            user_id TEXT NOT NULL,
            description TEXT,
            hours NUMERIC(5,2) NOT NULL CHECK (hours > 0 AND hours <= 24),
            logged_date DATE NOT NULL DEFAULT CURRENT_DATE,
            created_at TIMESTAMPTZ DEFAULT NOW()
          );

          CREATE INDEX IF NOT EXISTS idx_time_entries_project_id ON time_entries(project_id);
          CREATE INDEX IF NOT EXISTS idx_time_entries_tenant_id ON time_entries(tenant_id);
        `);
        logger.info('Database schema initialised successfully');
      } finally {
        client.release();
      }
    },
    { maxAttempts: 5, label: 'initDb' },
  );
}

// ─── Pool health check ────────────────────────────────────────────────────────
export async function checkDbHealth(): Promise<boolean> {
  try {
    const client = await pool.connect();
    try {
      await client.query('SELECT 1');
      return true;
    } finally {
      client.release();
    }
  } catch {
    return false;
  }
}

// ─── Graceful close ───────────────────────────────────────────────────────────
export async function closePool(): Promise<void> {
  await pool.end();
}
