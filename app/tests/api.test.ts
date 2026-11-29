process.env.NODE_ENV = 'test';
process.env.DATABASE_URL =
  process.env.DATABASE_URL ?? 'postgres://saasuser:saaspass@localhost:5432/saasdb';

import request from 'supertest';
import { app } from '../src/index';
import { pool, initDb, closePool } from '../src/db/pool';

// ─── Integration tests ────────────────────────────────────────────────────────
// These tests require a running PostgreSQL instance.
// Run with: docker compose up postgres -d && npm test

beforeAll(async () => {
  await initDb();
});

afterAll(async () => {
  await closePool();
});

describe('Health Endpoints', () => {
  describe('GET /healthz', () => {
    it('returns 200 and status ok', async () => {
      const res = await request(app).get('/healthz').expect(200);
      expect(res.body.status).toBe('ok');
      expect(res.body).toHaveProperty('uptime_seconds');
      expect(res.body).toHaveProperty('timestamp');
    });
  });

  describe('GET /readyz', () => {
    it('returns 200 when database is reachable', async () => {
      const res = await request(app).get('/readyz').expect(200);
      expect(res.body.status).toBe('ready');
      expect(res.body.checks.database).toBe('healthy');
    });
  });
});

describe('Projects API', () => {
  const TENANT_ID = '00000000-0000-0000-0000-000000000001';
  let createdProjectId: string;

  beforeAll(async () => {
    // Seed a test tenant
    await pool.query(
      `INSERT INTO tenants (id, name)
       VALUES ($1, 'Test Tenant')
       ON CONFLICT (id) DO NOTHING`,
      [TENANT_ID],
    );
  });

  afterAll(async () => {
    await pool.query('DELETE FROM tenants WHERE id = $1', [TENANT_ID]);
  });

  it('POST /api/v1/projects — creates a project', async () => {
    const res = await request(app)
      .post('/api/v1/projects')
      .set('x-tenant-id', TENANT_ID)
      .send({ name: 'Test Project', tenant_id: TENANT_ID })
      .expect(201);

    expect(res.body.data).toMatchObject({ name: 'Test Project', tenant_id: TENANT_ID });
    createdProjectId = res.body.data.id as string;
  });

  it('GET /api/v1/projects — lists projects for tenant', async () => {
    const res = await request(app)
      .get('/api/v1/projects')
      .set('x-tenant-id', TENANT_ID)
      .expect(200);

    expect(Array.isArray(res.body.data)).toBe(true);
    expect(res.body.data.length).toBeGreaterThanOrEqual(1);
  });

  it('GET /api/v1/projects/:id — retrieves single project', async () => {
    const res = await request(app)
      .get(`/api/v1/projects/${createdProjectId}`)
      .set('x-tenant-id', TENANT_ID)
      .expect(200);

    expect(res.body.data.id).toBe(createdProjectId);
  });

  it('GET /api/v1/projects/:id — returns 404 for wrong tenant', async () => {
    const otherTenant = '00000000-0000-0000-0000-000000000099';
    await request(app)
      .get(`/api/v1/projects/${createdProjectId}`)
      .set('x-tenant-id', otherTenant)
      .expect(404);
  });

  it('POST /api/v1/projects — returns 400 on validation error', async () => {
    const res = await request(app)
      .post('/api/v1/projects')
      .set('x-tenant-id', TENANT_ID)
      .send({ name: '', tenant_id: 'not-a-uuid' }) // invalid
      .expect(400);

    expect(res.body.code).toBe('VALIDATION_ERROR');
  });

  it('DELETE /api/v1/projects/:id — deletes the project', async () => {
    await request(app)
      .delete(`/api/v1/projects/${createdProjectId}`)
      .set('x-tenant-id', TENANT_ID)
      .expect(204);
  });
});

describe('Time Entries API', () => {
  const TENANT_ID = '00000000-0000-0000-0000-000000000002';
  let projectId: string;
  let entryId: string;

  beforeAll(async () => {
    await pool.query(
      `INSERT INTO tenants (id, name) VALUES ($1, 'Time Tenant') ON CONFLICT (id) DO NOTHING`,
      [TENANT_ID],
    );
    const res = await pool.query<{ id: string }>(
      `INSERT INTO projects (tenant_id, name) VALUES ($1, 'Time Project') RETURNING id`,
      [TENANT_ID],
    );
    projectId = res.rows[0].id;
  });

  afterAll(async () => {
    await pool.query('DELETE FROM tenants WHERE id = $1', [TENANT_ID]);
  });

  it('POST /api/v1/time-entries — creates a time entry', async () => {
    const res = await request(app)
      .post('/api/v1/time-entries')
      .set('x-tenant-id', TENANT_ID)
      .send({
        tenant_id: TENANT_ID,
        project_id: projectId,
        user_id: 'engineer@company.com',
        hours: 3.5,
        description: 'Setup CI/CD pipeline',
      })
      .expect(201);

    expect(res.body.data.hours).toBe('3.50');
    entryId = res.body.data.id as string;
  });

  it('GET /api/v1/time-entries — lists entries for tenant', async () => {
    const res = await request(app)
      .get('/api/v1/time-entries')
      .set('x-tenant-id', TENANT_ID)
      .expect(200);

    expect(res.body.data.length).toBeGreaterThanOrEqual(1);
  });

  it('DELETE /api/v1/time-entries/:id — deletes the entry', async () => {
    await request(app)
      .delete(`/api/v1/time-entries/${entryId}`)
      .set('x-tenant-id', TENANT_ID)
      .expect(204);
  });
});

describe('Metrics Endpoint', () => {
  it('GET /metrics — returns Prometheus text format', async () => {
    const res = await request(app).get('/metrics').expect(200);
    expect(res.text).toContain('http_requests_total');
    expect(res.text).toContain('http_request_duration_seconds');
  });
});
